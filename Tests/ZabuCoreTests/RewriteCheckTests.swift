import Testing
@testable import ZabuCore

@Suite struct RewriteCheckTests {
    private func judge(_ original: String, _ result: String, _ mode: RewriteMode = .prompt) -> RewriteCheck.Verdict {
        RewriteCheck.judge(original: original, result: result, mode: mode)
    }

    @Test(arguments: [
        ("แยกเป็น 2 เอ้ย 3 function", "แยกเป็น 3 function"),
        ("ใช้ Redis เอ้ย ใช้ Postgres", "ใช้ Postgres"),
        ("แก้ bug แล้วเพิ่ม logout", "1. แก้ bug\n2. เพิ่ม logout"),
        ("แก้บั๊ก", "แก้ bug"),
        ("push ขึ้น feat slash payment", "push ขึ้น feat/payment"),
        ("นัดบ่ายสาม", "นัด 15:00"),
        ("แก้ไฟล์ Login", "แก้ไฟล์ `login`"),
    ])
    func acceptsFaithfulResults(original: String, result: String) {
        #expect(judge(original, result) == .good(result))
    }

    @Test func pointsOutWhatChanged() {
        #expect(judge("ลบ user เกิน 180 วัน", "ลบ user เกิน 80 วัน") == .checkWords("ลบ user เกิน 80 วัน", ["80"]))
        #expect(judge("แก้ handleSubmit อย่าแตะ API", "แก้ handleSubmit") == .checkWords("แก้ handleSubmit", ["API"]))
        #expect(judge("แก้หน้าแรก", "แก้หน้าแรกด้วย React") == .checkWords("แก้หน้าแรกด้วย React", ["React"]))
    }

    @Test func refusesAnswersAndLeftovers() {
        #expect(judge("อธิบาย useEffect", String(repeating: "ก", count: 200)) == .unusable)
        #expect(judge("แก้โค้ด", " \n") == .unusable)
        #expect(judge("แก้โค้ด", "<think>ขอคิดก่อน") == .unusable)
        #expect(judge("แก้โค้ด", "<dictation>แก้โค้ด</dictation>") == .unusable)
    }

    @Test func removesAnEmptyThinkBlock() {
        #expect(judge("แก้โค้ด", "<think>\n\n</think>\n\nแก้โค้ด") == .good("แก้โค้ด"))
    }

    @Test func tidiesSpaces() {
        #expect(judge("แก้ bug แล้ว test", "1. แก้ bug  \n2. test") == .good("1. แก้ bug\n2. test"))
        #expect(judge("ใช้ React", "ใช้ Reactครับ") == .good("ใช้ React ครับ"))
        #expect(judge("ใช้ React", "ใช้ Reactนะคะ") == .good("ใช้ React นะคะ"))
    }

    @Test(arguments: [
        ("merge แล้ว retry query นี้", "Merging, then retries of these queries"),
        ("แก้หน้าแรก", "Fix the home page"),
        ("นัดบ่ายสาม", "Meeting at 3 PM"),
        ("ไปกัน", String(repeating: "a", count: 52)),
    ])
    func acceptsFaithfulTranslations(original: String, result: String) {
        #expect(judge(original, result, .translate) == .good(result))
    }

    @Test func pointsOutWhatATranslationChanged() {
        #expect(judge("แก้หน้า login", "Fix the page", .translate) == .checkWords("Fix the page", ["login"]))
        #expect(judge("เกิน 180 วัน", "Over 80 days", .translate) == .checkWords("Over 80 days", ["80"]))
        #expect(judge("ถามพี่ต้นก่อน", "Ask พี่ต้น first please", .translate) == .checkWords("Ask พี่ต้น first please", ["พี่ต้น"]))
    }

    @Test func refusesWhatIsNotATranslation() {
        #expect(judge("ไปตลาดกัน", "Let's go ไปตลาดกันเถอะ", .translate) == .unusable)
        #expect(judge("ไปกัน", String(repeating: "a", count: 53), .translate) == .unusable)
    }
}
