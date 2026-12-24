import Foundation
import Testing
@testable import ZabuCore

@Suite struct CodeContextTests {
    private let taught = [
        VocabularyEntry(term: "branch", aliases: ["บ้าน", "บ๊าน", "บาส"]), VocabularyEntry(term: "push", aliases: ["พุธ"]),
    ]
    private func applied(_ text: String, user: [VocabularyEntry]? = nil) throws -> String {
        Vocabulary(user: user ?? taught, builtIn: try DevVocabulary.load(), disabledBuiltIn: []).apply(to: text)
    }

    @Test(arguments: [
        ("สร้างบ้านใหม่แล้ว push", "สร้าง branch ใหม่แล้ว push"),
        ("ลบบ้านเก่าหลัง merge", "ลบ branch เก่าหลัง merge"),
        ("แก้ bug เสร็จแล้ว push ขึ้นบ้านนี้", "แก้ bug เสร็จแล้ว push ขึ้น branch นี้"),
        ("สร้างบ๊านใหม่", "สร้าง branch ใหม่"),
        ("รัน test ให้ผ่านก่อนแล้วค่อยพุธ", "รัน test ให้ผ่านก่อนแล้วค่อย push"),
    ])
    func aboutCodeItIsTheTerm(heard: String, wanted: String) throws {
        #expect(try applied(heard) == wanted)
    }

    @Test(arguments: [
        "เย็นนี้กลับบ้าน", "push เสร็จแล้วกลับบ้าน", "push เสร็จแล้วไปบ้าน", "แก้ bug อยู่ที่บ้าน", "สร้างบ้านใหม่ให้พ่อแม่",
        "push เสร็จแล้วไปดูบ้านใหม่", "push เสร็จแล้วไปงานขึ้นบ้านใหม่", "เย็นนี้ไปเล่นบาสกัน",
        "แก้ bug ทุกวันพุธ", "แก้ bug แล้วพุธนี้ประชุม", "ค่อยพุธหน้าแก้ bug",
        "แก้ bug แล้วสร้างบ้านเรือนไทย",
    ])
    func otherwiseItStays(text: String) throws {
        #expect(try applied(text) == text)
    }

    @Test func everydaySentencesDoNotChange() throws {
        let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "scripts/edge/ordinary.txt")
        let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n").map(String.init).filter { !$0.contains("{") }
        #expect(lines.count > 30)
        for line in lines { #expect(try applied(line) == applied(line, user: [])) }
    }

    @Test func aTaughtNameStillCountsEverywhere() throws {
        #expect(try applied("พี่บาสฝากบอก", user: [.init(term: "Bass", aliases: ["บาส"])]) == "พี่ Bass ฝากบอก")
    }

    /// Also with the bundled terms switched off.
    @Test func theRuleDoesNotNeedTheBundledList() {
        let mine = Vocabulary(user: taught, builtIn: [], disabledBuiltIn: [])
        #expect(mine.apply(to: "สร้างบาสใหม่แล้ว push") == "สร้าง branch ใหม่แล้ว push")
        #expect(mine.apply(to: "เย็นนี้ไปเล่นบาสกัน") == "เย็นนี้ไปเล่นบาสกัน")
    }

    @Test func scopes() {
        #expect(CodeContext.scope(heard: "บ๊าน", term: "branch") == .everywhere)
        #expect(CodeContext.scope(heard: "บ้าน", term: "Branch") == .aboutCode)
        #expect(CodeContext.scope(heard: "บ้าน", term: "Baan") == .everywhereThoughOrdinary)
        #expect(CodeContext.scope(heard: "skype", term: "Stripe") == .everywhere)
    }

    /// What push, merge, test and branch may also be heard as, in sentences developers say.
    @Test(arguments: [
        "ช่วยพูดเรื่อง bug ให้ทีมฟังหน่อย", "เดี๋ยวค่อยพูดเรื่อง release", "แก้ bug ก่อนแล้วค่อยพูด", "CPU พุ่งขึ้นหลัง deploy",
        "push แล้วมาเข้าประชุมด้วย", "เดี๋ยวค่อยมาแก้ bug", "push แล้วมาโค้ดต่อ", "เดี๋ยวค่อยพุธบ่าย deploy",
        "แก้ bug เสร็จแล้ววันพุธขึ้นบ้านใหม่", "พรุ่งนี้มาเจอกันที่ร้าน", "push แล้วมาเจอกันที่ร้าน", "ไปบ้านเรา",
        "เป็น best practice ของ code", "แก้ text field ในหน้า login", "เขียน text ลง log ของ production",
    ])
    func ordinaryDeveloperTalkStays(text: String) throws {
        let user = [
            VocabularyEntry(term: "push", aliases: ["พูด", "พุ่ง", "พุธ"]), VocabularyEntry(term: "merge", aliases: ["มา", "มาเจอ"]),
            VocabularyEntry(term: "test", aliases: ["best", "text"]), VocabularyEntry(term: "branch", aliases: ["บ้าน", "บ้านเรา"]),
        ]
        #expect(try applied(text, user: user) == applied(text, user: []))
    }
    @Test func phrasesAndEnglishWordsNeedContextToo() throws {
        for (heard, term) in [("มาเจอ", "merge"), ("บ้านเรา", "branch"), ("best", "test"), ("Text", "test")] {
            #expect(CodeContext.scope(heard: heard, term: term) == .aboutCode, "\(heard)")
        }
        for heard in ["บ๊าน", "แบรน", "บรานช์"] { #expect(CodeContext.scope(heard: heard, term: "branch") == .everywhere, "\(heard)") }
        #expect(CodeContext.scope(heard: "เมิด", term: "merge") == .everywhere)
        #expect(try applied("รัน Text ให้ผ่านก่อน deploy", user: [.init(term: "test", aliases: ["text"])]) == "รัน test ให้ผ่านก่อน deploy")
    }
    /// One taught word can be the sign that the next one is about code.
    @Test func taughtWordsHelpEachOther() throws {
        let user = [VocabularyEntry(term: "branch", aliases: ["บ้าน"]), VocabularyEntry(term: "merge", aliases: ["เมิด"]), VocabularyEntry(term: "push", aliases: ["พุธ"])]
        #expect(try applied("ลบบ้านเก่าหลังเมิด", user: user) == "ลบ branch เก่าหลัง merge")
        #expect(try applied("แก้ bug เสร็จแล้วพุธขึ้นบ้านนี้", user: user) == "แก้ bug เสร็จแล้ว push ขึ้น branch นี้")
    }
}
