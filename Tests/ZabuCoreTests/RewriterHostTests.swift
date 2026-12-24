import Synchronization
import Testing
@testable import ZabuCore

/// Counts what the host asks for. Loading and writing wait at a gate the test can close.
private final class FakeRewriter: TextRewriter {
    struct Failure: Error {}
    struct State {
        var loads = 0, unloads = 0, rewrites = 0, writing = 0
        var unloadedWhileWriting = false
        var isLoadBlocked = false, isWriteBlocked = false, isUnloadBlocked = false, failsToLoad = false
    }
    let state = Mutex(State())
    func set(_ change: (inout State) -> Void) { state.withLock { change(&$0) } }
    subscript<T: Sendable>(_ path: KeyPath<State, T> & Sendable) -> T { state.withLock { $0[keyPath: path] } }

    func prepare(for mode: RewriteMode) async throws {
        set { $0.loads += 1 }
        while self[\.isLoadBlocked] { await Task.yield() }
        if self[\.failsToLoad] { throw Failure() }
    }
    func rewrite(_ request: RewriteRequest) async throws -> RewriteOutput {
        set { $0.rewrites += 1; $0.writing += 1 }
        defer { set { $0.writing -= 1 } }
        while self[\.isWriteBlocked] { try Task.checkCancellation(); await Task.yield() }
        return RewriteOutput(text: "✓" + request.text)
    }
    func unload() async {
        set { $0.unloads += 1; if $0.writing > 0 { $0.unloadedWhileWriting = true } }
        while self[\.isUnloadBlocked] { await Task.yield() }
    }
}

@Suite struct RewriterHostTests {
    private let fake = FakeRewriter()
    private func host(idle: Duration = .seconds(60), limit: Duration = .seconds(30)) -> RewriterHost {
        RewriterHost(fake, idleTime: idle, loadLimit: limit)
    }
    private func rewrite(_ host: RewriterHost) async throws -> String {
        try await host.rewrite(RewriteRequest(text: "ก", mode: .prompt)).text
    }
    private func wait(_ what: Comment, until condition: () -> Bool) async throws {
        for _ in 0..<400 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        Issue.record(what)
    }

    @Test func parallelPreparesLoadOnce() async throws {
        let host = host()
        fake.set { $0.isLoadBlocked = true }
        async let first: Void = host.prepare(for: .prompt)
        async let second = rewrite(host)
        try await wait("never loaded") { fake[\.loads] == 1 }
        fake.set { $0.isLoadBlocked = false }
        try await first
        #expect(try await second == "✓ก")
        #expect(fake[\.loads] == 1)
    }

    @Test func unloadsAfterIdleTimeAndLoadsAgain() async throws {
        let host = host(idle: .milliseconds(30))
        try await host.prepare(for: .prompt)
        try await wait("never unloaded") { fake[\.unloads] == 1 }
        #expect(try await rewrite(host) == "✓ก")
        #expect(fake[\.loads] == 2)
    }

    @Test func useDuringTheCountdownKeepsItLoaded() async throws {
        let host = host(idle: .milliseconds(300))
        for _ in 0..<5 {
            _ = try await rewrite(host)
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(fake[\.unloads] == 0 && fake[\.loads] == 1)
    }

    @Test func neverUnloadsWhileRewriting() async throws {
        let host = host(idle: .milliseconds(10))
        fake.set { $0.isWriteBlocked = true }
        async let text = rewrite(host)
        try await wait("never started") { fake[\.writing] == 1 }
        async let unload: Void = host.unload()
        await host.releaseIfIdle()
        try await Task.sleep(for: .milliseconds(60))
        #expect(fake[\.unloads] == 0)
        fake.set { $0.isWriteBlocked = false }
        #expect(try await text == "✓ก")
        await unload
        #expect(fake[\.unloads] == 1 && !fake[\.unloadedWhileWriting])
    }

    @Test func memoryPressureFreesAnIdleModel() async throws {
        let host = host()
        await host.releaseIfIdle()
        #expect(fake[\.unloads] == 0)
        try await host.prepare(for: .prompt)
        await host.releaseIfIdle()
        #expect(fake[\.unloads] == 1)
    }

    @Test func unloadingWaitsForAReleaseThatHasBegun() async throws {
        let host = host()
        try await host.prepare(for: .prompt)
        fake.set { $0.isUnloadBlocked = true }
        async let release: Void = host.releaseIfIdle()
        try await wait("never released") { fake[\.unloads] == 1 }
        let isDone = Mutex(false)
        let unloading = Task { await host.unload(); isDone.withLock { $0 = true } }
        try await Task.sleep(for: .milliseconds(50))
        // Another model may only be loaded once this one is gone.
        #expect(!isDone.withLock { $0 })
        fake.set { $0.isUnloadBlocked = false }
        await unloading.value
        await release
        #expect(fake[\.unloads] == 1)
    }

    @Test func failedLoadCanBeRetried() async throws {
        let host = host()
        fake.set { $0.failsToLoad = true }
        await #expect(throws: FakeRewriter.Failure.self) { try await host.prepare(for: .prompt) }
        fake.set { $0.failsToLoad = false }
        #expect(try await rewrite(host) == "✓ก")
    }

    @Test func slowLoadThrowsButIsKeptForTheNextTime() async throws {
        let host = host(limit: .milliseconds(30))
        fake.set { $0.isLoadBlocked = true }
        await #expect(throws: RewriteError.loadTimedOut) { try await host.prepare(for: .prompt) }
        fake.set { $0.isLoadBlocked = false }
        #expect(try await rewrite(host) == "✓ก")
        #expect(fake[\.loads] == 1)
    }

    @Test func cancelledRewriteStopsAndLeavesTheModelUsable() async throws {
        let host = host()
        fake.set { $0.isWriteBlocked = true }
        let task = Task { try await rewrite(host) }
        try await wait("never started") { fake[\.writing] == 1 }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        fake.set { $0.isWriteBlocked = false }
        #expect(try await rewrite(host) == "✓ก")
        #expect(fake[\.loads] == 1)
    }

    @Test func cancellingWhileLoadingReturnsAtOnce() async throws {
        let host = host()
        fake.set { $0.isLoadBlocked = true }
        let task = Task { try await rewrite(host) }
        try await wait("never loaded") { fake[\.loads] == 1 }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        fake.set { $0.isLoadBlocked = false }
        #expect(try await rewrite(host) == "✓ก")
    }
}
