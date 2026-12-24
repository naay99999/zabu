import Foundation

/// Rough Thai spellings of Latin words, close enough for a search in what the speech model heard.
///
/// The rules are those of `boosting/asr/translit.py` in https://github.com/warit-s/typhoon-asr-edge,
/// Copyright 2026 Warit Sirichotedumrong, Apache License 2.0; rewritten in Swift for Zabu.
enum ThaiSpelling {
    private static let letters: [Character: String] = [
        "a": "เอ", "b": "บี", "c": "ซี", "d": "ดี", "e": "อี", "f": "เอฟ", "g": "จี", "h": "เอช", "i": "ไอ", "j": "เจ",
        "k": "เค", "l": "แอล", "m": "เอ็ม", "n": "เอ็น", "o": "โอ", "p": "พี", "q": "คิว", "r": "อาร์", "s": "เอส",
        "t": "ที", "u": "ยู", "v": "วี", "w": "ดับเบิลยู", "x": "เอ็กซ์", "y": "วาย", "z": "แซด",
        "0": "ศูนย์", "1": "หนึ่ง", "2": "สอง", "3": "สาม", "4": "สี่", "5": "ห้า", "6": "หก", "7": "เจ็ด", "8": "แปด",
        "9": "เก้า",
    ]
    private typealias Table = [(pattern: String, thai: String)]
    private static let onsets: Table = [
        ("sch", "ช"), ("sh", "ช"), ("ch", "ช"), ("th", "ท"), ("ph", "ฟ"), ("wh", "ว"), ("kn", "น"), ("kh", "ค"),
        ("wr", "ร"), ("qu", "คว"), ("ck", "ค"), ("gh", "ก"), ("b", "บ"), ("c", "ค"), ("d", "ด"), ("f", "ฟ"), ("g", "ก"),
        ("h", "ฮ"), ("j", "จ"), ("k", "ค"), ("l", "ล"), ("m", "ม"), ("n", "น"), ("p", "พ"), ("q", "ค"), ("r", "ร"),
        ("s", "ส"), ("t", "ท"), ("v", "ว"), ("w", "ว"), ("x", "ซ"), ("y", "ย"), ("z", "ซ"),
    ]
    private static let codas: Table = [
        ("ck", "ก"), ("ng", "ง"), ("nk", "งค์"), ("sh", "ช"), ("ch", "ช"), ("th", "ธ"), ("x", "กซ์"), ("b", "บ"),
        ("c", "ก"), ("d", "ด"), ("f", "ฟ"), ("g", "ก"), ("k", "ก"), ("l", "ล"), ("m", "ม"), ("n", "น"), ("p", "ป"),
        ("r", "ร์"), ("s", "ส"), ("t", "ต"), ("v", "ฟ"), ("z", "ส"),
    ]
    /// The two forms are the ones before a final consonant and at the end of a syllable.
    private static let vowels: [(pattern: String, closed: String, open: String)] = [
        ("ar", "าร์", "าร์"), ("or", "อร์", "อร์"), ("er", "เอร์", "เอร์"), ("ir", "เอร์", "เอร์"), ("ur", "เอร์", "เอร์"),
        ("ee", "ี", "ี"), ("ea", "ี", "ี"), ("oo", "ู", "ู"), ("ou", "า", "าว"), ("ow", "า", "าว"), ("ai", "เ", "เ"),
        ("ay", "เ", "เ"), ("ei", "เ", "เ"), ("ey", "เ", "เ"), ("oa", "โ", "โ"), ("oe", "โ", "โ"), ("au", "อ", "อ"),
        ("aw", "อ", "อ"), ("oi", "อย", "อย"), ("oy", "อย", "อย"), ("ie", "ี", "ี"), ("ue", "ู", "ู"), ("ui", "ู", "ู"),
        ("eu", "ิว", "ิว"), ("a", "ั", "า"), ("e", "เ็", "เ"), ("i", "ิ", "ิ"), ("o", "อ", "โ"), ("u", "ั", "ู"), ("y", "ี", "ี"),
    ]

    /// At most four, the likeliest first. Empty for a term without Latin letters or digits.
    static func of(_ term: String) -> [String] {
        var variants = [""]
        for part in parts(of: term) {
            let options = spellings(ofPart: part)
            variants = Array(variants.flatMap { start in options.map { start + $0 } }.prefix(4))
        }
        return unique(variants)
    }

    /// Runs of Latin letters and single digits. Everything else is not spoken, except Thai, which stays.
    private static func parts(of term: String) -> [String] {
        guard term.contains(where: { $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return [] }
        var parts: [String] = []
        var inWord = false
        for character in term {
            let isLetter = character.isASCII && character.isLetter
            if isLetter, inWord { parts[parts.count - 1].append(character) } else { parts.append(String(character)) }
            inWord = isLetter
        }
        return parts
    }

    private static func spellings(ofPart part: String) -> [String] {
        guard let first = part.first, first.isASCII else { return [part] }
        guard first.isLetter else { return [letters[first] ?? ""] }
        let word = part.lowercased()
        let spelledOut = word.compactMap { letters[$0] }.joined()
        let hasInnerVowel = word.dropFirst().contains { "aeiou".contains($0) }
        var result: [String] = []
        if part == part.uppercased(), part.count <= 3 || !hasInnerVowel { result.append(spelledOut) }
        result += spoken(word)
        return unique(result)
    }

    private static func spoken(_ word: String) -> [String] {
        var word = word
        // A silent e at the end: line → lin.
        if word.count > 2, word.hasSuffix("e"), !"aeiou".contains(word.dropLast().last!) { word.removeLast() }
        let sound = syllables(Substring(word))
        guard word.count <= 4, !word.dropFirst().contains(where: { "aeiou".contains($0) }) else { return [sound] }
        return [word.compactMap { letters[$0] }.joined(), sound]
    }

    private static func syllables(_ word: Substring) -> String {
        var rest = word, output = ""
        while !rest.isEmpty {
            let onset = onsets.first { rest.hasPrefix($0.pattern) }
            rest = rest.dropFirst(onset?.pattern.count ?? 0)
            let vowel = vowels.first { rest.hasPrefix($0.pattern) }
            rest = rest.dropFirst(vowel?.pattern.count ?? 0)
            // A consonant before a vowel starts the next syllable.
            let coda = codas.first { rest.hasPrefix($0.pattern) }.flatMap { coda in
                let after = rest.dropFirst(coda.pattern.count)
                return vowels.contains { after.hasPrefix($0.pattern) } ? nil : coda
            }
            rest = rest.dropFirst(coda?.pattern.count ?? 0)
            if onset == nil, vowel == nil, coda == nil {
                rest = rest.dropFirst()
                continue
            }
            var form = Array((vowel.map { coda == nil ? $0.open : $0.closed } ?? "").unicodeScalars)
            if let first = form.first, ThaiText.isLeadingVowel(first) {
                output.unicodeScalars.append(first)
                form.removeFirst()
            }
            output += onset?.thai ?? "อ"
            output.unicodeScalars.append(contentsOf: form)
            output += coda?.thai ?? ""
        }
        return output
    }

    private static func unique(_ values: [String]) -> [String] {
        var seen: Set<String> = []
        return values.filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}
