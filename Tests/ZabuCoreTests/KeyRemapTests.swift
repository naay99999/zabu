import Testing
@testable import ZabuCore

@Suite struct KeyRemapTests {
    private let caps = KeyMapping(source: 0x700000039, destination: 0x7000000E0)
    private let micToOther = KeyMapping(source: 0xC000000CF, destination: 0x700000068)

    @Test func addKeepsOthers() throws {
        #expect(try KeyRemap.adding(.micToF18, to: [caps]) == [caps, .micToF18])
    }
    @Test func addIsIdempotent() throws {
        #expect(try KeyRemap.adding(.micToF18, to: [.micToF18, caps]) == [.micToF18, caps])
    }
    @Test func addConflictThrows() {
        #expect(throws: KeyRemap.Failure.conflict(existing: micToOther)) {
            try KeyRemap.adding(.micToF18, to: [caps, micToOther])
        }
    }
    @Test func removeOnlyOurs() {
        #expect(KeyRemap.removing(.micToF18, from: [caps, .micToF18]) == [caps])
        #expect(KeyRemap.removing(.micToF18, from: [micToOther]) == [micToOther])
    }
}
