import Foundation

/// Compares a rewritten text with what was said. It cannot judge meaning, only catch what is plainly off.
public enum RewriteCheck {
    public enum Verdict: Sendable, Equatable {
        case good(String)
        /// Usable, but these words or numbers do not match what was said.
        case checkWords(String, [String])
        case unusable
    }

    private static let correctionCues = ["ไม่ใช่", "เอ้ย", "เอ๊ย", "เดี๋ยว", "เปลี่ยนเป็น", "ไม่เอา"]
    private static let cueDistance = 12
    /// Spoken names of characters, which end up as the character itself.
    private static let spokenSymbols: Set<String> = [
        "slash", "dash", "dot", "underscore", "hyphen", "colon", "space", "comma", "backslash",
    ]
    private static let vocabulary = Vocabulary(
        user: [], builtIn: (try? DevVocabulary.load()) ?? [], disabledBuiltIn: [])

    public static func judge(original: String, result: String, mode: RewriteMode) -> Verdict {
        let result = result
            .replacing(#/^\s*<think>\s*</think>/#, with: "")
            .replacing(#/[ \t]+(?=\n)/#, with: "")
            .replacing(#/([A-Za-z0-9])(ครับ|ค่ะ|คะ|นะครับ|นะคะ)/#) { "\($0.1) \($0.2)" }
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // A Thai letter and its marks count as one character, so English takes more of them.
        let isTranslation = mode == .translate
        guard !result.isEmpty, result.count <= original.count * (isTranslation ? 3 : 2) + 40,
              !isTranslation || !isMostlyThai(result),
              !["<think", "</think", "<|", "<dictation", "</dictation"].contains(where: result.contains)
        else { return .unusable }

        let odd = unexpectedNumbers(original, result) + differingWords(original, result, isTranslation: isTranslation)
            + (isTranslation ? thaiWords(in: result) : [])
        return odd.isEmpty ? .good(result) : .checkWords(result, odd)
    }

    private static func unexpectedNumbers(_ original: String, _ result: String) -> [String] {
        let withoutListNumbers = result.replacing(#/(?m)^\s*\d+[.)]\s+/#, with: "")
        return NumberReader.unexplained(in: withoutListNumbers, known: NumberReader.numbers(in: original))
    }

    // MARK: - Thai in a translation

    private static func isMostlyThai(_ text: String) -> Bool {
        let thai = text.unicodeScalars.count(where: ThaiText.isThai)
        return thai > 0 && thai >= text.unicodeScalars.count(where: ThaiText.isLatinWord)
    }

    private static func thaiWords(in text: String) -> [String] {
        text.unicodeScalars.split { !ThaiText.isThai($0) }.map { String(String.UnicodeScalarView($0)) }
    }

    // MARK: - English words

    private struct Word {
        var text: String
        var end: String.Index
        var key: String { text.lowercased() }
    }

    private static func differingWords(_ original: String, _ result: String, isTranslation: Bool) -> [String] {
        // Both sides are spelled the same way first, so บั๊ก and bug are one word.
        let original = vocabulary.apply(to: original), result = vocabulary.apply(to: result)
        let said = words(in: original), written = words(in: result)
        let saidLetters = letters(in: original), writtenLetters = letters(in: result)

        let missing = said.filter { word in
            // In a sentence merge becomes merging, and retry becomes retries.
            !writtenLetters.contains(isTranslation ? stem(word.key) : singular(word.key)) && !spokenSymbols.contains(word.key)
                && !isCorrected(word, in: original)
        }
        let added = isTranslation ? [] : written.filter { !saidLetters.contains(singular($0.key)) }
        var seen: Set<String> = []
        return (missing + added).filter { seen.insert($0.key).inserted }.map(\.text)
    }

    private static func words(in text: String) -> [Word] {
        text.matches(of: #/[0-9]*([A-Za-z][A-Za-z0-9]*)/#).map { Word(text: String($0.1), end: $0.range.upperBound) }
    }

    /// Letters and digits only: "handle submit" and handleSubmit are the same.
    private static func letters(in text: String) -> String {
        String(String.UnicodeScalarView(text.lowercased().unicodeScalars.filter(ThaiText.isLatinWord)))
    }

    private static func singular(_ word: String) -> String {
        word.count > 3 && word.hasSuffix("s") ? String(word.dropLast()) : word
    }

    private static func stem(_ word: String) -> String {
        let word = singular(word)
        return word.count > 3 && (word.hasSuffix("e") || word.hasSuffix("y")) ? String(word.dropLast()) : word
    }

    private static func isCorrected(_ word: Word, in text: String) -> Bool {
        let after = text[word.end...]
        return correctionCues.contains { cue in
            after.range(of: cue).map { after.distance(from: after.startIndex, to: $0.lowerBound) <= cueDistance } ?? false
        }
    }
}
