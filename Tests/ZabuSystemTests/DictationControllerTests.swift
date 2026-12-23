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
    func transcribe(_ samples: [Float]) async throws -> String {
        calls += 1
        return try await withCheckedThrowingContinuation { waiting.append($0) }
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
}

@MainActor private final class FakeInserter: TextInserting {
    var inserted: [(text: String, pid: pid_t?)] = []
    var decision = PasteDecision.paste
    func insert(_ text: String, targetPID: pid_t?) async -> PasteDecision {
        inserted.append((text, targetPID))
        return decision
    }
}

@Suite @MainActor struct DictationControllerTests {
    private let engine = FakeEngine()
    private let recorder = FakeRecorder()
    private let inserter = FakeInserter()
    private final class World { var pid: pid_t? = 5; var time = 0.0; var settings = UserSettings() }
    private let world = World()

    private func makeController(engine: FakeEngine? = nil) async -> DictationController {
        let controller = DictationController(
            engine: engine ?? self.engine, recorder: recorder, inserter: inserter,
            settings: { [world] in world.settings }, frontmostPID: { [world] in world.pid }, now: { [world] in world.time })
        await controller.load()
        return controller
    }

    private func hold(_ controller: DictationController) {
        controller.press()
        world.time += 1
        controller.release()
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
        #expect(c.lastTranscript == "ช่วย commit")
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
            settings: { UserSettings() }, frontmostPID: { 5 }, now: { 0 })
        #expect(c.status == .needsSetup)
        c.press()
        #expect(recorder.starts == 0)
        #expect(c.status == .notice("ยังตั้งค่าไม่เสร็จ เปิด Zabu จาก menu bar"))
    }

    @Test func failedLoadIsReportedAndCanBeRetried() async {
        let broken = FakeEngine(prepareFails: true)
        let c = await makeController(engine: broken)
        #expect(c.status == .loadFailed)
        c.press()
        #expect(c.status == .notice("โหลดโมเดลไม่สำเร็จ เปิดเมนู Zabu เพื่อลองใหม่"))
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

    @Test func remembersReplacementsOfTheLastTranscript() async {
        let c = await makeController()
        hold(c)
        await engine.answer(.success("คอมมิต"))
        await c.work?.value
        #expect(c.lastReplacements == [Correction(heard: "คอมมิต", wanted: "commit")])
    }
}
