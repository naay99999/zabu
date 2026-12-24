import Foundation
import MLX
import MLXLLM
import MLXLMCommon
import ZabuCore

/// A language model that runs on the GPU of this Mac.
actor LocalModel {
    /// The start of a conversation that the model has already read.
    private struct Prefix {
        var tokens: [Int]
        var cache: [any KVCache]
    }

    /// One per setting the user can switch between, so none of them has to be read again soon.
    private static let maxPrefixes = 6

    private let directory: URL
    private let reusesPrompt: Bool
    private var model: ModelContext?
    private var prefixes: [Prefix] = []

    init(directory: URL, reusesPrompt: Bool) {
        self.directory = directory
        self.reusesPrompt = reusesPrompt
    }

    func prepare() async throws {
        _ = try await loaded()
    }

    func unload() {
        model = nil
        prefixes = []
        Memory.clearCache()
    }

    /// `variant` is the same conversation with another last text. What both share is read only once.
    func answer(to messages: [ChatMessage], variant: [ChatMessage], maxTokens limit: Int) async throws -> String {
        let model = try await loaded()
        let tokens = try tokens(for: messages, model: model)
        let prefix = reusesPrompt
            ? try prefix(of: tokens, other: try self.tokens(for: variant, model: model), model: model)
            : Prefix(tokens: [], cache: try model.model.newCache(parameters: nil))
        try Task.checkCancellation()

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
        let loaded = try await loadModel(from: directory, using: LocalTokenizerLoader())
        // Freed buffers are kept for reuse. Without a limit they grow to several hundred megabytes.
        Memory.cacheLimit = 64 << 20
        model = loaded
        return loaded
    }

    private func tokens(for messages: [ChatMessage], model: ModelContext) throws -> [Int] {
        try model.tokenizer.applyChatTemplate(
            messages: messages.map { ["role": $0.role.rawValue, "content": $0.content] as [String: any Sendable] },
            tools: nil, additionalContext: ["enable_thinking": false])
    }

    private func prefix(of tokens: [Int], other: [Int], model: ModelContext) throws -> Prefix {
        // At least one token is left to read, and one more in case the last one merged with the text.
        let shared = zip(tokens, other).prefix { $0 == $1 }.count
        let head = Array(tokens.prefix(max(0, min(shared, tokens.count - 1) - 1)))
        // The variant decides how much is shared, and it can share a little more with one text than with another.
        if let i = prefixes.firstIndex(where: { tokens.starts(with: $0.tokens) && $0.tokens.count + 8 >= head.count }) {
            let known = prefixes.remove(at: i)
            prefixes.append(known)
            return known
        }
        let cache = try model.model.newCache(parameters: nil)
        if !head.isEmpty {
            _ = model.model(MLXArray(head.map(Int32.init))[.newAxis], cache: cache)
            eval(cache.flatMap { $0.state })
        }
        let prefix = Prefix(tokens: head, cache: cache)
        prefixes.append(prefix)
        if prefixes.count > Self.maxPrefixes { prefixes.removeFirst() }
        return prefix
    }
}
