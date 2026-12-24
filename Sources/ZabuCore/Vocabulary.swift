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
        /// Nil protects the word: it stays as it is, and shorter aliases inside it do not match.
        let term: String?
        let needsWordBoundary: Bool
        /// An ordinary word, replaced only where `CodeContext` says that it means the term.
        var needsContext = false
    }

    /// Thai aliases shorter than this easily occur inside unrelated words.
    private static let shortAliasLength = 5

    /// Ordinary words that start or end like a bundled alias.
    static let protectedWords = [
        "สเตตเมนต์", "สเตตเมนท์", "สเตทเมนต์", "สเตทเมนท์", "แพ็กเกจจิ้ง", "แพ็กเกจจิง", "แพ็คเกจจิ้ง", "แพ็คเกจจิง",
        "คอมมิตตี", "คอมมิตตี้", "คอมมิทตี", "คอมมิทตี้", "คอมมิตเมนต์", "คอมมิตเมนท์", "คอมมิทเมนต์", "คอมมิทเมนท์",
        "พรอมต์เพย์", "พรอมท์เพย์", "แคชแบ็ก", "แคชแบ็ค", "แคชเชียร์", "แคชเมียร์", "คลาสสิก", "คลาสสิค", "คลาสเมต",
        "เฟิร์สคลาส", "เฟิร์สต์คลาส", "บิสซิเนสคลาส", "บิซิเนสคลาส", "มาสเตอร์คลาส", "เวิลด์คลาส", "ไฮคลาส",
        "เทสลา", "เทสโก้", "เทเบิลเทนนิส", "ดีบักเกอร์", "ดีบั๊กเกอร์", "สคริปต์เตอร์", "โทเคนไนซ์", "โทเค็นไนซ์",
        "เซิร์ฟเวอร์เลส", "คอนฟิกูเรชัน", "คอนฟิกูเรชั่น", "คอมโพเนนต์ไลซ์",
    ]

    /// Longest alias first; user entries come before built-in ones of the same length.
    private let rules: [Rule]

    public init(user: [VocabularyEntry], builtIn: [VocabularyEntry], disabledBuiltIn: Set<String>) {
        var seen: Set<String> = []
        var rules: [Rule] = []
        let entries = user.map { ($0, true) } + builtIn.filter { !disabledBuiltIn.contains($0.term) }.map { ($0, false) }
        for (entry, isTaught) in entries {
            for alias in entry.aliases {
                let scalars = Self.folded(alias.trimmingCharacters(in: .whitespacesAndNewlines))
                guard !scalars.isEmpty, seen.insert(String(String.UnicodeScalarView(scalars))).inserted else { continue }
                rules.append(Rule(
                    alias: scalars,
                    term: entry.term,
                    needsWordBoundary: scalars.count < Self.shortAliasLength && scalars.contains(where: ThaiText.isThai),
                    needsContext: isTaught && CodeContext.scope(heard: alias, term: entry.term) == .aboutCode))
            }
        }
        if builtIn.contains(where: { $0.term == "branch" }), !disabledBuiltIn.contains("branch"), seen.insert(BranchWord.heard).inserted {
            rules.append(Rule(alias: Self.folded(BranchWord.heard), term: "branch", needsWordBoundary: false, needsContext: true))
        }
        for word in Self.protectedWords where seen.insert(word).inserted {
            rules.append(Rule(alias: Self.folded(word), term: nil, needsWordBoundary: false))
        }
        self.rules = rules.enumerated()
            .sorted { ($1.element.alias.count, $0.offset) < ($0.element.alias.count, $1.offset) }
            .map(\.element)
    }

    public func apply(to text: String) -> String {
        replacing(in: text).text
    }

    /// Also reports what was heard for every term it wrote, so a correction can be traced back to the model's words.
    public func replacing(in text: String) -> (text: String, replacements: [Correction]) {
        guard !text.isEmpty else { return (text, []) }
        var (text, replacements) = replacing(in: text, rules: rules.filter { !$0.needsContext }, places: [:])
        // The terms written so far tell what the talk is about, and each of these words may tell it for the next.
        let ordinary = rules.filter(\.needsContext), all = ordinary.map { String(String.UnicodeScalarView($0.alias)) }
        let branches = zip(ordinary, all).filter { $0.0.term?.lowercased() == "branch" }.map(\.1)
        for _ in ordinary {
            var places: [String: Set<Int>] = [:]
            for (rule, heard) in zip(ordinary, all) {
                places[heard] = CodeContext.positions(of: heard, for: rule.term ?? "", in: text, branches: branches)
            }
            guard places.values.contains(where: { !$0.isEmpty }) else { break }
            let result = replacing(in: text, rules: rules.filter { $0.needsContext || $0.term == nil }, places: places)
            guard !result.replacements.isEmpty else { break }
            text = result.text
            replacements += result.replacements
        }
        return (text, replacements)
    }

    private func replacing(in text: String, rules: [Rule], places: [String: Set<Int>]) -> (text: String, replacements: [Correction]) {
        var replacements: [Correction] = []
        let source = Array(text.unicodeScalars)
        let folded = Self.folded(text)
        let boundaries = Set(ThaiText.wordBoundaries(in: text).map {
            text.unicodeScalars.distance(from: text.startIndex, to: $0)
        })

        var output = String.UnicodeScalarView()
        var position = 0
        while position < source.count {
            guard let rule = rules.first(where: {
                matches($0, in: folded, at: position, boundaries: boundaries)
                    && (!$0.needsContext || places[String(String.UnicodeScalarView($0.alias))]?.contains(position) == true)
            }) else {
                output.append(source[position])
                position += 1
                continue
            }
            let end = position + rule.alias.count
            guard let wanted = rule.term else {
                output.append(contentsOf: source[position..<end])
                position = end
                continue
            }
            let term = Array(wanted.unicodeScalars)
            replacements.append(Correction(
                heard: String(String.UnicodeScalarView(source[position..<end])), wanted: wanted))
            if let previous = output.last, let first = term.first, Self.needsSpace(previous, first) {
                output.append(" ")
            }
            output.append(contentsOf: term)
            if end < source.count, let last = term.last, Self.needsSpace(last, source[end]) {
                output.append(" ")
            }
            position = end
        }
        return (String(output), replacements)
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
            if ThaiText.isThai(last), ThaiText.continuesWord(text[end...]) { return false }
        }
        // `CodeContext` looks for the edges of the word itself.
        return !rule.needsWordBoundary || rule.needsContext || (boundaries.contains(start) && boundaries.contains(end))
    }

    /// Lowercases ASCII only, so scalar offsets stay identical to the original text.
    private static func folded(_ text: String) -> [Unicode.Scalar] {
        text.unicodeScalars.map { ("A"..."Z").contains($0) ? Unicode.Scalar($0.value + 32)! : $0 }
    }

    static func needsSpace(_ left: Unicode.Scalar, _ right: Unicode.Scalar) -> Bool {
        (ThaiText.isThai(left) && ThaiText.isLatinWord(right)) || (ThaiText.isLatinWord(left) && ThaiText.isThai(right))
    }
}
