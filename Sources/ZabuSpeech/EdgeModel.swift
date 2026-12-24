import CoreML
import Foundation
import ZabuCore

/// A model that tells how likely every piece of text is at every moment.
public protocol FrameModel: Sendable {
    /// Safe to call again.
    func prepare() async throws
    func unload() async
    /// `samples` are 16 kHz mono, at most 30 s.
    func frames(_ samples: [Float]) async throws -> CTCFrames
}

/// Typhoon ASR Edge by SCB 10X (CC BY-SA 4.0), encoder and CTC head, converted by `scripts/edge/convert.py`.
public actor EdgeModel: FrameModel {
    private static let resources = ResourceBundle.named("Zabu_ZabuSpeech", else: .module)

    private let units: MLComputeUnits
    private var loaded: (model: MLModel, frontend: MelFrontend)?

    public init(units: MLComputeUnits = .cpuAndGPU) {
        self.units = units
    }

    /// The text of every piece by id. The blank comes after them.
    public static func pieces() throws -> [String] {
        try SentencePieceDecoder(modelData: Data(contentsOf: resource("typhoon-edge", "model"))).texts
    }

    private static func resource(_ name: String, _ type: String) throws -> URL {
        guard let url = resources?.url(forResource: name, withExtension: type) else { throw CocoaError(.fileNoSuchFile) }
        return url
    }

    public func prepare() async throws {
        guard loaded == nil else { return }
        let configuration = MLModelConfiguration()
        configuration.computeUnits = units
        let model = try await MLModel.load(contentsOf: Self.resource("typhoon-edge", "mlmodelc"), configuration: configuration)
        // Another caller may have finished loading while this one was suspended.
        guard loaded == nil else { return }
        let ready = (model, try MelFrontend(style: .nemo))
        _ = try Self.run([Float](repeating: 0, count: 16000), on: ready)
        loaded = ready
    }

    public func unload() {
        loaded = nil
    }

    public func frames(_ samples: [Float]) async throws -> CTCFrames {
        try Task.checkCancellation()
        try await prepare()
        guard let loaded else { throw CancellationError() }
        return try Self.run(samples, on: loaded)
    }

    private static func run(_ samples: [Float], on loaded: (model: MLModel, frontend: MelFrontend)) throws -> CTCFrames {
        let frames = MelFrontend.nemoFrameCount(samples: samples.count)
        guard frames > 0 else { return CTCFrames(logProbabilities: [], frames: 0, pieces: 1) }
        let rows = loaded.frontend.features(samples)
        var columns = [Float](repeating: 0, count: rows.count)
        for frame in 0..<frames {
            for bin in 0..<MelFrontend.bins {
                columns[bin * MelFrontend.frames + frame] = rows[frame * MelFrontend.bins + bin]
            }
        }
        let input = try MLDictionaryFeatureProvider(dictionary: [
            "mel": MLMultiArray(MLShapedArray<Float>(scalars: columns, shape: [1, MelFrontend.bins, MelFrontend.frames])),
            "length": MLMultiArray(MLShapedArray<Int32>(scalars: [Int32(frames)], shape: [1])),
        ])
        guard let output = try loaded.model.prediction(from: input).featureValue(for: "logp")?.multiArrayValue else {
            throw CocoaError(.featureUnsupported)
        }
        let pieces = output.shape[2].intValue, heard = (frames + 7) / 8
        return CTCFrames(
            logProbabilities: Array(MLShapedArray<Float>(output).scalars.prefix(heard * pieces)), frames: heard, pieces: pieces)
    }
}
