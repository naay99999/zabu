import Testing
@testable import ZabuCore

@Suite struct SpokenCorrectionTests {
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
