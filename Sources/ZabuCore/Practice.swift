import Foundation

public enum PracticeResult: Sendable, Equatable {
    case correct
    /// The terms that were heard as something else, ready for `UserSettings.learn(_:)`.
    case misheard([Correction])
    /// The terms are right, something else is not.
    case otherWords
    case tryAgain
}

/// A sentence to read aloud, so that Zabu learns how this user's developer terms sound to it.
public struct PracticeSentence: Sendable, Equatable {
    public let text: String
    /// Every occurrence, in order. Each term needs neighbours in `CodeContext`.
    public let targets: [String]

    /// The same terms come back next to other words, because nobody says a word the same way every time.
    public static let all = [
        PracticeSentence(text: "สร้าง branch ใหม่ แล้ว push ขึ้น GitHub", targets: ["branch", "push"]),
        PracticeSentence(text: "ลบ branch เก่า หลัง merge เข้า main แล้ว", targets: ["branch", "merge"]),
        PracticeSentence(text: "แก้ bug เสร็จแล้ว push ขึ้น branch นี้", targets: ["push", "branch"]),
        PracticeSentence(text: "รัน test ให้ผ่านก่อน แล้วค่อย push", targets: ["test", "push"]),
        PracticeSentence(text: "merge โค้ดล่าสุด แล้วรัน test อีกรอบ", targets: ["merge", "test"]),
        PracticeSentence(text: "แก้ test ที่พัง แล้ว merge เข้า production", targets: ["test", "merge"]),
    ]

    /// More characters than this are more than one misheard word.
    private static let longestWord = 12
    /// The part of the other words that may differ. A misheard product name alone can take up a third of a sentence.
    private static let mostDifferent = 0.4

    /// `replacements` are what the vocabulary changed in the transcript, and `dev` the bundled terms.
    public func judge(transcript: String, replacements: [Correction], dev: [VocabularyEntry]) -> PracticeResult {
        guard let (words, difference) = heardTargets(in: transcript), difference <= Self.mostDifferent else { return .tryAgain }
        var corrections: [Correction] = [], isUnclear = false, hasMore = false
        for (said, target) in zip(words, targets) {
            let heard = said.map(Self.withoutParticles)
            guard let heard, !heard.isEmpty, heard.unicodeScalars.count <= Self.longestWord else {
                isUnclear = true
                continue
            }
            if Self.contains(target, in: heard) {
                hasMore = hasMore || said?.lowercased() != target
                continue
            }
            let found = UserSettings.asHeard(Correction(heard: heard, wanted: target), replacements: replacements)
            if ([heard] + found.map(\.heard)).contains(where: { Self.isAnother($0, than: target, in: dev) }) {
                isUnclear = true
            } else {
                corrections += found.filter { !corrections.contains($0) }
            }
        }
        // The same sound cannot stand for two terms.
        let clear = corrections.filter { one in !corrections.contains { $0.heard == one.heard && $0.wanted != one.wanted } }
        if !clear.isEmpty { return .misheard(clear) }
        if isUnclear || !corrections.isEmpty { return .tryAgain }
        return difference > 0 || hasMore ? .otherWords : .correct
    }

    /// Learning a word that belongs to another term would break that one.
    private static func isAnother(_ heard: String, than target: String, in dev: [VocabularyEntry]) -> Bool {
        dev.contains { entry in
            entry.term.lowercased() != target && ([entry.term] + entry.aliases).contains { $0.lowercased() == heard.lowercased() }
        }
    }

    /// As a word of its own.
    private static func contains(_ target: String, in heard: String) -> Bool {
        heard.lowercased().split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.contains(Substring(target))
    }

    /// Words people add around a term while reading aloud.
    private static func withoutParticles(_ heard: String) -> String {
        var heard = heard.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        while true {
            if let end = ["ครับ", "ค่ะ", "คะ", "นะ", "เลย"].first(where: { heard.hasSuffix($0) && heard != $0 }) {
                heard.removeLast(end.count)
            } else if heard.hasPrefix("ก็"), heard != "ก็" {
                heard.removeFirst("ก็".count)
            } else {
                return heard
            }
            heard = heard.trimmingCharacters(in: .whitespaces)
        }
    }

    private enum Part { case letter(Unicode.Scalar), target }

    private static func letters(_ text: some StringProtocol) -> [(scalar: Unicode.Scalar, index: String.Index)] {
        text.unicodeScalars.indices.compactMap { index in
            let scalar = text.unicodeScalars[index]
            if scalar.properties.isWhitespace { return nil }
            return (("A"..."Z").contains(scalar) ? Unicode.Scalar(scalar.value + 32)! : scalar, index)
        }
    }

    private var parts: [Part] {
        var parts: [Part] = [], rest = text[...]
        for target in targets {
            guard let range = rest.range(of: target) else { continue }
            parts += Self.letters(rest[..<range.lowerBound]).map { .letter($0.scalar) } + [.target]
            rest = rest[range.upperBound...]
        }
        return parts + Self.letters(rest).map { .letter($0.scalar) }
    }

    /// What was said in the place of every target, nil where the letters next to it differ, and how much of everything
    /// else differs. An edit distance in which a target may be anything, at no cost.
    private func heardTargets(in transcript: String) -> (words: [String?], difference: Double)? {
        let said = Self.letters(transcript), parts = parts, width = said.count + 1
        guard !said.isEmpty else { return nil }
        var table = [Int](repeating: 0, count: (parts.count + 1) * width)
        for column in 0..<width { table[column] = column }
        for (row, part) in parts.enumerated() {
            let above = row * width, here = above + width
            switch part {
            case .target:
                table[here] = table[above]
                for column in 1..<width { table[here + column] = min(table[above + column], table[here + column - 1]) }
            case .letter(let letter):
                table[here] = table[above] + 1
                for column in 1..<width {
                    table[here + column] = min(
                        table[above + column] + 1, table[here + column - 1] + 1,
                        table[above + column - 1] + (said[column - 1].scalar == letter ? 0 : 1))
                }
            }
        }

        /// Where each part begins and ends in what was said. Nil for a letter that was not said.
        var places = [Range<Int>?](repeating: nil, count: parts.count)
        var row = parts.count, column = said.count
        while row > 0 {
            let here = table[row * width + column], above = (row - 1) * width
            switch parts[row - 1] {
            case .target:
                let end = column
                while column > 0, table[row * width + column - 1] == here { column -= 1 }
                places[row - 1] = column..<end
                row -= 1
            case .letter(let letter):
                if column > 0, said[column - 1].scalar == letter, here == table[above + column - 1] {
                    places[row - 1] = column - 1..<column
                    (row, column) = (row - 1, column - 1)
                } else if column > 0, here == table[above + column - 1] + 1 {
                    (row, column) = (row - 1, column - 1)
                } else if here == table[above + column] + 1 {
                    row -= 1
                } else {
                    column -= 1
                }
            }
        }

        var words: [String?] = [], inTargets = 0
        for (index, part) in parts.enumerated() {
            guard case .target = part, let place = places[index] else { continue }
            inTargets += place.count
            let isAttached = (index == 0 ? place.lowerBound == 0 : places[index - 1]?.upperBound == place.lowerBound)
                && (index == parts.count - 1 ? place.upperBound == said.count : places[index + 1]?.lowerBound == place.upperBound)
            guard isAttached, !place.isEmpty else {
                words.append(isAttached ? "" : nil)
                continue
            }
            let end = transcript.unicodeScalars.index(after: said[place.upperBound - 1].index)
            words.append(String(transcript[said[place.lowerBound].index..<end]))
        }
        let others = max(parts.count - words.count, said.count - inTargets)
        return (words, Double(table[parts.count * width + said.count]) / Double(others))
    }
}
