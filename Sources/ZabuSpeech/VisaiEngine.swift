import CoreML
import Foundation
import ZabuCore

/// VISAI OpenSpeech (offline, INT8 weights) on the Neural Engine.
public actor VisaiEngine: TranscriptionEngine {
    private static let encoderFrames = 376
    private static let maskValue: Float = -80
    private static let biasNames = stride(from: 1, through: 86, by: 5).map { "unf\($0)_bias" }

    private struct Loaded {
        let encoder: MLModel
        let decoder: VisaiDecoder
        let frontend: MelFrontend
        let tokenizer: SentencePieceDecoder
    }

    private let modelDirectory: URL
    private let compiledCache: URL
    private var mode: EngineMode
    private var loaded: Loaded?

    public init(modelDirectory: URL, compiledCache: URL, mode: EngineMode) {
        self.modelDirectory = modelDirectory
        self.compiledCache = compiledCache
        self.mode = mode
    }

    public func setMode(_ mode: EngineMode) {
        self.mode = mode
    }

    /// Frees the memory; the next `prepare` loads the files again.
    public func unload() {
        loaded = nil
    }

    public func prepare() async throws {
        guard loaded == nil else { return }
        let encoder = try await load("encoder_w8")
        let cross = try await load("decoder_cross_w8")
        let step = try await load("decoder_step_w8")
        // Another caller may have finished loading while this one was suspended.
        guard loaded == nil else { return }
        let loaded = Loaded(
            encoder: encoder,
            decoder: try VisaiDecoder(
                cross: cross, step: step,
                embeddings: NpyArray(url: modelDirectory.appending(path: "emb.npy")),
                positions: NpyArray(url: modelDirectory.appending(path: "pos.npy"))),
            frontend: try MelFrontend(),
            tokenizer: try SentencePieceDecoder(
                modelData: Data(contentsOf: modelDirectory.appending(path: "tokenizer.model"))))
        _ = try tokens(for: [Float](repeating: 0, count: 16000), mode: .accurate, using: loaded)
        self.loaded = loaded
    }

    public func transcribe(_ samples: [Float]) async throws -> Transcript {
        Transcript(text: try await transcribe(samples, mode: mode))
    }

    public func preview(_ samples: [Float]) async throws -> String {
        try await transcribe(samples, mode: .fast)
    }

    private func transcribe(_ samples: [Float], mode: EngineMode) async throws -> String {
        try Task.checkCancellation()
        try await prepare()
        guard let loaded else { return "" }
        let parts = try AudioSegmenter.split(samples).map { range in
            loaded.tokenizer.decode(try tokens(for: Array(samples[range]), mode: mode, using: loaded))
        }
        return TranscriptAssembly.join(parts)
    }

    private func tokens(for samples: [Float], mode: EngineMode, using loaded: Loaded) throws -> [Int] {
        try Task.checkCancellation()
        let length = MelFrontend.encoderLength(samples: samples.count)
        let output = try loaded.encoder.prediction(from: Self.encoderInput(samples, length: length, frontend: loaded.frontend))
        guard let ids = output.featureValue(for: "ctc_ids")?.multiArrayValue,
              let encoded = output.featureValue(for: "enc")?.multiArrayValue
        else { throw CocoaError(.featureUnsupported) }

        let ctc = TranscriptAssembly.collapseCTC(MLShapedArray<Int32>(ids).scalars, length: length)
        guard mode == .accurate else { return ctc }
        let result = try loaded.decoder.decode(encoded, length: length)
        return TranscriptAssembly.choose(aed: result.tokens, reachedLimit: result.reachedLimit, ctc: ctc)
    }

    private static func encoderInput(_ samples: [Float], length: Int, frontend: MelFrontend) throws -> MLFeatureProvider {
        let frames = MelFrontend.frameCount(samples: samples.count)
        let bias = MLShapedArray<Float>(
            scalars: (0..<encoderFrames).map { $0 < length ? 0 : maskValue }, shape: [1, 1, 1, encoderFrames])
        var inputs: [String: MLShapedArray<Float>] = [
            "_frontend_Div_output_0": .init(
                scalars: frontend.features(samples), shape: [1, MelFrontend.frames, MelFrontend.bins]),
            "_frontend_Unsqueeze_5_output_0__f": .init(
                scalars: (0..<MelFrontend.frames).map { $0 >= frames ? 1 : 0 }, shape: [1, MelFrontend.frames, 1]),
            "_encoder_Cast_1_output_0": .init(
                scalars: (0..<encoderFrames).map { $0 < length ? 1 : 0 }, shape: [1, encoderFrames, 1]),
        ]
        for name in biasNames { inputs[name] = bias }
        return try MLDictionaryFeatureProvider(dictionary: inputs.mapValues { MLMultiArray($0) })
    }

    /// Compiles the package once and reuses the result; a damaged cache entry is rebuilt.
    private func load(_ name: String) async throws -> MLModel {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuAndNeuralEngine
        let cached = compiledCache.appending(path: "\(name).mlmodelc")
        if let model = try? await MLModel.load(contentsOf: cached, configuration: configuration) { return model }

        let compiled = try await MLModel.compileModel(at: modelDirectory.appending(path: "\(name).mlpackage"))
        try FileManager.default.createDirectory(at: compiledCache, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: cached)
        try FileManager.default.moveItem(at: compiled, to: cached)
        return try await MLModel.load(contentsOf: cached, configuration: configuration)
    }
}
