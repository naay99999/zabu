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
        /// How to write it in digits, when it has one likely meaning and models tend to misread the words.
        var digits: String?
        var isTime = false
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

    /// Writes spoken numbers above ten, and clock times if asked, in digits: แสนห้า becomes 150,000.
    public static func writingDigits(in text: String, times: Bool) -> String {
        let scalars = Array(text.unicodeScalars)
        var output = String.UnicodeScalarView()
        var position = 0
        for mention in mentions(in: Array(folded(text).unicodeScalars)) {
            guard let digits = mention.digits, times || !mention.isTime else { continue }
            output.append(contentsOf: scalars[position..<mention.range.lowerBound])
            if let last = output.last, last != " ", last != "\n" { output.append(" ") }
            output.append(contentsOf: digits.unicodeScalars)
            position = mention.range.upperBound
            if position < scalars.count, scalars[position] != " ", scalars[position] != "\n" { output.append(" ") }
        }
        output.append(contentsOf: scalars[position...])
        return String(output)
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

    /// Numbers that were said without a pause. They can be several: ยี่สิบสามสิบ is 20 to 30, สองสามร้อย 200 to 300.
    private struct Run {
        var range: Range<Int>
        var values: Set<Decimal>
        var atoms: [Atom]
        /// It is one number, not several.
        var isOne: Bool
    }

    private struct Piece {
        var atom: Atom
        var end: Int
        /// Separated by a space from a finished number: สองพัน 5 คน.
        var isLoose = false

        var isDigitWord: Bool { if case .number(_, isWord: true) = atom { true } else { false } }
        var unit: Decimal? { if case .unit(let unit) = atom { unit } else { nil } }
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
        // The half is part of the minutes, so it is only looked at.
        if let bare = matches("ทุ่ม", text, start), boundaries.contains(start) {
            let end = ["นึง", "หนึ่ง", "ตรง"].lazy.compactMap { matches($0, text, bare) }.first
            if let last = end ?? matches("ครึ่ง", text, bare), endsEveningTime(text, last, isExact: matches("ตรง", text, bare) != nil) {
                return time([19, 7], spoken: 19, range: start..<(end ?? bare), text, boundaries: boundaries)
            }
        }
        for (name, hours, hour) in namedTimes {
            if let end = matches(name, text, start) {
                return time(hours, spoken: hour, range: start..<end, text, boundaries: boundaries)
            }
        }

        let afterPrefix = ["บ่าย", "ตี"].lazy.compactMap { prefix in
            // โจมตี 3 ครั้ง is not three in the morning.
            boundaries.contains(start) ? matches(prefix, text, start).map { (prefix, skippingSpaces(text, $0)) } : nil
        }.first
        let (prefix, numberStart) = afterPrefix ?? ("", start)
        guard let run = run(in: text, at: numberStart, boundaries: boundaries, afterPrefix: !prefix.isEmpty) else { return nil }
        let (range, values, atoms) = (run.range, run.values, run.atoms)

        let next = skippingSpaces(text, range.upperBound)
        let hours = values.filter { $0 >= 1 && $0 <= 12 }
        let hour = hours.count == 1 ? hours.first.map { NSDecimalNumber(decimal: $0).intValue } : nil
        if !prefix.isEmpty {
            guard values.allSatisfy({ $0 >= 1 && $0 <= (prefix == "ตี" ? 5 : 6) }) else { return nil }
            // บ่ายสองคน and ตีสองครั้ง may be times or not.
            if startsWithCounter(text, next) {
                return Mention(range: start..<range.upperBound, readings: [[values.union(prefix == "ตี" ? [] : values.map { $0 + 12 })]], isTime: true)
            }
        }
        if prefix == "บ่าย" {
            let end = matches("โมง", text, next) ?? range.upperBound
            return time(values.union(hours.map { $0 + 12 }), spoken: hour.map { $0 + 12 }, range: start..<end, text, boundaries: boundaries)
        }
        if prefix == "ตี" {
            return time(values, spoken: hour, range: start..<range.upperBound, text, boundaries: boundaries)
        }
        if let end = matches("ทุ่ม", text, next) {
            return time(Set(hours.flatMap { [$0 + 18, $0 + 6] }), spoken: hour.map { $0 + 18 }, range: start..<end, text, boundaries: boundaries)
        }
        if let end = matches("โมง", text, next) {
            let rest = skippingSpaces(text, end)
            if let end = matches("เช้า", text, rest) {
                // The old way of counting starts again at six: สามโมงเช้า is nine.
                return time(values.union(hours.filter { $0 < 6 }.map { $0 + 6 }), spoken: hour.flatMap { $0 >= 6 ? $0 : nil },
                            range: start..<end, text, boundaries: boundaries)
            }
            let afternoon = values.union(hours.filter { $0 < 7 }.map { $0 + 12 })
            if let end = matches("เย็น", text, rest) {
                return time(afternoon, spoken: hour.map { $0 + 12 }, range: start..<end, text, boundaries: boundaries)
            }
            return time(afternoon, spoken: hour.flatMap { $0 > 6 ? $0 : nil }, range: start..<end, text, boundaries: boundaries)
        }

        // อีกครั้งหนึ่ง and หน่อยนึง count nothing.
        if atoms.count == 1, case .number(1, isWord: true) = atoms[0] { return nil }
        let isHalved = matches("ครึ่ง", text, next) != nil
        return Mention(
            range: range, readings: isHalved ? [[values], [Set(values.map { $0 + 0.5 })]] : [[values]],
            digits: isHalved || !run.isOne ? nil : digits(for: values, atoms: atoms))
    }

    private static let namedTimes: [(name: String, hours: Set<Decimal>, hour: Int?)] = [
        ("เที่ยงคืน", [0, 12, 24], nil), ("เที่ยง", [12], nil), ("บ่ายโมง", [13, 1], 13),
    ]

    /// A clock time, with the minutes that may follow the hour. `spoken` is the hour of the day when that is certain.
    private static func time(
        _ hours: Set<Decimal>, spoken hour: Int?, range: Range<Int>, _ text: [Unicode.Scalar], boundaries: Set<Int>
    ) -> Mention {
        var minute = 0
        var end = range.upperBound
        var isClear = true
        switch minutes(in: text, after: end, boundaries: boundaries) {
        case .none: break
        case .some((let value?, let minutesEnd)): (minute, end) = (value, minutesEnd)
        case .some((nil, _)): isClear = false
        }
        return Mention(
            range: range.lowerBound..<end, readings: [minute == 0 ? [hours] : [hours, [Decimal(minute)]]],
            digits: isClear ? hour.map { String(format: "%02d:%02d น.", $0, minute) } : nil, isTime: true)
    }

    /// The minutes after an hour. Without a value when the number that follows may count something else.
    private static func minutes(in text: [Unicode.Scalar], after hourEnd: Int, boundaries: Set<Int>) -> (value: Int?, end: Int)? {
        let next = skippingSpaces(text, hourEnd)
        if let half = matches("ครึ่ง", text, next), matches("ชั่วโมง", text, half) == nil { return (30, half) }
        guard let run = run(in: text, at: next, boundaries: boundaries, afterPrefix: true), run.isOne, run.values.count == 1,
              let value = run.values.first.map({ NSDecimalNumber(decimal: $0).intValue }), value > 0, value < 60
        else { return nil }
        let end = run.range.upperBound, after = skippingSpaces(text, end)
        if let unit = matches("นาที", text, after) { return (value, unit) }
        // Nobody says สองทุ่มสี่ for 20:04: in สองทุ่มสี่คน they are people.
        if value < 10 && value % 5 != 0 || startsWithCounter(text, after) { return nil }
        return next == hourEnd && endsPhrase(text, end) ? (value, end) : (nil, end)
    }

    private static func startsWithCounter(_ text: [Unicode.Scalar], _ index: Int) -> Bool {
        ["คน", "ครั้ง", "รอบ", "บาท", "ท่าน", "ชิ้น", "อัน", "โมง", "ทุ่ม", "นาฬิกา", "ชั่วโมง"].contains { matches($0, text, index) != nil }
    }

    /// ทุ่ม is also "to spend a lot": in ทุ่มหนึ่งล้าน and ทุ่มตรงนี้ it is no time.
    private static func endsEveningTime(_ text: [Unicode.Scalar], _ index: Int, isExact: Bool) -> Bool {
        let next = skippingSpaces(text, index)
        if next == text.count || [",", ".", ")", "\n"].contains(text[next]) { return true }
        if ["ล้าน", "แสน", "หมื่น", "พัน", "ร้อย", "หนึ่ง"].contains(where: { matches($0, text, next) != nil }) || startsWithCounter(text, next) {
            return false
        }
        return next > index || ["นะ", "ครับ", "ค่ะ", "คะ", "แล้ว", "ถึง", "ก่อน"].contains { matches($0, text, index) != nil }
            || !isExact && matches("ที่", text, index) != nil
    }

    /// Whether nothing that could be counted follows.
    private static func endsPhrase(_ text: [Unicode.Scalar], _ index: Int) -> Bool {
        guard index < text.count, !["\n", ",", ".", ")"].contains(text[index]) else { return true }
        if text[index] == " " {
            let next = skippingSpaces(text, index)
            return next == text.count || !ThaiText.isLatinWord(text[next])
        }
        return ["น.", "นะ", "ครับ", "ค่ะ", "คะ", "แล้ว", "ถึง", "ก่อน", "จะ", "ให้", "วัน", "พรุ่งนี้"].contains { matches($0, text, index) != nil }
    }

    private static func digits(for values: Set<Decimal>, atoms: [Atom]) -> String? {
        guard values.count == 1, let value = values.first, atoms.count > 1 else { return nil }
        // สามแสน is as clear as it gets.
        if value >= 10_000, case .unit = atoms.last { return nil }
        return value.formatted(.number.locale(Locale(identifier: "en_US")).grouping(value < 10_000 ? .never : .automatic))
    }

    /// Numbers in digits, in words, or mixed as in 5 ล้าน.
    private static func run(in text: [Unicode.Scalar], at start: Int, boundaries: Set<Int>, afterPrefix: Bool) -> Run? {
        guard afterPrefix || startsNumeral(text, start) || boundaries.contains(start) else { return nil }
        var pieces: [Piece] = []
        while true {
            let position = pieces.last?.end ?? start
            let here = pieces.isEmpty ? position : skippingSpaces(text, position)
            if startsNumeral(text, here), let (value, end) = numeral(text, here) {
                // Two numerals next to each other are two numbers.
                if let last = pieces.last, last.unit == nil { break }
                let isLoose = !pieces.isEmpty && here > position && word(units, text, skippingSpaces(text, end)) == nil
                pieces.append(Piece(atom: .number(value, isWord: false), end: end, isLoose: isLoose))
            } else if let (value, end) = word(digits, text, here), here == position {
                if let last = pieces.last, last.unit == nil, !last.isDigitWord { break }
                pieces.append(Piece(atom: .number(value, isWord: true), end: end))
            } else if let (value, end) = word(units, text, here) {
                pieces.append(Piece(atom: .unit(value), end: end))
            } else {
                break
            }
        }
        // ห้า inside ห้าม is not a number. สามทุ่ม is a single word to the tokenizer, though.
        while let last = pieces.last, last.unit != nil || last.isDigitWord, !boundaries.contains(last.end) {
            let next = skippingSpaces(text, last.end)
            if matches("ทุ่ม", text, next) != nil || matches("โมง", text, next) != nil { break }
            pieces.removeLast()
        }
        guard let end = pieces.last?.end else { return nil }

        let choices = choosingDigits(pieces)
        let followsDigit = !afterPrefix && digits.contains { word, _ in
            matches(word, text, max(0, start - word.unicodeScalars.count)) == start
        }
        let isOne = choices.count == 1 && !followsDigit && !pieces.contains(where: \.isLoose)
            && split(pieces, digitGoesLeft: false).count == 1
        let parts = isOne ? [pieces] : choices.flatMap { choice in
            [false, true].flatMap { split(choice, digitGoesLeft: $0) }
                + splitAtSpaces(choice).flatMap { split($0, digitGoesLeft: false) }
        }
        return Run(
            range: start..<end, values: Set(parts.flatMap { values(of: $0.map(\.atom)) }), atoms: pieces.map(\.atom), isOne: isOne)
    }

    /// สองสามร้อย is สองร้อย or สามร้อย: one of the digits that follow each other counts at a time.
    private static func choosingDigits(_ pieces: [Piece]) -> [[Piece]] {
        var choices: [[Piece]] = [[]]
        var index = 0
        while index < pieces.count {
            var group = [pieces[index]]
            while group[0].isDigitWord, index + group.count < pieces.count, pieces[index + group.count].isDigitWord {
                group.append(pieces[index + group.count])
            }
            choices = Array(choices.flatMap { choice in group.map { choice + [$0] } }.prefix(256))
            index += group.count
        }
        return choices
    }

    /// Within one number the units get smaller, and start again after ล้าน. Where they do not, another number begins:
    /// ยี่สิบ|สามสิบ, or with the digit on the left สิบสอง|สิบสาม.
    private static func split(_ pieces: [Piece], digitGoesLeft: Bool) -> [[Piece]] {
        var parts: [[Piece]] = []
        var current: [Piece] = []
        for piece in pieces {
            if let unit = piece.unit, let previous = current.last(where: { $0.unit != nil })?.unit {
                if unit == 1_000_000 {
                    if let million = current.lastIndex(where: { $0.unit == 1_000_000 }), million < current.count - 1 {
                        parts.append(Array(current[...million]))
                        current.removeSubrange(...million)
                    }
                } else if previous != 1_000_000, unit >= previous {
                    let keepsDigit = digitGoesLeft || current.last?.unit != nil
                    let digit = keepsDigit ? [] : [current.removeLast()]
                    parts.append(current)
                    current = digit
                }
            }
            current.append(piece)
        }
        return parts + [current]
    }

    private static func splitAtSpaces(_ pieces: [Piece]) -> [[Piece]] {
        pieces.reduce(into: [[]]) { parts, piece in
            if piece.isLoose { parts.append([piece]) } else { parts[parts.count - 1].append(piece) }
        }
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
