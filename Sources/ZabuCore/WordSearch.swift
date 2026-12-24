import Foundation

/// How likely every piece of text is in every 80 ms. The blank is the last piece.
public struct CTCFrames: Sendable {
    public let logProbabilities: [Float]
    public let frames: Int
    public let pieces: Int

    public init(logProbabilities: [Float], frames: Int, pieces: Int) {
        precondition(logProbabilities.count == frames * pieces)
        self.logProbabilities = logProbabilities
        self.frames = frames
        self.pieces = pieces
    }
}

public struct WordFind: Sendable, Equatable {
    public var term: String
    public var spelling: String
    /// Average per character: 0 is a perfect match.
    public var score: Float
    public var worst: Float
    /// Characters of the spelling that the model can write.
    public var length: Int
    public var frames: ClosedRange<Int>
}

/// Finds listed words in what a speech model considered possible, also where it settled on something else.
///
/// The method is that of `boosting/asr/kws.py` in https://github.com/warit-s/typhoon-asr-edge,
/// Copyright 2026 Warit Sirichotedumrong, Apache License 2.0; rewritten in Swift for Zabu.
public struct WordSearch: Sendable {
    /// Some of a spelling's characters, from `start` up to `end`, written by any of `pieces`.
    private struct Step: Sendable { let start: Int, end: Int, pieces: [Int] }
    private struct Spelling: Sendable { let text: String, length: Int, steps: [Step] }
    private struct Path {
        var score = -Double.infinity
        var start = 0
        /// The step taken last, which may go on sounding.
        var step = -1
        var worst = 0.0
    }

    private static let skipCost = -5.0

    private let words: [(term: String, spellings: [Spelling])]

    /// `pieces` are the texts of the model's pieces by id, without the blank.
    public init(pieces: [String], words: [ListenedWord]) {
        var ids: [String: [Int]] = [:]
        for (id, piece) in pieces.enumerated() {
            let text = String(piece.drop { $0 == " " }).lowercased()
            if !text.isEmpty { ids[text, default: []].append(id) }
        }
        let known = Set(ids.keys.flatMap(\.unicodeScalars))
        let longest = ids.keys.map(\.unicodeScalars.count).max() ?? 0
        self.words = words.map { word in
            (word.term, word.spellings.compactMap { Self.compile($0, ids: ids, known: known, longest: longest) })
        }
    }

    private static func compile(
        _ text: String, ids: [String: [Int]], known: Set<Unicode.Scalar>, longest: Int
    ) -> Spelling? {
        let scalars = text.precomposedStringWithCompatibilityMapping.lowercased().unicodeScalars.filter(known.contains)
        let characters = Array(scalars)
        var steps: [Step] = []
        var reachable = Set([0])
        for start in characters.indices {
            for end in start + 1..<min(characters.count, start + longest) + 1 {
                guard let pieces = ids[String(String.UnicodeScalarView(characters[start..<end]))] else { continue }
                steps.append(Step(start: start, end: end, pieces: pieces))
                if reachable.contains(start) { reachable.insert(end) }
            }
        }
        guard !characters.isEmpty, reachable.contains(characters.count) else { return nil }
        return Spelling(text: text, length: characters.count, steps: steps)
    }

    /// The best place for every word, however unlikely.
    public func find(in frames: CTCFrames) -> [WordFind] {
        guard frames.frames > 0, !words.isEmpty else { return [] }
        let loudest = (0..<frames.frames).map { frame in
            frames.logProbabilities[frame * frames.pieces..<(frame + 1) * frames.pieces].max()!
        }
        let results = Results(count: words.count)
        DispatchQueue.concurrentPerform(iterations: words.count) { index in
            let (term, spellings) = words[index]
            var best: WordFind?
            for spelling in spellings {
                guard let find = Self.search(spelling, term: term, in: frames, loudest: loudest) else { continue }
                if best.map({ find.score > $0.score }) ?? true { best = find }
            }
            results.set(best, at: index)
        }
        return results.values
    }

    /// Every character of the spelling is a state. A path moves on with a step, waits on the blank or by repeating its
    /// last step, and may skip a character at a cost. Scores are relative to the loudest piece of each frame.
    private static func search(_ spelling: Spelling, term: String, in frames: CTCFrames, loudest: [Float]) -> WordFind? {
        let last = spelling.length, blank = frames.pieces - 1
        var paths = [Path](repeating: Path(), count: last + 1), next = paths
        var heard = [Double](repeating: 0, count: spelling.steps.count)
        var best: (score: Double, worst: Double, frames: ClosedRange<Int>)?

        frames.logProbabilities.withUnsafeBufferPointer { values in
            for frame in 0..<frames.frames {
                let row = frame * frames.pieces
                for (index, step) in spelling.steps.enumerated() {
                    var value = -Float.infinity
                    for piece in step.pieces { value = max(value, values[row + piece]) }
                    heard[index] = Double(value - loudest[frame])
                }
                let silence = Double(values[row + blank] - loudest[frame])

                for state in 1...last {
                    next[state] = paths[state]
                    next[state].score = -.infinity
                }
                for (index, step) in spelling.steps.enumerated() {
                    let from = step.start == 0 ? Path(score: 0, start: frame) : paths[step.start]
                    let score = from.score + heard[index]
                    guard score > next[step.end].score else { continue }
                    next[step.end] = Path(
                        score: score, start: from.start, step: index, worst: min(from.worst, heard[index]))
                }
                for state in 1...last where paths[state].score > -.infinity {
                    let path = paths[state]
                    let cost = max(silence, path.step >= 0 ? heard[path.step] : -.infinity)
                    guard path.score + cost > next[state].score else { continue }
                    next[state].score = path.score + cost
                    next[state].start = path.start
                    next[state].step = path.step
                    next[state].worst = min(path.worst, cost)
                }
                for state in 1..<last where next[state].score + skipCost > next[state + 1].score {
                    next[state + 1] = next[state]
                    next[state + 1].score += skipCost
                    next[state + 1].worst = min(next[state].worst, skipCost)
                }
                swap(&paths, &next)

                let end = paths[last]
                if end.score > -.infinity {
                    let score = end.score / Double(last)
                    if best.map({ score > $0.score }) ?? true { best = (score, end.worst, end.start...frame) }
                    paths[last].score = -.infinity
                }
            }
        }
        return best.map {
            WordFind(term: term, spelling: spelling.text, score: Float($0.score), worst: Float($0.worst),
                     length: last, frames: $0.frames)
        }
    }

    /// Each index is written by one thread only.
    private final class Results: @unchecked Sendable {
        private let storage: UnsafeMutableBufferPointer<WordFind?>

        init(count: Int) {
            storage = .allocate(capacity: count)
            storage.initialize(repeating: nil)
        }
        deinit {
            storage.deinitialize()
            storage.deallocate()
        }
        func set(_ find: WordFind?, at index: Int) { storage[index] = find }
        var values: [WordFind] { storage.compactMap { $0 } }
    }
}
