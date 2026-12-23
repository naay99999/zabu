import CoreGraphics
import Testing
import ZabuCore
@testable import ZabuSystem

@Suite struct PanelPlacementTests {
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    private let size = CGSize(width: 720, height: 128)

    private func frame(_ visible: CGRect, in screen: CGRect? = nil, size: CGSize? = nil) -> CGRect {
        PanelPlacement.frame(size: size ?? self.size, screen: screen ?? self.screen, visible: visible)
    }

    @Test func standsOnTheDock() {
        #expect(frame(CGRect(x: 0, y: 85, width: 1512, height: 864)) == CGRect(x: 396, y: 85, width: 720, height: 128))
    }
    @Test func standsOnTheScreenEdgeWithoutABottomDock() {
        #expect(frame(screen).minY == 0)
        // A hidden Dock still reserves a few points.
        #expect(frame(CGRect(x: 0, y: 4, width: 1512, height: 940)).minY == 0)
        // A Dock on the side does not push it off centre.
        #expect(frame(CGRect(x: 90, y: 0, width: 1422, height: 949)).midX == 756)
    }
    @Test func staysOnASecondScreen() {
        let second = CGRect(x: -1920, y: -200, width: 1920, height: 1080)
        let result = frame(second, in: second)
        #expect(second.contains(result) && result.midX == -960 && result.minY == -200)
    }
    @Test func neverWiderThanTheScreen() {
        #expect(frame(screen, size: CGSize(width: 2000, height: 128)) == CGRect(x: 0, y: 0, width: 1512, height: 128))
    }
    @Test(arguments: [(0, 0), (10, 60), (30, 180), (300, 180), (-5, 0)] as [(Double, CGFloat)])
    func stretches(seconds: Double, points: CGFloat) {
        #expect(PanelPlacement.stretch(after: seconds) == points)
    }
    @Test func shortKeyNames() {
        #expect(Shortcut.shortName(of: .micKey) == "F5")
        #expect(Shortcut.shortName(of: .fn) == "Fn")
        #expect(Shortcut.shortName(of: .combo(keyCode: 49, carbonModifiers: 2048)) == "⌥Space")
    }
}
