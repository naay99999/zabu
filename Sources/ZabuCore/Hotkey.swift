public enum Hotkey: Codable, Sendable, Equatable {
    /// The microphone key (F5 on Apple silicon MacBooks).
    case micKey
    case fn
    case combo(keyCode: UInt32, carbonModifiers: UInt32)
}
