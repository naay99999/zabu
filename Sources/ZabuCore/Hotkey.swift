/// What a key was pressed for.
public enum Purpose: Sendable, Hashable, CaseIterable {
    /// Paste what was said.
    case dictate
    /// Rewrite it first.
    case rewrite
}

public enum Hotkey: Codable, Sendable, Equatable {
    /// The microphone key (F5 on Apple silicon MacBooks).
    case micKey
    /// ⌥ with the microphone key. Works only while that key is Zabu's.
    case optionMicKey
    case fn
    case combo(keyCode: UInt32, carbonModifiers: UInt32)

    /// The AI key for people who have not chosen one.
    public static func aiDefault(besides talkKey: Hotkey) -> Hotkey {
        if talkKey == .micKey { return .optionMicKey }
        let space: UInt32 = 49, shift: UInt32 = 0x200, option: UInt32 = 0x800, control: UInt32 = 0x1000
        let usual = combo(keyCode: space, carbonModifiers: option | shift)
        return talkKey == usual ? combo(keyCode: space, carbonModifiers: control | option) : usual
    }
}
