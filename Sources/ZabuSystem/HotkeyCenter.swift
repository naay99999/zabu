import AppKit
import Carbon.HIToolbox
import ZabuCore

public enum HotkeyError: Error {
    case unavailable(OSStatus)
    case accessibilityRequired
}

/// Reports press and release of the dictation key anywhere in the system.
@MainActor public final class HotkeyCenter {
    /// Both pass when the key moved, on the clock of `ProcessInfo.systemUptime`.
    public var onPress: ((TimeInterval) -> Void)?
    public var onRelease: ((TimeInterval) -> Void)?
    public var onEscape: (() -> Void)?
    /// Fn was held but used for a shortcut such as fn+arrow.
    public var onFnChord: (() -> Void)?

    private enum ID: UInt32 { case dictation = 1, escape = 2 }
    private static let signature: OSType = 0x5A41_4255 // "ZABU"

    private var current: Hotkey?
    private var dictationRef: EventHotKeyRef?
    private var escapeRef: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var fnMonitors: [Any] = []
    private var fnIsDown = false

    public init() {
        var events = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            let number = id.id, pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            let time = GetEventTime(event)
            let center = Unmanaged<HotkeyCenter>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { center.handle(number, pressed: pressed, at: time) }
            return noErr
        }, events.count, &events, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    /// Switches to a new key. If that fails, the previous key keeps working.
    public func register(_ hotkey: Hotkey) throws {
        guard hotkey != current else { return }
        var newRef: EventHotKeyRef?
        switch hotkey {
        case .micKey: newRef = try carbonHotkey(UInt32(kVK_F18), 0, .dictation)
        case .combo(let keyCode, let modifiers): newRef = try carbonHotkey(keyCode, modifiers, .dictation)
        case .fn: guard AXIsProcessTrusted() else { throw HotkeyError.accessibilityRequired }
        }
        if let dictationRef { UnregisterEventHotKey(dictationRef) }
        dictationRef = newRef
        stopWatchingFn()
        if hotkey == .fn { startWatchingFn() }
        current = hotkey
    }

    /// Esc is taken from other apps only while there is something to cancel.
    public func setEscapeEnabled(_ enabled: Bool) {
        if enabled, escapeRef == nil {
            escapeRef = try? carbonHotkey(UInt32(kVK_Escape), 0, .escape)
        } else if !enabled, let ref = escapeRef {
            UnregisterEventHotKey(ref)
            escapeRef = nil
        }
    }

    private func carbonHotkey(_ keyCode: UInt32, _ modifiers: UInt32, _ id: ID) throws -> EventHotKeyRef? {
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(keyCode, modifiers, EventHotKeyID(signature: Self.signature, id: id.rawValue),
                                         GetEventDispatcherTarget(), 0, &ref)
        guard status == noErr else { throw HotkeyError.unavailable(status) }
        return ref
    }

    private func handle(_ id: UInt32, pressed: Bool, at time: TimeInterval) {
        switch ID(rawValue: id) {
        case .dictation: pressed ? onPress?(time) : onRelease?(time)
        case .escape: if pressed { onEscape?() }
        case nil: break
        }
    }

    private func startWatchingFn() {
        let mask: NSEvent.EventTypeMask = [.flagsChanged, .keyDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handleFn(event) }
        }) { fnMonitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handleFn(event) }
            return event
        }) { fnMonitors.append(local) }
    }

    private func stopWatchingFn() {
        fnMonitors.forEach(NSEvent.removeMonitor)
        fnMonitors = []
        fnIsDown = false
    }

    private func handleFn(_ event: NSEvent) {
        if event.type == .keyDown {
            if fnIsDown {
                fnIsDown = false
                onFnChord?()
            }
            return
        }
        guard event.keyCode == UInt16(kVK_Function) else { return }
        let isDown = event.modifierFlags.contains(.function)
        guard isDown != fnIsDown else { return }
        fnIsDown = isDown
        isDown ? onPress?(event.timestamp) : onRelease?(event.timestamp)
    }

    isolated deinit {
        stopWatchingFn()
        setEscapeEnabled(false)
        if let dictationRef { UnregisterEventHotKey(dictationRef) }
        if let handler { RemoveEventHandler(handler) }
    }
}
