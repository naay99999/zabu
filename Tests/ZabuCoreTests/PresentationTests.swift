import Testing
@testable import ZabuCore

@Suite struct PresentationTests {
    private func on(_ activity: Activity, shows: Bool = true) -> Presentation? {
        Presentation.on(activity, keyName: "F5", showsCharacter: shows)
    }

    @Test func idleShowsNothing() { #expect(on(.idle) == nil) }
    @Test func holding() {
        #expect(on(.listening(handsFree: false)) == Presentation(pose: .listening, message: "กำลังฟัง", showsLevel: true))
    }
    @Test func handsFreeSaysHowToFinish() {
        #expect(on(.listening(handsFree: true)) == Presentation(pose: .listening, message: "แตะ F5 เมื่อพูดจบ", showsLevel: true))
    }
    @Test func transcribing() {
        #expect(on(.transcribing) == Presentation(pose: .writing, message: "กำลังเขียน", showsLevel: false))
    }
    @Test func noticeKeepsItsText() {
        #expect(on(.notice("ไม่ได้ยินเสียงพูด")) == Presentation(pose: .problem, message: "ไม่ได้ยินเสียงพูด", showsLevel: false))
    }
    @Test func hiddenCharacterStillShowsNotices() {
        #expect(on(.listening(handsFree: false), shows: false) == nil)
        #expect(on(.transcribing, shows: false) == nil)
        #expect(on(.notice("x"), shows: false)?.pose == .problem)
    }
}
