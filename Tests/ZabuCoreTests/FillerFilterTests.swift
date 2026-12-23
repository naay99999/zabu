import Testing
@testable import ZabuCore

@Suite struct FillerFilterTests {
    @Test func removesLeadingFiller() {
        #expect(FillerFilter.apply(to: "เอิ่มคือช่วยสร้าง") == "คือช่วยสร้าง")
    }
    @Test func removesSpacedFiller() {
        #expect(FillerFilter.apply(to: "ช่วย เอ่อ สร้าง branch") == "ช่วย สร้าง branch")
    }
    @Test func keepsWordsThatOnlyLookLikeFillers() {
        #expect(FillerFilter.apply(to: "เออ ใช่") == "เออ ใช่")
        #expect(FillerFilter.apply(to: "อืมมม ใช่") == "อืมมม ใช่")
    }
    @Test func keepsTheVerbMeaningOverflow() {
        #expect(FillerFilter.apply(to: "น้ำเอ่อท่วม") == "น้ำเอ่อท่วม")
        #expect(FillerFilter.apply(to: "น้ำตาเอ่อ") == "น้ำตาเอ่อ")
    }
    @Test func onlyFillersBecomesEmpty() {
        #expect(FillerFilter.apply(to: "เอ่อ อืม") == "")
    }
    @Test func textWithoutFillersIsUntouched() {
        #expect(FillerFilter.apply(to: "a  b") == "a  b")
    }
}
