import SwiftUI
import Testing
import ZabuCore
@testable import Zabu

@Suite(.language(.thai)) @MainActor struct CharacterStageTests {
    private let listening = Presentation(pose: .listening, message: "กำลังฟัง", showsLevel: true)
    private let writing = Presentation(pose: .writing, message: "กำลังเขียน", showsLevel: false)
    private let problem = Presentation(pose: .problem, message: "ไม่ได้ยินเสียงพูด", showsLevel: false)

    private func makeStage() -> CharacterStage { CharacterStage(exitTime: .milliseconds(20), level: { 0.6 }) }

    @Test func appearsAtOnceAndLeavesAfterTheExit() async {
        let stage = makeStage()
        var changes: [Bool] = []
        stage.onScreenChange = { changes.append($0) }
        stage.present(listening)
        #expect(stage.isUp && changes == [true])
        stage.present(nil)
        #expect(!stage.isUp && changes == [true])
        await stage.exit?.value
        #expect(changes == [true, false])
    }
    @Test func aNewDictationDuringTheExitStays() async {
        let stage = makeStage()
        var changes: [Bool] = []
        stage.onScreenChange = { changes.append($0) }
        stage.present(problem)
        stage.present(nil)
        let oldExit = stage.exit
        stage.present(listening)
        await oldExit?.value
        #expect(stage.isUp && stage.presentation == listening && changes == [true])
    }
    @Test func aVeryShortDictationDoesNotGetStuck() async {
        let stage = makeStage()
        stage.present(listening)
        stage.present(writing)
        stage.present(nil)
        await stage.exit?.value
        #expect(!stage.isUp && !stage.isOnScreen)
    }
    @Test func readsTheLevelOnlyWhileListening() async throws {
        let stage = makeStage()
        stage.present(listening)
        try await Task.sleep(for: .milliseconds(80))
        #expect(stage.level == 0.6)
        stage.present(writing)
        #expect(stage.level == 0)
        try await Task.sleep(for: .milliseconds(80))
        #expect(stage.level == 0)
    }
    @Test func choosesTheScreenWhenListeningStarts() {
        let stage = makeStage()
        var placements = 0
        stage.onPlace = { placements += 1 }
        stage.present(problem)
        #expect(placements == 1)
        stage.present(listening)
        #expect(placements == 2)
        // Held to hands-free, and then writing, is still the same dictation.
        stage.present(Presentation(pose: .listening, message: "แตะ F5 เมื่อพูดจบ", showsLevel: true))
        stage.present(writing)
        #expect(placements == 2)
        stage.present(nil)
        stage.present(listening)
        #expect(placements == 3)
    }
    @Test func leavingNothingDoesNothing() {
        let stage = makeStage()
        stage.present(nil)
        #expect(stage.exit == nil && !stage.isOnScreen)
    }
    @Test func barGrowsWithTextAndFitsItsWindow() throws {
        func size(_ presentation: Presentation) throws -> CGSize {
            let image = try #require(ImageRenderer(content: StatusBar(presentation: presentation)).cgImage)
            return CGSize(width: image.width, height: image.height)
        }
        func live(_ text: String, hint: String? = nil) -> Presentation {
            Presentation(pose: .listening, message: "", showsLevel: true, live: LiveText(settled: text), hint: hint)
        }
        let short = try size(live("ช่วยแก้")), line = try size(live("ช่วยแก้ bug หน้า login"))
        let long = try size(live(String(repeating: "ช่วยแก้ bug หน้า login แล้วเปิด pull request ", count: 60), hint: "แตะ ⌃⌥⇧⌘Space เมื่อพูดจบ"))
        #expect(short.width < line.width && short.height == line.height)
        #expect(long.height > line.height)
        #expect(long.width <= CharacterView.size.width - 2 * CharacterView.margin)
        #expect(long.height <= CharacterView.size.height - 2 * CharacterView.margin)
    }
    @Test func wholeNoticeIsShown() {
        for message in ["แตะ ⌃⌥⇧⌘Space เมื่อพูดจบ", "ซาบูเตรียมตัวไม่สำเร็จ เปิดเมนู Zabu เพื่อลองใหม่"] {
            #expect(BarText.size(of: message, width: BarText.maxWidth).height <= 2 * BarText.size(of: "ก", width: 100).height)
        }
    }
}
