import AppKit
import OSLog
import Observation
import ZabuCore
import ZabuSpeech

@MainActor public protocol Recording: AnyObject {
    func start() throws
    func stop() throws -> [Float]
    func discard()
    func level() -> Float
    func samples(from start: Int) -> [Float]
}

@MainActor public protocol TextInserting: AnyObject {
    func insert(_ text: String, targetPID: pid_t?) async -> PasteDecision
}

extension AudioRecorder: Recording {}
extension TextInserter: TextInserting {}

/// Runs one dictation at a time: record, transcribe, clean up, insert.
@MainActor @Observable public final class DictationController {
    public enum Status: Equatable {
        case needsSetup, loadingModel, loadFailed, ready, listening, transcribing
        case notice(String)
    }

    private enum Model { case notLoaded, loading, loaded, failed }

    /// Never log transcripts, only how long things took.
    @ObservationIgnored private let logger = Logger(subsystem: "dev.zabu.Zabu", category: "dictation")

    private let engine: any TranscriptionEngine
    private let recorder: any Recording
    private let inserter: any TextInserting
    private let settings: () -> UserSettings
    private let frontmostPID: () -> pid_t?
    private let now: () -> TimeInterval
    private let liveInterval: Duration
    private let devVocabulary = (try? DevVocabulary.load()) ?? []

    private var machine = DictationMachine()
    private var model = Model.notLoaded
    private var notice: String?
    /// About an earlier dictation, kept back until the current one is over.
    @ObservationIgnored private var lateNotice: String?
    /// Kept in memory only.
    public private(set) var lastTranscript: String?
    /// What the user has said so far in this recording. Never stored, and never what gets inserted.
    public private(set) var liveText = LiveText()
    /// What the vocabulary changed in `lastTranscript`.
    public private(set) var lastReplacements: [Correction] = []

    /// Identifies the current run, so a cancelled run that finishes late is ignored.
    @ObservationIgnored private var run = 0
    @ObservationIgnored private(set) var work: Task<Void, Never>?
    @ObservationIgnored private var live: Task<Void, Never>?
    @ObservationIgnored private var noticeTimer: Task<Void, Never>?

    /// Called when there starts or stops being something for Esc to cancel.
    @ObservationIgnored public var onActivityChange: ((Bool) -> Void)?
    @ObservationIgnored public var onNotice: ((String) -> Void)?

    public init(
        engine: any TranscriptionEngine, recorder: any Recording, inserter: any TextInserting,
        settings: @escaping () -> UserSettings,
        frontmostPID: @escaping () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier },
        now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        liveInterval: Duration = .milliseconds(500)
    ) {
        self.engine = engine
        self.recorder = recorder
        self.inserter = inserter
        self.settings = settings
        self.frontmostPID = frontmostPID
        self.now = now
        self.liveInterval = liveInterval
    }

    public var isActive: Bool { machine.state != .idle }

    public var status: Status {
        if let notice { return .notice(notice) }
        switch machine.state {
        case .held, .latched: return .listening
        case .transcribing: return .transcribing
        case .idle:
            switch model {
            case .notLoaded: return .needsSetup
            case .loading: return .loadingModel
            case .failed: return .loadFailed
            case .loaded: return .ready
            }
        }
    }

    /// What the character should be doing.
    public var activity: Activity {
        if let notice { return .notice(notice) }
        switch machine.state {
        case .held: return .listening(handsFree: false)
        case .latched: return .listening(handsFree: true)
        case .transcribing: return .transcribing
        case .idle: return .idle
        }
    }

    /// How loud the microphone hears the user, from 0 to 1.
    public func level() -> Float { recorder.level() }

    /// Stays true while a notice covers the status.
    public var loadFailed: Bool { model == .failed }

    /// Can be called again after a failure.
    public func load() async {
        guard model == .notLoaded || model == .failed else { return }
        model = .loading
        do {
            try await engine.prepare()
            model = .loaded
            machine.isReady = true
        } catch {
            logger.error("Model failed to load: \(error)")
            model = .failed
        }
    }

    /// Call after deleting the model.
    public func unload() {
        cancel()
        model = .notLoaded
        machine.isReady = false
    }

    /// Pass the time the key moved: starting the microphone can delay the release by longer than a tap lasts.
    public func press(at time: TimeInterval? = nil) { handle(.press(time ?? now())) }
    public func release(at time: TimeInterval? = nil) { handle(.release(time ?? now())) }
    public func cancel() { handle(.cancel) }
    /// The held key turned out to be part of a shortcut. A recording that was already finished is kept.
    public func usedInShortcut() {
        if case .held = machine.state { cancel() }
    }
    /// Transcribes what was recorded before the recording ended by itself.
    public func interrupted(_ reason: AudioRecorder.Interruption) {
        let wasRecording = isActive
        handle(.stopRequested)
        if reason == .timeLimit, wasRecording { show("ครบ 5 นาทีแล้ว กำลังเขียนให้") }
    }

    private func handle(_ event: DictationMachine.Event) {
        let wasActive = isActive
        let action = machine.handle(event)
        if action == .stopAndTranscribe || action == .discardRecording { stopLiveText() }
        switch action {
        case .none: break
        case .startRecording: startRecording()
        case .stopAndTranscribe: transcribe(Result { try recorder.stop() }, into: frontmostPID())
        case .discardRecording: recorder.discard()
        case .cancelTranscription:
            run += 1
            work?.cancel()
            clearNotice()
        case .notifyBusy: show("กำลังถอดเสียงอยู่")
        case .notifyNotReady:
            switch model {
            case .loading: show("กำลังโหลดโมเดล")
            case .failed: show("โหลดโมเดลไม่สำเร็จ เปิดเมนู Zabu เพื่อลองใหม่")
            case .notLoaded, .loaded: show("ยังตั้งค่าไม่เสร็จ เปิด Zabu จาก menu bar")
            }
        }
        if !isActive, let late = lateNotice {
            lateNotice = nil
            show(late)
        }
        if isActive != wasActive { onActivityChange?(isActive) }
    }

    private func startRecording() {
        clearNotice()
        let started = now()
        do {
            try recorder.start()
            // The character appears after this, so it has to stay under 0.1 s.
            logger.notice("Microphone started in \(self.now() - started, format: .fixed(precision: 3)) s")
        } catch {
            logger.error("Recording failed to start: \(error)")
            _ = machine.handle(.cancel)
            show(Self.microphoneFailed)
            return
        }
        let settings = settings()
        // Nobody would see it with the bar hidden.
        if settings.showsCharacter, settings.showsLiveText { startLiveText() }
    }

    private func startLiveText() {
        let transcriber = LiveTranscriber(
            engine: engine, interval: liveInterval, audio: { [recorder] in recorder.samples(from: $0) },
            clean: { [weak self] in self?.cleaned($0).text ?? "" },
            show: { [weak self] in self?.liveText.update($0) })
        live = Task { await transcriber.run() }
    }

    private func stopLiveText() {
        live?.cancel()
        live = nil
        if !liveText.isEmpty { liveText = LiveText() }
    }

    private static let microphoneFailed = "เปิดไมโครโฟนไม่ได้ ตรวจสิทธิ์และอุปกรณ์"

    private func transcribe(_ recording: Result<[Float], any Error>, into target: pid_t?) {
        run += 1
        let run = run
        // Finishing before returning would confuse `handle`, which is still processing the release.
        let samples: [Float]
        do {
            samples = try recording.get()
        } catch {
            logger.error("Recording could not be read: \(error)")
            work = Task { finish(run, notice: Self.microphoneFailed) }
            return
        }
        guard AudioSegmenter.hasSpeech(samples) else {
            work = Task { finish(run, notice: "ไม่ได้ยินเสียงพูด") }
            return
        }
        let started = now()
        work = Task {
            do {
                let raw = try await engine.transcribe(samples)
                guard run == self.run else { return }
                let (text, replacements) = cleaned(raw)
                guard !text.isEmpty else { return finish(run, notice: "ไม่ได้ยินเสียงพูด") }
                lastTranscript = text
                lastReplacements = replacements
                // The next dictation may start while the clipboard is being restored.
                finish(run)
                logger.info("Transcribed \(Double(samples.count) / 16000, format: .fixed(precision: 1)) s of audio in \(self.now() - started, format: .fixed(precision: 3)) s")
                if case .clipboardOnly = await inserter.insert(text, targetPID: target) {
                    let message = "คัดลอกข้อความไว้แล้ว กด ⌘V เพื่อวาง"
                    if isActive { lateNotice = message } else { show(message) }
                }
            } catch {
                guard run == self.run else { return }
                logger.error("Transcription failed: \(error)")
                finish(run, notice: "ถอดเสียงไม่สำเร็จ ลองใหม่อีกครั้ง")
            }
        }
    }

    private func finish(_ run: Int, notice: String? = nil) {
        guard run == self.run else { return }
        let notices = [notice, lateNotice].compactMap(\.self)
        lateNotice = nil
        handle(.finished)
        if !notices.isEmpty { show(notices.joined(separator: "\n")) }
    }

    private func cleaned(_ raw: String) -> (text: String, replacements: [Correction]) {
        let settings = settings()
        let text = settings.removeFillers ? FillerFilter.apply(to: raw) : raw
        let result = Vocabulary(
            user: settings.vocabulary, builtIn: settings.useDevVocabulary ? devVocabulary : [],
            disabledBuiltIn: settings.disabledBuiltIn
        ).replacing(in: text)
        return (result.text.trimmingCharacters(in: .whitespacesAndNewlines), result.replacements)
    }

    private func show(_ message: String) {
        clearNotice()
        notice = message
        onNotice?(message)
        noticeTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { self?.notice = nil }
        }
    }

    private func clearNotice() {
        noticeTimer?.cancel()
        notice = nil
    }
}
