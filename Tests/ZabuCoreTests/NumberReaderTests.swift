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
        // One in the evening needs no number, but ทุ่ม is also "to throw" and "to devote".
        ("นัดทุ่มครึ่งนะ", "นัด 19:30 น. นะ"), ("เจอกันตอนทุ่มนึง", "เจอกันตอน 19:00 น."), ("ทุ่มตรง เจอกัน", "19:00 น. เจอกัน"),
        ("นัดทุ่มครึ่งที่ร้าน", "นัด 19:30 น. ที่ร้าน"),
        ("บริษัททุ่มหนึ่งล้านบาททำโฆษณา", "บริษัททุ่มหนึ่งล้านบาททำโฆษณา"), ("ทุ่มหนึ่ง ล้านบาท", "ทุ่มหนึ่ง ล้านบาท"),
        ("ทุ่มครึ่งหนึ่งของงบ", "ทุ่มครึ่งหนึ่งของงบ"), ("ทุ่มตรงนี้ให้หมด", "ทุ่มตรงนี้ให้หมด"),
        ("เขาทุ่มตรงไปที่งาน", "เขาทุ่มตรงไปที่งาน"), ("ทุ่มหนึ่งวันเต็มๆ", "ทุ่มหนึ่งวันเต็มๆ"), ("ทุ่มตรงที่จำเป็น", "ทุ่มตรงที่จำเป็น"),
        ("ทุ่มเทให้งาน", "ทุ่มเทให้งาน"), ("ทุ่มเงินก้อนใหญ่", "ทุ่มเงินก้อนใหญ่"),
        // Six could be morning or evening.
        ("หกโมง ก่อนเที่ยง สามโมงเช้า", "หกโมง ก่อนเที่ยง สามโมงเช้า"),
    ])
    func writesTimesAsDigits(text: String, expected: String) {
        #expect(NumberReader.writingDigits(in: text, times: true) == expected)
    }

    @Test func minutesAfterAnHourAreKnown() {
        #expect(NumberReader.unexplained(in: "13:40 น.", known: NumberReader.numbers(in: "บ่ายโมงสี่สิบ")).isEmpty)
    }

    @Test(arguments: [
        // Two amounts in a row are a range, not a sum.
        ("รอยี่สิบสามสิบนาที", [20, 30]), ("ราคาพันสองพัน", [1000, 2000]), ("ร้อยสองร้อยบาท", [100, 200]),
        ("สองร้อยสามร้อยบาท", [200, 300]), ("แบ่งกันห้าสิบห้าสิบ", [50]), ("สิบยี่สิบคน", [10, 20]),
        ("วันที่สิบสองสิบสาม", [12, 13]), ("สองล้านสามล้าน", [2_000_000, 3_000_000]), ("ห้าร้อยพันนึง", [500]),
        ("สองสามร้อยบาท", [200, 300]), ("สี่ห้าสิบคน", [40, 50]), ("สิบสองสามคน", [12, 13]), ("ปัญหาร้อยแปดพันเก้า", []),
        // The second number counts something else.
        ("งบสองพัน 5 คน", [2000, 5]), ("งบสองพัน 20 คน", [2000, 20]),
    ] as [(String, Set<Decimal>)])
    func leavesUnclearNumbersAlone(text: String, meant: Set<Decimal>) {
        #expect(NumberReader.writingDigits(in: text, times: true) == text)
        #expect(NumberReader.numbers(in: text).isSuperset(of: meant))
        #expect(NumberReader.unexplained(in: text, known: NumberReader.numbers(in: text)).isEmpty)
    }

    @Test(arguments: [
        ("รอยี่สิบสามสิบนาที", "รอ 50 นาที", ["50"]), ("ราคาพันสองพัน", "ราคา 3,000", ["3,000"]),
        ("รอยี่สิบสามสิบนาที", "รอ 20-30 นาที", []), ("สองสามร้อยบาท", "200-300 บาท", []),
    ])
    func noticesAWrongSum(original: String, result: String, odd: [String]) {
        #expect(NumberReader.unexplained(in: result, known: NumberReader.numbers(in: original)) == odd)
    }

    @Test(arguments: [
        ("จองโต๊ะสองทุ่มสี่คน", "จองโต๊ะ 20:00 น. สี่คน"), ("นัดสิบโมงสามคน", "นัด 10:00 น. สามคน"),
        ("นัดสองทุ่มสิบคน", "นัด 20:00 น. สิบคน"), ("สิบโมงสิบเอ็ดโมง", "10:00 น. 11:00 น."),
        ("server โดนโจมตี 3 ครั้ง", "server โดนโจมตี 3 ครั้ง"), ("ตีสองครั้ง", "ตีสองครั้ง"), ("บ่ายสองคน", "บ่ายสองคน"),
        ("บ่ายโมงสี่นาที", "13:04 น."), ("บ่ายสองสามโมง", "บ่ายสองสามโมง"),
        // Forty minutes past, or forty of something: only the hour would be wrong.
        ("บ่ายโมงสี่สิบที่ห้องใหญ่", "บ่ายโมง 40 ที่ห้องใหญ่"),
    ])
    func countedThingsAreNotMinutes(text: String, expected: String) {
        #expect(NumberReader.writingDigits(in: text, times: true) == expected)
    }

    @Test(arguments: [
        ("สองล้านห้าแสน", 2_500_000), ("พันห้าร้อยยี่สิบสาม", 1523), ("สองหมื่นห้าพัน", 25_000), ("ร้อยยี่สิบ", 120), ("สิบล้านบาท", 10_000_000),
        ("สองร้อยเก้าอี้", 200),
    ] as [(String, Decimal)])
    func stillReadsLongNumbers(text: String, expected: Decimal) {
        #expect(NumberReader.numbers(in: text) == [expected])
    }
}
