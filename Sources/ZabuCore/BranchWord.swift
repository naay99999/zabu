/// The speech model writes บาส for "branch", which is also basketball and a common nickname. Only what is around it tells.
enum BranchWord {
    static let heard = "บาส"

    /// Only branches are made, split off, deleted and switched between.
    private static let verbs = ["สร้าง", "แตก", "ลบ", "สลับ"]
    /// Between other words from version control these are said about a branch, and rarely about a person.
    private static let before = ["มี", "เป็น", "จาก", "ใน", "เข้า", "ไป", "บน", "ที่", "เปลี่ยน", "ทุก"]
    private static let after = ["นี้", "นั้น", "ใหม่", "เก่า", "เดิม", "หลัก", "ไหน", "อื่น", "สำหรับ", "ชื่อ"]
    private static let subjects: Set<String> = [
        "git", "github", "gitlab", "branch", "merge", "push", "pull", "commit", "checkout", "rebase", "repo", "repository", "pr",
        "main", "master", "staging", "production", "develop", "deploy", "release", "hotfix", "feature", "bug", "fix", "code", "conflict",
    ]
    private static let thaiSubjects = ["พุช", "คอมมิ", "เมิร์จ", "เมิร์ก", "โค้ด", "ดีพลอย", "รีโพ", "บั๊ก", "บัก"]

    static func isAboutCode(_ text: String, also more: Set<String> = []) -> Bool {
        let latin = text.lowercased().split { !($0.isASCII && $0.isLetter) }.map(String.init)
        return latin.contains { subjects.contains($0) || more.contains($0) } || thaiSubjects.contains(where: text.contains)
    }

    /// Where the word means a branch, counted in scalars.
    static func positions(in text: String) -> Set<Int> {
        let found = text.ranges(of: heard)
        guard !found.isEmpty else { return [] }
        let isAboutCode = isAboutCode(text)
        return Set(found.filter { range in
            let left = text[..<range.lowerBound].trimmingSuffix(" "), right = text[range.upperBound...].drop { $0 == " " }
            if verbs.contains(where: left.hasSuffix) || left.hasSuffix("เปิด") && right.hasPrefix("ใหม่") { return !right.hasPrefix("เก") }
            return isAboutCode && !right.hasPrefix("เก")
                && (before.contains(where: left.hasSuffix) || after.contains(where: right.hasPrefix))
        }.map { text.unicodeScalars.distance(from: text.startIndex, to: $0.lowerBound) })
    }
}

private extension Substring {
    func trimmingSuffix(_ character: Character) -> Substring {
        var text = self
        while text.last == character { text.removeLast() }
        return text
    }
}
