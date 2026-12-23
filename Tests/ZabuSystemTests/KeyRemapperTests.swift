import Foundation
import Testing
import ZabuCore
@testable import ZabuSystem

/// Only the parsing is tested; tests must never write the real mapping.
@Suite @MainActor struct KeyRemapperTests {
    @Test func readsMissingAndPresentTables() throws {
        #expect(try KeyRemapper.table(from: nil) == [])
        #expect(try KeyRemapper.table(from: [] as NSArray) == [])
        let entry: NSDictionary = ["HIDKeyboardModifierMappingSrc": 0xC000000CF, "HIDKeyboardModifierMappingDst": 0x70000006D]
        #expect(try KeyRemapper.table(from: [entry] as NSArray) == [.micToF18])
    }
    @Test func refusesTablesItCannotRead() {
        #expect(throws: (any Error).self) { try KeyRemapper.table(from: "?" as NSString) }
        #expect(throws: (any Error).self) { try KeyRemapper.table(from: [["other": 1]] as NSArray) }
    }
}
