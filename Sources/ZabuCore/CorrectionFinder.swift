import Foundation

public struct Correction: Codable, Sendable, Equatable {
    public var heard: String
    public var wanted: String

    public init(heard: String, wanted: String) {
        self.heard = heard
        self.wanted = wanted
    }
}

/// Finds which words the user replaced when editing a transcript.
public enum CorrectionFinder {
    private static let maxLength = 40

    public static func find(original: String, edited: String) -> [Correction] {
        let before = ThaiText.words(in: original)
        let after = ThaiText.words(in: edited)
        let difference = after.map { String(edited[$0]) }.difference(from: before.map { String(original[$0]) })

        var removed: Set<Int> = []
        var inserted: Set<Int> = []
        for change in difference {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): inserted.insert(offset)
            }
        }

        var corrections: [Correction] = []
        var i = 0, j = 0
        while i < before.count || j < after.count {
            let startI = i, startJ = j
            while removed.contains(i) { i += 1 }
            while inserted.contains(j) { j += 1 }
            if i == startI, j == startJ {
                i += 1
                j += 1
            } else if i > startI, j > startJ {
                let heard = String(original[before[startI].lowerBound..<before[i - 1].upperBound])
                let wanted = String(edited[after[startJ].lowerBound..<after[j - 1].upperBound])
                if isUseful(heard, wanted) {
                    corrections.append(Correction(heard: heard, wanted: wanted))
                }
            }
        }
        return corrections
    }

    private static func isUseful(_ heard: String, _ wanted: String) -> Bool {
        heard.count <= maxLength && wanted.count <= maxLength
            && heard.filter { !$0.isWhitespace } != wanted.filter { !$0.isWhitespace }
    }
}
