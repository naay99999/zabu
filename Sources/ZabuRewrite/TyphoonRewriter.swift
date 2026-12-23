import Foundation
import MLX
import MLXLLM
import MLXLMCommon
import ZabuCore

/// Typhoon 2.5 4B, running on the GPU of this Mac.
public actor TyphoonRewriter: TextRewriter {
    private struct Style: Hashable {
        var mode: RewriteMode
        var ending: PoliteEnding
    }

    /// The rules and examples, already read by the model. They are the same for every text in one style.
    private struct Prefix {
        var tokens: [Int]
        var cache: [any KVCache]
    }

    private let modelDirectory: URL
    private var model: ModelContext?
    private var prefixes: [Style: Prefix] = [:]

    public init(modelDirectory: URL) {
        self.modelDirectory = modelDirectory
    }

    public func prepare() async throws {
        _ = try await loaded()
    }

    public func unload() {
        model = nil
        prefixes = [:]
        Memory.clearCache()
    }

    public func rewrite(_ text: String, mode: RewriteMode, ending: PoliteEnding) async throws -> String {
        let model = try await loaded()
        let tokens = try tokens(for: text, mode: mode, ending: ending, model: model)
        let prefix = try prefix(of: tokens, style: Style(mode: mode, ending: ending), model: model)
        try Task.checkCancellation()

        let limit = RewritePrompt.maxTokens(for: text)
        var iterator = try TokenIterator(
            input: LMInput(tokens: MLXArray(tokens[prefix.tokens.count...].map(Int32.init))), model: model.model,
            cache: prefix.cache.map { $0.copy() }, parameters: GenerateParameters(maxTokens: limit + 1, temperature: 0))
        // The iterator works one token ahead. Let that finish before the memory is used for something else.
        defer { Stream.defaultStream.synchronize() }

        var endings = model.configuration.eosTokenIds
        if let end = model.tokenizer.eosTokenId { endings.insert(end) }
        var written: [Int] = []
        while let token = iterator.next(), !endings.contains(token) {
            try Task.checkCancellation()
            guard written.count < limit else { throw RewriteError.tooLong }
            written.append(token)
        }
        return model.tokenizer.decode(tokenIds: written, skipSpecialTokens: false)
    }

    private func loaded() async throws -> ModelContext {
        if let model { return model }
        let loaded = try await loadModel(from: modelDirectory, using: LocalTokenizerLoader())
        // Freed buffers are kept for reuse. Without a limit they grow to several hundred megabytes.
        Memory.cacheLimit = 64 << 20
        model = loaded
        return loaded
    }

    private func tokens(for text: String, mode: RewriteMode, ending: PoliteEnding, model: ModelContext) throws -> [Int] {
        let messages = RewritePrompt.messages(for: text, mode: mode, ending: ending).map {
            ["role": $0.role.rawValue, "content": $0.content] as [String: any Sendable]
        }
        return try model.tokenizer.applyChatTemplate(
            messages: messages, tools: nil, additionalContext: ["enable_thinking": false])
    }

    private func prefix(of tokens: [Int], style: Style, model: ModelContext) throws -> Prefix {
        if let known = prefixes[style], tokens.starts(with: known.tokens) { return known }
        let other = try self.tokens(for: "ก", mode: style.mode, ending: style.ending, model: model)
        // At least one token is left to read, and one more in case the last one merged with the text.
        let shared = zip(tokens, other).prefix { $0 == $1 }.count
        let head = Array(tokens.prefix(max(0, min(shared, tokens.count - 1) - 1)))
        let cache = try model.model.newCache(parameters: nil)
        if !head.isEmpty {
            _ = model.model(MLXArray(head.map(Int32.init))[.newAxis], cache: cache)
            eval(cache.flatMap { $0.state })
        }
        let prefix = Prefix(tokens: head, cache: cache)
        prefixes[style] = prefix
        return prefix
    }
}
