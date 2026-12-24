/// Takes swear words out before the model reads the text, because a small model tends to repeat them.
enum Swearing {
    static func removed(from text: String) -> String {
        var text = text
            .replacing(/(?:ไอ้)?(?:แม่ง|เหี้ย|สัส|ห่า|เชี่ย)\s*(?:เอ๊ย|เอ้ย|เอ๋ย)\s*/.matchingSemantics(.unicodeScalar), with: "")
            .replacing(/(?:เหี้ย|ห่า|ควย|เชี่ย|แม่ง)\s*(อะไร|ไร)/.matchingSemantics(.unicodeScalar)) { _ in "อะไร" }
            .replacing(/ฉิบหาย|ชิบหาย/.matchingSemantics(.unicodeScalar), with: "มาก")
            // Particles, so only where a phrase ends.
            .replacing(/(?:วะ|ว่ะ|เว้ย|เว่ย|โว้ย)(?:แม่ง)?(?=\s|$)/.matchingSemantics(.unicodeScalar), with: "")
        for (rude, plain) in [("มึง", "คุณ"), ("กู", "เรา")] { text = replacing(rude, with: plain, in: text) }
        return text
    }

    /// Whole words only: กูเกิล and กู้ start the same way.
    private static func replacing(_ word: String, with plain: String, in text: String) -> String {
        guard text.contains(word) else { return text }
        let boundaries = ThaiText.wordBoundaries(in: text)
        var output = "", position = text.startIndex
        for range in text.ranges(of: word) where boundaries.contains(range.lowerBound) && boundaries.contains(range.upperBound) {
            output += text[position..<range.lowerBound] + plain
            position = range.upperBound
        }
        return output + text[position...]
    }
}
