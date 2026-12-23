public struct TimeLimitExceeded: Error {
    public init() {}
}

extension Task where Failure == any Error {
    /// Waits for the task, but no longer than the limit and not after the caller was cancelled. The task itself goes on.
    public func value(within limit: Duration) async throws -> Success {
        let (results, continuation) = AsyncStream.makeStream(of: Result<Success, any Error>.self)
        let work = Task<Void, Never> { continuation.yield(await self.result) }
        let clock = Task<Void, Never> {
            do { try await Task<Never, Never>.sleep(for: limit) } catch { return }
            continuation.yield(.failure(TimeLimitExceeded()))
        }
        defer {
            work.cancel()
            clock.cancel()
        }
        for await result in results { return try result.get() }
        throw Swift.CancellationError()
    }
}
