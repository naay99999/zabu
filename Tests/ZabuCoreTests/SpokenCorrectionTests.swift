import Testing
@testable import ZabuCore

@Suite struct SpokenCorrectionTests {
    /// "Monday, oops, not, Tuesday" would otherwise be read as "Monday, not Tuesday".
    @Test(arguments: [
        ("ส่งวันจันทร์นะเอ้ยไม่ใช่ไม่ใช่วันอังคาร", "ส่งวันจันทร์ เอ้ย วันอังคาร"),
        ("ส่งวันจันทร์ เอ้ย ไม่ใช่สิ วันอังคาร", "ส่งวันจันทร์ เอ้ย วันอังคาร"),
        ("ใช้ Postgres เอ๊ย ไม่ใช่ ใช้ SQLite", "ใช้ Postgres เอ้ย ใช้ SQLite"),
        ("นัดหมอสิบโมงนะเอ้ยไม่ใช่สิบเอ็ดโมง", "นัดหมอสิบโมง เอ้ย สิบเอ็ดโมง"),
        ("เอาสีแดงเอ้ยไม่ใช่สินค้าสีฟ้า", "เอาสีแดง เอ้ย สินค้าสีฟ้า"),
        ("ไว้ใน utils เดี๋ยวนะ ไม่ใช่ เอาไว้ใน helpers", "ไว้ใน utils เอ้ย เอาไว้ใน helpers"),
        // Real negations, and an exclamation.
        ("อันนี้ไม่ใช่ของพี่ ไม่ใช่ของผมด้วย", "อันนี้ไม่ใช่ของพี่ ไม่ใช่ของผมด้วย"),
        ("แม่งเอ๊ย ไม่ใช่ความผิดผม", "แม่งเอ๊ย ไม่ใช่ความผิดผม"),
        ("โธ่เอ้ย ไม่ใช่แบบนี้", "โธ่เอ้ย ไม่ใช่แบบนี้"),
    ])
    func aCorrectionIsNotANegation(spoken: String, marked: String) {
        #expect(SpokenCorrection.marked(spoken) == marked)
        if spoken != marked { #expect(SpokenCorrection.isIn(spoken)) }
    }

    @Test(arguments: [
        "วันจันทร์ เอ้ย วันอังคาร", "สองอัน ไม่ใช่สิ สามอัน", "เดี๋ยวๆ เอาเป็นสีน้ำเงิน", "ส่งให้นก พูดผิด ส่งให้แนน",
        "ส่งวันจันทร์เอ้ยวันอังคาร", "กาแฟ ไม่เอาดีกว่า ชาเขียว", "กาแฟ เปลี่ยนใจ ชาเขียว",
        "ไว้ใน folder utils เดี๋ยวนะ ไม่ใช่ เอาไว้ใน folder helpers", "ชั้นสอง เดี๋ยว ไม่ใช่ ชั้นสาม",
    ])
    func noticesWhatWasTakenBack(text: String) {
        #expect(SpokenCorrection.isIn(text))
    }

    @Test(arguments: [
        "นี่ไม่ใช่ปัญหาของเรา", "เปลี่ยนเป็นสีแดง", "เดี๋ยวส่งให้นะ", "ไม่เอาน้ำแข็ง", "ไม่ใช่สิ่งที่ขอ", "ไม่ใช่สิทธิ์ของเรา", "",
        "ลูกค้าเปลี่ยนใจไม่ซื้อแล้ว", "ถ้าเปลี่ยนใจบอกได้นะ", "ขอโทษที่พูดผิดเมื่อวาน", "เมื่อวาน พูดผิดไปหน่อย",
    ])
    func leavesOrdinaryWordsAlone(text: String) {
        #expect(!SpokenCorrection.isIn(text))
    }
}
