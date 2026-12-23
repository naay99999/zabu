import Testing
@testable import ZabuCore

@Suite struct CorrectionFinderTests {
    @Test func findsLatinReplacement() {
        #expect(CorrectionFinder.find(original: "จาก skype แล้ว", edited: "จาก Stripe แล้ว")
            == [Correction(heard: "skype", wanted: "Stripe")])
    }
    @Test func mergesAdjacentThaiTokens() {
        #expect(CorrectionFinder.find(original: "แล้วค่อยคอมมิตแต่", edited: "แล้วค่อย commit แต่")
            == [Correction(heard: "คอมมิต", wanted: "commit")])
    }
    @Test func findsSeveralCorrections() {
        #expect(CorrectionFinder.find(original: "ใช้ skype กับ versatile ครับ", edited: "ใช้ Stripe กับ Vercel ครับ")
            == [Correction(heard: "skype", wanted: "Stripe"), Correction(heard: "versatile", wanted: "Vercel")])
    }
    @Test func ignoresPureInsertionAndDeletion() {
        #expect(CorrectionFinder.find(original: "รัน test", edited: "รัน test ก่อน") == [])
        #expect(CorrectionFinder.find(original: "รัน test ก่อน", edited: "รัน test") == [])
    }
    @Test func ignoresWhitespaceOnlyChange() {
        #expect(CorrectionFinder.find(original: "รันtest ก่อน", edited: "รัน test ก่อน") == [])
        #expect(CorrectionFinder.find(original: "type script ครับ", edited: "typescript ครับ") == [])
    }
    @Test func ignoresFullRewriteOver40Characters() {
        let long = String(repeating: "alpha ", count: 8)
        #expect(CorrectionFinder.find(original: long, edited: "beta") == [])
    }
    @Test func identicalAndEmpty() {
        #expect(CorrectionFinder.find(original: "abc", edited: "abc") == [])
        #expect(CorrectionFinder.find(original: "", edited: "") == [])
    }
}
