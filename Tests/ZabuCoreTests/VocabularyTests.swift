import Testing
@testable import ZabuCore

@Suite struct VocabularyTests {
    private let v = Vocabulary(user: [], builtIn: [
        .init(term: "commit", aliases: ["คอมมิต", "คอมมิท"]),
        .init(term: "test", aliases: ["เทส", "เทสต์"]),
        .init(term: "webhook", aliases: ["เว็บ hook", "เว็บฮุก"]),
        .init(term: "TypeScript", aliases: ["typescript", "type script"]),
    ], disabledBuiltIn: [])

    private func single(_ term: String, _ aliases: String...) -> Vocabulary {
        Vocabulary(user: [], builtIn: [.init(term: term, aliases: aliases)], disabledBuiltIn: [])
    }

    @Test func replacesInsideUnspacedThai() {
        #expect(v.apply(to: "ผ่านแล้วค่อยคอมมิตแต่ยังไม่ต้อง") == "ผ่านแล้วค่อย commit แต่ยังไม่ต้อง")
    }
    @Test func longestAliasWins() {
        #expect(v.apply(to: "รันเทสต์ให้หมด") == "รัน test ให้หมด")
    }
    @Test func shortAliasBetweenThaiWords() {
        #expect(v.apply(to: "รันเทสให้หมดก่อน") == "รัน test ให้หมดก่อน")
    }
    @Test func mixedScriptAlias() {
        #expect(v.apply(to: "เพิ่มเว็บ hook endpoint") == "เพิ่ม webhook endpoint")
    }
    @Test func caseInsensitiveLatin() {
        #expect(v.apply(to: "ใน Type Script นะ") == "ใน TypeScript นะ")
    }
    @Test func latinNeedsWordEdge() {
        let vocabulary = single("TEST", "test")
        #expect(vocabulary.apply(to: "the latest tests") == "the latest tests")
        #expect(vocabulary.apply(to: "รัน test2 กับ test") == "รัน test2 กับ TEST")
    }
    @Test func rejectsWhenVowelFollows() {
        #expect(single("leak", "ลีก").apply(to: "ลีกา") == "ลีกา")
        #expect(single("column", "คอลัมน").apply(to: "คอลัมน์") == "คอลัมน์")
    }
    @Test func rejectsAfterLeadingVowel() {
        #expect(single("X", "ทสอบระบบ").apply(to: "เทสอบระบบ") == "เทสอบระบบ")
    }
    @Test func shortAliasNeedsBoundary() {
        #expect(single("GA", "การ").apply(to: "ธนาคารกับอาการป่วย") == "ธนาคารกับอาการป่วย")
    }
    @Test func userOverridesBuiltIn() {
        let vocabulary = Vocabulary(
            user: [.init(term: "Commit", aliases: ["คอมมิต"])],
            builtIn: [.init(term: "commit", aliases: ["คอมมิต"])],
            disabledBuiltIn: [])
        #expect(vocabulary.apply(to: "คอมมิต") == "Commit")
    }
    @Test func disabledBuiltInIsSkipped() {
        let vocabulary = Vocabulary(
            user: [], builtIn: [.init(term: "commit", aliases: ["คอมมิต"])], disabledBuiltIn: ["commit"])
        #expect(vocabulary.apply(to: "คอมมิต") == "คอมมิต")
    }
    @Test func emptyAndPlainTextUnchanged() {
        #expect(v.apply(to: "") == "")
        #expect(v.apply(to: "สวัสดีครับ  hello") == "สวัสดีครับ  hello")
        #expect(single("x", "").apply(to: "abc") == "abc")
    }
    @Test func replacementIsNotReplacedAgain() {
        let vocabulary = Vocabulary(
            user: [.init(term: "beta", aliases: ["alpha"]), .init(term: "gamma", aliases: ["beta"])],
            builtIn: [], disabledBuiltIn: [])
        #expect(vocabulary.apply(to: "alpha beta") == "beta gamma")
    }

    @Test(arguments: [
        "สเตตเมนต์", "สเตทเมนต์", "แพ็กเกจจิ้ง", "คอมมิตตี", "คอมมิตตี้", "คอมมิตเมนต์", "พรอมต์เพย์", "แคชแบ็ก", "แคชเชียร์",
        "คลาสสิก", "เทสลา", "เฟิร์สคลาส", "ดีบักเกอร์",
    ]) func bundledListLeavesLongerWordsAlone(word: String) throws {
        let vocabulary = Vocabulary(user: [], builtIn: try DevVocabulary.load(), disabledBuiltIn: [])
        let result = vocabulary.apply(to: "ใช้\(word)นะ")
        #expect(result == "ใช้\(word)นะ")
    }
    @Test func reportsWhatItReplaced() {
        #expect(v.replacing(in: "คอมมิท แล้ว Type Script").replacements
            == [Correction(heard: "คอมมิท", wanted: "commit"), Correction(heard: "Type Script", wanted: "TypeScript")])
    }
    @Test func bundledListKnowsBug() throws {
        let vocabulary = Vocabulary(user: [], builtIn: try DevVocabulary.load(), disabledBuiltIn: [])
        #expect(vocabulary.apply(to: "แก้บักตรงนี้") == "แก้ bug ตรงนี้")
        #expect(vocabulary.apply(to: "มีบั๊กในโค้ด") == "มี bug ในโค้ด")
        #expect(vocabulary.apply(to: "ช่วยดีบักหน่อย") == "ช่วย debug หน่อย")
        #expect(vocabulary.apply(to: "เชื้อบักเตรี") == "เชื้อบักเตรี")
    }
    @Test func rejectsWhenSilencedConsonantFollows() {
        let vocabulary = single("Stripe", "สไตร")
        #expect(vocabulary.apply(to: "คนงานสไตรค์วันนี้") == "คนงานสไตรค์วันนี้")
        #expect(vocabulary.apply(to: "จ่ายผ่านสไตรนะ") == "จ่ายผ่าน Stripe นะ")
    }

    /// The speech model writes the same word for branch and for basketball.
    @Test(arguments: [
        ("ช่วยสร้างบาสใหม่แล้ว push", "ช่วยสร้าง branch ใหม่แล้ว push"),
        ("ต้องแตกบาสจาก staging", "ต้องแตก branch จาก staging"),
        ("บาสนี้เป็นบาสสำหรับแก้ bug", "branch นี้เป็น branch สำหรับแก้ bug"),
        ("เปิดบาสใหม่ให้หน่อย", "เปิด branch ใหม่ให้หน่อย"),
        ("เย็นนี้ไปเล่นบาสกัน", "เย็นนี้ไปเล่นบาสกัน"),
        ("แก้ bug เสร็จแล้วไปเล่นบาสกัน", "แก้ bug เสร็จแล้วไปเล่นบาสกัน"),
        ("push โค้ดแล้วเจอกันที่สนามบาส", "push โค้ดแล้วเจอกันที่สนามบาส"),
        ("ชอบดูบาสเกตบอล", "ชอบดูบาสเกตบอล"),
        ("พี่บาสฝากบอกว่ามาสาย", "พี่บาสฝากบอกว่ามาสาย"),
        ("ส่ง email ให้พี่บาสด้วย", "ส่ง email ให้พี่บาสด้วย"),
    ])
    func branchIsRecognisedByWhatIsAroundIt(heard: String, wanted: String) throws {
        let dev = try DevVocabulary.load()
        #expect(Vocabulary(user: [], builtIn: dev, disabledBuiltIn: []).apply(to: heard)
            == Vocabulary(user: [], builtIn: dev, disabledBuiltIn: []).apply(to: wanted))
        #expect(Vocabulary(user: [], builtIn: dev, disabledBuiltIn: []).apply(to: heard).contains("branch") == wanted.contains("branch"))
        #expect(!Vocabulary(user: [], builtIn: dev, disabledBuiltIn: ["branch"]).apply(to: heard).contains("branch"))
        // What the user taught always counts.
        let mine = [VocabularyEntry(term: "Bass", aliases: ["บาส"])]
        #expect(!Vocabulary(user: mine, builtIn: dev, disabledBuiltIn: []).apply(to: heard).contains("branch"))
    }

    @Test func bundledListIsValid() throws {
        let entries = try DevVocabulary.load()
        #expect((60...100).contains(entries.count))
        #expect(Set(entries.map { $0.term.lowercased() }).count == entries.count)
        let aliases = entries.flatMap(\.aliases).map { $0.lowercased() }
        #expect(Set(aliases).count == aliases.count)
        for banned in ["ล็อก", "พุธ", "ฟุต", "บาส", "สวิตช์", "skype"] {
            #expect(!aliases.contains(banned), "\(banned) means something else")
        }
    }
}
