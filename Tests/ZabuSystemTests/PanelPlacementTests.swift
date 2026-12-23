import CoreGraphics
import Testing
import ZabuCore
@testable import ZabuSystem

@Suite struct PanelPlacementTests {
    /// A Dock of 85 points at the bottom and a menu bar of 33 at the top.
    private let visible = CGRect(x: 0, y: 85, width: 1512, height: 864)
    private let size = CGSize(width: 480, height: 140)

    @Test func presetsTouchTheEdges() {
        func frame(_ position: BarPosition) -> CGRect { PanelPlacement.frame(size: size, at: position, in: visible) }
        #expect(frame(.bottom) == CGRect(x: 516, y: 85, width: 480, height: 140))
        #expect(frame(BarPosition(x: 1, y: 0)) == CGRect(x: 1032, y: 809, width: 480, height: 140))
        #expect(BarPosition.presets.allSatisfy { visible.contains(frame($0)) })
    }
    @Test func staysOnASecondScreen() {
        let second = CGRect(x: -1920, y: -200, width: 1920, height: 1080)
        #expect(BarPosition.presets.allSatisfy { second.contains(PanelPlacement.frame(size: size, at: $0, in: second)) })
    }
    @Test func neverLargerThanTheScreen() {
        let frame = PanelPlacement.frame(size: CGSize(width: 3000, height: 140), at: .bottom, in: visible)
        #expect(frame.minX == 0 && frame.width == 1512)
    }
    @Test(arguments: [BarPosition(x: 0.2, y: 0.7), .bottom, BarPosition(x: 1, y: 0)])
    func draggingRoundTrips(position: BarPosition) {
        let frame = PanelPlacement.frame(size: size, at: position, in: visible)
        let found = PanelPlacement.position(of: frame, in: visible)
        #expect(abs(found.x - position.x) < 0.001 && abs(found.y - position.y) < 0.001)
    }
    @Test func draggingOutsideIsBroughtBack() {
        #expect(PanelPlacement.position(of: CGRect(x: -300, y: 2000, width: 480, height: 140), in: visible) == BarPosition(x: 0, y: 0))
        #expect(PanelPlacement.position(of: visible, in: visible) == BarPosition(x: 0.5, y: 0.5))
    }
    @Test func shortKeyNames() {
        #expect(Shortcut.shortName(of: .micKey) == "F5")
        #expect(Shortcut.shortName(of: .fn) == "Fn")
        #expect(Shortcut.shortName(of: .combo(keyCode: 49, carbonModifiers: 2048)) == "⌥Space")
    }
}
