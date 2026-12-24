import Foundation
import Testing
import ZabuCore
@testable import ZabuSpeech

private struct Failure: Error {}

/// Understands everything as `text`, one per call.
private actor FakeBase: TranscriptionEngine {
    var texts: [String]
    var delay = Duration.zero
    private(set) var isTranscribing = false
    private(set) var lengths: [Int] = []
    private(set) var wasCancelled = false
    private var fails = false

    init(_ texts: [String], delay: Duration = .zero, fails: Bool = false) {
        (self.texts, self.delay, self.fails) = (texts, delay, fails)
    }
    func prepare() async throws { if fails { throw Failure() } }
    func transcribe(_ samples: [Float]) async throws -> Transcript {
        isTranscribing = true
        lengths.append(samples.count)
        do { try await Task.sleep(for: delay) } catch { wasCancelled = true; throw error }
        return Transcript(text: texts.count > 1 ? texts.removeFirst() : texts[0])
    }
    func preview(_ samples: [Float]) async throws -> String { "preview" }
}

/// Hears "คอมมิต" in everything.
private actor FakeFrames: FrameModel {
    static let pieces = ["คอม", "มิต", "ช่วย", "โค้ด"]
    private(set) var calls = 0, prepares = 0, unloads = 0
    private(set) var wasCancelled = false
    var delay: Duration
    var fails: Bool, prepareFails: Bool
    var onFrames: (@Sendable () async -> Void)?

    init(delay: Duration = .zero, fails: Bool = false, prepareFails: Bool = false, onFrames: (@Sendable () async -> Void)? = nil) {
        (self.delay, self.fails, self.prepareFails, self.onFrames) = (delay, fails, prepareFails, onFrames)
    }
    func prepare() async throws { prepares += 1; if prepareFails { throw Failure() } }
    func unload() { unloads += 1 }
    func frames(_ samples: [Float]) async throws -> CTCFrames {
        calls += 1
        await onFrames?()
        do { try await Task.sleep(for: delay) } catch { wasCancelled = true; throw error }
        if fails { throw Failure() }
        var values = [Float](repeating: -20, count: 4 * 5)
        for (frame, piece) in [2, 0, 1, 3].enumerated() { values[frame * 5 + piece] = 0 }
        return CTCFrames(logProbabilities: values, frames: 4, pieces: 5)
    }
}

@Suite struct BoostingEngineTests {
    private let words = [ListenedWord(term: "commit", spellings: ["commit", "คอมมิต"])]
    private let audio = [Float](repeating: 0.1, count: 16000)

    private func engine(
        _ base: FakeBase, _ model: FakeFrames, words: [ListenedWord]?, patience: Duration = .seconds(5)
    ) async throws -> BoostingEngine {
        let engine = BoostingEngine(base: base, model: model, pieces: { FakeFrames.pieces }, patience: patience)
        await engine.setWords(words)
        try await engine.prepare()
        await engine.finishLoading()
        return engine
    }

    @Test func writesTheWordThatWasHeard() async throws {
        let engine = try await engine(FakeBase(["ช่วยคอมมิดโค้ด"]), FakeFrames(), words: words)
        #expect(try await engine.transcribe(audio) == Transcript(
            text: "ช่วย commit โค้ด", replacements: [Correction(heard: "คอมมิด", wanted: "commit")]))
    }
    @Test func bothModelsWorkAtTheSameTime() async throws {
        let base = FakeBase(["ช่วยคอมมิดโค้ด"], delay: .milliseconds(300))
        let overlapped = Flag()
        let model = FakeFrames(onFrames: {
            for _ in 0..<200 where await !base.isTranscribing { try? await Task.sleep(for: .milliseconds(1)) }
            if await base.isTranscribing { await overlapped.set() }
        })
        _ = try await engine(base, model, words: words).transcribe(audio)
        #expect(await overlapped.value)
    }
    @Test func aFailureOfTheSecondModelChangesNothing() async throws {
        let engine = try await engine(FakeBase(["ช่วยคอมมิดโค้ด"]), FakeFrames(fails: true), words: words)
        #expect(try await engine.transcribe(audio) == Transcript(text: "ช่วยคอมมิดโค้ด"))
    }
    @Test func aSlowSecondModelIsNotWaitedFor() async throws {
        let model = FakeFrames(delay: .seconds(30))
        let engine = try await engine(FakeBase(["ช่วยคอมมิดโค้ด"]), model, words: words, patience: .milliseconds(50))
        let started = ContinuousClock.now
        #expect(try await engine.transcribe(audio) == Transcript(text: "ช่วยคอมมิดโค้ด"))
        #expect(ContinuousClock.now - started < .seconds(5))
    }
    @Test func aSecondModelThatCannotLoadIsNotUsed() async throws {
        let model = FakeFrames(prepareFails: true)
        let engine = try await engine(FakeBase(["ช่วยคอมมิดโค้ด"]), model, words: words)
        #expect(try await engine.transcribe(audio) == Transcript(text: "ช่วยคอมมิดโค้ด"))
        #expect(await model.calls == 0)
    }
    @Test func withoutItsFilesBoostingIsOff() async throws {
        let engine = BoostingEngine(base: FakeBase(["ช่วยคอมมิดโค้ด"]), model: FakeFrames(), pieces: { throw Failure() })
        await engine.setWords(words)
        try await engine.prepare()
        #expect(await engine.listenedWords == nil)
        #expect(try await engine.transcribe(audio) == Transcript(text: "ช่วยคอมมิดโค้ด"))
    }
    @Test func onlyTheFirstModelHasToLoad() async throws {
        let engine = BoostingEngine(base: FakeBase([""], fails: true), model: FakeFrames(), pieces: { FakeFrames.pieces })
        await engine.setWords(words)
        await #expect(throws: Failure.self) { try await engine.prepare() }
    }
    @Test func previewUsesTheFirstModelOnly() async throws {
        let model = FakeFrames()
        let engine = try await engine(FakeBase([""]), model, words: words)
        #expect(try await engine.preview(audio) == "preview")
        #expect(await model.calls == 0)
    }
    @Test func longSpeechIsBoostedPieceByPiece() async throws {
        let base = FakeBase(["ช่วยคอมมิดโค้ด", "คอมมิบโค้ด"]), model = FakeFrames()
        let engine = try await engine(base, model, words: words)
        let result = try await engine.transcribe([Float](repeating: 0.1, count: 40 * 16000))
        #expect(result.text == "ช่วย commit โค้ด commit โค้ด")
        #expect(result.replacements.map(\.heard) == ["คอมมิด", "คอมมิบ"])
        #expect(await model.calls == 2)
        #expect(await base.lengths.reduce(0, +) == 40 * 16000)
    }
    @Test func switchedOffItNeverLoads() async throws {
        let model = FakeFrames()
        let engine = try await engine(FakeBase(["ช่วยคอมมิดโค้ด"]), model, words: nil)
        #expect(try await engine.transcribe(audio) == Transcript(text: "ช่วยคอมมิดโค้ด"))
        #expect(await model.prepares == 0)
    }
    @Test func switchingOffFreesTheModel() async throws {
        let model = FakeFrames()
        let engine = try await engine(FakeBase(["ช่วยคอมมิดโค้ด"]), model, words: words)
        await engine.setWords(nil)
        #expect(await model.unloads == 1)
        #expect(try await engine.transcribe(audio).replacements.isEmpty)
        #expect(await model.calls == 0)
    }
    @Test func wordsCanChangeWhileRunning() async throws {
        let engine = try await engine(FakeBase(["ช่วยคอมมิดโค้ด"]), FakeFrames(), words: words)
        await engine.setWords([ListenedWord(term: "COMMIT", spellings: ["คอมมิต"])])
        #expect(try await engine.transcribe(audio).text == "ช่วย COMMIT โค้ด")
    }
    @Test func switchingOnAfterTheStartLoadsTheModel() async throws {
        let engine = try await engine(FakeBase(["ช่วยคอมมิดโค้ด"]), FakeFrames(), words: nil)
        await engine.setWords(words)
        await engine.finishLoading()
        #expect(try await engine.transcribe(audio).text == "ช่วย commit โค้ด")
    }
    @Test func cancellingStopsBoth() async throws {
        let base = FakeBase(["x"], delay: .seconds(30)), model = FakeFrames(delay: .seconds(30))
        let engine = try await engine(base, model, words: words)
        let task = Task { try await engine.transcribe(audio) }
        for _ in 0..<500 where await !base.isTranscribing { try? await Task.sleep(for: .milliseconds(2)) }
        for _ in 0..<500 where await model.calls == 0 { try? await Task.sleep(for: .milliseconds(2)) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(await base.wasCancelled)
        for _ in 0..<500 where await !model.wasCancelled { try? await Task.sleep(for: .milliseconds(2)) }
        #expect(await model.wasCancelled)
    }
    @Test func silenceStaysEmpty() async throws {
        let engine = try await engine(FakeBase([""]), FakeFrames(), words: words)
        #expect(try await engine.transcribe([]).text == "")
    }
}

private actor Flag {
    private(set) var value = false
    func set() { value = true }
}
