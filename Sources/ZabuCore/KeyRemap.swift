/// One keyboard remapping, as HID usage page and usage packed into a number.
public struct KeyMapping: Sendable, Hashable {
    public var source: UInt64
    public var destination: UInt64

    public init(source: UInt64, destination: UInt64) {
        self.source = source
        self.destination = destination
    }

    /// The MacBook microphone key becomes F18, a key no MacBook has.
    public static let micToF18 = KeyMapping(source: 0xC_0000_00CF, destination: 0x7_0000_006D)
}

/// Edits the system-wide mapping table without disturbing entries that belong to someone else.
public enum KeyRemap {
    public enum Failure: Error, Equatable {
        case conflict(existing: KeyMapping)
    }

    public static func adding(_ mapping: KeyMapping, to table: [KeyMapping]) throws -> [KeyMapping] {
        guard let existing = table.first(where: { $0.source == mapping.source }) else { return table + [mapping] }
        guard existing == mapping else { throw Failure.conflict(existing: existing) }
        return table
    }

    public static func removing(_ mapping: KeyMapping, from table: [KeyMapping]) -> [KeyMapping] {
        table.filter { $0 != mapping }
    }
}
