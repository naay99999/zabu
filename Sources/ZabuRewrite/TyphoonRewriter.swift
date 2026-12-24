import Foundation
import ZabuCore

/// Typhoon 2.5 4B, which rewrites Thai.
public actor TyphoonRewriter: TextRewriter {
    private let model: LocalModel

    public init(modelDirectory: URL) {
        model = LocalModel(directory: modelDirectory, reusesPrompt: true)
    }

    public func prepare() async throws {
        try await model.prepare()
    }

    public func unload() async {
        await model.unload()
    }

    public func rewrite(_ text: String, mode: RewriteMode, ending: PoliteEnding) async throws -> String {
        try await model.answer(
            to: RewritePrompt.messages(for: RewriteRequest(text: text, mode: mode, ending: ending)),
            variant: RewritePrompt.messages(for: RewriteRequest(text: "ก", mode: mode, ending: ending)),
            maxTokens: RewritePrompt.maxTokens(for: text))
    }
}
