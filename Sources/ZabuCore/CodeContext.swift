import Foundation

/// Tells where an ordinary Thai word stands for a developer term, as in "สร้างบ้านใหม่แล้ว push" for somebody whose
/// "branch" sounds like บ้าน. When in doubt it does not.
public enum CodeContext {
    /// Where a taught word is replaced.
    public enum Scope: Sendable {
        case everywhere
        /// An ordinary word, only replaced where the talk is about code.
        case aboutCode
        /// An ordinary word, but nothing is known about where the term occurs.
        case everywhereThoughOrdinary
    }

    /// What stands directly around a term, without spaces and in small letters.
    private struct Neighbours {
        var before: [String] = []
        /// Not enough for an English word: people also write a text and fix one.
        var beforeThai: [String] = []
        /// Only where the talk ends with the term.
        var beforeAtEnd: [String] = []
        var after: [String] = []
        /// Followed by the name of something in code, as in push ขึ้น GitHub.
        var into: String?
        var neverAfter: [String] = []
        var neverBefore: [String] = []
        /// Says nothing about the meaning, only that the word is over: the tokenizer reads บ้านเก่า as one word.
        var endings: [String] = []
    }

    /// Only what is hardly ever said around the ordinary word: ใหม่ would also fit a new house, and ขึ้นบ้านใหม่ is a party.
    private static let neighbours: [String: Neighbours] = [
        "branch": Neighbours(before: [
            "สร้าง", "แตก", "ลบ", "สลับ", "สลับไป", "checkout", "merge", "pushขึ้น", "พุชขึ้น", "mergeเข้า", "commitลง",
        ], endings: ["ใหม่", "เก่า", "เดิม", "หลัก", "นี้", "นั้น", "อื่น"]),
        "push": Neighbours(
            before: ["git"], beforeAtEnd: ["ค่อย", "สั่ง"], after: ["โค้ด", "code"], into: "ขึ้น", neverAfter: ["วัน"],
            neverBefore: ["นี้", "หน้า", "ที่"]),
        "merge": Neighbours(before: ["git"], beforeAtEnd: ["ค่อย", "สั่ง"], after: ["โค้ด", "code"], into: "เข้า"),
        "test": Neighbours(before: ["รัน", "unit"], beforeThai: ["เขียน", "แก้"], after: ["ให้ผ่าน", "ที่พัง"]),
    ]

    /// Verbs that fit nearly everywhere a term does, so that only `before` and `into` count: ค่อยพูด, มาโค้ด.
    private static let commonVerbs: Set<String> = ["พูด", "พุ่ง", "มา", "ไป", "เท", "เมิน"]

    public static func scope(heard: String, term: String) -> Scope {
        guard neighbours[term.lowercased()] != nil else { return ThaiWords.contains(heard) ? .everywhereThoughOrdinary : .everywhere }
        // Which English words are ordinary is not known, and best or text sound like test.
        let isEnglish = !heard.unicodeScalars.contains(where: ThaiText.isThai)
        return isEnglish || ThaiWords.contains(heard) || isPhrase(heard) ? .aboutCode : .everywhere
    }

    /// Whether practice may suggest it. Where nothing is known about the words around a term, an ordinary word would change
    /// in every sentence, and which English words are ordinary is not known.
    static func canSuggest(_ heard: String, for term: String) -> Bool {
        neighbours[term.lowercased()] != nil || heard.unicodeScalars.contains(where: ThaiText.isThai) && !ThaiWords.contains(heard)
    }

    /// Ordinary words in a row, such as บ้านเรา. Shorter ones may be a misheard word that only looks like two: แบ and รน.
    private static func isPhrase(_ heard: String) -> Bool {
        guard heard.unicodeScalars.count >= 5 else { return false }
        let words = ThaiText.words(in: heard).map { String(heard[$0]) }
        return words.count > 1 && words.allSatisfy { $0.unicodeScalars.count > 1 && ThaiWords.contains($0) }
    }

    /// Where the heard word means the term, counted in scalars. `branches` are other words that stand for a branch.
    static func positions(of heard: String, for term: String, in text: String, branches: [String] = []) -> Set<Int> {
        let term = term.lowercased(), heard = heard.lowercased()
        if term == "branch", heard == BranchWord.heard { return BranchWord.positions(in: text) }
        let text = String(String.UnicodeScalarView(text.unicodeScalars.map { ("A"..."Z").contains($0) ? Unicode.Scalar($0.value + 32)! : $0 }))
        guard let neighbours = neighbours[term] else { return [] }
        let found = text.ranges(of: heard)
        guard !found.isEmpty else { return [] }
        let boundaries = ThaiText.wordBoundaries(in: text), isEnglish = !heard.unicodeScalars.contains(where: ThaiText.isThai)
        let isVerb = commonVerbs.contains(heard)
        return Set(found.filter { range in
            let left = flat(text[..<range.lowerBound]), right = flat(text[range.upperBound...])
            guard !neighbours.neverBefore.contains(where: right.hasPrefix), !neighbours.neverAfter.contains(where: left.hasSuffix) else { return false }
            let fitsLeft = neighbours.before.contains(where: left.hasSuffix)
                || !isEnglish && neighbours.beforeThai.contains(where: left.hasSuffix)
                || !isVerb && right.isEmpty && neighbours.beforeAtEnd.contains(where: left.hasSuffix)
            let fitsRight = !isVerb && neighbours.after.contains(where: right.hasPrefix)
                || neighbours.into.map { right.hasPrefix($0) && isInCode(right.dropFirst($0.count), branches: branches) } == true
            guard fitsLeft || fitsRight else { return false }
            let endsHere = fitsRight || neighbours.endings.contains(where: right.hasPrefix)
            guard fitsLeft || boundaries.contains(range.lowerBound), endsHere || boundaries.contains(range.upperBound) else { return false }
            return BranchWord.isAboutCode("\(text[..<range.lowerBound]) \(text[range.upperBound...])", also: ["test", "cache"])
        }.map { text.unicodeScalars.distance(from: text.startIndex, to: $0.lowerBound) })
    }

    private static func isInCode(_ rest: Substring, branches: [String]) -> Bool {
        if let first = rest.unicodeScalars.first, ("a"..."z").contains(first) { return true }
        return rest.hasPrefix("โค้ด") || branches.contains { rest.hasPrefix($0) && !rest.dropFirst($0.count).hasPrefix("ใหม่") }
    }

    private static func flat(_ text: Substring) -> String { text.filter { !$0.isWhitespace } }
}
