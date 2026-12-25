import Foundation
import Testing
import ZabuCore
import ZabuSpeech
@testable import ZabuSystem

/// Each call to `transcribe` waits until the test answers it.
private actor FakeEngine: TranscriptionEngine {
    struct Failure: Error {}
    private(set) var calls = 0
    private var waiting: [CheckedContinuation<String, any Error>] = []
    private var prepareFails: Bool

    init(prepareFails: Bool = false) { self.prepareFails = prepareFails }
    func repair() { prepareFails = false }

    func prepare() async throws { if prepareFails { throw Failure() } }
    private var boosted: [Correction] = []
    func willBoost(_ replacements: [Correction]) { boosted = replacements }
    func transcribe(_ samples: [Float]) async throws -> Transcript {
        calls += 1
        let text = try await withCheckedThrowingContinuation { waiting.append($0) }
        return Transcript(text: text, replacements: boosted)
    }
    private(set) var previews: [Int] = []
    var previewText: [String] = []
    private var failingPreviews: Set<Int> = []
    func willPreview(_ text: [String], failing: Set<Int> = []) { (previewText, failingPreviews) = (text, failing) }
    func preview(_ samples: [Float]) async throws -> String {
        previews.append(samples.count)
        if failingPreviews.contains(previews.count) { throw Failure() }
        return previewText.count > 1 ? previewText.removeFirst() : previewText.first ?? ""
    }
    func answer(_ result: Result<String, any Error>) async {
        while waiting.isEmpty { await Task.yield() }
        waiting.removeFirst().resume(with: result)
    }
}

@MainActor private final class FakeRecorder: Recording {
    var samples = [Float](repeating: 0.1, count: 16000)
    var startError: (any Error)?
    var starts = 0, discards = 0
    func start() throws { starts += 1; if let startError { throw startError } }
    var stopError: (any Error)?
    func stop() throws -> [Float] { if let stopError { throw stopError }; return samples }
    func discard() { discards += 1 }
    func level() -> Float { 0.7 }
    func samples(from start: Int) -> [Float] { Array(samples.dropFirst(start)) }
}

@MainActor private final class FakeInserter: TextInserting {
    var inserted: [(text: String, pid: pid_t?)] = []
    var decision = PasteDecision.paste
    func insert(_ text: String, targetPID: pid_t?) async -> PasteDecision {
        inserted.append((text, targetPID))
        if isSlow { await withCheckedContinuation { waiting = $0 } }
        return decision
    }
    var secureAnswers: [Bool] = []
    func focusIsSecure() -> Bool { secureAnswers.isEmpty ? false : secureAnswers.removeFirst() }
    var isSlow = false
    private var waiting: CheckedContinuation<Void, Never>?
    var isWaiting: Bool { waiting != nil }
    func finish() { isSlow = false; waiting?.resume(); waiting = nil }
}

/// Each rewrite waits until the test answers it.
private actor FakeRewriter: TextRewriter {
    struct Failure: Error {}
    private(set) var prepares = 0
    private(set) var asked: [String] = []
    private(set) var modes: [RewriteMode] = []
    private var waiting: [CheckedContinuation<String, any Error>] = []
    private var prepareFails = false

    func breakLoading() { prepareFails = true }
    private(set) var prepared: [RewriteMode] = []
    private(set) var requests: [RewriteRequest] = []
    func prepare(for mode: RewriteMode) async throws { prepares += 1; prepared.append(mode); if prepareFails { throw Failure() } }
    private(set) var keepsCorrection = false
    func keepCorrections() { keepsCorrection = true }
    func rewrite(_ request: RewriteRequest) async throws -> RewriteOutput {
        requests.append(request)
        asked.append(request.text)
        modes.append(request.mode)
        let text = try await withCheckedThrowingContinuation { waiting.append($0) }
        return RewriteOutput(text: text, mayKeepCorrection: keepsCorrection)
    }
    func unload() async {}
    func answer(_ result: Result<String, any Error>) async {
        while waiting.isEmpty { await Task.yield() }
        waiting.removeFirst().resume(with: result)
    }
}

@Suite(.language(.thai)) @MainActor struct DictationControllerTests {
    private let rewriter = FakeRewriter()
    private let engine = FakeEngine()
    private let recorder = FakeRecorder()
    private let inserter = FakeInserter()
    private final class World {
        var pid: pid_t? = 5; var time = 0.0; var settings = { var s = UserSettings(); s.useDevVocabulary = true; return s }()
        var missingModes: Set<RewriteMode> = []
        var examples: [RewriteExample] = []
        var entries: [HistoryEntry] = [], missing = 0
    }
    private let world = World()

    private func makeController(
        engine: FakeEngine? = nil, rewriteLimit: Duration = .seconds(60), slowAfter: Duration = .seconds(60)
    ) async -> DictationController {
        let controller = DictationController(
            engine: engine ?? self.engine, recorder: recorder, inserter: inserter,
            settings: { [world] in world.settings }, frontmostPID: { [world] in world.pid }, now: { [world] in world.time },
            liveInterval: .milliseconds(5), rewriter: rewriter, rewriterStatus: { [world] in world.missingModes.contains($0) ? .missing : .ready },
            examples: { [world] mode, ending in world.examples.filter { $0.mode == mode && $0.ending == ending } },
            rewriteLimit: { _, _ in rewriteLimit }, slowAfter: slowAfter)
        controller.onEntry = { [world] in world.entries.append($0) }
        controller.onRewriterMissing = { [world] in world.missing += 1 }
        await controller.load()
        return controller
    }

    private func hold(_ controller: DictationController, _ purpose: Purpose = .dictate) {
        controller.press(purpose)
        world.time += 1
        controller.release(purpose)
    }

    @Test func fullFlow() async {
        let c = await makeController()
        #expect(c.status == .ready)
        c.press()
        #expect(c.status == .listening && c.isActive)
        world.time += 1
        c.release()
        #expect(c.status == .transcribing && c.isActive)
        await engine.answer(.success("เอ่อ ช่วยคอมมิต"))
        await c.work?.value
        #expect(inserter.inserted.map(\.text) == ["ช่วย commit"])
        #expect(c.status == .ready && !c.isActive)
    }

    @Test func settingsTurnOffFiltersAndAddUserWords() async {
        world.settings.removeFillers = false
        world.settings.useDevVocabulary = false
        world.settings.vocabulary = [.init(term: "Stripe", aliases: ["skype"])]
        let c = await makeController()
        hold(c)
        await engine.answer(.success("เอ่อ คอมมิต skype"))
        await c.work?.value
        #expect(inserter.inserted.map(\.text) == ["เอ่อ คอมมิต Stripe"])
    }

    @Test(.language(.english)) func noticesInEnglish() async {
        recorder.samples = [Float](repeating: 0, count: 16000)
        let c = await makeController()
        hold(c)
        await c.work?.value
        #expect(c.status == .notice("No speech heard"))
    }

    @Test func silenceNeverReachesEngine() async {
        recorder.samples = [Float](repeating: 0, count: 16000)
        let c = await makeController()
        hold(c)
        await c.work?.value
        #expect(await engine.calls == 0)
        #expect(inserter.inserted.isEmpty)
        #expect(c.status == .notice("ไม่ได้ยินเสียงพูด"))
        #expect(!c.isActive)
    }

    @Test func targetIsCapturedAtStop() async {
        let c = await makeController()
        hold(c)
        world.pid = 9
        await engine.answer(.success("ทดสอบ"))
        await c.work?.value
        #expect(inserter.inserted.map(\.pid) == [5])
    }

    @Test func cancelDuringRecordingDiscards() async {
        let c = await makeController()
        c.press()
        c.cancel()
        #expect(recorder.discards == 1)
        #expect(c.status == .ready)
    }

    @Test func cancelledResultCannotLeakIntoNextRun() async {
        let c = await makeController()
        hold(c)
        let first = c.work
        while await engine.calls < 1 { await Task.yield() }
        c.cancel()
        #expect(c.status == .ready)
        hold(c)
        let second = c.work
        while await engine.calls < 2 { await Task.yield() }
        await engine.answer(.success("เก่า"))
        await first?.value
        #expect(inserter.inserted.isEmpty)
        #expect(c.status == .transcribing)
        await engine.answer(.success("ใหม่"))
        await second?.value
        #expect(inserter.inserted.map(\.text) == ["ใหม่"])
    }

    @Test func interruptionTranscribesPartialAudio() async {
        let c = await makeController()
        c.press()
        c.interrupted(.noMicrophone)
        #expect(c.status == .transcribing)
        await engine.answer(.success("ครึ่งเดียว"))
        await c.work?.value
        #expect(inserter.inserted.map(\.text) == ["ครึ่งเดียว"])
    }

    @Test func timeLimitSaysWhyItStoppedAndKeepsTheText() async {
        let c = await makeController()
        c.press()
        c.interrupted(.timeLimit)
        #expect(c.activity == .notice("ครบ 5 นาทีแล้ว กำลังเขียนให้"))
        await engine.answer(.success("ยังอยู่ครบ"))
        await c.work?.value
        #expect(inserter.inserted.map(\.text) == ["ยังอยู่ครบ"])
    }

    @Test func activityTellsHoldingFromHandsFree() async {
        let c = await makeController()
        #expect(c.activity == .idle)
        c.press(at: 0)
        #expect(c.activity == .listening(handsFree: false))
        #expect(c.level() == 0.7)
        c.release(at: 0.1)
        #expect(c.activity == .listening(handsFree: true))
        c.press(at: 5)
        #expect(c.activity == .transcribing)
        await engine.answer(.success("ก"))
        await c.work?.value
        #expect(c.activity == .idle)
    }

    private func wait(until done: () async -> Bool) async {
        for _ in 0..<400 where await !done() { try? await Task.sleep(for: .milliseconds(5)) }
    }

    @Test func showsTextWhileSpeakingAndInsertsTheFinalText() async {
        await engine.willPreview(["คอมมิต", "คอมมิต แล้ว"])
        let c = await makeController()
        c.press()
        await wait { c.liveText.settled == "commit แล้ว" }
        // The same clean-up as the final text.
        #expect(c.liveText == LiveText(settled: "commit แล้ว", tentative: ""))
        world.time += 1
        c.release()
        #expect(c.liveText.isEmpty)
        await engine.answer(.success("ข้อความจริง"))
        await c.work?.value
        #expect(inserter.inserted.map(\.text) == ["ข้อความจริง"] && c.liveText.isEmpty)
    }

    @Test func cancellingClearsLiveText() async {
        await engine.willPreview(["ลับ"])
        let c = await makeController()
        c.press()
        await wait { !c.liveText.isEmpty }
        c.cancel()
        #expect(c.liveText.isEmpty)
        let count = await engine.previews.count
        try? await Task.sleep(for: .milliseconds(40))
        #expect(c.liveText.isEmpty)
        #expect(await engine.previews.count <= count + 1)
    }

    @Test func liveTextCanBeTurnedOffAndSkipsSilence() async {
        await engine.willPreview(["x"])
        world.settings.showsLiveText = false
        let c = await makeController()
        c.press()
        try? await Task.sleep(for: .milliseconds(40))
        c.cancel()
        world.settings.showsLiveText = true
        recorder.samples = [Float](repeating: 0, count: 16000)
        c.press()
        try? await Task.sleep(for: .milliseconds(40))
        c.cancel()
        #expect(await engine.previews.isEmpty)
    }

    @Test func longSpeechDoesNotRepeatOldAudio() async {
        await engine.willPreview(["ท่อนแรก", "ท่อนสอง"])
        recorder.samples = [Float](repeating: 0.1, count: 40 * 16000)
        let c = await makeController()
        c.press()
        await wait { await engine.previews.count >= 4 }
        c.cancel()
        let sizes = await engine.previews
        #expect(sizes.allSatisfy { $0 <= 30 * 16000 })
        // The first piece is transcribed once and only the rest is repeated.
        #expect(sizes[0] + sizes[1] == 40 * 16000 && sizes[2...].allSatisfy { $0 == sizes[1] })
    }

    @Test func pressWhileTranscribingSaysBusy() async {
        let c = await makeController()
        hold(c)
        c.press()
        #expect(c.status == .notice("กำลังถอดเสียงอยู่"))
        #expect(recorder.starts == 1)
        await engine.answer(.success("ก"))
        await c.work?.value
    }

    @Test func engineErrorAllowsNextRun() async {
        let c = await makeController()
        hold(c)
        await engine.answer(.failure(FakeEngine.Failure()))
        await c.work?.value
        #expect(c.status == .notice("ถอดเสียงไม่สำเร็จ ลองใหม่อีกครั้ง"))
        c.press()
        #expect(c.status == .listening)
    }

    @Test func recorderStartFailureReturnsToIdle() async {
        recorder.startError = FakeEngine.Failure()
        let c = await makeController()
        c.press()
        #expect(c.status == .notice("เปิดไมโครโฟนไม่ได้ ตรวจสิทธิ์และอุปกรณ์"))
        recorder.startError = nil
        c.release()
        c.press()
        #expect(c.status == .listening)
    }

    @Test func clipboardOnlyShowsNotice() async {
        inserter.decision = .clipboardOnly(.appChanged)
        let c = await makeController()
        hold(c)
        await engine.answer(.success("ทดสอบ"))
        await c.work?.value
        #expect(c.status == .notice("คัดลอกข้อความไว้แล้ว กด ⌘V เพื่อวาง"))
    }

    @Test func cancellingRemovesTheTimeLimitNotice() async {
        let c = await makeController()
        c.press()
        c.interrupted(.timeLimit)
        c.cancel()
        #expect(c.activity == .idle)
    }

    @Test func lateNoticeWaitsForTheRecordingToEnd() async {
        inserter.decision = .clipboardOnly(.appChanged)
        inserter.isSlow = true
        let c = await makeController()
        hold(c)
        await engine.answer(.success("ทดสอบ"))
        await wait { inserter.isWaiting }
        let first = c.work
        c.press()
        inserter.finish()
        await first?.value
        #expect(c.activity == .listening(handsFree: false))
        world.time += 1
        c.release()
        #expect(c.activity == .transcribing)
        await engine.answer(.success(""))
        await c.work?.value
        // The first text is only on the clipboard, so the silent second try must not hide that.
        #expect(c.activity == .notice("ไม่ได้ยินเสียงพูด\nคัดลอกข้อความไว้แล้ว กด ⌘V เพื่อวาง"))
    }

    @Test func aFailedRoundKeepsTheTextOnScreen() async {
        await engine.willPreview(["สวัสดี"], failing: [3, 4, 5, 6])
        let c = await makeController()
        c.press()
        await wait { await engine.previews.count >= 3 }
        for _ in 0..<5 {
            #expect(!c.liveText.isEmpty)
            try? await Task.sleep(for: .milliseconds(2))
        }
        c.cancel()
    }

    @Test func noLiveTextWhenTheBarIsHidden() async {
        world.settings.showsCharacter = false
        let c = await makeController()
        c.press()
        try? await Task.sleep(for: .milliseconds(40))
        c.cancel()
        #expect(await engine.previews.isEmpty)
    }

    @Test func emptyTranscriptIsNotInserted() async {
        let c = await makeController()
        hold(c)
        await engine.answer(.success("เอ่อ"))
        await c.work?.value
        #expect(inserter.inserted.isEmpty)
        #expect(c.status == .notice("ไม่ได้ยินเสียงพูด"))
    }

    @Test func pressBeforeModelIsReady() async {
        let c = DictationController(
            engine: engine, recorder: recorder, inserter: inserter,
            settings: { UserSettings() }, frontmostPID: { 5 }, now: { 0 }, rewriter: rewriter,
            rewriterStatus: { _ in .ready })
        #expect(c.status == .needsSetup)
        c.press()
        #expect(recorder.starts == 0)
        #expect(c.status == .notice("ยังตั้งค่าไม่เสร็จ เปิด Zabu จากแถบเมนู"))
    }

    @Test func failedLoadIsReportedAndCanBeRetried() async {
        let broken = FakeEngine(prepareFails: true)
        let c = await makeController(engine: broken)
        #expect(c.status == .loadFailed)
        c.press()
        #expect(c.status == .notice("ซาบูเตรียมตัวไม่สำเร็จ เปิดเมนู Zabu เพื่อลองใหม่"))
        await broken.repair()
        await c.load()
        c.press()
        #expect(c.status == .listening)
    }

    @Test func tapIsJudgedByWhenKeysMovedNotWhenHandled() async {
        let c = await makeController()
        c.press(at: 10)
        world.time = 11
        c.release(at: 10.1)
        #expect(c.status == .listening)
    }

    @Test func fnShortcutCancelsOnlyWhileHeld() async {
        let c = await makeController()
        c.press(at: 0)
        c.usedInShortcut()
        #expect(recorder.discards == 1 && !c.isActive)

        c.press(at: 1)
        c.release(at: 1.1)
        c.press(at: 5)
        c.usedInShortcut()
        #expect(c.status == .transcribing)
        await engine.answer(.success("ยังอยู่"))
        await c.work?.value
        #expect(inserter.inserted.map(\.text) == ["ยังอยู่"])
    }

    @Test func unreadableMicrophoneIsNotCalledSilence() async {
        recorder.stopError = FakeEngine.Failure()
        let c = await makeController()
        hold(c)
        await c.work?.value
        #expect(c.status == .notice("เปิดไมโครโฟนไม่ได้ ตรวจสิทธิ์และอุปกรณ์"))
        #expect(!c.isActive)
    }

    // MARK: AI key

    /// Speaks "เอ่อ แก้ คอมมิต" with the AI key and waits for the rewriter to be asked.
    private func speakToAI(_ c: DictationController) async {
        let asked = await rewriter.asked.count
        hold(c, .rewrite)
        await engine.answer(.success("เอ่อ แก้ คอมมิต"))
        await wait { await rewriter.asked.count > asked }
    }

    @Test func aiKeyPastesTheRewrite() async {
        world.settings.rewriteMode = .polite
        let c = await makeController()
        c.press(.rewrite)
        #expect(c.activeMode == .polite && c.activity == .listening(handsFree: false))
        c.cancel()
        #expect(c.activeMode == nil)
        await speakToAI(c)
        #expect(c.activity == .rewriting(.polite, isSlow: false) && c.status == .rewriting && c.isActive)
        #expect(await rewriter.asked == ["แก้ commit"])
        #expect(await rewriter.modes == [.polite])
        await rewriter.answer(.success("รบกวนแก้ commit ให้ถูก"))
        await c.work?.value
        #expect(inserter.inserted.map(\.text) == ["รบกวนแก้ commit ให้ถูก"])
        #expect(c.status == .ready && c.activeMode == nil)
    }

    @Test func aiKeyLoadsTheModelWhileSpeaking() async {
        let c = await makeController()
        c.press(.rewrite)
        await wait { await rewriter.prepares == 1 }
        #expect(await rewriter.prepares == 1)
        #expect(c.status == .listening)
        c.cancel()
    }

    @Test func plainKeyNeverTouchesTheRewriter() async {
        let c = await makeController()
        hold(c)
        await engine.answer(.success("แก้"))
        await c.work?.value
        #expect(await rewriter.prepares == 0)
        #expect(await rewriter.asked.isEmpty)
        #expect(inserter.inserted.map(\.text) == ["แก้"])
    }

    @Test(arguments: [Result<String, any Error>.failure(FakeEngine.Failure()), .success(" "), .success("<think>ก")])
    func aFailedRewritePastesTheOriginal(answer: Result<String, any Error>) async {
        let c = await makeController()
        await speakToAI(c)
        await rewriter.answer(answer)
        await c.work?.value
        #expect(inserter.inserted.map(\.text) == ["แก้ commit"])
        #expect(c.status == .notice("เรียบเรียงไม่สำเร็จ วางข้อความเดิมให้แล้ว"))
        #expect(world.entries.map(\.rewrite) == [nil])
    }

    @Test func aModelThatCannotLoadPastesTheOriginal() async {
        await rewriter.breakLoading()
        let c = await makeController()
        hold(c, .rewrite)
        await engine.answer(.success("แก้"))
        await c.work?.value
        #expect(inserter.inserted.map(\.text) == ["แก้"])
        #expect(c.status == .notice("เรียบเรียงไม่สำเร็จ วางข้อความเดิมให้แล้ว"))
    }

    @Test func aSlowRewritePastesTheOriginal() async {
        let c = await makeController(rewriteLimit: .milliseconds(30))
        await speakToAI(c)
        await c.work?.value
        #expect(inserter.inserted.map(\.text) == ["แก้ commit"])
        #expect(c.status == .notice("เรียบเรียงไม่สำเร็จ วางข้อความเดิมให้แล้ว"))
        await rewriter.answer(.success("สายไปแล้ว"))
        #expect(inserter.inserted.count == 1)
    }

    @Test func aTextTooLongToFinishInTimeIsPastedAtOnce() async {
        let c = await makeController()
        let long = String(repeating: "ก", count: 2500)
        hold(c, .rewrite)
        await engine.answer(.success(long))
        await c.work?.value
        #expect(await rewriter.asked.isEmpty)
        #expect(inserter.inserted.map(\.text) == [long])
        #expect(c.status == .notice("ยาวเกินกว่าจะเรียบเรียงได้ทัน วางข้อความเดิมให้แล้ว"))
    }

    @Test func suspiciousResultIsPastedWithANotice() async {
        let c = await makeController()
        await speakToAI(c)
        await rewriter.answer(.success("แก้ commit 80"))
        await c.work?.value
        #expect(inserter.inserted.map(\.text) == ["แก้ commit 80"])
        #expect(c.status == .notice("ตรวจอีกครั้ง: 80"))
    }

    @Test func bothNoticesAreShownWhenNothingCouldBePasted() async {
        inserter.decision = .clipboardOnly(.appChanged)
        let c = await makeController()
        await speakToAI(c)
        await rewriter.answer(.success("แก้ commit 80"))
        await c.work?.value
        #expect(c.status == .notice("คัดลอกข้อความไว้แล้ว กด ⌘V เพื่อวาง\nตรวจอีกครั้ง: 80"))
    }

    /// The bar has two lines, and the first one says where the text is.
    @Test func afterCopyingTheWordsToCheckTakeOneLine() async {
        world.settings.rewriteMode = .translate
        await rewriter.keepCorrections()
        inserter.decision = .clipboardOnly(.appChanged)
        let c = await makeController()
        await speakToAI(c)
        await rewriter.answer(.success("Fix it"))
        await c.work?.value
        #expect(c.status == .notice("คัดลอกข้อความไว้แล้ว กด ⌘V เพื่อวาง\nตรวจอีกครั้ง: commit"))
    }

    @Test func escWhileRewritingPastesNothingAndKeepsTheOriginal() async {
        let c = await makeController()
        await speakToAI(c)
        let work = c.work
        c.cancel()
        #expect(c.activity == .idle)
        await rewriter.answer(.success("แก้ commit"))
        await work?.value
        #expect(inserter.inserted.isEmpty)
        #expect(world.entries.map(\.transcript) == ["แก้ commit"] && world.entries.first?.rewrite == nil)
    }

    @Test func dictatingRightAfterACancelledRewriteWorks() async {
        let c = await makeController()
        await speakToAI(c)
        let old = c.work
        c.cancel()
        hold(c)
        #expect(c.activity == .transcribing && c.activeMode == nil)
        await rewriter.answer(.success("เก่า"))
        await old?.value
        await engine.answer(.success("ใหม่"))
        await c.work?.value
        #expect(inserter.inserted.map(\.text) == ["ใหม่"])
    }

    @Test func missingModelDoesNotRecord() async {
        world.missingModes = [.prompt, .polite, .casual, .formal]
        let c = await makeController()
        hold(c, .rewrite)
        #expect(recorder.starts == 0 && world.missing == 1 && !c.isActive)
        #expect(c.status == .notice("ต้องดาวน์โหลดชุดเรียบเรียงก่อน"))
        hold(c)
        #expect(c.status == .transcribing)
        await engine.answer(.success("ก"))
        await c.work?.value
    }

    @Test func switchingAppsWhileRewritingKeepsTheTargetOfTheRelease() async {
        let c = await makeController()
        await speakToAI(c)
        world.pid = 9
        await rewriter.answer(.success("แก้ commit"))
        await c.work?.value
        #expect(inserter.inserted.map(\.pid) == [5])
    }

    @Test func purposeStaysWithTheKeyThatStarted() async {
        let c = await makeController()
        c.press(.rewrite)
        world.time += 1
        c.release(.dictate)
        #expect(c.status == .listening)
        c.release(.rewrite)
        #expect(c.status == .transcribing)
        c.cancel()

        // Hands-free: either key ends it, and it stays a rewrite.
        c.press(.rewrite)
        c.release(.rewrite)
        world.time += 5
        c.press(.dictate)
        #expect(c.status == .transcribing && c.activeMode == .prompt)
        c.cancel()
    }

    @Test func saysHowToStopALongRewrite() async {
        let c = await makeController(slowAfter: .milliseconds(400))
        await speakToAI(c)
        await wait { c.activity == .rewriting(.prompt, isSlow: true) }
        #expect(c.activity == .rewriting(.prompt, isSlow: true))
        await rewriter.answer(.success("แก้ commit"))
        await c.work?.value
        await speakToAI(c)
        #expect(c.activity == .rewriting(.prompt, isSlow: false))
        c.cancel()
    }

    // MARK: Translating

    @Test func translateModePastesEnglishAndKeepsTheThai() async {
        world.settings.rewriteMode = .translate
        let c = await makeController()
        await speakToAI(c)
        #expect(c.activity == .rewriting(.translate, isSlow: false))
        #expect(await rewriter.prepared.allSatisfy { $0 == .translate })
        await rewriter.answer(.success("Fix the commit"))
        await c.work?.value
        #expect(inserter.inserted.map(\.text) == ["Fix the commit"])
        #expect(world.entries.map(\.transcript) == ["แก้ commit"])
        #expect(world.entries.first?.rewrite == "Fix the commit" && world.entries.first?.mode == .translate)
        #expect(c.status == .ready)
    }

    @Test func missingTranslatorDoesNotRecord() async {
        world.missingModes = [.translate]
        world.settings.rewriteMode = .translate
        let c = await makeController()
        hold(c, .rewrite)
        #expect(recorder.starts == 0 && world.missing == 1)
        #expect(c.status == .notice("ต้องดาวน์โหลดชุดแปลก่อน"))
        world.settings.rewriteMode = .prompt
        c.press(.rewrite)
        #expect(recorder.starts == 1 && world.missing == 1)
        c.cancel()
    }

    @Test(arguments: [("Fix the commit", "มีการพูดแก้ ตรวจอีกครั้ง"), ("Fix it", "มีการพูดแก้ ตรวจอีกครั้ง: commit")])
    func anOpenCorrectionAsksToCheck(answer: String, notice: String) async {
        world.settings.rewriteMode = .translate
        await rewriter.keepCorrections()
        let c = await makeController()
        await speakToAI(c)
        await rewriter.answer(.success(answer))
        await c.work?.value
        #expect(inserter.inserted.map(\.text) == [answer])
        #expect(c.status == .notice(notice))
    }

    @Test(.language(.english)) func aFailedTranslationSaysSoInEnglish() async {
        world.settings.rewriteMode = .translate
        let c = await makeController()
        await speakToAI(c)
        await rewriter.answer(.failure(FakeEngine.Failure()))
        await c.work?.value
        #expect(c.status == .notice("Could not translate. Kept the original."))
    }

    @Test func aFailedTranslationPastesTheThai() async {
        world.settings.rewriteMode = .translate
        let c = await makeController()
        await speakToAI(c)
        await rewriter.answer(.failure(FakeEngine.Failure()))
        await c.work?.value
        #expect(inserter.inserted.map(\.text) == ["แก้ commit"])
        #expect(c.status == .notice("แปลไม่สำเร็จ วางข้อความเดิมให้แล้ว"))
        #expect(world.entries.map(\.rewrite) == [nil])
    }

    @Test func tooLongToTranslateIsPastedAtOnce() async {
        world.settings.rewriteMode = .translate
        let c = await makeController()
        hold(c, .rewrite)
        await engine.answer(.success(String(repeating: "ก", count: 2500)))
        await c.work?.value
        #expect(await rewriter.asked.isEmpty)
        #expect(c.status == .notice("ยาวเกินกว่าจะแปลได้ทัน วางข้อความเดิมให้แล้ว"))
    }

    @Test func changingTheModeWhileSpeakingDoesNotChangeThisRun() async {
        world.settings.rewriteMode = .translate
        let c = await makeController()
        c.press(.rewrite)
        world.settings.rewriteMode = .formal
        world.time += 1
        c.release(.rewrite)
        await engine.answer(.success("แก้"))
        await rewriter.answer(.success("Fix it"))
        await c.work?.value
        #expect(await rewriter.modes == [.translate])
        #expect(world.entries.first?.mode == .translate)
    }

    @Test func theModelSeesTheExamplesOfTheMode() async {
        let mine = RewriteExample(mode: .prompt, spoken: "ก", written: "ข")
        world.examples = [mine, RewriteExample(mode: .formal, spoken: "ค", written: "ง")]
        let c = await makeController()
        await speakToAI(c)
        await rewriter.answer(.success("แก้ commit"))
        await c.work?.value
        #expect(await rewriter.requests.map(\.examples) == [[mine]])
    }

    // MARK: History

    @Test func plainRunReportsAnEntry() async {
        let c = await makeController()
        hold(c)
        await engine.answer(.success("คอมมิต"))
        await c.work?.value
        #expect(world.entries.map(\.transcript) == ["commit"])
        #expect(world.entries.first?.replacements == [Correction(heard: "คอมมิต", wanted: "commit")])
        #expect(world.entries.first?.rewrite == nil && world.entries.first?.mode == nil)
    }

    /// Teaching from the history has to change the words the first model really understood.
    @Test func boostedWordsAreReportedBeforeTheVocabularys() async {
        let c = await makeController()
        await engine.willBoost([Correction(heard: "ดีพอย", wanted: "deploy")])
        hold(c)
        await engine.answer(.success("คอมมิตแล้ว deploy"))
        await c.work?.value
        #expect(world.entries.first?.replacements
            == [Correction(heard: "ดีพอย", wanted: "deploy"), Correction(heard: "คอมมิต", wanted: "commit")])
    }

    @Test func aiRunReportsBothTexts() async {
        let c = await makeController()
        await speakToAI(c)
        await rewriter.answer(.success("แก้ commit ให้ถูก"))
        await c.work?.value
        #expect(world.entries.map(\.transcript) == ["แก้ commit"])
        #expect(world.entries.first?.rewrite == "แก้ commit ให้ถูก" && world.entries.first?.mode == .prompt)
        #expect(world.entries.first?.ending == PoliteEnding.none)
    }

    @Test(arguments: [[true, false], [false, true]]) func nothingIsReportedFromAPasswordField(answers: [Bool]) async {
        inserter.secureAnswers = answers
        let c = await makeController()
        hold(c)
        await engine.answer(.success("ความลับ"))
        await c.work?.value
        #expect(world.entries.isEmpty)
        #expect(inserter.inserted.count == 1)
    }

    @Test func cancelledTranscriptionReportsNothing() async {
        let c = await makeController()
        hold(c)
        let work = c.work
        c.cancel()
        await engine.answer(.success("ก"))
        await work?.value
        #expect(world.entries.isEmpty)
    }

    // MARK: A receiver instead of the app

    @Test func aReceiverGetsTheTextInsteadOfTheApp() async {
        let controller = await makeController()
        var received: [HistoryEntry] = []
        controller.receiver = { DictationReceiver { received.append($0) } }
        hold(controller)
        await engine.answer(.success("สร้างบ้านใหม่"))
        await controller.work?.value
        #expect(received.map(\.transcript) == ["สร้างบ้านใหม่"])
        #expect(inserter.inserted.isEmpty && world.entries.isEmpty)
        #expect(controller.status == .ready)
    }

    @Test func theReceiverIsChosenWhenTalkingStarts() async {
        let controller = await makeController()
        var received = 0
        controller.receiver = { DictationReceiver { _ in received += 1 } }
        controller.press()
        controller.receiver = { nil }
        world.time += 1
        controller.release()
        await engine.answer(.success("ทดลอง"))
        await controller.work?.value
        #expect(received == 1)
        #expect(inserter.inserted.isEmpty)
        // The next one is pasted again.
        hold(controller)
        await engine.answer(.success("ทดลอง"))
        await controller.work?.value
        #expect(received == 1)
        #expect(inserter.inserted.count == 1 && world.entries.count == 1)
    }

    @Test func cancellingTellsTheReceiverNothing() async {
        let controller = await makeController()
        var received = 0
        controller.receiver = { DictationReceiver { _ in received += 1 } }
        hold(controller)
        let transcribing = controller.work
        controller.cancel()
        await engine.answer(.success("ทดลอง"))
        await transcribing?.value
        hold(controller, .rewrite)
        await engine.answer(.success("ทดลอง"))
        while await rewriter.asked.isEmpty { await Task.yield() }
        let rewriting = controller.work
        controller.cancel()
        await rewriter.answer(.success("ทดลองแล้ว"))
        await rewriting?.value
        #expect(received == 0)
        #expect(inserter.inserted.isEmpty && world.entries.isEmpty)
    }

    @Test func aReceiverAlsoGetsTheRewrite() async {
        let controller = await makeController()
        var received: [HistoryEntry] = []
        controller.receiver = { DictationReceiver { received.append($0) } }
        hold(controller, .rewrite)
        await engine.answer(.success("ช่วยแก้หน้า login หน่อย"))
        await rewriter.answer(.success("แก้หน้า login"))
        await controller.work?.value
        #expect(received.map(\.transcript) == ["ช่วยแก้หน้า login หน่อย"])
        #expect(received.map(\.rewrite) == ["แก้หน้า login"])
        #expect(inserter.inserted.isEmpty)
    }

    @Test func aReceiverHearsWhyThereIsNoText() async {
        let controller = await makeController()
        var received = 0, problems: [String] = []
        controller.receiver = { DictationReceiver(take: { _ in received += 1 }, fail: { problems.append($0) }) }
        hold(controller)
        await engine.answer(.success(""))
        await controller.work?.value
        #expect(problems == ["ไม่ได้ยินเสียงพูด"] && received == 0)
        #expect(controller.status == .notice("ไม่ได้ยินเสียงพูด"))
    }
}
