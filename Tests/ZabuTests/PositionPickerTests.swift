import AppKit
import Testing
import ZabuCore
@testable import Zabu

@Suite @MainActor struct PositionPickerTests {
    private func window() -> NSWindow {
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 50, height: 50), styleMask: .titled, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        return window
    }
    private func drag(_ picker: PositionPicker) throws {
        let panel = try #require(picker.panel)
        panel.setFrameOrigin(NSPoint(x: panel.frame.minX + 80, y: panel.frame.minY - 120))
    }

    @Test func draggingCountsWithoutPressingTheButton() throws {
        let picker = PositionPicker(), settings = window()
        var chosen: [BarPosition] = []
        picker.show(at: BarPosition.presets[0], owner: settings) { chosen.append($0) }
        try drag(picker)
        settings.close()
        let position = try #require(chosen.first)
        #expect(position.x > 0 && position.x < 1 && position.y > 0 && position.y < 1, "\(position)")
        #expect(chosen.count == 1 && picker.panel == nil)
        picker.close()
        #expect(chosen.count == 1)
    }

    @Test func aBarThatWasNotMovedChangesNothing() {
        let picker = PositionPicker(), settings = window()
        var chosen: [BarPosition] = []
        picker.show(at: BarPosition.presets[0], owner: settings) { chosen.append($0) }
        settings.close()
        #expect(chosen.isEmpty && picker.panel == nil)
    }

    @Test func cancellingChangesNothing() throws {
        let picker = PositionPicker()
        var chosen: [BarPosition] = []
        picker.show(at: BarPosition.presets[0]) { chosen.append($0) }
        try drag(picker)
        picker.discard()
        #expect(chosen.isEmpty && picker.panel == nil)
    }
}
