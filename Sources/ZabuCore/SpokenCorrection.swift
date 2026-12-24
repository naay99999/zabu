/// Notices when speakers take back something they just said.
public enum SpokenCorrection {
    private static let cues = [
        "เอ้ย", "เอ๊ย", "ไม่ใช่สิ", "ไม่ใช่ๆ", "ไม่ใช่ ๆ", "เดี๋ยวๆ", "เดี๋ยว ๆ", "ไม่เอาดีกว่า",
        "เดี๋ยวนะ ไม่ใช่", "เดี๋ยว ไม่ใช่",
        // Common in ordinary sentences too, so only between pauses.
        " พูดผิด ", " เปลี่ยนใจ ",
    ]

    /// "Monday, oops, not, Tuesday" without its "not", which would otherwise belong to Tuesday.
    static func marked(_ text: String) -> String {
        // สิ is a particle here, but also starts สิบ, สินค้า, สิทธิ์ and สิ่ง.
        text.replacing(/\s*(?:นะ|น่ะ)?\s*(?:เอ้ย|เอ๊ย|เดี๋ยวนะ|เดี๋ยวๆ|เดี๋ยว ๆ)\s*(?:ไม่ใช่\s*(?:สิ(?!บ|น|ทธ|\u{0E48}|\u{0E49})|ๆ)?\s*)+/.matchingSemantics(.unicodeScalar)) { match in
            // An exclamation takes nothing back.
            ["แม่ง", "โธ่", "โถ่", "สัส", "ห่า", "เหี้ย"].contains(where: text[..<match.range.lowerBound].hasSuffix) ? String(match.0) : " เอ้ย "
        }
    }

    public static func isIn(_ text: String) -> Bool {
        let text = marked(text)
        guard cues.contains(where: text.contains) else { return false }
        let boundaries = ThaiText.wordBoundaries(in: text)
        return cues.contains { cue in
            text.ranges(of: cue).contains { boundaries.contains($0.lowerBound) && boundaries.contains($0.upperBound) }
        }
    }
}
