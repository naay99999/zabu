import Foundation

/// One character of what the second speech model settled on, and when it was said.
public struct HeardScalar: Sendable, Equatable {
    public let scalar: Unicode.Scalar
    public let frame: Int

    public init(scalar: Unicode.Scalar, frame: Int) {
        self.scalar = scalar
        self.frame = frame
    }

    /// The loudest piece of every frame, without repeats. `pieces` are the texts by id, without the blank.
    public static func read(_ frames: CTCFrames, pieces: [String]) -> [HeardScalar] {
        var heard: [HeardScalar] = []
        var previous = -1
        for frame in 0..<frames.frames {
            let row = frames.logProbabilities[frame * frames.pieces..<(frame + 1) * frames.pieces]
            let loudest = row.indices.max { row[$0] < row[$1] }! - row.startIndex
            if loudest != previous, pieces.indices.contains(loudest) {
                heard += pieces[loudest].unicodeScalars.map { HeardScalar(scalar: $0, frame: frame) }
            }
            previous = loudest
        }
        return heard
    }
}

/// Decides which finds are believable and writes them over the part of the text they were heard in.
///
/// The text comes from another model, so a find that sounds like the text there is confirmed twice. For the same reason a
/// find gives way where the text is already right: a listed word, an everyday word, or a word both models heard. The numbers were
/// measured with `scripts/edge/measure.py`; see `Tests/BoostCases/README.md`.
public enum WordPlacer {
    private static let lowestAverage = -2.0
    private static let lowestWorst = -11.0
    private static let costOfSoundingDifferent = 2.0
    private static let strictnessPerMissingCharacter = 0.5
    private static let lowestSimilarity = 0.5
    /// Words with fewer characters easily occur inside others.
    private static let shortLength = 6

    private struct Place { let range: Range<Int>, term: String, isOrdinary: Bool, value: Double }

    public static func place(
        _ finds: [WordFind], words: [ListenedWord], heard: [HeardScalar], in text: String
    ) -> (text: String, replacements: [Correction]) {
        guard !text.isEmpty else { return (text, []) }
        let source = Array(text.unicodeScalars)
        let boundaries = Set(ThaiText.wordBoundaries(in: text).map {
            text.unicodeScalars.distance(from: text.startIndex, to: $0)
        })
        let text = source.map(lowercased), heardText = heard.map { lowercased($0.scalar) }
        let positions = align(heardText, with: text)
        let listed = Dictionary(words.map { ($0.term, $0) }) { first, _ in first }

        let written = writtenTerms(words.filter { !$0.isOrdinary }, in: text)
        let everyday = everydayWords(except: words, in: text, boundaries: boundaries)
        /// Letter by letter, without anything in between.
        func isAgreed(_ range: Range<Int>) -> Bool {
            guard let start = positions.firstIndex(of: range.lowerBound), start + range.count <= heardText.count else { return false }
            return heardText[start..<start + range.count].elementsEqual(text[range])
        }
        func isRight(_ range: Range<Int>, _ word: ListenedWord) -> Bool {
            let isLongerTerm = { (place: Place) in
                word.term.count > place.term.count && word.term.lowercased().contains(place.term.lowercased())
                    && range.lowerBound <= place.range.lowerBound && range.upperBound >= place.range.upperBound
            }
            if written.contains(where: { $0.range.overlaps(range) && !isLongerTerm($0) }) { return true }
            let isPartOfMore = { (word: Range<Int>) in
                // เว็บ in a misheard webhook.
                range.lowerBound <= word.lowerBound && range.upperBound >= word.upperBound && range.count >= word.count + 3
            }
            if everyday.contains(where: { $0.overlaps(range) && !isPartOfMore($0) }) { return true }
            // Also without its end, which both models tend to drop from foreign words: พรอม(ต์).
            return isAgreed(range) && !word.spellings.contains { $0.lowercased().hasScalarPrefix(text[range]) }
        }

        let places = finds.compactMap { find -> Place? in
            guard let word = listed[find.term],
                  let (range, similarity) = bestRange(
                    for: find, word: word, heard: heard, positions: positions, source: source, boundaries: boundaries)
            else { return nil }
            let length = Double(find.length)
            let margin = Double(find.score) - lowestAverage - costOfSoundingDifferent * (1 - similarity)
                - strictnessPerMissingCharacter * Double(max(0, shortLength - find.length))
            guard margin >= 0, similarity >= lowestSimilarity,
                  Double(find.worst) + 0.05 * length >= lowestWorst,
                  word.isOrdinary || !isRight(range, word) else { return nil }
            return Place(range: range, term: find.term, isOrdinary: word.isOrdinary, value: (margin + 1) * length)
        }

        var taken: [Place] = []
        for place in places.sorted(by: { $0.value > $1.value })
        where !taken.contains(where: { $0.range.overlaps(place.range) }) {
            taken.append(place)
        }
        taken += written.filter { term in !taken.contains { $0.range.overlaps(term.range) } }
        return write(taken.filter { !$0.isOrdinary }.sorted { $0.range.lowerBound < $1.range.lowerBound }, over: source)
    }

    /// Every place where a listed word is already spelled out, longer words first.
    private static func writtenTerms(_ words: [ListenedWord], in text: [Unicode.Scalar]) -> [Place] {
        var places: [Place] = []
        for word in words.sorted(by: { $0.term.unicodeScalars.count > $1.term.unicodeScalars.count }) {
            for range in occurrences(of: word.term, in: text) where !places.contains(where: { $0.range.overlaps(range) }) {
                places.append(Place(range: range, term: word.term, isOrdinary: false, value: 0))
            }
        }
        return places
    }

    /// A word the user taught as a spelling of something else is not an everyday word to them.
    private static func everydayWords(
        except words: [ListenedWord], in text: [Unicode.Scalar], boundaries: Set<Int>
    ) -> [Range<Int>] {
        let taught = Set(words.filter { !$0.isOrdinary }.flatMap(\.spellings))
        return (WordList.everyday + Vocabulary.protectedWords).filter { !taught.contains($0) }.flatMap { word in
            // Short ones also occur inside other words.
            occurrences(of: word, in: text).filter {
                $0.count >= 5 || (boundaries.contains($0.lowerBound) && boundaries.contains($0.upperBound))
            }
        }
    }

    private static func occurrences(of word: String, in text: [Unicode.Scalar]) -> [Range<Int>] {
        let word = word.unicodeScalars.map(lowercased)
        guard !word.isEmpty, word.count <= text.count else { return [] }
        return (0...text.count - word.count).filter { start in
            text[start..<start + word.count].elementsEqual(word)
                && canCut(text, at: start) && canCut(text, at: start + word.count)
        }.map { $0..<$0 + word.count }
    }

    private static func write(_ places: [Place], over source: [Unicode.Scalar]) -> (String, [Correction]) {
        var output = String.UnicodeScalarView()
        var replacements: [Correction] = []
        var position = 0
        for place in places {
            output.append(contentsOf: source[position..<place.range.lowerBound])
            let old = String(String.UnicodeScalarView(source[place.range]))
            let term = Array(place.term.unicodeScalars)
            if let previous = output.last, Vocabulary.needsSpace(previous, term[0]) { output.append(" ") }
            output.append(contentsOf: term)
            position = place.range.upperBound
            if position < source.count, Vocabulary.needsSpace(term[term.count - 1], source[position]) { output.append(" ") }
            if old != place.term { replacements.append(Correction(heard: old, wanted: place.term)) }
        }
        output.append(contentsOf: source[position...])
        return (String(output), replacements)
    }

    /// The part of the text around the find that sounds most like the word.
    private static func bestRange(
        for find: WordFind, word: ListenedWord, heard: [HeardScalar], positions: [Int?], source: [Unicode.Scalar],
        boundaries: Set<Int>
    ) -> (Range<Int>, similarity: Double)? {
        let hits = zip(heard, positions).compactMap { find.frames.contains($0.frame) ? $1 : nil }
        guard let first = hits.min(), let last = hits.max() else { return nil }
        let end = last + 1
        let keys = Set(word.spellings.map(soundKey))
        var best: (range: Range<Int>, similarity: Double, edges: Int, shift: Int)?
        for lower in max(0, first - 4)..<min(end, first + 3) where canCut(source, at: lower) && source[lower] != " " {
            let shortest = max(lower + 1, end - 3), longest = min(source.count, end + 4)
            guard shortest <= longest else { continue }
            for upper in shortest...longest where canCut(source, at: upper) && source[upper - 1] != " " {
                let count = upper - lower
                let edges = (boundaries.contains(lower) ? 1 : 0) + (boundaries.contains(upper) ? 1 : 0)
                // A short part of a longer word is not the listed word: เทศ in เทศบาล.
                if count < 5 || Double(count) < 0.6 * Double(find.length), edges < 2 { continue }
                let key = soundKey(source[lower..<upper])
                let similarity = keys.map { Self.similarity(key, $0) }.max() ?? 0
                let shift = -(abs(lower - first) + abs(upper - end))
                if best.map({ (similarity, edges, shift) > ($0.similarity, $0.edges, $0.shift) }) ?? true {
                    best = (lower..<upper, similarity, edges, shift)
                }
            }
        }
        return best.map { ($0.range, $0.similarity) }
    }

    /// Not inside an English word, and not inside a Thai syllable.
    private static func canCut(_ text: [Unicode.Scalar], at index: Int) -> Bool {
        guard index > 0, index < text.count else { return true }
        return !(ThaiText.isLatinWord(text[index - 1]) && ThaiText.isLatinWord(text[index]))
            && !ThaiText.isLeadingVowel(text[index - 1]) && !ThaiText.continuesWord(text[index...])
    }

    // MARK: Sound

    /// 1 when both would be read the same, 0 when nothing agrees.
    static func similarity(_ a: String, _ b: String) -> Double {
        similarity(soundKey(a), soundKey(b))
    }

    private static func similarity(_ a: [Unicode.Scalar], _ b: [Unicode.Scalar]) -> Double {
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        return 1 - Double(distances(a, b).last!) / Double(max(a.count, b.count))
    }

    private static func soundKey(_ text: String) -> [Unicode.Scalar] { soundKey(ArraySlice(text.unicodeScalars)) }

    /// Merges letters with the same sound and drops tone marks, silenced letters and punctuation.
    private static func soundKey(_ text: ArraySlice<Unicode.Scalar>) -> [Unicode.Scalar] {
        var key: [Unicode.Scalar] = []
        for scalar in text {
            switch scalar {
            case "์":
                if let last = key.last, last == "ิ" || last == "ุ" { key.removeLast() }
                if let last = key.last, ("ก"..."ฮ").contains(last) { key.removeLast() }
            case "่", "้", "๊", "๋", "็", "ํ", "-", ".", "'", "’": continue
            case "ร", "ฬ", "ฦ", "ฤ": key.append("ล")
            case "ศ", "ษ", "ซ": key.append("ส")
            case "ฎ": key.append("ด")
            case "ฏ": key.append("ต")
            case "ฑ", "ฒ", "ธ": key.append("ท")
            case "ฐ": key.append("ถ")
            case "ณ": key.append("น")
            case "ภ": key.append("พ")
            case "ฆ", "ฅ": key.append("ค")
            case "ฌ": key.append("ช")
            case "ญ": key.append("ย")
            default: if !scalar.properties.isWhitespace { key.append(lowercased(scalar)) }
            }
        }
        return key
    }

    // MARK: Alignment

    /// Edit distances between every start of `a` and every start of `b`, row by row.
    private static func distances(_ a: [Unicode.Scalar], _ b: [Unicode.Scalar]) -> [Int] {
        let width = b.count + 1
        var table = [Int](repeating: 0, count: (a.count + 1) * width)
        for column in 0..<width { table[column] = column }
        for row in 0..<a.count {
            table[(row + 1) * width] = row + 1
            for column in 0..<b.count {
                let above = row * width + column, below = above + width
                table[below + 1] = min(table[above + 1], table[below]) + 1
                table[below + 1] = min(table[below + 1], table[above] + (a[row] == b[column] ? 0 : 1))
            }
        }
        return table
    }

    /// For every character of `a`, its place in `b`.
    private static func align(_ a: [Unicode.Scalar], with b: [Unicode.Scalar]) -> [Int?] {
        let table = distances(a, b), width = b.count + 1
        var result = [Int?](repeating: nil, count: a.count)
        var row = a.count, column = b.count
        while row > 0, column > 0 {
            let here = table[row * width + column]
            if here == table[(row - 1) * width + column - 1] + (a[row - 1] == b[column - 1] ? 0 : 1) {
                row -= 1
                column -= 1
                result[row] = column
            } else if here == table[(row - 1) * width + column] + 1 {
                row -= 1
            } else {
                column -= 1
            }
        }
        return result
    }

    private static func lowercased(_ scalar: Unicode.Scalar) -> Unicode.Scalar {
        ("A"..."Z").contains(scalar) ? Unicode.Scalar(scalar.value + 32)! : scalar
    }
}

private extension String {
    /// `hasPrefix` compares whole characters, and a Thai letter with its marks is one.
    func hasScalarPrefix(_ prefix: ArraySlice<Unicode.Scalar>) -> Bool { unicodeScalars.starts(with: prefix) }
}
