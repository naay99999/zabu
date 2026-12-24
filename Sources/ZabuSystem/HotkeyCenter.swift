import AppKit
import Carbon.HIToolbox
import ZabuCore

public enum HotkeyError: Error {
    case unavailable(OSStatus)
    case accessibilityRequired
    /// A key that would never arrive.
    case unsupported
}

/// Reports press and release of the talk key and the AI key anywhere in the system.
@MainActor public final class HotkeyCenter {
    /// Both pass when the key moved, on the clock of `ProcessInfo.systemUptime`.
    public var onPress: ((Purpose, TimeInterval) -> Void)?
    public var onRelease: ((Purpose, TimeInterval) -> Void)?
    public var onEscape: (() -> Void)?
    /// Fn was held but used for a shortcut such as fn+arrow.
    public var onFnChord: (() -> Void)?

    private enum ID: UInt32 { case dictation = 1, escape = 2, rewriting = 3 }
    private static let signature: OSType = 0x5A41_4255 // "ZABU"

    private var current: [Purpose: Hotkey] = [:]
    private var refs: [Purpose: EventHotKeyRef] = [:]
    private var escapeRef: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var fnMonitors: [Any] = []
    private var fnPurpose: Purpose?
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

    /// Switches to a new key, or to none. If that fails, the previous key keeps working.
    public func register(_ hotkey: Hotkey?, for purpose: Purpose) throws {
        guard hotkey != current[purpose] else { return }
        let id: ID = purpose == .dictate ? .dictation : .rewriting
        var newRef: EventHotKeyRef?
        switch hotkey {
        case nil: break
        case .micKey: newRef = try carbonHotkey(UInt32(kVK_F18), 0, id)
        case .optionMicKey: newRef = try carbonHotkey(UInt32(kVK_F18), UInt32(optionKey), id)
        case .combo(let keyCode, let modifiers): newRef = try carbonHotkey(keyCode, modifiers, id)
        case .fn: guard AXIsProcessTrusted() else { throw HotkeyError.accessibilityRequired }
        }
        if let old = refs[purpose] { UnregisterEventHotKey(old) }
        refs[purpose] = newRef
        if fnPurpose == purpose { stopWatchingFn() }
        if hotkey == .fn { startWatchingFn(for: purpose) }
        current[purpose] = hotkey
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
        case .dictation: pressed ? onPress?(.dictate, time) : onRelease?(.dictate, time)
        case .rewriting: pressed ? onPress?(.rewrite, time) : onRelease?(.rewrite, time)
        case .escape: if pressed { onEscape?() }
        case nil: break
        }
    }

    private func startWatchingFn(for purpose: Purpose) {
        stopWatchingFn()
        fnPurpose = purpose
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
        fnPurpose = nil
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
        guard event.keyCode == UInt16(kVK_Function), let fnPurpose else { return }
        let isDown = event.modifierFlags.contains(.function)
        guard isDown != fnIsDown else { return }
        fnIsDown = isDown
        isDown ? onPress?(fnPurpose, event.timestamp) : onRelease?(fnPurpose, event.timestamp)
    }

    isolated deinit {
        stopWatchingFn()
        setEscapeEnabled(false)
        refs.values.forEach { UnregisterEventHotKey($0) }
        if let handler { RemoveEventHandler(handler) }
    }
}
