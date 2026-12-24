import SwiftUI
import ZabuCore
import ZabuSystem

/// A sample bar the user drags to where the real one should appear.
@MainActor final class PositionPicker {
    private(set) var panel: NSPanel?
    private var ownerCloses: (any NSObjectProtocol)?
    private var start: NSPoint?
    private var done: ((BarPosition) -> Void)?

    /// Closes together with `owner`. Wherever it was dragged to counts, unless the user cancels.
    func show(at position: BarPosition, owner: NSWindow? = nil, done: @escaping (BarPosition) -> Void) {
        close()
        let view = NSHostingView(rootView: SampleBar { [weak self] in self?.close() } cancel: { [weak self] in self?.discard() })
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: view.fittingSize), styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        panel.contentView = view
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.hasShadow = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        if let screen = NSScreen.main {
            panel.setFrame(PanelPlacement.frame(size: panel.frame.size, at: position, in: screen.visibleFrame), display: false)
        }
        panel.orderFrontRegardless()
        self.panel = panel
        self.done = done
        start = panel.frame.origin
        if let owner {
            ownerCloses = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: owner, queue: .main
            ) { [weak self] _ in MainActor.assumeIsolated { self?.close() } }
        }
    }

    func discard() {
        done = nil
        close()
    }

    func close() {
        let done = done
        self.done = nil
        if let done, let panel, panel.frame.origin != start, let screen = panel.screen ?? NSScreen.main {
            done(PanelPlacement.position(of: panel.frame, in: screen.visibleFrame))
        }
        if let ownerCloses { NotificationCenter.default.removeObserver(ownerCloses) }
        ownerCloses = nil
        panel?.close()
        panel = nil
    }
}

struct SampleBar: View {
    let done: () -> Void
    let cancel: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            ZabuHead(.greeting).frame(height: 38)
            Text(L("ลากซาบูไปวางที่ที่ชอบ", "Drag Zabu to where you like")).font(.system(size: 14, weight: .medium))
            Button(L("ยกเลิก", "Cancel"), action: cancel)
            Button(L("วางตรงนี้", "Place here"), action: done).buttonStyle(.borderedProminent)
        }
        .padding(EdgeInsets(top: 7, leading: 10, bottom: 7, trailing: 14))
        .frame(minHeight: 52)
        .zabuGlass()
        .contentShape(.rect)
        .gesture(WindowDragGesture())
        // Its window never becomes key, so without this the first click, which is every click, is ignored.
        .allowsWindowActivationEvents(true)
        .fixedSize()
        .padding(CharacterView.margin)
    }
}

/// A small screen with the six spots to choose from.
struct PositionGrid: View {
    let position: BarPosition
    let choose: (BarPosition) -> Void

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8).fill(.quaternary)
            ForEach(BarPosition.presets, id: \.self) { preset in
                PositionLayout(position: preset) {
                    Button { choose(preset) } label: { mark(isChosen: preset == position).padding(6).contentShape(.rect) }
                        .buttonStyle(.plain)
                        .help(preset.name)
                        .accessibilityLabel(preset.name)
                        .accessibilityAddTraits(preset == position ? .isSelected : [])
                }
            }
            if !BarPosition.presets.contains(position) {
                PositionLayout(position: position) { mark(isChosen: true).padding(6) }.allowsHitTesting(false)
            }
        }
        .frame(width: 176, height: 104)
    }

    private func mark(isChosen: Bool) -> some View {
        Capsule().fill(isChosen ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.tertiary)).frame(width: 38, height: 11)
    }
}
