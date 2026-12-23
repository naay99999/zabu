import Foundation
import Testing
@testable import ZabuCore

@Suite struct NpyArrayTests {
    private func write(_ header: String, _ values: [Float]) throws -> URL {
        let padded = header.padding(toLength: 118 - 1, withPad: " ", startingAt: 0) + "\n"
        var data = Data([0x93]) + Data("NUMPY".utf8) + Data([1, 0, 118, 0]) + Data(padded.utf8)
        values.withUnsafeBytes { data.append(contentsOf: $0) }
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).npy")
        try data.write(to: url)
        return url
    }

    @Test func readsRows() throws {
        let url = try write("{'descr': '<f4', 'fortran_order': False, 'shape': (2, 3), }", [1, 2, 3, 4, 5, 6])
        defer { try? FileManager.default.removeItem(at: url) }
        let array = try NpyArray(url: url)
        #expect(array.shape == [2, 3])
        #expect(array.row(1) == [4, 5, 6])
    }

    @Test func rejectsOtherTypesAndShortFiles() throws {
        let double = try write("{'descr': '<f8', 'fortran_order': False, 'shape': (1, 1), }", [1, 2])
        let short = try write("{'descr': '<f4', 'fortran_order': False, 'shape': (2, 3), }", [1, 2])
        defer { [double, short].forEach { try? FileManager.default.removeItem(at: $0) } }
        #expect(throws: (any Error).self) { try NpyArray(url: double) }
        #expect(throws: (any Error).self) { try NpyArray(url: short) }
    }
}
