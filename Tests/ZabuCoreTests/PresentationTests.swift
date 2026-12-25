import Testing
@testable import ZabuCore

@Suite(.language(.thai)) struct PresentationTests {
    private func on(_ activity: Activity, shows: Bool = true) -> Presentation? {
        Presentation.on(activity, keyName: "F5", showsCharacter: shows)
    }

    @Test func idleShowsNothing() { #expect(on(.idle) == nil) }
    @Test func holdingSaysHowToFinish() {
        #expect(on(.listening(handsFree: false)) == Presentation(pose: .listening, message: "ปล่อย F5 เมื่อพูดจบ", showsLevel: true))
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
    @Test func liveTextReplacesTheMessageAndKeepsTheHint() {
        let live = LiveText(settled: "ช่วยแก้", tentative: " bug")
        func shown(_ activity: Activity) -> Presentation? {
            Presentation.on(activity, keyName: "F5", showsCharacter: true, live: live)
        }
        #expect(shown(.listening(handsFree: false))?.live == live)
        #expect(shown(.listening(handsFree: false))?.hint == "ปล่อย F5 เมื่อพูดจบ")
        #expect(shown(.listening(handsFree: true))?.hint == "แตะ F5 เมื่อพูดจบ")
        #expect(shown(.transcribing)?.live == nil && shown(.notice("x"))?.live == nil)
        #expect(on(.listening(handsFree: true))?.live == nil && on(.listening(handsFree: true))?.hint == nil)
    }
    @Test func hiddenCharacterStillShowsNotices() {
        #expect(on(.listening(handsFree: false), shows: false) == nil)
        #expect(on(.transcribing, shows: false) == nil)
        #expect(on(.notice("x"), shows: false)?.pose == .problem)
    }

    @Test func rewritingSaysSoAndHowToStop() {
        #expect(on(.rewriting(.prompt, isSlow: false))
            == Presentation(pose: .writing, message: "กำลังเรียบเรียง", showsLevel: false, badge: "คำสั่ง AI"))
        #expect(on(.rewriting(.formal, isSlow: true))?.hint == "กด Esc เพื่อยกเลิก")
        #expect(on(.rewriting(.formal, isSlow: true), shows: false) == nil)
    }
    @Test func theModeShowsFromTheStart() {
        func badge(_ activity: Activity) -> String? {
            Presentation.on(activity, keyName: "⌥F5", showsCharacter: true, mode: .casual)?.badge
        }
        #expect(badge(.listening(handsFree: true)) == "กันเอง" && badge(.transcribing) == "กันเอง")
        #expect(badge(.notice("x")) == nil && on(.transcribing)?.badge == nil)
    }

    @Test func saysThatItIsTranslating() {
        let shown = Presentation.on(.rewriting(.translate, isSlow: false), keyName: "F5", showsCharacter: true)
        #expect(shown?.message == "กำลังแปล" && shown?.badge == "แปลอังกฤษ")
    }
}
