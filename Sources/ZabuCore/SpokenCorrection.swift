/// Notices when speakers take back something they just said.
public enum SpokenCorrection {
    private static let cues = [
        "เอ้ย", "เอ๊ย", "ไม่ใช่สิ", "ไม่ใช่ๆ", "ไม่ใช่ ๆ", "เดี๋ยวๆ", "เดี๋ยว ๆ", "ไม่เอาดีกว่า",
        "เดี๋ยวนะ ไม่ใช่", "เดี๋ยว ไม่ใช่",
        // Common in ordinary sentences too, so only between pauses.
        " พูดผิด ", " เปลี่ยนใจ ",
    ]

    public static func isIn(_ text: String) -> Bool {
        guard cues.contains(where: text.contains) else { return false }
        let boundaries = ThaiText.wordBoundaries(in: text)
        return cues.contains { cue in
            text.ranges(of: cue).contains { boundaries.contains($0.lowerBound) && boundaries.contains($0.upperBound) }
        }
    }
}
