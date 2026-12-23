import Foundation

/// Drops spoken hesitations. Only whole tokens are removed, so words that contain them are safe.
public enum FillerFilter {
    public static let words: Set<String> = ["เอ่อ", "อืม", "เอิ่ม"]

    public static func apply(to text: String) -> String {
        let fillers = ThaiText.words(in: text).filter { words.contains(String(text[$0])) }
        guard !fillers.isEmpty else { return text }
        var result = text
        for range in fillers.reversed() {
            result.removeSubrange(range)
        }
        return result.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
