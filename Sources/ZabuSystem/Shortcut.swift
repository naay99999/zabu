import AppKit
import Carbon.HIToolbox
import ZabuCore

/// Turns key events into hotkeys and hotkeys into readable names.
public enum Shortcut {
    private static let functionKeys: [Int: String] = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7",
        kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14",
        kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F19: "F19", kVK_F20: "F20",
    ]
    private static let namedKeys: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
    ]
    private static let modifierKeys: [(flag: NSEvent.ModifierFlags, carbon: Int, name: String)] = [
        (.control, controlKey, "⌃"), (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘"),
    ]

    /// Returns nil for keys that would get in the way of typing or of app shortcuts such as ⌘V and ⌃C, and for
    /// Esc, which cancels a dictation.
    public static func hotkey(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> Hotkey? {
        let hasModifier = modifiers.contains(.option)
            || modifiers.contains(.control) && !modifiers.isDisjoint(with: [.shift, .command])
        guard keyCode != UInt16(kVK_Escape), hasModifier || functionKeys[Int(keyCode)] != nil else { return nil }
        let carbon = modifierKeys.filter { modifiers.contains($0.flag) }.reduce(0) { $0 | $1.carbon }
        // The mic key arrives as F18 while it is Zabu's.
        if Int(keyCode) == kVK_F18, carbon == optionKey { return .optionMicKey }
        return .combo(keyCode: UInt32(keyCode), carbonModifiers: UInt32(carbon))
    }

    public static func name(of hotkey: Hotkey) -> String {
        switch hotkey {
        case .micKey: L("ปุ่มไมค์ (F5)", "Mic key (F5)")
        case .optionMicKey: "⌥F5"
        case .fn: "Fn / 🌐"
        case .combo(let keyCode, let modifiers):
            modifierKeys.filter { Int(modifiers) & $0.carbon != 0 }.map(\.name).joined() + keyName(Int(keyCode))
        }
    }

    /// For places with little room.
    public static func shortName(of hotkey: Hotkey) -> String {
        switch hotkey {
        case .micKey: "F5"
        case .fn: "Fn"
        case .optionMicKey, .combo: name(of: hotkey)
        }
    }

    /// The Latin letter on the key, whatever the current input source.
    private static func keyName(_ keyCode: Int) -> String {
        if let name = functionKeys[keyCode] ?? namedKeys[keyCode] { return name }
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return "#\(keyCode)" }
        let layout = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        var deadKeys: UInt32 = 0, length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        layout.withUnsafeBytes { bytes in
            _ = UCKeyTranslate(bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress, UInt16(keyCode),
                               UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                               OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, characters.count, &length, &characters)
        }
        let name = String(utf16CodeUnits: characters, count: length).uppercased()
        return name.isEmpty ? "#\(keyCode)" : name
    }
}
