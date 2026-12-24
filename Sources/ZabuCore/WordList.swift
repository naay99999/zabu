import Foundation

/// A word the speech search listens for.
public struct ListenedWord: Sendable, Equatable {
    /// How it should be written.
    public var term: String
    /// How it may sound, in Thai or Latin letters.
    public var spellings: [String]
    /// An everyday word that resembles a listed one. It competes in the search and is never written.
    public var isOrdinary: Bool

    public init(term: String, spellings: [String], isOrdinary: Bool = false) {
        self.term = term
        self.spellings = spellings
        self.isOrdinary = isOrdinary
    }
}

public enum WordList {
    public static let limit = 150
    /// Everyday words that resemble a bundled one, such as แคชเชียร์ and cache.
    public static let ordinary = Vocabulary.protectedWords.map {
        ListenedWord(term: $0, spellings: [$0], isOrdinary: true)
    }

    /// Taught words first, the newest at the front, then the bundled ones that are switched on.
    public static func words(
        user: [VocabularyEntry], builtIn: [VocabularyEntry], disabledBuiltIn: Set<String>
    ) -> [ListenedWord] {
        var words: [ListenedWord] = []
        var positions: [String: Int] = [:]
        for entry in user.reversed() + builtIn.filter({ !disabledBuiltIn.contains($0.term) }) {
            let term = entry.term.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !term.isEmpty else { continue }
            let aliases = entry.aliases.filter { !$0.allSatisfy(\.isWhitespace) }
            if let position = positions[term.lowercased()] {
                add(aliases, to: &words[position])
            } else if words.count < limit {
                positions[term.lowercased()] = words.count
                var word = ListenedWord(term: term, spellings: [term])
                add(aliases + ThaiSpelling.of(term).prefix(2), to: &word)
                words.append(word)
            }
        }
        return words
    }

    private static func add(_ spellings: [String], to word: inout ListenedWord) {
        for spelling in spellings where !word.spellings.contains(spelling) { word.spellings.append(spelling) }
    }
}
