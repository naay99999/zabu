import Testing
@testable import ZabuCore

@Suite struct SwearingTests {
    @Test(arguments: [
        ("มึงทำเหี้ยอะไรอยู่วะ เมื่อไหร่จะส่งงานกูสักที", "คุณทำอะไรอยู่ เมื่อไหร่จะส่งงานเราสักที"),
        ("ไอ้สัสเอ๊ย server ล่มอีกแล้ว", "server ล่มอีกแล้ว"),
        ("จ่ายช้าฉิบหาย", "จ่ายช้ามาก"),
        ("เป็นควยอะไรอะ", "เป็นอะไรอะ"),
        ("รอนานแล้วนะเว้ย มาสักที", "รอนานแล้วนะ มาสักที"),
        // Ordinary words with the same letters.
        ("เปิดกูเกิลแล้วกู้ไฟล์คืน", "เปิดกูเกิลแล้วกู้ไฟล์คืน"),
        ("แวะซื้อของ อย่าลืมกุญแจ", "แวะซื้อของ อย่าลืมกุญแจ"),
        ("ธุรกิจล่มสลาย ฟาร์มเลี้ยงสัตว์", "ธุรกิจล่มสลาย ฟาร์มเลี้ยงสัตว์"),
    ])
    func isLeftOutBeforeTheModelReadsIt(spoken: String, clean: String) {
        #expect(Swearing.removed(from: spoken) == clean)
    }

    @Test func aTranslationKeepsTheTone() {
        func last(_ mode: RewriteMode) -> String { RewritePrompt.messages(for: RewriteRequest(text: "ช้าฉิบหาย", mode: mode)).last!.content }
        #expect(last(.translate).contains("ฉิบหาย") && !last(.casual).contains("ฉิบหาย") && !last(.prompt).contains("ฉิบหาย"))
    }
}
