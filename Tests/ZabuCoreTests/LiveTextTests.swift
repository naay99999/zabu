import Foundation
import Testing
@testable import ZabuCore

@Suite struct LiveTextTests {
    @Test func wordsSettleOnceTheyRepeat() {
        var live = LiveText()
        #expect(live.isEmpty)
        live.update("ช่วยแก้")
        #expect(live == LiveText(settled: "", tentative: "ช่วยแก้"))
        live.update("ช่วยแก้ bug")
        #expect(live == LiveText(settled: "ช่วยแก้", tentative: " bug"))
    }
    @Test func rewrittenWordsBecomeTentativeAgain() {
        var live = LiveText()
        for text in ["เปิด บาส", "เปิด บาส ใหม่", "เปิด branch ใหม่"] { live.update(text) }
        #expect(live == LiveText(settled: "เปิด ", tentative: "branch ใหม่"))
    }
    @Test func neverSplitsAThaiSyllable() {
        var live = LiveText()
        live.update("ที")
        live.update("ที่")
        #expect(live == LiveText(settled: "", tentative: "ที่"))
    }
    @Test func positionsStayInsideTheScreen() throws {
        #expect(BarPosition(x: -1, y: 3) == BarPosition(x: 0, y: 1))
        #expect(BarPosition(x: .nan, y: 0) == BarPosition(x: 0.5, y: 0))
        let decoded = try JSONDecoder().decode(BarPosition.self, from: Data(#"{"x":9,"y":0.25}"#.utf8))
        #expect(decoded == BarPosition(x: 1, y: 0.25))
        #expect(Set(BarPosition.presets.map(\.name)).count == 6)
        #expect(BarPosition(x: 0.3, y: 0.4).name == "กำหนดเอง")
    }
}
