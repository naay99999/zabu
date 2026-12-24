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
        var after: [String] = []
        var neverBefore: [String] = []
        /// Says nothing about the meaning, only that the word is over: the tokenizer reads บ้านเก่า as one word.
        var endings: [String] = []
    }

    /// Only what is hardly ever said around the ordinary word: ใหม่ would also fit a new house, and ขึ้นบ้านใหม่ is a party.
    private static let neighbours: [String: Neighbours] = [
        "branch": Neighbours(before: [
            "สร้าง", "แตก", "ลบ", "สลับ", "สลับไป", "checkout", "merge", "pushขึ้น", "พุชขึ้น", "mergeเข้า", "commitลง",
        ], endings: ["ใหม่", "เก่า", "เดิม", "หลัก", "นี้", "นั้น", "อื่น"]),
        "push": Neighbours(before: ["git", "ค่อย", "สั่ง", "ช่วย"], after: ["ขึ้น", "โค้ด", "code"], neverBefore: ["นี้", "หน้า", "ที่"]),
        "merge": Neighbours(before: ["git", "ค่อย", "สั่ง"], after: ["เข้า", "โค้ด", "code"]),
        "test": Neighbours(before: ["รัน", "เขียน", "unit", "แก้"], after: ["ให้ผ่าน", "ที่พัง"]),
    ]

    public static func scope(heard: String, term: String) -> Scope {
        guard ThaiWords.contains(heard) else { return .everywhere }
        return neighbours[term.lowercased()] == nil ? .everywhereThoughOrdinary : .aboutCode
    }

    /// Where the heard word means the term, counted in scalars.
    static func positions(of heard: String, for term: String, in text: String) -> Set<Int> {
        let term = term.lowercased()
        if term == "branch", heard == BranchWord.heard { return BranchWord.positions(in: text) }
        guard let neighbours = neighbours[term] else { return [] }
        let found = text.ranges(of: heard)
        guard !found.isEmpty else { return [] }
        let boundaries = ThaiText.wordBoundaries(in: text)
        return Set(found.filter { range in
            let left = flat(text[..<range.lowerBound]), right = flat(text[range.upperBound...])
            let fitsLeft = neighbours.before.contains(where: left.hasSuffix), fitsRight = neighbours.after.contains(where: right.hasPrefix)
            guard fitsLeft || fitsRight, !neighbours.neverBefore.contains(where: right.hasPrefix) else { return false }
            let endsHere = fitsRight || neighbours.endings.contains(where: right.hasPrefix)
            guard fitsLeft || boundaries.contains(range.lowerBound), endsHere || boundaries.contains(range.upperBound) else { return false }
            return BranchWord.isAboutCode("\(text[..<range.lowerBound]) \(text[range.upperBound...])", also: ["test", "cache"])
        }.map { text.unicodeScalars.distance(from: text.startIndex, to: $0.lowerBound) })
    }

    private static func flat(_ text: Substring) -> String { text.lowercased().filter { !$0.isWhitespace } }
}
