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
    func focusIsSecure() -> Bool
}

extension AudioRecorder: Recording {}
extension TextInserter: TextInserting {}

/// Something that gets what is said instead of the app in front.
@MainActor public struct DictationReceiver {
    public let take: (HistoryEntry) -> Void
    /// Called with the notice when nothing could be made of the recording.
    public let fail: (String) -> Void

    public init(take: @escaping (HistoryEntry) -> Void, fail: @escaping (String) -> Void = { _ in }) {
        self.take = take
        self.fail = fail
    }
}

/// Runs one dictation at a time: record, transcribe, clean up, rewrite if the AI key was used, insert.
@MainActor @Observable public final class DictationController {
    public enum Status: Equatable {
        case needsSetup, loadingModel, loadFailed, ready, listening, transcribing, rewriting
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
    private let rewriter: any TextRewriter
    private let rewriterStatus: (RewriteMode) -> RewriterStatus
    private let examples: (RewriteMode, PoliteEnding) -> [RewriteExample]
    private let rewriteLimit: (String, RewriteMode) -> Duration
    private let slowAfter: Duration
    private let devVocabulary = (try? DevVocabulary.load()) ?? []

    private var machine = DictationMachine()
    private var model = Model.notLoaded
    private var notice: String?
    /// About an earlier dictation, kept back until the current one is over.
    @ObservationIgnored private var lateNotice: String?
    /// The mode of the current run, when it was started with the AI key.
    private var mode: RewriteMode?
    private var isRewriting = false
    private var isSlow = false
    /// What the user has said so far in this recording. Never stored, and never what gets inserted.
    public private(set) var liveText = LiveText()

    /// Identifies the current run, so a cancelled run that finishes late is ignored.
    @ObservationIgnored private var run = 0
    @ObservationIgnored private(set) var work: Task<Void, Never>?
    @ObservationIgnored private var live: Task<Void, Never>?
    @ObservationIgnored private var noticeTimer: Task<Void, Never>?

    /// Called when there starts or stops being something for Esc to cancel.
    @ObservationIgnored public var onActivityChange: ((Bool) -> Void)?
    @ObservationIgnored public var onNotice: ((String) -> Void)?
    /// The AI key was pressed before its model was downloaded.
    @ObservationIgnored public var onRewriterMissing: (() -> Void)?
    /// Called for everything that was understood, except in password fields.
    @ObservationIgnored public var onEntry: ((HistoryEntry) -> Void)?
    /// Asked when a recording starts. What it returns gets the text instead of the app in front, and `onEntry` does not.
    @ObservationIgnored public var receiver: (() -> DictationReceiver?)?
    /// Of the current run.
    @ObservationIgnored private var receive: DictationReceiver?

    public init(
        engine: any TranscriptionEngine, recorder: any Recording, inserter: any TextInserting,
        settings: @escaping () -> UserSettings,
        frontmostPID: @escaping () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier },
        now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        liveInterval: Duration = .milliseconds(500),
        rewriter: any TextRewriter, rewriterStatus: @escaping (RewriteMode) -> RewriterStatus,
        examples: @escaping (RewriteMode, PoliteEnding) -> [RewriteExample] = { _, _ in [] },
        rewriteLimit: @escaping (String, RewriteMode) -> Duration = RewritePrompt.timeLimit, slowAfter: Duration = .seconds(5)
    ) {
        self.engine = engine
        self.recorder = recorder
        self.inserter = inserter
        self.settings = settings
        self.frontmostPID = frontmostPID
        self.now = now
        self.liveInterval = liveInterval
        self.rewriter = rewriter
        self.rewriterStatus = rewriterStatus
        self.examples = examples
        self.rewriteLimit = rewriteLimit
        self.slowAfter = slowAfter
    }

    public var isActive: Bool { machine.state != .idle }

    /// How the text will be rewritten. Nil for plain dictation.
    public var activeMode: RewriteMode? { isActive ? mode : nil }

    public var status: Status {
        if let notice { return .notice(notice) }
        switch machine.state {
        case .held, .latched: return .listening
        case .transcribing: return isRewriting ? .rewriting : .transcribing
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
        case .transcribing:
            if isRewriting, let mode { return .rewriting(mode, isSlow: isSlow) }
            return .transcribing
        case .idle: return .idle
        }
    }

    /// How loud the microphone hears the user, from 0 to 1.
    public func level() -> Float { recorder.level() }

    /// Stays true while a notice covers the status.
    public var loadFailed: Bool { model == .failed }
    public var isLoaded: Bool { model == .loaded }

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
    public func press(_ purpose: Purpose = .dictate, at time: TimeInterval? = nil) {
        if !isActive {
            // Without the speech model there is something more basic to say.
            if purpose == .rewrite, machine.isReady, rewriterStatus(settings().rewriteMode) == .missing {
                show(settings().rewriteMode == .translate ? L("ต้องดาวน์โหลดชุดแปลก่อน", "Download the translation files first") : L("ต้องดาวน์โหลดชุดเรียบเรียงก่อน", "Download the rewriting files first"))
                onRewriterMissing?()
                return
            }
            mode = purpose == .rewrite ? settings().rewriteMode : nil
            receive = receiver?()
        }
        let wasActive = isActive
        handle(.press(time ?? now()))
        // Loading takes over a second, about as long as saying something.
        if purpose == .rewrite, isActive, !wasActive { Task { [rewriter, mode] in if let mode { try? await rewriter.prepare(for: mode) } } }
    }

    /// Only the key that started a recording can end it by being let go.
    public func release(_ purpose: Purpose = .dictate, at time: TimeInterval? = nil) {
        guard (purpose == .rewrite) == (mode != nil) else { return }
        handle(.release(time ?? now()))
    }
    public func cancel() { handle(.cancel) }
    /// The held key turned out to be part of a shortcut. A recording that was already finished is kept.
    public func usedInShortcut() {
        if case .held = machine.state { cancel() }
    }
    /// Transcribes what was recorded before the recording ended by itself.
    public func interrupted(_ reason: AudioRecorder.Interruption) {
        let wasRecording = isActive
        handle(.stopRequested)
        if reason == .timeLimit, wasRecording { show(L("ครบ 5 นาทีแล้ว กำลังเขียนให้", "That was 5 minutes. Writing it down now.")) }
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
            isRewriting = false
            work?.cancel()
            clearNotice()
        case .notifyBusy: show(L("กำลังถอดเสียงอยู่", "Still transcribing"))
        case .notifyNotReady:
            switch model {
            case .loading: show(L("ซาบูกำลังเตรียมตัว รอสักครู่", "Zabu is getting ready. One moment."))
            case .failed: show(L("ซาบูเตรียมตัวไม่สำเร็จ เปิดเมนู Zabu เพื่อลองใหม่", "Zabu could not get ready. Try again from the Zabu menu."))
            case .notLoaded, .loaded: show(L("ยังตั้งค่าไม่เสร็จ เปิด Zabu จากแถบเมนู", "Setup is not finished. Open Zabu from the menu bar."))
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
            receive?.fail(Self.microphoneFailed)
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

    private static var microphoneFailed: String { L("เปิดไมโครโฟนไม่ได้ ตรวจสิทธิ์และอุปกรณ์", "Could not use the microphone. Check its permission and connection.") }

    private func transcribe(_ recording: Result<[Float], any Error>, into target: pid_t?) {
        run += 1
        let run = run
        // Finishing before returning would confuse `handle`, which is still processing the release.
        let samples: [Float]
        do {
            samples = try recording.get()
        } catch {
            logger.error("Recording could not be read: \(error)")
            work = Task { fail(run, notice: Self.microphoneFailed) }
            return
        }
        guard AudioSegmenter.hasSpeech(samples) else {
            work = Task { fail(run, notice: L("ไม่ได้ยินเสียงพูด", "No speech heard")) }
            return
        }
        let started = now()
        let mode = mode, receive = receive
        let isSecure = inserter.focusIsSecure()
        work = Task {
            let text: String, replacements: [Correction]
            do {
                let raw = try await engine.transcribe(samples)
                guard run == self.run else { return }
                let cleaned = cleaned(raw.text)
                (text, replacements) = (cleaned.text, raw.replacements + cleaned.replacements)
            } catch {
                guard run == self.run else { return }
                logger.error("Transcription failed: \(error)")
                fail(run, notice: L("ถอดเสียงไม่สำเร็จ ลองใหม่อีกครั้ง", "Could not transcribe. Please try again."))
                return
            }
            guard !text.isEmpty else { return fail(run, notice: L("ไม่ได้ยินเสียงพูด", "No speech heard")) }
            logger.info("Transcribed \(Double(samples.count) / 16000, format: .fixed(precision: 1)) s of audio in \(self.now() - started, format: .fixed(precision: 3)) s")

            var result = Rewritten(text: text)
            if let mode {
                result = await rewritten(text, mode: mode, run: run)
                guard run == self.run else {
                    // The user stopped the rewriting, but what they said is still worth finding again.
                    if receive == nil, !isSecure { onEntry?(HistoryEntry(transcript: text, replacements: replacements)) }
                    return
                }
            }
            let entry = HistoryEntry(
                transcript: text, replacements: replacements, rewrite: result.isRewrite ? result.text : nil,
                mode: result.isRewrite ? mode : nil, ending: result.ending)
            if let receive {
                finish(run, notice: result.notice)
                return receive.take(entry)
            }
            if !isSecure, !inserter.focusIsSecure() { onEntry?(entry) }
            // The next dictation may start while the clipboard is being restored.
            finish(run, notice: result.notice)
            if case .clipboardOnly = await inserter.insert(result.text, targetPID: target) {
                let message = [L("คัดลอกข้อความไว้แล้ว กด ⌘V เพื่อวาง", "Copied. Press ⌘V to paste."), result.secondLine ?? result.notice].compactMap(\.self).joined(separator: "\n")
                if isActive { lateNotice = message } else { show(message) }
            }
        }
    }

    private struct Rewritten {
        var text: String
        var isRewrite = false
        var ending: PoliteEnding?
        var notice: String?
        /// A shorter one, for below another notice.
        var secondLine: String?
    }

    /// Never fails: whatever goes wrong, the user gets the words they said.
    private func rewritten(_ text: String, mode: RewriteMode, run: Int) async -> Rewritten {
        let isTranslating = mode == .translate
        guard RewritePrompt.fits(text, mode: mode) else {
            return Rewritten(text: text, notice: isTranslating
                ? L("ยาวเกินกว่าจะแปลได้ทัน วางข้อความเดิมให้แล้ว", "Too long to translate. Kept the original.")
                : L("ยาวเกินกว่าจะเรียบเรียงได้ทัน วางข้อความเดิมให้แล้ว", "Too long to rewrite. Kept the original."))
        }
        let started = now()
        isSlow = false
        isRewriting = true
        let slow = Task {
            try? await Task.sleep(for: slowAfter)
            if !Task.isCancelled, run == self.run { isSlow = true }
        }
        defer {
            slow.cancel()
            if run == self.run { isRewriting = false }
        }
        do {
            // Another model may have to finish and leave first.
            let preparing = Task { [rewriter] in try await rewriter.prepare(for: mode) }
            defer { preparing.cancel() }
            try await preparing.value(within: .seconds(30))
            let ending = settings().politeEnding
            let request = RewriteRequest(text: text, mode: mode, ending: ending, examples: examples(mode, ending))
            let writing = Task { [rewriter] in try await rewriter.rewrite(request) }
            defer { writing.cancel() }
            let answer = try await writing.value(within: rewriteLimit(text, mode))
            logger.info("Rewrote \(text.count) characters in \(self.now() - started, format: .fixed(precision: 3)) s")
            switch RewriteCheck.judge(original: text, result: answer.text, mode: mode) {
            case .good(let result):
                return Rewritten(
                    text: result, isRewrite: true, ending: ending, notice: answer.mayKeepCorrection ? L("มีการพูดแก้ ตรวจอีกครั้ง", "You corrected yourself. Please check.") : nil)
            case .checkWords(let result, let words):
                return Rewritten(
                    text: result, isRewrite: true, ending: ending,
                    notice: Self.checkNotice(words, wasCorrected: answer.mayKeepCorrection),
                    secondLine: Self.checkNotice(words, wasCorrected: answer.mayKeepCorrection, isSecondLine: true))
            case .unusable: logger.error("The rewrite was not usable")
            }
        } catch {
            logger.error("Rewriting failed: \(error)")
        }
        return Rewritten(text: text, notice: isTranslating
            ? L("แปลไม่สำเร็จ วางข้อความเดิมให้แล้ว", "Could not translate. Kept the original.")
            : L("เรียบเรียงไม่สำเร็จ วางข้อความเดิมให้แล้ว", "Could not rewrite. Kept the original."))
    }

    /// The bar has room for two lines, so words that do not fit are left out.
    static func checkNotice(_ words: [String], wasCorrected: Bool, isSecondLine: Bool = false) -> String {
        let limit = isSecondLine ? 22 : 36
        var list = String((words.first ?? "").prefix(limit))
        for word in words.prefix(4).dropFirst() where list.count + word.count + 2 <= limit { list += ", " + word }
        return wasCorrected && !isSecondLine
            ? L("มีการพูดแก้ ตรวจอีกครั้ง: \(list)", "You corrected yourself. Please check: \(list)")
            : L("ตรวจอีกครั้ง: \(list)", "Please check: \(list)")
    }

    /// Ends a run that has no text to show for it.
    private func fail(_ run: Int, notice: String) {
        guard run == self.run else { return }
        let receive = receive
        finish(run, notice: notice)
        receive?.fail(notice)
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
