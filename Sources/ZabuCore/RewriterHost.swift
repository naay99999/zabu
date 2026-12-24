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

    public func prepare(for mode: RewriteMode) async throws {
        countdown?.cancel()
        defer { startCountdown() }
        try await load(for: mode)
    }

    public func rewrite(_ request: RewriteRequest) async throws -> RewriteOutput {
        countdown?.cancel()
        writing += 1
        defer {
            writing -= 1
            startCountdown()
        }
        try await load(for: request.mode)
        return try await rewriter.rewrite(request)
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
        // One that has already begun counts too: another model may be loaded right after this.
        await unloading?.value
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

    private func load(for mode: RewriteMode) async throws {
        watchMemory()
        await unloading?.value
        if isLoaded { return }
        let task = loading ?? Task {
            defer { loading = nil }
            try await rewriter.prepare(for: mode)
            isLoaded = true
            startCountdown()
        }
        loading = task
        do {
            try await task.value(within: loadLimit)
        } catch is TimeLimitExceeded {
            throw RewriteError.loadTimedOut
        }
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
