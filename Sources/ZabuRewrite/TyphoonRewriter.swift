import Foundation
import ZabuCore

/// Typhoon 2.5 4B, which rewrites Thai.
public actor TyphoonRewriter: TextRewriter {
    private let model: LocalModel

    public init(modelDirectory: URL) {
        model = LocalModel(directory: modelDirectory, reusesPrompt: true)
    }

    public func prepare(for mode: RewriteMode) async throws {
        try await model.prepare()
    }

    public func unload() async {
        await model.unload()
    }

    public func rewrite(_ request: RewriteRequest) async throws -> RewriteOutput {
        var other = request
        other.text = "ก"
        return RewriteOutput(text: try await model.answer(
            to: RewritePrompt.messages(for: request), variant: RewritePrompt.messages(for: other),
            maxTokens: RewritePrompt.maxTokens(for: request.text)))
    }
}
