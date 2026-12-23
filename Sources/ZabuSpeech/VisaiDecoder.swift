import CoreML
import Foundation
import ZabuCore

/// Greedy attention decoder. The key/value caches live here and are fed back on every step.
final class VisaiDecoder {
    private static let layers = 6
    private static let heads = 12
    private static let headSize = 64
    private static let width = 768
    private static let slots = 256
    private static let encoderFrames = 376
    private static let endOfText = 3
    /// sot, th, transcribe, noitn, nopnc, notimestamps, nospeakerchange
    private static let prompt = [2, 18, 12, 14, 16, 7, 9]
    /// Text positions start after the 64 positions reserved for prompts.
    private static let firstTextPosition = 64
    private static let masked: Float16 = -10000

    private let cross: MLModel
    private let step: MLModel
    private let embeddings: NpyArray
    private let positions: NpyArray

    init(cross: MLModel, step: MLModel, embeddings: NpyArray, positions: NpyArray) throws {
        guard embeddings.shape[1] == Self.width, positions.shape[1] == Self.width,
              positions.shape[0] >= Self.firstTextPosition + Self.slots
        else { throw CocoaError(.fileReadCorruptFile) }
        self.cross = cross
        self.step = step
        self.embeddings = embeddings
        self.positions = positions
    }

    func decode(_ encoded: MLMultiArray, length: Int) throws -> (tokens: [Int], reachedLimit: Bool) {
        var inputs = try crossInputs(encoded, length: length)
        let pastKeys = try (0..<Self.layers).map { _ in try Self.zeros([1, Self.heads, Self.slots, Self.headSize]) }
        let pastValues = try (0..<Self.layers).map { _ in try Self.zeros([1, Self.heads, Self.slots, Self.headSize]) }
        for i in 0..<Self.layers {
            inputs["past_k\(i)"] = pastKeys[i]
            inputs["past_v\(i)"] = pastValues[i]
        }
        // One mask entry per cache slot, plus a last one for the current token, which is always visible.
        let selfMask = try Self.zeros([1, 1, 1, Self.slots + 1])
        Self.fill(selfMask) { $0 < Self.slots ? Self.masked : 0 }
        inputs["self_add"] = selfMask
        let x = try Self.zeros([1, Self.width])
        inputs["x"] = x
        let provider = try MLDictionaryFeatureProvider(dictionary: inputs)

        var tokens: [Int] = []
        var next = 0
        for slot in 0..<Self.slots {
            try Task.checkCancellation()
            let isPrompt = slot < Self.prompt.count
            let token = isPrompt ? Self.prompt[slot] : next
            if !isPrompt {
                if token == Self.endOfText { return (tokens, false) }
                tokens.append(token)
            }
            let position = positions.row(isPrompt ? slot : Self.firstTextPosition + slot - Self.prompt.count)
            let embedding = embeddings.row(token)
            Self.fill(x) { Float16(embedding[$0] + position[$0]) }

            let output = try step.prediction(from: provider)
            for i in 0..<Self.layers {
                try Self.store(output, "new_k\(i)", in: pastKeys[i], slot: slot)
                try Self.store(output, "new_v\(i)", in: pastValues[i], slot: slot)
            }
            selfMask.withUnsafeMutableBufferPointer(ofType: Float16.self) { buffer, _ in buffer[slot] = 0 }
            guard let ids = output.featureValue(for: "next_ids")?.multiArrayValue else {
                throw CocoaError(.featureUnsupported)
            }
            next = ids[0].intValue
        }
        return (tokens, next != Self.endOfText)
    }

    private func crossInputs(_ encoded: MLMultiArray, length: Int) throws -> [String: MLMultiArray] {
        // Copying drops both the padding after the speech and any row alignment in the model's own buffer.
        var speech = MLShapedArray<Float16>(encoded).scalars
        for i in min(length * Self.width, speech.count)..<speech.count { speech[i] = 0 }
        let input = MLMultiArray(MLShapedArray<Float16>(scalars: speech, shape: [1, Self.encoderFrames, Self.width]))
        let output = try cross.prediction(from: MLDictionaryFeatureProvider(dictionary: ["enc": input]))

        var inputs: [String: MLMultiArray] = [:]
        for name in output.featureNames {
            guard let array = output.featureValue(for: name)?.multiArrayValue else { continue }
            inputs[name] = array
        }
        let mask = try Self.zeros([1, 1, 1, Self.encoderFrames])
        Self.fill(mask) { $0 < length ? 0 : Self.masked }
        inputs["cross_add"] = mask
        return inputs
    }

    private static func zeros(_ shape: [Int]) throws -> MLMultiArray {
        let array = try MLMultiArray(shape: shape.map { $0 as NSNumber }, dataType: .float16)
        fill(array) { _ in 0 }
        return array
    }

    /// For arrays created by `zeros`, whose elements are contiguous.
    private static func fill(_ array: MLMultiArray, _ value: (Int) -> Float16) {
        array.withUnsafeMutableBufferPointer(ofType: Float16.self) { buffer, _ in
            for i in buffer.indices { buffer[i] = value(i) }
        }
    }

    /// Copies one new `[1, heads, 1, headSize]` row into the cache.
    private static func store(_ output: MLFeatureProvider, _ name: String, in cache: MLMultiArray, slot: Int) throws {
        guard let row = output.featureValue(for: name)?.multiArrayValue else { throw CocoaError(.featureUnsupported) }
        let headStride = row.strides[1].intValue, valueStride = row.strides[3].intValue
        row.withUnsafeBufferPointer(ofType: Float16.self) { source in
            cache.withUnsafeMutableBufferPointer(ofType: Float16.self) { target, _ in
                for head in 0..<heads {
                    let start = (head * slots + slot) * headSize
                    for i in 0..<headSize { target[start + i] = source[head * headStride + i * valueStride] }
                }
            }
        }
    }
}
