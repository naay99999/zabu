/// Picks the model for the mode and keeps only one of them in memory. Everything runs one after the other.
public actor RewriterPair: TextRewriter {
    private let rewriter: RewriterHost
    private let translator: RewriterHost
    private let canRewrite: @Sendable () async -> Bool
    /// Ends when everything that was asked for so far is done.
    private var queue: Task<Void, Never>?

    /// `canRewrite` tells whether the rewriting model is on this Mac.
    public init(rewriter: RewriterHost, translator: RewriterHost, canRewrite: @escaping @Sendable () async -> Bool) {
        self.rewriter = rewriter
        self.translator = translator
        self.canRewrite = canRewrite
    }

    public func prepare(for mode: RewriteMode) async throws {
        try await inTurn { try await load(mode == .translate ? translator : rewriter, for: mode) }
    }

    public func rewrite(_ request: RewriteRequest) async throws -> RewriteOutput {
        try await inTurn {
            guard request.mode == .translate else { return try await write(request, with: rewriter) }
            guard SpokenCorrection.isIn(request.text) else { return try await write(request, with: translator) }
            var resolved = request
            let text = try await resolvingCorrection(request)
            resolved.text = text ?? request.text
            var output = try await write(resolved, with: translator)
            output.mayKeepCorrection = text.map(SpokenCorrection.isIn) ?? true
            return output
        }
    }

    public func unload() async {
        try? await inTurn {
            await rewriter.unload()
            await translator.unload()
        }
    }

    /// The translator keeps both versions of what was said. Nil when the rewriting model could not help.
    private func resolvingCorrection(_ request: RewriteRequest) async throws -> String? {
        guard await canRewrite() else { return nil }
        do {
            // The user's examples show translations.
            let result = try await write(
                RewriteRequest(text: request.text, mode: .translate, ending: request.ending), with: rewriter)
            switch RewriteCheck.judge(original: request.text, result: result.text, mode: .prompt) {
            case .good(let text), .checkWords(let text, _): return text
            case .unusable: return nil
            }
        } catch {
            try Task.checkCancellation()
            return nil
        }
    }

    private func write(_ request: RewriteRequest, with host: RewriterHost) async throws -> RewriteOutput {
        try await load(host, for: request.mode)
        return try await host.rewrite(request)
    }

    private func load(_ host: RewriterHost, for mode: RewriteMode) async throws {
        await (host === rewriter ? translator : rewriter).unload()
        try Task.checkCancellation()
        try await host.prepare(for: mode)
    }

    private func inTurn<T>(_ work: () async throws -> T) async throws -> T {
        let previous = queue
        let (done, finish) = AsyncStream.makeStream(of: Never.self)
        queue = Task {
            await previous?.value
            for await _ in done {}
        }
        defer { finish.finish() }
        await previous?.value
        try Task.checkCancellation()
        return try await work()
    }
}
