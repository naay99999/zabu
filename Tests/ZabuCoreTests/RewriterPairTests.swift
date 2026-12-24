import Synchronization
import Testing
@testable import ZabuCore

/// Two models that write down everything they are asked to do, in one shared list.
private final class Log: Sendable {
    let events = Mutex<[String]>([])
    let loaded = Mutex<(now: Set<String>, most: Int)>(([], 0))
    func add(_ event: String) { events.withLock { $0.append(event) } }
    var all: [String] { events.withLock { $0 } }
    var most: Int { loaded.withLock { $0.most } }
}

private final class FakeModel: TextRewriter {
    struct Failure: Error {}
    struct State { var failsToLoad = false, failsToWrite = false, isBlocked = false, answer: String? }
    let name: String, log: Log
    let state = Mutex(State())
    let requests = Mutex<[RewriteRequest]>([])
    init(_ name: String, _ log: Log) { self.name = name; self.log = log }
    func set(_ change: (inout State) -> Void) { state.withLock { change(&$0) } }
    private var now: State { state.withLock { $0 } }

    func prepare(for mode: RewriteMode) async throws {
        log.add("load \(name)")
        log.loaded.withLock { $0.now.insert(name); $0.most = max($0.most, $0.now.count) }
        try? await Task.sleep(for: .milliseconds(5))
        if now.failsToLoad { log.loaded.withLock { _ = $0.now.remove(name) }; throw Failure() }
    }
    func rewrite(_ request: RewriteRequest) async throws -> RewriteOutput {
        requests.withLock { $0.append(request) }
        log.add("write \(name)")
        while now.isBlocked { try Task.checkCancellation(); await Task.yield() }
        if now.failsToWrite { throw Failure() }
        return RewriteOutput(text: now.answer ?? request.text)
    }
    func unload() async {
        log.add("unload \(name)")
        log.loaded.withLock { _ = $0.now.remove(name) }
    }
}

@Suite struct RewriterPairTests {
    private let log = Log()
    private let thai: FakeModel, english: FakeModel
    private let corrected = "ส่งวันจันทร์ เอ้ย วันอังคาร"

    init() {
        thai = FakeModel("thai", log)
        english = FakeModel("english", log)
    }
    private func pair(canRewrite: Bool = true) -> RewriterPair {
        RewriterPair(rewriter: RewriterHost(thai), translator: RewriterHost(english), canRewrite: { canRewrite })
    }

    @Test func translatingLoadsOnlyTheTranslator() async throws {
        let pair = pair()
        try await pair.prepare(for: .translate)
        #expect(try await pair.rewrite(RewriteRequest(text: "ไป", mode: .translate)) == RewriteOutput(text: "ไป"))
        #expect(log.all == ["load english", "write english"])
    }

    @Test(arguments: [RewriteMode.prompt, .polite, .casual, .formal])
    func theOtherModesLoadOnlyTheRewriter(mode: RewriteMode) async throws {
        // A correction is nothing special here.
        _ = try await pair().rewrite(RewriteRequest(text: corrected, mode: mode))
        #expect(log.all == ["load thai", "write thai"])
    }

    @Test func switchingModesFreesTheOtherModelFirst() async throws {
        let pair = pair()
        try await pair.prepare(for: .prompt)
        try await pair.prepare(for: .translate)
        try await pair.prepare(for: .formal)
        #expect(log.all == ["load thai", "unload thai", "load english", "unload english", "load thai"])
    }

    @Test func aCorrectionIsResolvedBeforeTranslating() async throws {
        thai.set { $0.answer = "ส่งวันอังคาร" }
        let result = try await pair().rewrite(RewriteRequest(text: corrected, mode: .translate))
        #expect(result == RewriteOutput(text: "ส่งวันอังคาร", mayKeepCorrection: false))
        #expect(thai.requests.withLock { $0 } == [RewriteRequest(text: corrected, mode: .translate)])
        #expect(log.all == ["load thai", "write thai", "unload thai", "load english", "write english"])
    }

    @Test func aCorrectionThatStaysInIsMentioned() async throws {
        thai.set { $0.answer = "ส่งวันจันทร์ เอ้ย ส่งวันอังคาร" }
        let result = try await pair().rewrite(RewriteRequest(text: corrected, mode: .translate))
        #expect(result == RewriteOutput(text: "ส่งวันจันทร์ เอ้ย ส่งวันอังคาร", mayKeepCorrection: true))
    }

    @Test(arguments: ["missing", "load", "write", "unusable"])
    func withoutTheRewriterACorrectionIsTranslatedAsItIs(problem: String) async throws {
        thai.set {
            $0.failsToLoad = problem == "load"
            $0.failsToWrite = problem == "write"
            $0.answer = problem == "unusable" ? "<think>" : "ส่งวันอังคาร"
        }
        let result = try await pair(canRewrite: problem != "missing").rewrite(RewriteRequest(text: corrected, mode: .translate))
        #expect(result == RewriteOutput(text: corrected, mayKeepCorrection: true))
        #expect(log.most == 1)
    }

    @Test func cancellingWhileSwitchingStops() async throws {
        let pair = pair()
        thai.set { $0.isBlocked = true }
        let task = Task { try await pair.rewrite(RewriteRequest(text: corrected, mode: .translate)) }
        while !log.all.contains("write thai") { try await Task.sleep(for: .milliseconds(1)) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(!log.all.contains("load english"))
        thai.set { $0.isBlocked = false }
        #expect(try await pair.rewrite(RewriteRequest(text: "ไป", mode: .translate)).text == "ไป")
    }

    @Test func manyRequestsAtOnceNeverHoldTwoModels() async throws {
        let pair = pair()
        try await withThrowingTaskGroup(of: String.self) { group in
            for i in 0..<12 {
                group.addTask {
                    let mode = RewriteMode.allCases[i % 5]
                    if i % 3 == 0 { try await pair.prepare(for: mode) }
                    return try await pair.rewrite(RewriteRequest(text: "\(i)", mode: mode)).text
                }
            }
            var texts: Set<String> = []
            for try await text in group { texts.insert(text) }
            #expect(texts.count == 12)
        }
        #expect(log.most == 1)
    }

    @Test func unloadingFreesEverything() async throws {
        let pair = pair()
        try await pair.prepare(for: .translate)
        await pair.unload()
        #expect(log.all == ["load english", "unload english"])
    }
}
