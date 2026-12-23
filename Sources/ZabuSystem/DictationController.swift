import AppKit
import OSLog
import Observation
import ZabuCore
import ZabuSpeech

@MainActor public protocol Recording: AnyObject {
    func start() throws
    func stop() -> [Float]
    func discard()
}

@MainActor public protocol TextInserting: AnyObject {
    func insert(_ text: String, targetPID: pid_t?) async -> PasteDecision
}

extension AudioRecorder: Recording {}
extension TextInserter: TextInserting {}

/// Runs one dictation at a time: record, transcribe, clean up, insert.
@MainActor @Observable public final class DictationController {
    public enum Status: Equatable {
        case needsSetup, loadingModel, ready, listening, transcribing
        case notice(String)
    }

    private enum Model { case notLoaded, loading, loaded }

    /// Never log transcripts, only how long things took.
    @ObservationIgnored private let logger = Logger(subsystem: "dev.zabu.Zabu", category: "dictation")

    private let engine: any TranscriptionEngine
    private let recorder: any Recording
    private let inserter: any TextInserting
    private let settings: () -> UserSettings
    private let frontmostPID: () -> pid_t?
    private let now: () -> TimeInterval
    private let devVocabulary = (try? DevVocabulary.load()) ?? []

    private var machine = DictationMachine()
    private var model = Model.notLoaded
    private var notice: String?
    /// Kept in memory only.
    public private(set) var lastTranscript: String?

    /// Identifies the current run, so a cancelled run that finishes late is ignored.
    @ObservationIgnored private var run = 0
    @ObservationIgnored private(set) var work: Task<Void, Never>?
    @ObservationIgnored private var noticeTimer: Task<Void, Never>?

    /// Called when there starts or stops being something for Esc to cancel.
    @ObservationIgnored public var onActivityChange: ((Bool) -> Void)?
    @ObservationIgnored public var onNotice: (() -> Void)?

    public init(
        engine: any TranscriptionEngine, recorder: any Recording, inserter: any TextInserting,
        settings: @escaping () -> UserSettings,
        frontmostPID: @escaping () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier },
        now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.engine = engine
        self.recorder = recorder
        self.inserter = inserter
        self.settings = settings
        self.frontmostPID = frontmostPID
        self.now = now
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
            case .loaded: return .ready
            }
        }
    }

    public func load() async {
        guard model == .notLoaded else { return }
        model = .loading
        do {
            try await engine.prepare()
            model = .loaded
            machine.isReady = true
        } catch {
            logger.error("Model failed to load: \(error)")
            model = .notLoaded
        }
    }

    /// Call after deleting the model.
    public func unload() {
        cancel()
        model = .notLoaded
        machine.isReady = false
    }

    public func press() { handle(.press(now())) }
    public func release() { handle(.release(now())) }
    public func cancel() { handle(.cancel) }
    /// The microphone went away or the time limit was reached.
    public func interrupted() { handle(.stopRequested) }

    private func handle(_ event: DictationMachine.Event) {
        let wasActive = isActive
        switch machine.handle(event) {
        case .none: break
        case .startRecording: startRecording()
        case .stopAndTranscribe: transcribe(recorder.stop(), into: frontmostPID())
        case .discardRecording: recorder.discard()
        case .cancelTranscription:
            run += 1
            work?.cancel()
        case .notifyBusy: show("กำลังถอดเสียงอยู่")
        case .notifyNotReady:
            show(model == .loading ? "กำลังโหลดโมเดล" : "ยังตั้งค่าไม่เสร็จ เปิด Zabu จาก menu bar")
        }
        if isActive != wasActive { onActivityChange?(isActive) }
    }

    private func startRecording() {
        clearNotice()
        do {
            try recorder.start()
        } catch {
            logger.error("Recording failed to start: \(error)")
            _ = machine.handle(.cancel)
            show("เปิดไมโครโฟนไม่ได้ ตรวจสิทธิ์และอุปกรณ์")
        }
    }

    private func transcribe(_ samples: [Float], into target: pid_t?) {
        run += 1
        let run = run
        guard AudioSegmenter.hasSpeech(samples) else {
            // Finishing here would confuse `handle`, which is still processing the release.
            work = Task { finish(run, notice: "ไม่ได้ยินเสียงพูด") }
            return
        }
        let started = now()
        work = Task {
            do {
                let raw = try await engine.transcribe(samples)
                guard run == self.run else { return }
                let text = cleaned(raw)
                guard !text.isEmpty else { return finish(run, notice: "ไม่ได้ยินเสียงพูด") }
                lastTranscript = text
                // The next dictation may start while the clipboard is being restored.
                finish(run)
                logger.info("Transcribed \(Double(samples.count) / 16000, format: .fixed(precision: 1)) s of audio in \(self.now() - started, format: .fixed(precision: 3)) s")
                if case .clipboardOnly = await inserter.insert(text, targetPID: target) {
                    show("คัดลอกข้อความไว้แล้ว กด ⌘V เพื่อวาง")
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
        handle(.finished)
        if let notice { show(notice) }
    }

    private func cleaned(_ raw: String) -> String {
        let settings = settings()
        let text = settings.removeFillers ? FillerFilter.apply(to: raw) : raw
        return Vocabulary(
            user: settings.vocabulary, builtIn: settings.useDevVocabulary ? devVocabulary : [],
            disabledBuiltIn: settings.disabledBuiltIn
        ).apply(to: text).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func show(_ message: String) {
        clearNotice()
        notice = message
        onNotice?()
        noticeTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { self?.notice = nil }
        }
    }

    private func clearNotice() {
        noticeTimer?.cancel()
        notice = nil
    }
}
