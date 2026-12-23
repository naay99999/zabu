import Foundation
import Testing
@testable import ZabuCore

@Suite struct NumberReaderTests {
    @Test(arguments: [
        ("แสนห้า", [150_000]), ("สองหมื่นห้า", [25_000]), ("150,000 กับ ๓", [150_000, 3]), ("สิบห้าเปอร์เซ็นต์", [15]),
        ("ยี่สิบเอ็ด", [21]), ("สองพันห้าร้อย", [2500]), ("สามล้านสองแสน", [3_200_000]), ("1.5", [1.5]),
        ("ห้าม สามารถ เจ็บ", []), ("ไฟล์ h264", []), ("เกิน 90 วัน", [90]),
    ] as [(String, Set<Decimal>)])
    func readsNumbers(text: String, expected: Set<Decimal>) {
        #expect(NumberReader.numbers(in: text) == expected)
    }

    @Test func colloquialHundredsHaveTwoReadings() {
        #expect(NumberReader.numbers(in: "ร้อยห้า") == [105, 150])
    }

    @Test(arguments: [
        ("บ่ายสามครึ่ง", [15, 3, 30]), ("สามทุ่ม", [21, 9]), ("ตีสอง", [2]), ("สิบโมง", [10]), ("ห้าโมงเย็น", [17, 5]),
        ("บ่ายโมง", [13, 1]), ("เที่ยง", [12]), ("บ่าย 3", [15, 3]),
    ] as [(String, Set<Decimal>)])
    func readsClockTimes(text: String, expected: Set<Decimal>) {
        #expect(NumberReader.numbers(in: text).isSuperset(of: expected))
    }

    @Test func eveningHoursAreNotTheBareNumber() {
        // Reading สามทุ่ม as 3 is the mistake to catch.
        #expect(!NumberReader.numbers(in: "สามทุ่ม").contains(3))
    }

    @Test func aMentionIsKnownWhenOneReadingFits() {
        let known = NumberReader.numbers(in: "จากสิบโมงเป็นบ่ายสองครึ่ง")
        #expect(NumberReader.unexplained(in: "จาก 10.00 เป็น 14.30 น.", known: known).isEmpty)
        #expect(NumberReader.unexplained(in: "จาก 10:00 เป็น 15:30", known: known) == ["15:30"])
    }

    @Test(arguments: [
        ("งบแสนห้า จ่ายสามสิบเปอร์เซ็นต์", "งบ 150,000 จ่าย 30 เปอร์เซ็นต์"),
        ("ซื้อเกินพันห้าส่งฟรี", "ซื้อเกิน 1500 ส่งฟรี"),
        ("ก่อนสิบห้านาที", "ก่อน 15 นาที"),
        // Read correctly as they are, or with more than one meaning.
        ("สองคน สิบคน ห้าหมื่น ร้อยห้า สองสามวัน ห้าม", "สองคน สิบคน ห้าหมื่น ร้อยห้า สองสามวัน ห้าม"),
        ("เจอกันบ่ายสามครึ่ง", "เจอกันบ่ายสามครึ่ง"),
        ("25 MB h264", "25 MB h264"),
    ])
    func writesLongNumbersAsDigits(text: String, expected: String) {
        #expect(NumberReader.writingDigits(in: text, times: false) == expected)
    }

    @Test(arguments: [
        ("รถออกตีห้าครึ่งนะ", "รถออก 05:30 น. นะ"), ("ปิดสามทุ่ม", "ปิด 21:00 น."), ("บ่ายโมงสี่สิบ", "13:40 น."),
        ("จากสิบโมงเป็นบ่าย 2 ครึ่ง", "จาก 10:00 น. เป็น 14:30 น."), ("ห้าโมงเย็น", "17:00 น."), ("เก้าโมงเช้า", "09:00 น."),
        ("สามทุ่ม ครึ่งชั่วโมง", "21:00 น. ครึ่งชั่วโมง"),
        // Six could be morning or evening.
        ("หกโมง ก่อนเที่ยง สามโมงเช้า", "หกโมง ก่อนเที่ยง สามโมงเช้า"),
    ])
    func writesTimesAsDigits(text: String, expected: String) {
        #expect(NumberReader.writingDigits(in: text, times: true) == expected)
    }

    @Test func minutesAfterAnHourAreKnown() {
        #expect(NumberReader.unexplained(in: "13:40 น.", known: NumberReader.numbers(in: "บ่ายโมงสี่สิบ")).isEmpty)
    }
}
