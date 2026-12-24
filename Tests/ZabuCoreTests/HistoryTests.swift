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
        #expect(store.load(days: 30).entries.isEmpty)
        let entries = [entry("เก่า", daysAgo: 2), entry("ใหม่", rewrite: "ใหม่กว่า"), entry("กลาง", daysAgo: 1)]
        try store.save(entries)
        #expect(store.load(days: 30).entries == [entries[1], entries[2], entries[0]])
    }

    @Test func dropsEntriesOlderThanTheLimitFromDiskToo() throws {
        defer { cleanUp() }
        try store.save([entry("ลืมได้แล้ว", daysAgo: 31), entry("ยังอยู่", daysAgo: 29)])
        #expect(store.load(days: 30).entries.map(\.transcript) == ["ยังอยู่"])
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
        #expect(store.load(days: 30).entries.isEmpty)
        let backup = folder.appending(path: "history.corrupt.json")
        #expect(try Data(contentsOf: backup) == Data("not json".utf8))
        #expect(try permissions(backup) == 0o600)
        try store.save([entry("ข")])
        // Deleting the last entry is not deleting what was set aside.
        try store.save([])
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["history.corrupt.json"])
        try store.save([], forgetsSetAside: true)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
        try store.save([])
    }

    @Test func sayingThatAFileWasSetAsideLastsUntilItIsDeleted() throws {
        defer { cleanUp() }
        #expect(!store.load(days: 30).isSetAside)
        try store.save([entry("ก")])
        #expect(!store.load(days: 30).isSetAside)
        try Data("not json".utf8).write(to: url)
        #expect(store.load(days: 30).isSetAside)
        try store.save([entry("ข")])
        #expect(store.load(days: 30).isSetAside)
        try store.save([], forgetsSetAside: true)
        #expect(!store.load(days: 30).isSetAside)
    }

    @Test func aFileThatCannotBeReadIsNotOverwritten() throws {
        defer { cleanUp() }
        try store.save([entry("สำคัญ")])
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
        #expect(store.load(days: 30).isSetAside)
        try store.save([entry("ใหม่")])
        let backup = folder.appending(path: "history.corrupt.json")
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup.path)
        #expect(try String(contentsOf: backup, encoding: .utf8).contains("สำคัญ"))
    }

    @Test func theFileSetAsideIsForgottenToo() throws {
        defer { cleanUp() }
        try store.save([entry("ก")])
        let backup = folder.appending(path: "history.corrupt.json")
        try Data("x".utf8).write(to: backup)
        try FileManager.default.setAttributes([.modificationDate: now - 29 * 86_400], ofItemAtPath: backup.path)
        #expect(store.load(days: 30).isSetAside)
        try FileManager.default.setAttributes([.modificationDate: now - 31 * 86_400], ofItemAtPath: backup.path)
        #expect(!store.load(days: 30).isSetAside)
        #expect(!FileManager.default.fileExists(atPath: backup.path))
    }

    @Test func aLateSaveDoesNotBringBackAnOlderVersion() throws {
        defer { cleanUp() }
        try store.save([entry("ก")], version: 1)
        let store = store
        try store.save([entry("ใหม่")], version: 3)
        try store.save([entry("ลบแล้ว"), entry("ใหม่")], version: 2)
        #expect(store.load(days: 30).entries.map(\.transcript) == ["ใหม่"])
        try store.save([], version: 5)
        try store.save([entry("ใหม่")], version: 4)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func leftoversOfAnInterruptedSaveAreRemoved() throws {
        defer { cleanUp() }
        try store.save([entry("ก")])
        let draft = folder.appending(path: "history.\(UUID().uuidString).tmp")
        try Data("ลับ".utf8).write(to: draft)
        _ = store.load(days: 30)
        #expect(!FileManager.default.fileExists(atPath: draft.path))
        try Data("ลับ".utf8).write(to: draft)
        try store.save([])
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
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

    @Test func aModeFromANewerVersionCostsNothingButTheMode() throws {
        let entries = [HistoryEntry(transcript: "ก", rewrite: "ข", mode: .formal), HistoryEntry(transcript: "ค")]
        let json = String(decoding: try JSONEncoder().encode(entries), as: UTF8.self).replacing("formal", with: "future")
        let decoded = try JSONDecoder().decode([HistoryEntry].self, from: Data(json.utf8))
        #expect(decoded.map(\.text) == ["ข", "ค"])
        #expect(decoded[0].mode == nil)
    }

    @Test func whatCanBeCorrected() {
        #expect(HistoryEntry(transcript: "ก").corrections == [.words])
        #expect(HistoryEntry(transcript: "ก", rewrite: "ข", mode: .polite).corrections == [.words, .result])
        // Examples make translations worse.
        #expect(HistoryEntry(transcript: "ก", rewrite: "b", mode: .translate).corrections == [.words])
        #expect(HistoryEntry(transcript: "ก", rewrite: "ข").corrections == [.words])
    }

    @Test func remembersTheEndingAndReadsOlderEntries() throws {
        let entry = HistoryEntry(transcript: "ก", rewrite: "ข", mode: .polite, ending: .kha)
        #expect(try JSONDecoder().decode(HistoryEntry.self, from: JSONEncoder().encode(entry)).ending == .kha)
        let older = try JSONEncoder().encode(HistoryEntry(transcript: "ก"))
        #expect(!String(decoding: older, as: UTF8.self).contains("ending"))
        #expect(try JSONDecoder().decode(HistoryEntry.self, from: older).ending == nil)
    }
}
