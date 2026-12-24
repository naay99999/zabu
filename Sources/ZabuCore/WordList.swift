import Foundation

/// A word the speech search listens for.
public struct ListenedWord: Sendable, Equatable {
    /// How it should be written.
    public var term: String
    /// How it may sound, in Thai or Latin letters.
    public var spellings: [String]
    /// An everyday word that resembles a listed one. It competes in the search and is never written.
    public var isOrdinary: Bool

    public init(term: String, spellings: [String], isOrdinary: Bool = false) {
        self.term = term
        self.spellings = spellings
        self.isOrdinary = isOrdinary
    }
}

public enum WordList {
    public static let limit = 150
    /// Everyday words that resemble a bundled one, such as แคชเชียร์ and cache.
    public static let ordinary = Vocabulary.protectedWords.map {
        ListenedWord(term: $0, spellings: [$0], isOrdinary: true)
    }

    /// Everyday words that sound almost like a bundled one. Where the text has one of these, it was not misheard.
    static let everyday = [
        "แบรนด์", "แบรนด์เนม", "บิล", "ใบบิล", "บิ๊ว", "บิวตี้", "บิวท์อิน", "พร้อม", "พรม", "ไมเกรน", "ฟิวเจอร์", "ฟีเวอร์",
        "ฟิวเจอร์พาร์ค", "ฟิวเจอร์พาร์ก", "ฟีเจอร์โฟน", "ด็อกเตอร์", "ดอกเตอร์", "เทศ", "เทศบาล", "เทศกาล", "ประเทศ",
        "คอมเมนต์", "คอมเมนท์", "คอมเม้น", "คอมมิชชั่น", "คอมมิชชัน", "คอมมูนิตี้", "คอนเฟิร์ม", "คอนเฟิม", "คอนเทนต์", "คอนเทนท์",
        "คอนโด", "คอลัมนิสต์", "คอลเซ็นเตอร์", "คอลเลกชัน", "คอลเลคชั่น", "พุธ", "พุทธ", "พูด", "ปุ่ม", "ล็อก", "ล็อค", "ล็อกดาวน์",
        "ล็อคดาวน์", "ล็อกเกอร์", "ล็อคเกอร์", "โลจิสติกส์", "โลจิสติก", "สเต็ก", "สเตชัน", "สเตชั่น", "สเตทเมนต์", "เสต็ก",
        "คิว", "คลาสเรียน", "แคมป์", "แคชเชียร์", "แคชเมียร์", "เซอร์วิส", "เซอร์เวย์", "เซิร์ฟ", "เซิร์ฟสเก็ต", "อินเตอร์",
        "อินเตอร์เน็ต", "อินเทอร์เน็ต", "มิเตอร์", "เมโทร", "เมทัล", "เมมเบอร์", "พร็อพเพอร์ตี้", "รีโมท", "รีโมต", "รีวิว", "รีเซ็ต",
        "รีเฟรช", "รีสอร์ต", "รีสอร์ท", "สปอนเซอร์", "วาเลนไทน์", "โตเกียว", "แบ็กแพ็ก", "แบ็คแพ็ค", "วีกเอนด์", "วีคเอนด์", "ฟอนต์",
        "เคเบิล", "เคเบิ้ล", "สกรีน", "สกินแคร์", "สวิตช์", "สวิตซ์", "สไตล์", "สไปรท์", "เวอร์ชัน", "เวอร์ชั่น", "โพสต์", "โพสท์",
        "แพ็ก", "แพ็ค", "เพลย์ลิสต์", "เพย์เมนต์", "ดาวน์โหลด", "อัปโหลด", "อัพโหลด", "เอไอ", "เอพี", "โน้ต", "โน๊ต", "เรียก",
        "เทอร์มินอล", "ฮุกขวา", "บัตร", "บัส", "บาก", "เว็บ", "เว็บไซต์", "เว็บบอร์ด", "ไลก์", "ไพรเวต",
    ]

    /// Taught words first, the newest at the front, then the bundled ones that are switched on.
    public static func words(
        user: [VocabularyEntry], builtIn: [VocabularyEntry], disabledBuiltIn: Set<String>
    ) -> [ListenedWord] {
        var words: [ListenedWord] = []
        var positions: [String: Int] = [:]
        // Searching for the sound of บ้าน would find every real one.
        let taught = user.reversed().map { entry in
            VocabularyEntry(term: entry.term, aliases: entry.aliases.filter { CodeContext.scope(heard: $0, term: entry.term) != .aboutCode })
        }
        for entry in taught + builtIn.filter({ !disabledBuiltIn.contains($0.term) }) {
            let term = entry.term.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !term.isEmpty else { continue }
            let aliases = entry.aliases.filter { !$0.allSatisfy(\.isWhitespace) }
            if let position = positions[term.lowercased()] {
                add(aliases, to: &words[position])
            } else if words.count < limit {
                positions[term.lowercased()] = words.count
                var word = ListenedWord(term: term, spellings: [term])
                add(aliases + ThaiSpelling.of(term).prefix(2), to: &word)
                words.append(word)
            }
        }
        return words
    }

    private static func add(_ spellings: [String], to word: inout ListenedWord) {
        for spelling in spellings where !word.spellings.contains(spelling) { word.spellings.append(spelling) }
    }
}
