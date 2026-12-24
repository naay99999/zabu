import Foundation
import ZabuCore

public struct Transcript: Sendable, Equatable {
    public var text: String
    /// Listed words that were written over what the model understood.
    public var replacements: [Correction]

    public init(text: String, replacements: [Correction] = []) {
        self.text = text
        self.replacements = replacements
    }
}

/// Turns speech into text on this machine. Add another model by conforming to this.
public protocol TranscriptionEngine: Sendable {
    /// Loads and warms up the model. Safe to call again.
    func prepare() async throws
    /// `samples` are 16 kHz mono, any length.
    func transcribe(_ samples: [Float]) async throws -> Transcript
    /// A quick, less exact version for showing text while the user speaks.
    func preview(_ samples: [Float]) async throws -> String
}

enum TranscriptAssembly {
    private static let blank: Int32 = 0

    /// Greedy CTC: merge repeats, then drop blanks.
    static func collapseCTC(_ ids: [Int32], length: Int) -> [Int] {
        var result: [Int] = []
        var previous = blank
        for id in ids.prefix(length) {
            if id != blank, id != previous { result.append(Int(id)) }
            previous = id
        }
        return result
    }

    /// A decoder that runs out of room is almost always repeating itself; CTC cannot loop.
    static func choose(aed: [Int], reachedLimit: Bool, ctc: [Int]) -> [Int] {
        reachedLimit ? ctc : aed
    }

    static func join(_ parts: [String]) -> String {
        parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: " ")
    }
}
