import Foundation
import Testing
import ZabuSpeech
@testable import Zabu

@Suite @MainActor struct ModelDownloadsTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "zabu-\(UUID().uuidString)")

    private func make(_ folder: String, manifest: ModelManifest = .typhoon) -> ModelDownloads {
        ModelDownloads(store: ModelStore(root: root, folder: folder, keepsCompiledCopy: false, manifest: manifest))
    }
    /// The right sizes are enough to count as downloaded.
    private func fill(_ folder: String) throws {
        for file in ModelManifest.typhoon.files {
            let url = root.appending(path: folder).appending(path: file.path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: url.path, contents: nil)
            // Sparse, so it takes no space.
            let handle = try FileHandle(forWritingTo: url)
            try handle.truncate(atOffset: UInt64(file.size))
            try handle.close()
        }
    }

    @Test func deletingOneModelLeavesTheOther() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try fill("a")
        try fill("b")
        let a = make("a"), b = make("b")
        await a.refresh()
        await b.refresh()
        #expect(a.status == .ready && b.status == .ready)
        var steps: [String] = []
        a.willDelete = { steps.append("released") }
        await a.delete()
        await b.refresh()
        #expect(a.status == .missing && b.status == .ready && steps == ["released"])
        #expect(a.sizeOnDisk == 0)
    }

    @Test func aFailedDownloadSaysWhy() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        // A file where the models belong makes it fail before it reaches the network.
        try Data().write(to: root)
        let model = make("a")
        model.start()
        #expect(model.state == .running(0))
        while case .running = model.state { try await Task.sleep(for: .milliseconds(5)) }
        guard case .failed = model.state else { Issue.record("\(model.state)"); return }
        #expect(model.status == .missing)
    }
}
