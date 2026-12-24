import Foundation
import ZabuCore

/// ChindaMT 4B, which translates Thai to English and can do nothing else.
public actor ChindaTranslator: TextRewriter {
    private let model: LocalModel

    public init(modelDirectory: URL) {
        // The prompt is short, so reading it again costs little.
        model = LocalModel(directory: modelDirectory, reusesPrompt: false)
    }

    public func prepare(for mode: RewriteMode) async throws {
        try await model.prepare()
    }

    public func unload() async {
        await model.unload()
    }

    public func rewrite(_ request: RewriteRequest) async throws -> RewriteOutput {
        let messages = TranslationPrompt.messages(for: request)
        return RewriteOutput(text: try await model.answer(
            to: messages, variant: messages, maxTokens: RewritePrompt.maxTokens(for: request.text)))
    }
}
