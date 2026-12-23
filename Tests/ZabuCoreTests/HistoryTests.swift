import Foundation
import Testing
@testable import ZabuCore

@Suite struct HistoryTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "zabu-\(UUID().uuidString)")
    private var url: URL { folder.appending(path: "history.json") }
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var store: HistoryStore { HistoryStore(url: url, now: { [now] in now }) }

    private func entry(_ text: String, daysAgo: Double = 0, rewrite: String? = nil) -> HistoryEntry {
        HistoryEntry(date: now - daysAgo * 86_400, transcript: text, rewrite: rewrite, mode: rewrite == nil ? nil : .prompt)
    }
    private func permissions(_ url: URL) throws -> Int {
        try #require(FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int)
    }
    private func cleanUp() { try? FileManager.default.removeItem(at: folder) }

    @Test func savesNewestFirst() throws {
        defer { cleanUp() }
        #expect(store.load(days: 30).isEmpty)
        let entries = [entry("เก่า", daysAgo: 2), entry("ใหม่", rewrite: "ใหม่กว่า"), entry("กลาง", daysAgo: 1)]
        try store.save(entries)
        #expect(store.load(days: 30) == [entries[1], entries[2], entries[0]])
    }

    @Test func dropsEntriesOlderThanTheLimitFromDiskToo() throws {
        defer { cleanUp() }
        try store.save([entry("ลืมได้แล้ว", daysAgo: 31), entry("ยังอยู่", daysAgo: 29)])
        #expect(store.load(days: 30).map(\.transcript) == ["ยังอยู่"])
        let left = try String(contentsOf: url, encoding: .utf8)
        #expect(left.contains("ยังอยู่") && !left.contains("ลืมได้แล้ว"))
    }

    @Test func fileIsPrivateAndNotBackedUp() throws {
        defer { cleanUp() }
        for _ in 0..<2 {
            try store.save([entry("ก")])
            #expect(try permissions(url) == 0o600)
            var fresh = URL(filePath: url.path)
            fresh.removeAllCachedResourceValues()
            #expect(try fresh.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["history.json"])
    }

    @Test func aDamagedFileIsSetAside() throws {
        defer { cleanUp() }
        try store.save([entry("ก")])
        try Data("not json".utf8).write(to: url)
        #expect(store.load(days: 30).isEmpty)
        let backup = folder.appending(path: "history.corrupt.json")
        #expect(try Data(contentsOf: backup) == Data("not json".utf8))
        #expect(try permissions(backup) == 0o600)
        try store.save([entry("ข")])
        try store.deleteAll()
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
        try store.deleteAll()
    }

    @Test func savingInAReadOnlyFolderThrows() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
            cleanUp()
        }
        #expect(throws: (any Error).self) { try store.save([entry("ก")]) }
    }

    @Test func searchIgnoresCaseAndLooksInBothTexts() {
        let entries = [entry("แก้ Login"), entry("เอ่อ", rewrite: "เพิ่ม logout"), entry("อื่น")]
        #expect(entries.matching("LOG").count == 2)
        #expect(entries.matching(" login ").map(\.transcript) == ["แก้ Login"])
        #expect(entries.matching("  ").count == 3)
    }
}
