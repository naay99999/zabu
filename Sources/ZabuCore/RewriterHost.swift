import Dispatch

public enum RewriteError: Error {
    case loadTimedOut
    /// The model kept writing far beyond the length of the text.
    case tooLong
}

/// Keeps a large model in memory only while it is being used.
public actor RewriterHost: TextRewriter {
    private let rewriter: any TextRewriter
    private let idleTime: Duration
    private let loadLimit: Duration
    /// Kept after a caller gave up waiting, so the next one joins it.
    private var loading: Task<Void, any Error>?
    private var isLoaded = false
    private var unloading: Task<Void, Never>?
    private var writing = 0
    private var countdown: Task<Void, Never>?
    private var pressure: (any DispatchSourceMemoryPressure)?

    public init(_ rewriter: any TextRewriter, idleTime: Duration = .seconds(300), loadLimit: Duration = .seconds(30)) {
        self.rewriter = rewriter
        self.idleTime = idleTime
        self.loadLimit = loadLimit
    }

    deinit { pressure?.cancel() }

    public func prepare() async throws {
        countdown?.cancel()
        defer { startCountdown() }
        try await load()
    }

    public func rewrite(_ text: String, mode: RewriteMode, ending: PoliteEnding) async throws -> String {
        countdown?.cancel()
        writing += 1
        defer {
            writing -= 1
            startCountdown()
        }
        try await load()
        return try await rewriter.rewrite(text, mode: mode, ending: ending)
    }

    /// Waits for work in progress first.
    public func unload() async {
        _ = try? await loading?.value
        while writing > 0 { try? await Task.sleep(for: .milliseconds(20)) }
        await release()
    }

    /// Frees the model unless it is being loaded or used.
    func releaseIfIdle() async {
        guard writing == 0, loading == nil else { return }
        await release()
    }

    private func release() async {
        countdown?.cancel()
        guard isLoaded, writing == 0, loading == nil else { return }
        isLoaded = false
        let task = Task { await rewriter.unload() }
        unloading = task
        await task.value
        if unloading == task { unloading = nil }
    }

    private func startCountdown() {
        countdown?.cancel()
        guard writing == 0 else { return }
        countdown = Task { [weak self, idleTime] in
            try? await Task.sleep(for: idleTime)
            if !Task.isCancelled { await self?.releaseIfIdle() }
        }
    }

    private func load() async throws {
        watchMemory()
        await unloading?.value
        if isLoaded { return }
        let task = loading ?? Task {
            defer { loading = nil }
            try await rewriter.prepare()
            isLoaded = true
            startCountdown()
        }
        loading = task
        try await wait(for: task)
    }

    /// Returns when the load is done, the limit has passed or the caller was cancelled. The load itself goes on.
    private func wait(for task: Task<Void, any Error>) async throws {
        let (results, continuation) = AsyncStream.makeStream(of: Result<Void, any Error>.self)
        let load = Task { continuation.yield(await task.result) }
        let limit = Task { [loadLimit] in
            try await Task.sleep(for: loadLimit)
            continuation.yield(.failure(RewriteError.loadTimedOut))
        }
        defer {
            load.cancel()
            limit.cancel()
        }
        for await result in results { return try result.get() }
        throw CancellationError()
    }

    private func watchMemory() {
        guard pressure == nil else { return }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .global())
        source.setEventHandler { [weak self] in
            Task { await self?.releaseIfIdle() }
        }
        source.activate()
        pressure = source
    }
}
