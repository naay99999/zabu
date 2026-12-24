import Foundation
import Testing
@testable import ZabuCore

@Suite(.language(.thai)) struct LiveTextTests {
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
    @Test func endKeepsRecentWordsAndMovesInSteps() {
        let short = LiveText(settled: "ช่วยแก้", tentative: " bug")
        #expect(short.end(keeping: 300, step: 200) == short)
        let long = LiveText(settled: String(repeating: "ก", count: 700), tentative: "ขข")
        #expect(long.end(keeping: 300, step: 200) == LiveText(settled: String(repeating: "ก", count: 300), tentative: "ขข"))
        // The start stays put while words are added, so the lines do not shift on every update.
        let more = LiveText(settled: String(repeating: "ก", count: 750), tentative: "")
        #expect(more.end(keeping: 300, step: 200).settled.count == 350)
        // Even when nothing has settled.
        #expect(LiveText(tentative: String(repeating: "ก", count: 900)).end(keeping: 300, step: 200).tentative.count == 300)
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
