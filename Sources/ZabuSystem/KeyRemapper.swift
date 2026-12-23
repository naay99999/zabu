import AppKit
import IOKit.hid
import IOKit.hidsystem
import ZabuCore

/// Turns the mic key into F18 while Zabu runs. The system forgets mappings on restart, and new keyboards start without
/// them, so the mapping is applied again after wake and when a keyboard appears.
@MainActor public final class KeyRemapper {
    public enum Failure: Error { case systemRefused, unreadableTable }

    private static let property = "UserKeyMapping" as CFString
    private static let sourceKey = "HIDKeyboardModifierMappingSrc"
    private static let destinationKey = "HIDKeyboardModifierMappingDst"

    private let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
    private var isActive = false
    private var wakeObserver: (any NSObjectProtocol)?
    private var keyboards: IOHIDManager?

    public init() {}

    public func apply() throws {
        let current = try readTable()
        let updated = try KeyRemap.adding(.micToF18, to: current)
        // Written even when unchanged: a newly attached keyboard may not have the mapping yet.
        try write(updated)
        isActive = true
        startWatching()
    }

    public func restore() {
        isActive = false
        guard let current = try? readTable() else { return }
        let updated = KeyRemap.removing(.micToF18, from: current)
        if updated != current { try? write(updated) }
    }

    private func reapply() {
        if isActive { try? apply() }
    }

    private func readTable() throws -> [KeyMapping] {
        try Self.table(from: IOHIDEventSystemClientCopyProperty(client, Self.property))
    }

    /// Fails on anything unexpected, because writing back a partly read table would erase other apps' entries.
    static func table(from value: CFTypeRef?) throws -> [KeyMapping] {
        guard let value else { return [] }
        guard let entries = value as? [[String: NSNumber]] else { throw Failure.unreadableTable }
        return try entries.map { entry in
            guard let source = entry[sourceKey], let destination = entry[destinationKey] else { throw Failure.unreadableTable }
            return KeyMapping(source: source.uint64Value, destination: destination.uint64Value)
        }
    }

    private func write(_ table: [KeyMapping]) throws {
        let value = table.map {
            [Self.sourceKey: NSNumber(value: $0.source), Self.destinationKey: NSNumber(value: $0.destination)]
        }
        guard IOHIDEventSystemClientSetProperty(client, Self.property, value as CFArray) else { throw Failure.systemRefused }
    }

    private func startWatching() {
        guard wakeObserver == nil else { return }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reapply() }
        }

        // Only watches for devices appearing; the manager is never opened, so it cannot read keystrokes.
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(manager, [
            kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_Keyboard,
        ] as CFDictionary)
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, _, _, _ in
            guard let context else { return }
            let remapper = Unmanaged<KeyRemapper>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { remapper.reapply() }
        }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        keyboards = manager
    }

    isolated deinit {
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        if let keyboards {
            IOHIDManagerRegisterDeviceMatchingCallback(keyboards, nil, nil)
            IOHIDManagerUnscheduleFromRunLoop(keyboards, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        }
    }
}
