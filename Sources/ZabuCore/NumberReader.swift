import Foundation

/// Finds the numbers a Thai text mentions, written as digits, as words, or as spoken clock times.
///
/// Spoken Thai is ambiguous (ร้อยห้า is 105 or 150, บ่ายสาม is 3 or 15), so a mention can have several readings.
public enum NumberReader {
    /// One way to understand a mention. A clock time has two parts, the hour and the minutes.
    private typealias Reading = [Set<Decimal>]

    private struct Mention {
        var range: Range<Int>
        var readings: [Reading]
    }

    public static func numbers(in text: String) -> Set<Decimal> {
        Set(mentions(in: Array(folded(text).unicodeScalars)).flatMap { $0.readings.joined().joined() })
    }

    /// The numbers in the text that cannot be explained by the known ones, as they are written.
    public static func unexplained(in text: String, known: Set<Decimal>) -> [String] {
        let scalars = Array(folded(text).unicodeScalars)
        return mentions(in: scalars).compactMap { mention in
            let isExplained = mention.readings.contains { $0.allSatisfy { !$0.isDisjoint(with: known) } }
            return isExplained ? nil : string(scalars[mention.range])
        }
    }

    // MARK: - Reading

    private static let digits: [(String, Int)] = [
        ("หนึ่ง", 1), ("นึง", 1), ("เอ็ด", 1), ("สอง", 2), ("ยี่", 2), ("สาม", 3), ("สี่", 4), ("ห้า", 5), ("หก", 6),
        ("เจ็ด", 7), ("แปด", 8), ("เก้า", 9), ("ศูนย์", 0),
    ]
    private static let units: [(String, Int)] = [
        ("สิบ", 10), ("ร้อย", 100), ("พัน", 1000), ("หมื่น", 10_000), ("แสน", 100_000), ("ล้าน", 1_000_000),
    ]

    private enum Atom {
        case number(Decimal, isWord: Bool)
        case unit(Decimal)
    }

    private static func mentions(in text: [Unicode.Scalar]) -> [Mention] {
        let boundaries = wordBoundaries(of: text)
        var mentions: [Mention] = []
        var position = 0
        while position < text.count {
            if let mention = clock(in: text, at: position) ?? number(in: text, at: position, boundaries: boundaries) {
                mentions.append(mention)
                position = mention.range.upperBound
            } else if text[position].properties.numericType != nil {
                // Digits inside a name such as h264 are part of the name.
                position = end(of: text, from: position, while: isNumeral)
            } else {
                position += 1
            }
        }
        return mentions
    }

    /// 15:30, or 15.30 which may also be a plain decimal.
    private static func clock(in text: [Unicode.Scalar], at start: Int) -> Mention? {
        guard startsNumeral(text, start) else { return nil }
        let hourEnd = end(of: text, from: start, while: isNumeral)
        guard hourEnd - start <= 2, hourEnd < text.count, text[hourEnd] == ":" || text[hourEnd] == "." else { return nil }
        let minuteEnd = end(of: text, from: hourEnd + 1, while: isNumeral)
        guard minuteEnd - hourEnd == 3, let hour = Int(string(text[start..<hourEnd])), hour < 25,
              let minute = Int(string(text[(hourEnd + 1)..<minuteEnd])), minute < 60
        else { return nil }
        if minuteEnd + 1 < text.count, text[minuteEnd] == "." || text[minuteEnd] == ":", isNumeral(text[minuteEnd + 1]) { return nil }

        var hours: Set<Decimal> = [Decimal(hour)]
        if hour > 12 { hours.insert(Decimal(hour - 12)) }
        if hour == 0 { hours.insert(24) }
        var readings: [Reading] = [minute == 0 ? [hours] : [hours, [Decimal(minute)]]]
        if text[hourEnd] == ".", let plain = Decimal(string: string(text[start..<minuteEnd])) { readings.append([[plain]]) }
        return Mention(range: start..<minuteEnd, readings: readings)
    }

    private static func number(in text: [Unicode.Scalar], at start: Int, boundaries: Set<Int>) -> Mention? {
        if let time = namedTime(in: text, at: start) { return time }

        let afterPrefix = ["บ่าย", "ตี"].lazy.compactMap { prefix in
            matches(prefix, text, start).map { (prefix, skippingSpaces(text, $0)) }
        }.first
        let (prefix, numberStart) = afterPrefix ?? ("", start)
        guard let (range, values, isPlainOne) = run(in: text, at: numberStart, boundaries: boundaries, afterPrefix: !prefix.isEmpty)
        else { return nil }

        var readings = values
        var end = range.upperBound
        let next = skippingSpaces(text, end)
        let hours = values.filter { $0 >= 1 && $0 <= 12 }
        if prefix == "บ่าย" {
            readings.formUnion(hours.map { $0 + 12 })
            if let after = matches("โมง", text, next) { end = after }
        } else if let after = matches("ทุ่ม", text, next) {
            readings = Set(hours.flatMap { [$0 + 18, $0 + 6] })
            end = after
        } else if let after = matches("โมง", text, next) {
            let rest = skippingSpaces(text, after)
            if matches("เช้า", text, rest) != nil {
                readings.formUnion(hours.filter { $0 < 6 }.map { $0 + 6 })
            } else {
                readings.formUnion(hours.filter { $0 < 7 }.map { $0 + 12 })
            }
            end = after
        } else if prefix.isEmpty, isPlainOne {
            // อีกครั้งหนึ่ง and หน่อยนึง count nothing.
            return nil
        }
        return Mention(range: start..<end, readings: withHalf(readings, text, end))
    }

    private static func namedTime(in text: [Unicode.Scalar], at start: Int) -> Mention? {
        let names: [(String, Set<Decimal>)] = [
            ("เที่ยงคืน", [0, 12, 24]), ("เที่ยง", [12]), ("บ่ายโมง", [13, 1]),
        ]
        for (name, hours) in names {
            if let end = matches(name, text, start) { return Mention(range: start..<end, readings: withHalf(hours, text, end)) }
        }
        return nil
    }

    /// ครึ่ง adds thirty minutes to a time. It is listed as another reading, so 30 becomes a known number.
    private static func withHalf(_ values: Set<Decimal>, _ text: [Unicode.Scalar], _ end: Int) -> [Reading] {
        guard matches("ครึ่ง", text, skippingSpaces(text, end)) != nil else { return [[values]] }
        return [[values], [[30]], [Set(values.map { $0 + 0.5 })]]
    }

    /// A number in digits, in words, or mixed as in 5 ล้าน.
    private static func run(
        in text: [Unicode.Scalar], at start: Int, boundaries: Set<Int>, afterPrefix: Bool
    ) -> (Range<Int>, Set<Decimal>, isPlainOne: Bool)? {
        guard afterPrefix || startsNumeral(text, start) || boundaries.contains(start) else { return nil }
        var atoms: [Atom] = []
        var position = start
        var lastWordEnd = start
        while position < text.count {
            let here = atoms.isEmpty ? position : skippingSpaces(text, position)
            if startsNumeral(text, here), let (value, end) = numeral(text, here) {
                // Two numerals next to each other are two numbers.
                if case .number = atoms.last { break }
                atoms.append(.number(value, isWord: false))
                (position, lastWordEnd) = (end, end)
            } else if let (value, end) = word(digits, text, here), atoms.isEmpty || here == position {
                if case .number = atoms.last { break }
                atoms.append(.number(value, isWord: true))
                (position, lastWordEnd) = (end, end)
            } else if let (value, end) = word(units, text, here) {
                atoms.append(.unit(value))
                (position, lastWordEnd) = (end, end)
            } else {
                break
            }
        }
        guard !atoms.isEmpty else { return nil }
        if case .number(_, isWord: false) = atoms.last {} else {
            // ห้า inside ห้าม is not a number.
            // สามทุ่ม is a single word to the tokenizer, though.
            let next = skippingSpaces(text, lastWordEnd)
            let isTime = matches("ทุ่ม", text, next) != nil || matches("โมง", text, next) != nil
            guard isTime || boundaries.contains(lastWordEnd) else { return nil }
        }
        var isPlainOne = false
        if atoms.count == 1, case .number(1, isWord: true) = atoms[0] { isPlainOne = true }
        return (start..<lastWordEnd, values(of: atoms), isPlainOne)
    }

    private static func values(of atoms: [Atom]) -> Set<Decimal> {
        var total: Decimal = 0
        var pending: Decimal?
        var lastUnit: Decimal?
        for atom in atoms {
            switch atom {
            case .number(let value, _):
                pending = value
            case .unit(1_000_000):
                total = (total + (pending ?? (total == 0 ? 1 : 0))) * 1_000_000
                (pending, lastUnit) = (nil, 1_000_000)
            case .unit(let unit):
                total += (pending ?? 1) * unit
                (pending, lastUnit) = (nil, unit)
            }
        }
        guard let pending else { return [total] }
        guard let lastUnit, lastUnit >= 100, pending < 10, pending > 0 else { return [total + pending] }
        // แสนห้า means one and a half hundred thousand. ร้อยห้า is used both ways.
        let short = total + pending * lastUnit / 10
        return lastUnit == 100 ? [short, total + pending] : [short]
    }

    // MARK: - Scanning

    private static func isNumeral(_ scalar: Unicode.Scalar) -> Bool { ("0"..."9").contains(scalar) }

    /// Digits that begin a number, rather than continue a name or another number.
    private static func startsNumeral(_ text: [Unicode.Scalar], _ index: Int) -> Bool {
        guard index < text.count, isNumeral(text[index]) else { return false }
        guard index > 0 else { return true }
        return !ThaiText.isLatinWord(text[index - 1]) && text[index - 1] != "_"
    }

    private static func numeral(_ text: [Unicode.Scalar], _ start: Int) -> (Decimal, Int)? {
        var position = start
        var written = ""
        while position < text.count {
            let isSeparator = (text[position] == "," || (text[position] == "." && !written.contains(".")))
                && position + 1 < text.count && isNumeral(text[position + 1])
            guard isNumeral(text[position]) || isSeparator else { break }
            if text[position] != "," { written.unicodeScalars.append(text[position]) }
            position += 1
        }
        return Decimal(string: written).map { ($0, position) }
    }

    private static func word(_ words: [(String, Int)], _ text: [Unicode.Scalar], _ start: Int) -> (Decimal, Int)? {
        for (word, value) in words {
            if let end = matches(word, text, start) { return (Decimal(value), end) }
        }
        return nil
    }

    private static func matches(_ word: String, _ text: [Unicode.Scalar], _ start: Int) -> Int? {
        let scalars = Array(word.unicodeScalars), end = start + scalars.count
        return end <= text.count && text[start..<end].elementsEqual(scalars) ? end : nil
    }

    private static func skippingSpaces(_ text: [Unicode.Scalar], _ start: Int) -> Int {
        end(of: text, from: start) { $0 == " " }
    }

    private static func end(of text: [Unicode.Scalar], from start: Int, while condition: (Unicode.Scalar) -> Bool) -> Int {
        text[start...].firstIndex { !condition($0) } ?? text.count
    }

    private static func string(_ scalars: ArraySlice<Unicode.Scalar>) -> String {
        String(String.UnicodeScalarView(scalars))
    }

    /// Thai digits as ordinary ones. The number of scalars stays the same.
    private static func folded(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map {
            (0x0E50...0x0E59).contains($0.value) ? Unicode.Scalar($0.value - 0x0E50 + 0x30)! : $0
        }))
    }

    private static func wordBoundaries(of scalars: [Unicode.Scalar]) -> Set<Int> {
        let text = string(scalars[...])
        return Set(ThaiText.wordBoundaries(in: text).map { text.unicodeScalars.distance(from: text.startIndex, to: $0) })
    }
}
