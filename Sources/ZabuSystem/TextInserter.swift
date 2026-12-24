import AppKit
import Carbon.HIToolbox
import ZabuCore

/// Puts text at the cursor of the frontmost app by pasting, then gives the clipboard back.
@MainActor public final class TextInserter {
    struct Environment {
        var isTrusted: @MainActor () -> Bool
        /// Nil when the app does not tell.
        var isSecureField: @MainActor () -> Bool?
        var secureInput: @MainActor () -> Bool
        var frontmostPID: @MainActor () -> pid_t?
    }

    /// Clipboard managers skip items marked with this type.
    private static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    private let pasteboard: NSPasteboard
    private let sendPaste: @MainActor () -> Void
    private let restoreDelay: Duration
    private let environment: Environment
    private var pendingRestore: Task<Void, Never>?

    public convenience init(
        pasteboard: NSPasteboard = .general,
        sendPaste: @escaping @MainActor () -> Void = TextInserter.postCommandV,
        restoreDelay: Duration = .milliseconds(500)
    ) {
        self.init(pasteboard: pasteboard, sendPaste: sendPaste, restoreDelay: restoreDelay, environment: Environment(
            isTrusted: { Permissions.accessibility },
            isSecureField: Self.focusIsSecureField,
            secureInput: { IsSecureEventInputEnabled() },
            frontmostPID: { NSWorkspace.shared.frontmostApplication?.processIdentifier }))
    }

    init(pasteboard: NSPasteboard, sendPaste: @escaping @MainActor () -> Void, restoreDelay: Duration, environment: Environment) {
        self.pasteboard = pasteboard
        self.sendPaste = sendPaste
        self.restoreDelay = restoreDelay
        self.environment = environment
    }

    /// Whether what is said now may be a password, and must not be kept.
    public func focusIsSecure() -> Bool { environment.isSecureField() ?? environment.secureInput() }

    /// Returns once the clipboard has been restored, or right away when the text was left on it.
    public func insert(_ text: String, targetPID: pid_t?) async -> PasteDecision {
        // Finish an earlier paste first, or its text would be saved as the user's clipboard.
        while let pendingRestore { await pendingRestore.value }

        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .paste }
        let decision = PasteDecision.decide(
            trusted: environment.isTrusted(), secureField: environment.isSecureField() == true,
            targetPID: targetPID, frontmostPID: environment.frontmostPID())
        guard decision == .paste else {
            clearPasteboard()
            pasteboard.setString(text, forType: .string)
            return decision
        }

        let saved = copyItems()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        item.setData(Data(), forType: Self.transient)
        clearPasteboard()
        pasteboard.writeObjects([item])
        let ours = pasteboard.changeCount
        sendPaste()

        let restore = Task {
            try? await Task.sleep(for: restoreDelay)
            if pasteboard.changeCount == ours {
                clearPasteboard()
                pasteboard.writeObjects(saved)
            }
            pendingRestore = nil
        }
        pendingRestore = restore
        await restore.value
        return .paste
    }

    /// Keeps dictated text off the user's other devices. The restored clipboard stays here too: whether its owner had
    /// asked for that, as password managers do, cannot be read back.
    private func clearPasteboard() {
        pasteboard.prepareForNewContents(with: .currentHostOnly)
    }

    /// Pasteboard items die with the next change, so their contents are copied.
    private func copyItems() -> [NSPasteboardItem] {
        (pasteboard.pasteboardItems ?? []).map { original in
            let copy = NSPasteboardItem()
            for type in original.types {
                if let data = original.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        }
    }

    public static func postCommandV() {
        let source = CGEventSource(stateID: .privateState)
        for isDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: isDown)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
    }

    /// Asks about the focused field itself. `IsSecureEventInputEnabled()` would also be true for every terminal window
    /// with Secure Keyboard Entry on.
    private static func focusIsSecureField() -> Bool? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.1)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID()
        else { return nil }
        let element = focused as! AXUIElement
        var subrole: CFTypeRef?
        switch AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole) {
        // Most fields have no subrole.
        case .success, .noValue, .attributeUnsupported: break
        default: return nil
        }
        return subrole as? String == kAXSecureTextFieldSubrole
    }
}
