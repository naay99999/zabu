import Foundation

public struct VocabularyEntry: Codable, Sendable, Equatable, Identifiable {
    /// How the word should be written.
    public var term: String
    /// How the speech model tends to write it.
    public var aliases: [String]
    public var id: String { term }

    public init(term: String, aliases: [String]) {
        self.term = term
        self.aliases = aliases
    }
}

/// Rewrites transliterated or misheard terms the way the user wants them written.
public struct Vocabulary: Sendable {
    private struct Rule: Sendable {
        let alias: [Unicode.Scalar]
        let term: String
        let needsWordBoundary: Bool
    }

    /// Thai aliases shorter than this easily occur inside unrelated words.
    private static let shortAliasLength = 5

    /// Longest alias first; user entries come before built-in ones of the same length.
    private let rules: [Rule]

    public init(user: [VocabularyEntry], builtIn: [VocabularyEntry], disabledBuiltIn: Set<String>) {
        var seen: Set<String> = []
        var rules: [Rule] = []
        for entry in user + builtIn.filter({ !disabledBuiltIn.contains($0.term) }) {
            for alias in entry.aliases {
                let scalars = Self.folded(alias.trimmingCharacters(in: .whitespacesAndNewlines))
                guard !scalars.isEmpty, seen.insert(String(String.UnicodeScalarView(scalars))).inserted else { continue }
                rules.append(Rule(
                    alias: scalars,
                    term: entry.term,
                    needsWordBoundary: scalars.count < Self.shortAliasLength && scalars.contains(where: ThaiText.isThai)))
            }
        }
        self.rules = rules.enumerated()
            .sorted { ($1.element.alias.count, $0.offset) < ($0.element.alias.count, $1.offset) }
            .map(\.element)
    }

    public func apply(to text: String) -> String {
        guard !rules.isEmpty, !text.isEmpty else { return text }
        let source = Array(text.unicodeScalars)
        let folded = Self.folded(text)
        let boundaries = Set(ThaiText.wordBoundaries(in: text).map {
            text.unicodeScalars.distance(from: text.startIndex, to: $0)
        })

        var output = String.UnicodeScalarView()
        var position = 0
        while position < source.count {
            guard let rule = rules.first(where: { matches($0, in: folded, at: position, boundaries: boundaries) }) else {
                output.append(source[position])
                position += 1
                continue
            }
            let term = Array(rule.term.unicodeScalars)
            let end = position + rule.alias.count
            if let previous = output.last, let first = term.first, Self.needsSpace(previous, first) {
                output.append(" ")
            }
            output.append(contentsOf: term)
            if end < source.count, let last = term.last, Self.needsSpace(last, source[end]) {
                output.append(" ")
            }
            position = end
        }
        return String(output)
    }

    private func matches(_ rule: Rule, in text: [Unicode.Scalar], at start: Int, boundaries: Set<Int>) -> Bool {
        let end = start + rule.alias.count
        guard end <= text.count, text[start..<end].elementsEqual(rule.alias) else { return false }

        if start > 0 {
            let previous = text[start - 1]
            if ThaiText.isLatinWord(rule.alias[0]), ThaiText.isLatinWord(previous) { return false }
            if ThaiText.isThai(rule.alias[0]), ThaiText.isLeadingVowel(previous) { return false }
        }
        if end < text.count {
            let last = rule.alias[rule.alias.count - 1]
            if ThaiText.isLatinWord(last), ThaiText.isLatinWord(text[end]) { return false }
            if ThaiText.isThai(last), ThaiText.continuesSyllable(text[end]) { return false }
        }
        return !rule.needsWordBoundary || (boundaries.contains(start) && boundaries.contains(end))
    }

    /// Lowercases ASCII only, so scalar offsets stay identical to the original text.
    private static func folded(_ text: String) -> [Unicode.Scalar] {
        text.unicodeScalars.map { ("A"..."Z").contains($0) ? Unicode.Scalar($0.value + 32)! : $0 }
    }

    private static func needsSpace(_ left: Unicode.Scalar, _ right: Unicode.Scalar) -> Bool {
        (ThaiText.isThai(left) && ThaiText.isLatinWord(right)) || (ThaiText.isLatinWord(left) && ThaiText.isThai(right))
    }
}
