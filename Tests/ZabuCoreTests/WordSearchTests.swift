import Foundation
import Testing
import TestSupport
@testable import ZabuCore

@Suite struct WordSearchTests {
    /// The blank is 6, after the pieces.
    private let pieces = [" co", "mmit", "c", "o", "m", "it"]

    /// Every frame gives `loud` pieces 0 and everything else -10.
    private func frames(_ loud: [[Int]]) -> CTCFrames {
        var values = [Float](repeating: -10, count: loud.count * 7)
        for (t, ids) in loud.enumerated() { for id in ids { values[t * 7 + id] = 0 } }
        return CTCFrames(logProbabilities: values, frames: loud.count, pieces: 7)
    }
    private func find(_ word: String, _ loud: [[Int]]) -> WordFind? {
        WordSearch(pieces: pieces, words: [ListenedWord(term: word, spellings: [word])]).find(in: frames(loud)).first
    }

    @Test func findsAWordMadeOfDifferentPieces() throws {
        for loud in [[[6], [0], [1], [6]], [[6], [2], [3], [4], [6], [4], [5], [6]]] {
            let find = try #require(find("commit", loud))
            #expect(find.score == 0)
            #expect(find.worst == 0)
        }
    }
    @Test func reportsWhereTheWordIs() {
        #expect(find("commit", [[6], [6], [0], [6], [1], [6], [6]])?.frames == 2...4)
    }
    @Test func blanksAndRepeatsAreAllowed() {
        #expect(find("commit", [[0], [0], [6], [6], [1], [1]])?.score == 0)
    }
    @Test func oneSkippedCharacterCostsFive() throws {
        let find = try #require(find("comit", [[2], [3], [5], [6]]))
        #expect(find.score == -1)
        #expect(find.worst == -5)
    }
    @Test func aWordNoPiecesCanSpellIsNotFound() {
        #expect(find("cot", [[2], [3], [6]]) == nil)
    }
    @Test func silenceScoresBadly() {
        #expect((find("commit", [[6], [6], [6], [6]])?.score ?? -100) < -2)
    }
    @Test func theBestSpellingWins() throws {
        let word = ListenedWord(term: "X", spellings: ["mm", "co"])
        let find = try #require(WordSearch(pieces: pieces, words: [word]).find(in: frames([[6], [0], [6]])).first)
        #expect(find.spelling == "co")
        #expect(find.length == 2)
    }
    @Test func charactersNoPieceHasAreIgnored() {
        #expect(find("c-O 9", [[0]])?.score == 0)
        #expect(find("99", [[0]]) == nil)
    }
    @Test func emptyInput() {
        #expect(find("co", []) == nil)
        let none = WordSearch(pieces: pieces, words: [])
        #expect(none.find(in: frames([[0]])).isEmpty)
    }
}

/// What `scripts/edge/measure.py golden` wrote.
struct WordReference: Decodable {
    struct Find: Decodable { let term: String, score: Float, worst: Float, K: Int, frames: [Int] }
    struct Clip: Decodable { let base: String, heard: String, finds: [Find], text: String }
    let words: [String: [String]], taught: [String], clips: [String: Clip]

    static let folder = LocalAssets.root.appending(path: "golden/edge")
    static let available = FileManager.default.fileExists(atPath: folder.appending(path: "words.json").path)
    static func load() throws -> WordReference {
        try JSONDecoder().decode(Self.self, from: Data(contentsOf: folder.appending(path: "words.json")))
    }
    func frames(_ clip: String) throws -> CTCFrames {
        let data = try Data(contentsOf: Self.folder.appending(path: "\(clip).frames.f32"))
        let values = data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        return CTCFrames(logProbabilities: values, frames: values.count / 2049, pieces: 2049)
    }
    static func pieces() throws -> [String] {
        let model = LocalAssets.root.deletingLastPathComponent().appending(path: "Sources/ZabuSpeech/Resources/typhoon-edge.model")
        return try SentencePieceDecoder(modelData: Data(contentsOf: model)).texts
    }
    var listened: [ListenedWord] { words.map { ListenedWord(term: $0.key, spellings: $0.value) } + WordList.ordinary }
}

@Suite(.enabled(if: WordReference.available)) struct WordReferenceTests {
    @Test func searchAgreesWithTheMeasuredOne() throws {
        let reference = try WordReference.load()
        let search = WordSearch(pieces: try WordReference.pieces(), words: reference.listened)
        var compared = 0
        for (name, clip) in reference.clips {
            let finds = Dictionary(uniqueKeysWithValues: search.find(in: try reference.frames(name)).map { ($0.term, $0) })
            for expected in clip.finds where expected.score > -6 {
                let find = finds[expected.term.trimmingPrefix("=").description]
                let same = find.map { abs($0.score - expected.score) < 0.01 && abs($0.worst - expected.worst) < 0.01 } ?? false
                #expect(same, "clip \(name)")
                compared += 1
            }
        }
        #expect(compared > 100)
    }
    /// Spellings the app makes itself are the ones that were measured.
    @Test func spellingsAgreeWithTheMeasuredOnes() throws {
        let reference = try WordReference.load()
        let builtIn = try DevVocabulary.load()
        let list = WordList.words(user: reference.taught.map { .init(term: $0, aliases: []) }, builtIn: builtIn, disabledBuiltIn: [])
        let different = list.filter { reference.words[$0.term] != $0.spellings }
        #expect(list.count == 97)
        #expect(different.count == 0)
    }
}
