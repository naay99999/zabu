import SwiftUI

/// Shows a short message near the bottom of the screen without taking focus from the app in use.
@MainActor final class NoticePanel {
    private var panel: NSPanel?
    private var hide: Task<Void, Never>?

    func show(_ message: String) {
        hide?.cancel()
        panel?.close()
        NSSound.beep()

        let view = NSHostingView(rootView: Text(message)
            .font(.title3).padding(.horizontal, 20).padding(.vertical, 12)
            .background(.regularMaterial, in: .capsule).padding(8))
        let size = view.fittingSize
        let screen = NSScreen.main?.visibleFrame ?? .zero
        let panel = NSPanel(
            contentRect: NSRect(x: screen.midX - size.width / 2, y: screen.minY + 80, width: size.width, height: size.height),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = view
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.orderFrontRegardless()
        self.panel = panel

        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
        hide = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { panel.close() }
        }
    }
}
