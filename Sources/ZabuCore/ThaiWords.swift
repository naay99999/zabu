import Foundation

/// Ordinary Thai words. macOS has no Thai spelling dictionary to ask.
public enum ThaiWords {
    /// The list of PyThaiNLP (CC0 1.0), with the loanwords Zabu already knows to be ordinary.
    private static let all: Set<String> = {
        var words = Set(WordList.everyday + Vocabulary.protectedWords)
        if let url = ResourceBundle.core?.url(forResource: "thai-words", withExtension: "txt"),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            words.formUnion(text.split(whereSeparator: \.isNewline).map(String.init))
        }
        return words
    }()

    static func contains(_ word: String) -> Bool { all.contains(word.trimmingCharacters(in: .whitespacesAndNewlines)) }

    /// Reading the list takes a moment, so it is better done before the first dictation.
    public static func preload() { _ = all.count }
}
