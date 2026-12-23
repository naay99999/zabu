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
}
