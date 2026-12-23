import Foundation

/// Drops spoken hesitations. Only whole tokens are removed, so words that contain them are safe.
public enum FillerFilter {
    public static let words: Set<String> = ["เอ่อ", "อืม", "เอิ่ม"]

    public static func apply(to text: String) -> String {
        let fillers = ThaiText.words(in: text).filter { range in
            guard words.contains(String(text[range])) else { return false }
            // Right after another word, เอ่อ is the verb "to well up", as in น้ำเอ่อ.
            guard text[range] == "เอ่อ", range.lowerBound > text.startIndex else { return true }
            return !text[text.index(before: range.lowerBound)].unicodeScalars.contains(where: ThaiText.isThai)
        }
        guard !fillers.isEmpty else { return text }
        var result = text
        for range in fillers.reversed() {
            result.removeSubrange(range)
        }
        return result.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
