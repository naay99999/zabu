import Foundation
import Testing
import ZabuCore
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

    @Test func tooLittleSpaceSaysHowMuchToFree() {
        let message = Language.$current.withValue(.english) {
            ModelDownloads.describe(ModelStoreError.notEnoughDisk(needed: 5_000_000_000, available: 3_720_000_000))
        }
        // Rounded up, or it would still not be enough.
        #expect(message == "Not enough space. Free up at least 1.3 GB and try again.")
    }

    /// A speech model whose sources were removed after it had been compiled.
    private func shrunkSpeechStore() async throws -> ModelStore {
        let store = ModelStore(root: root, manifest: .visaiOffline)
        for file in ModelManifest.visaiOffline.files {
            let url = store.modelDirectory.appending(path: file.path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: url.path, contents: nil)
            let handle = try FileHandle(forWritingTo: url)
            try handle.truncate(atOffset: UInt64(file.size))
            try handle.close()
        }
        for name in ["encoder_w8", "decoder_cross_w8", "decoder_step_w8"] {
            let folder = store.compiledCache.appending(path: "\(name).mlmodelc")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data("not a model".utf8).write(to: folder.appending(path: "model.mil"))
        }
        return store
    }

    @Test func removesTheSourcesOnRequest() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let speech = ModelDownloads(store: try await shrunkSpeechStore())
        await speech.refresh()
        #expect(speech.sizeToDownloadAgain == nil)
        await speech.discardSources()
        #expect(speech.status == .ready)
        #expect(speech.sizeToDownloadAgain == 339_936_462)
        #expect(!FileManager.default.fileExists(atPath: root.appending(path: "visai-offline/encoder_w8.mlpackage").path))
    }

    @Test func aDamagedModelDownloadsNothingByItself() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try await shrunkSpeechStore().discardSources()
        let folder = root.deletingLastPathComponent().appending(path: "app-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: root, to: folder.appending(path: "Models"))
        let model = AppModel(folder: folder)
        await model.speech.refresh()
        await model.loadSpeech()
        #expect(model.controller.loadFailed)
        #expect(model.speech.state == .idle && model.speech.status == .ready)
        #expect(model.speech.sizeToDownloadAgain == 339_936_462)
    }
}
