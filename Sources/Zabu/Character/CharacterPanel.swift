import SwiftUI
import ZabuCore
import ZabuSystem

/// The window the character lives in. It never takes focus or clicks from the app in use.
@MainActor final class CharacterPanel {
    let stage: CharacterStage
    /// Used from the next dictation on.
    var position = BarPosition.bottom
    private(set) lazy var panel = makePanel()

    init(stage: CharacterStage) {
        self.stage = stage
        stage.onPlace = { [weak self] in self?.place() }
        stage.onScreenChange = { [weak self] in self?.setVisible($0) }
    }

    /// Builds the window ahead of time, so the first dictation does not wait for it.
    func prepare() { _ = panel }

    /// Keeps the stage in step with whatever `presentation` reads.
    func follow(_ presentation: @escaping @MainActor () -> Presentation?) {
        let next = withObservationTracking(presentation) { [weak self] in
            Task { @MainActor in self?.follow(presentation) }
        }
        if next != stage.presentation || !stage.isUp { stage.present(next) }
    }

    /// Notices are also heard, because the user may be looking elsewhere.
    static func announce(_ message: String) {
        NSSound.beep()
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    private func setVisible(_ visible: Bool) {
        if visible { panel.orderFrontRegardless() } else { panel.orderOut(nil) }
    }

    /// Moves to the screen in use. Not called again during a dictation, so the character does not jump.
    private func place() {
        guard let screen = NSScreen.main else { return }
        panel.setFrame(
            PanelPlacement.frame(size: CharacterView.size, at: position, in: screen.visibleFrame), display: false)
        stage.position = position
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: CharacterView.size),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let view = NSHostingView(rootView: CharacterView(stage: stage))
        view.sizingOptions = []
        panel.contentView = view
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.hasShadow = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return panel
    }
}
