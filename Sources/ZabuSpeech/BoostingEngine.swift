import Foundation
import OSLog
import ZabuCore

/// Listens for the user's words with a second, small model next to the main one.
///
/// The main model always has the last word: whatever goes wrong with the second, its text comes back unchanged.
public actor BoostingEngine: TranscriptionEngine {
    private struct Hints: Sendable { let finds: [WordFind], heard: [HeardScalar] }

    private let logger = Logger(subsystem: "dev.zabu.Zabu", category: "boosting")
    private let base: any TranscriptionEngine
    private let model: any FrameModel
    private let loadPieces: @Sendable () throws -> [String]
    /// How long to wait for the second model after the main one has finished.
    private let patience: Duration

    private var pieces: [String]?
    private var words: [ListenedWord] = []
    /// Nil while boosting is switched off.
    private var search: WordSearch?
    private var isBaseReady = false
    private var isModelReady = false
    private var loading: Task<Void, Never>?

    public init(
        base: any TranscriptionEngine, model: any FrameModel = EdgeModel(),
        pieces: @escaping @Sendable () throws -> [String] = EdgeModel.pieces, patience: Duration = .seconds(1)
    ) {
        self.base = base
        self.model = model
        loadPieces = pieces
        self.patience = patience
    }

    /// Nil while boosting is switched off.
    public var listenedWords: [ListenedWord]? { search == nil ? nil : words }

    /// Nil switches boosting off and frees its model.
    public func setWords(_ words: [ListenedWord]?) async {
        guard let words, !words.isEmpty else {
            search = nil
            self.words = []
            loading?.cancel()
            loading = nil
            isModelReady = false
            await model.unload()
            return
        }
        guard search == nil || words != self.words else { return }
        do {
            let pieces = try pieces ?? loadPieces()
            self.pieces = pieces
            search = WordSearch(pieces: pieces, words: words + WordList.ordinary)
            self.words = words
        } catch {
            logger.error("The pieces of the second model could not be read: \(error)")
            return
        }
        startLoading()
    }

    /// Ready as soon as the main model is; the second one joins when it has loaded.
    public func prepare() async throws {
        try await base.prepare()
        isBaseReady = true
        startLoading()
    }

    /// Call after deleting the main model.
    public func unload() async {
        isBaseReady = false
        loading?.cancel()
        loading = nil
        isModelReady = false
        await model.unload()
    }

    private func startLoading() {
        guard isBaseReady, search != nil, !isModelReady, loading == nil else { return }
        loading = Task {
            do {
                try await model.prepare()
                // Switched off in the meantime.
                guard !Task.isCancelled else { return await freeIfUnused() }
                isModelReady = true
            } catch {
                logger.error("The second model failed to load: \(error)")
            }
            if !Task.isCancelled { loading = nil }
        }
    }

    private func freeIfUnused() async {
        if search == nil || !isBaseReady { await model.unload() }
    }

    /// Waits until the second model has loaded or failed.
    public func finishLoading() async {
        await loading?.value
    }

    public func preview(_ samples: [Float]) async throws -> String {
        try await base.preview(samples)
    }

    public func transcribe(_ samples: [Float]) async throws -> Transcript {
        guard let search, let pieces, isModelReady else { return try await base.transcribe(samples) }
        let words = words + WordList.ordinary
        let parts = AudioSegmenter.split(samples).map { Array(samples[$0]) }
        let hints = Task { [model] in
            var hints: [Hints] = []
            for part in parts {
                let frames = try await model.frames(part)
                try Task.checkCancellation()
                hints.append(Hints(finds: search.find(in: frames), heard: HeardScalar.read(frames, pieces: pieces)))
            }
            return hints
        }
        defer { hints.cancel() }

        var transcripts: [Transcript] = []
        for part in parts { transcripts.append(try await base.transcribe(part)) }
        do {
            for (i, hint) in try await hints.value(within: patience).enumerated() {
                let placed = WordPlacer.place(hint.finds, words: words, heard: hint.heard, in: transcripts[i].text)
                transcripts[i].text = placed.text
                transcripts[i].replacements += placed.replacements
            }
        } catch {
            try Task.checkCancellation()
            logger.error("Continuing without the second model: \(error)")
        }
        return Transcript(
            text: TranscriptAssembly.join(transcripts.map(\.text)), replacements: transcripts.flatMap(\.replacements))
    }
}
