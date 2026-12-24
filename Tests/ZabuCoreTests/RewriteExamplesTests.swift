import Foundation
import Testing
@testable import ZabuCore

@Suite struct RewriteExamplesTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "zabu-\(UUID().uuidString)")
    private var url: URL { folder.appending(path: "examples.json") }
    private var store: ExampleStore { ExampleStore(url: url) }
    private func cleanUp() { try? FileManager.default.removeItem(at: folder) }
    private func example(_ spoken: String, _ mode: RewriteMode = .prompt, _ ending: PoliteEnding = .none) -> RewriteExample {
        RewriteExample(mode: mode, ending: ending, spoken: spoken, written: spoken + "!")
    }

    @Test func aFourthExampleReplacesTheOldestOfItsMode() {
        var all = [example("อื่น", .formal)]
        for spoken in ["1", "2", "3", "4"] { all.remember(example(spoken)) }
        #expect(all.fitting(.prompt, ending: .none).map(\.spoken) == ["2", "3", "4"])
        #expect(all.fitting(.formal, ending: .none).map(\.spoken) == ["อื่น"])
        #expect(all.count == 4)
    }

    @Test func correctingTheSameTextAgainReplacesTheExample() {
        var all: [RewriteExample] = []
        for spoken in ["1", "2", "1"] { all.remember(example(spoken)) }
        #expect(all.map(\.spoken) == ["2", "1"])
        all.remember(example("1", .formal))
        #expect(all.count == 3)
    }

    @Test func longExamplesLeaveOutTheOldest() {
        let long = String(repeating: "ก", count: 480)
        var all: [RewriteExample] = []
        for number in 1...3 { all.remember(example(long + "\(number)")) }
        // All three would take the model about 20 seconds to read.
        #expect(all.count == 3 && all.fitting(.prompt, ending: .none).map(\.spoken) == [long + "3"])
        all.remember(example("สั้น"))
        #expect(all.fitting(.prompt, ending: .none).map(\.spoken) == [long + "3", "สั้น"])
    }

    @Test func onlyThePoliteModeCaresAboutTheEnding() {
        var all: [RewriteExample] = []
        all.remember(example("ชาย", .polite, .khrap))
        all.remember(example("หญิง", .polite, .kha))
        all.remember(example("งาน", .prompt, .kha))
        #expect(all.fitting(.polite, ending: .khrap).map(\.spoken) == ["ชาย"])
        #expect(all.fitting(.polite, ending: .none).isEmpty)
        #expect(all.fitting(.prompt, ending: .khrap).map(\.spoken) == ["งาน"])
        // Three per ending, so switching back finds them again.
        for spoken in ["1", "2", "3"] { all.remember(example(spoken, .polite, .khrap)) }
        #expect(all.fitting(.polite, ending: .kha).map(\.spoken) == ["หญิง"])
    }

    @Test func fileIsPrivateAndGoesAwayWithTheLastExample() throws {
        defer { cleanUp() }
        #expect(store.load().isEmpty && !store.hasSetAside)
        try store.save([example("ก")])
        #expect(store.load().map(\.spoken) == ["ก"])
        #expect(try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int == 0o600)
        #expect(try URL(filePath: url.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        try store.save([])
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @Test func aDamagedFileIsSetAsideUntilEverythingIsDeleted() throws {
        defer { cleanUp() }
        try store.save([example("ก")])
        try Data("not json".utf8).write(to: url)
        #expect(store.load().isEmpty && store.hasSetAside)
        #expect(try Data(contentsOf: folder.appending(path: "examples.corrupt.json")) == Data("not json".utf8))
        try store.save([example("ข")])
        #expect(store.hasSetAside)
        // Deleting the last example is not deleting what was set aside.
        try store.save([])
        #expect(store.hasSetAside && !FileManager.default.fileExists(atPath: url.path))
        try store.deleteAll()
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @Test func aFileWithNothingReadableIsSetAside() throws {
        defer { cleanUp() }
        try store.save([example("ก", .formal), example("ข", .formal)])
        let newer = Data(try String(contentsOf: url, encoding: .utf8).replacing("formal", with: "future").utf8)
        try newer.write(to: url)
        #expect(store.load().isEmpty && store.hasSetAside)
        try store.save([example("ค")])
        #expect(try Data(contentsOf: folder.appending(path: "examples.corrupt.json")) == newer)
    }

    @Test func anUnknownModeCostsOnlyItsOwnExample() throws {
        defer { cleanUp() }
        try store.save([example("ก", .formal), example("ข")])
        try Data(String(contentsOf: url, encoding: .utf8).replacing("formal", with: "future").utf8).write(to: url)
        #expect(store.load().map(\.spoken) == ["ข"] && !store.hasSetAside)
    }
}
