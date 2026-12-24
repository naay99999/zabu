import CryptoKit
import Foundation
import Synchronization
import Testing
@testable import ZabuSpeech

/// Answers requests from memory so the tests never touch the network.
final class FakeServer: URLProtocol, @unchecked Sendable {
    struct State {
        var files: [String: Data] = [:]
        var status: Int?
        var ignoresRange = false
        var ranges: [String: String] = [:]
    }
    static let hosts = Mutex<[String: State]>([:])

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeServer.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!, range = request.value(forHTTPHeaderField: "Range")
        let (status, body) = Self.hosts.withLock { hosts -> (Int, Data) in
            let state = hosts[url.host()!]!
            let path = String(url.path().dropFirst())
            if let range { hosts[url.host()!]!.ranges[path] = range }
            if let status = state.status { return (status, Data("oops".utf8)) }
            guard let file = state.files[path] else { return (404, Data()) }
            if let range, !state.ignoresRange, let start = Int(range.dropFirst(6).dropLast()) {
                return (206, file.dropFirst(start))
            }
            return (200, file)
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
}

@Suite struct ModelStoreTests {
    private let host = "h\(UUID().uuidString.lowercased())"
    private let root = FileManager.default.temporaryDirectory.appending(path: "zabu-\(UUID().uuidString)")
    private let files = ["a/weights.bin": Data("0123456789".utf8), "tokenizer.model": Data("hello".utf8)]

    private func makeStore(expecting: [String: Data]? = nil, available: Int64 = .max, folder: String = "visai-offline",
                           keepsCompiledCopy: Bool = true) -> ModelStore {
        FakeServer.hosts.withLock { $0[host] = .init(files: files) }
        let manifest = ModelManifest(
            baseURL: URL(string: "https://\(host)/")!,
            files: (expecting ?? files).sorted { $0.key < $1.key }.map { path, data in
                let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                return ModelFile(path: path, size: Int64(data.count), sha256: hash)
            })
        return ModelStore(root: root, folder: folder, keepsCompiledCopy: keepsCompiledCopy, manifest: manifest,
                          session: FakeServer.session(), availableBytes: { available })
    }

    private func server(_ change: (inout FakeServer.State) -> Void) {
        FakeServer.hosts.withLock { change(&$0[host]!) }
    }

    private func writePart(_ store: ModelStore, _ path: String, _ text: String) throws {
        let url = store.modelDirectory.appending(path: path + ".part")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func read(_ store: ModelStore, _ path: String) -> Data? {
        try? Data(contentsOf: store.modelDirectory.appending(path: path))
    }

    private func cleanUp() { try? FileManager.default.removeItem(at: root) }

    @Test func manifestTotal() {
        #expect(ModelManifest.visaiOffline.files.count == 12)
        #expect(ModelManifest.visaiOffline.totalSize == 409_383_239)
        #expect(ModelManifest.visaiOffline.files.allSatisfy { $0.sha256.count == 64 })
    }

    @Test func downloadsAndVerifies() async throws {
        defer { cleanUp() }
        let store = makeStore()
        #expect(await store.status() == .missing)
        let progress = Mutex<[Int64]>([])
        try await store.download { value in progress.withLock { $0.append(value) } }
        #expect(await store.status() == .ready)
        #expect(read(store, "a/weights.bin") == files["a/weights.bin"])
        progress.withLock { values in
            #expect(values.last == 15)
            #expect(values == values.sorted())
        }
    }

    @Test func resumesPartialFile() async throws {
        defer { cleanUp() }
        let store = makeStore()
        try writePart(store, "a/weights.bin", "01234")
        #expect(await store.status() == .partial(5))
        try await store.download { _ in }
        #expect(FakeServer.hosts.withLock { $0[host]!.ranges } == ["a/weights.bin": "bytes=5-"])
        #expect(read(store, "a/weights.bin") == files["a/weights.bin"])
    }

    @Test func serverIgnoringRangeRestartsFile() async throws {
        defer { cleanUp() }
        let store = makeStore()
        server { $0.ignoresRange = true }
        try writePart(store, "a/weights.bin", "01234")
        try await store.download { _ in }
        #expect(read(store, "a/weights.bin") == files["a/weights.bin"])
    }

    @Test func fullPartIsVerifiedWithoutDownloading() async throws {
        defer { cleanUp() }
        let store = makeStore()
        try writePart(store, "a/weights.bin", "0123456789")
        try await store.download { _ in }
        #expect(FakeServer.hosts.withLock { $0[host]!.ranges } == [:])
        #expect(await store.status() == .ready)
    }

    @Test func checksumMismatchThrowsAndRemovesPart() async throws {
        defer { cleanUp() }
        let store = makeStore(expecting: ["tokenizer.model": Data("HELLO".utf8)])
        await #expect(throws: ModelStoreError.checksumMismatch("tokenizer.model")) { try await store.download { _ in } }
        #expect(read(store, "tokenizer.model") == nil && read(store, "tokenizer.model.part") == nil)
    }

    @Test func cancellingAnswersWhileAFileIsBeingChecked() async throws {
        defer { cleanUp() }
        FakeServer.hosts.withLock { $0[host] = .init() }
        let size: Int64 = 12_000_000_000
        let store = ModelStore(
            root: root, folder: "big", keepsCompiledCopy: false,
            manifest: ModelManifest(baseURL: URL(string: "https://\(host)/")!, files: [ModelFile(path: "big", size: size, sha256: "")]),
            session: FakeServer.session(), availableBytes: { .max })
        try writePart(store, "big", "")
        let part = store.modelDirectory.appending(path: "big.part")
        // Sparse, so it takes no space.
        let handle = try FileHandle(forWritingTo: part)
        try handle.truncate(atOffset: UInt64(size))
        try handle.close()
        let download = Task { try await store.download { _ in } }
        try await Task.sleep(for: .milliseconds(200))
        let started = ContinuousClock.now
        download.cancel()
        await #expect(throws: CancellationError.self) { try await download.value }
        #expect(ContinuousClock.now - started < .seconds(1))
        // It continues from here the next time.
        #expect(FileManager.default.fileExists(atPath: part.path))
    }

    @Test func httpErrorKeepsPart() async throws {
        defer { cleanUp() }
        let store = makeStore()
        server { $0.status = 503 }
        try writePart(store, "a/weights.bin", "01234")
        await #expect(throws: ModelStoreError.http(503)) { try await store.download { _ in } }
        #expect(read(store, "a/weights.bin.part") == Data("01234".utf8))
    }

    @Test func refusesWhenDiskIsNearlyFull() async throws {
        defer { cleanUp() }
        let store = makeStore(available: 2_000_000_029)
        await #expect(throws: ModelStoreError.notEnoughDisk(needed: 2_000_000_030, available: 2_000_000_029)) { try await store.download { _ in } }
    }

    @Test func plainModelNeedsItsSizePlusTwoGigabytes() async throws {
        defer { cleanUp() }
        let store = makeStore(available: 2_000_000_009, folder: "plain", keepsCompiledCopy: false)
        try writePart(store, "a/weights.bin", "01234")
        #expect(await store.spaceNeeded() == 2_000_000_010)
        await #expect(throws: ModelStoreError.notEnoughDisk(needed: 2_000_000_010, available: 2_000_000_009)) { try await store.download { _ in } }
    }

    @Test func twoModelsShareARootWithoutTouchingEachOther() async throws {
        defer { cleanUp() }
        let speech = makeStore(), language = makeStore(folder: "plain", keepsCompiledCopy: false)
        try await speech.download { _ in }
        #expect(await language.status() == .missing)
        try await language.download { _ in }
        try await speech.delete()
        #expect(await speech.status() == .missing)
        #expect(await language.status() == .ready)
    }

    @Test func reportsSizeOnDisk() async throws {
        defer { cleanUp() }
        let store = makeStore()
        #expect(await store.sizeOnDisk() == 0)
        try await store.download { _ in }
        try FileManager.default.createDirectory(at: store.compiledCache, withIntermediateDirectories: true)
        try Data(count: 1_000_000).write(to: store.compiledCache.appending(path: "weights"))
        // Files take whole blocks on disk.
        #expect((1_000_000...1_050_000).contains(await store.sizeOnDisk()))
    }

    @Test func typhoonIsPinned() {
        let manifest = ModelManifest.typhoon
        #expect(manifest.files.count == 6 && manifest.totalSize == 2_274_514_139)
        #expect(manifest.files.allSatisfy { $0.sha256.count == 64 })
        #expect(manifest.baseURL.path().contains("f8188b241af94eee41a9657e570e477b88e3f475"))
    }

    @Test func deleteReturnsToMissing() async throws {
        defer { cleanUp() }
        let store = makeStore()
        try await store.download { _ in }
        try FileManager.default.createDirectory(at: store.compiledCache, withIntermediateDirectories: true)
        try await store.delete()
        #expect(await store.status() == .missing)
        #expect(!FileManager.default.fileExists(atPath: store.compiledCache.path))
        try await store.delete()
    }

    // MARK: Compiled copy

    private static let packaged = [
        "enc.mlpackage/weights.bin": Data("0123456789".utf8), "enc.mlpackage/Manifest.json": Data("{}".utf8),
        "tokenizer.model": Data("hello".utf8),
    ]
    private func packagedStore(revision: String = "r1", files: [String: Data] = packaged) -> ModelStore {
        FakeServer.hosts.withLock { hosts in
            var state = hosts[host] ?? .init()
            for (path, data) in files { state.files["\(revision)/\(path)"] = data }
            hosts[host] = state
        }
        let manifest = ModelManifest(
            baseURL: URL(string: "https://\(host)/\(revision)/")!,
            files: files.sorted { $0.key < $1.key }.map { path, data in
                ModelFile(path: path, size: Int64(data.count),
                          sha256: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())
            })
        return ModelStore(root: root, folder: "visai-offline", keepsCompiledCopy: true, manifest: manifest,
                          session: FakeServer.session(), availableBytes: { .max })
    }
    /// What the engine leaves behind after loading.
    private func compile(_ store: ModelStore, _ content: String = "compiled weights") throws {
        let folder = store.compiledCache.appending(path: "enc.mlmodelc/weights")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(content.utf8).write(to: folder.appending(path: "weight.bin"))
    }
    private func hasSources(_ store: ModelStore) -> Bool {
        FileManager.default.fileExists(atPath: store.modelDirectory.appending(path: "enc.mlpackage").path)
    }
    private func shrunk() async throws -> ModelStore {
        let store = packagedStore()
        try await store.download { _ in }
        try compile(store)
        try await store.discardSources()
        return store
    }

    @Test func sourcesCanGoOnceTheModelIsCompiled() async throws {
        defer { cleanUp() }
        let store = packagedStore()
        try await store.download { _ in }
        try compile(store)
        let before = await store.sizeOnDisk()
        try await store.discardSources()
        #expect(!hasSources(store) && read(store, "tokenizer.model") != nil)
        #expect(await store.status() == .ready)
        #expect(await store.sizeOnDisk() < before)
        #expect(await packagedStore().status() == .ready)
    }
    @Test func sourcesStayWhileNothingIsCompiled() async throws {
        defer { cleanUp() }
        let store = packagedStore()
        try await store.download { _ in }
        await #expect(throws: (any Error).self) { try await store.discardSources() }
        #expect(hasSources(store))
        #expect(await store.status() == .ready)
    }
    @Test func sourcesStayWhenTheNoteCannotBeWritten() async throws {
        defer { cleanUp() }
        let store = packagedStore()
        try await store.download { _ in }
        try compile(store)
        // A folder in its place.
        try FileManager.default.createDirectory(
            at: store.compiledCache.appending(path: "compiled.json/x"), withIntermediateDirectories: true)
        await #expect(throws: (any Error).self) { try await store.discardSources() }
        #expect(hasSources(store))
        #expect(await store.status() == .ready)
    }
    @Test func anInterruptedCleanUpIsFinishedLater() async throws {
        defer { cleanUp() }
        let store = try await shrunk()
        // As if the app had quit after the note and before the last file.
        let left = store.modelDirectory.appending(path: "enc.mlpackage")
        try FileManager.default.createDirectory(at: left, withIntermediateDirectories: true)
        try Data("0123".utf8).write(to: left.appending(path: "weights.bin"))
        #expect(await store.status() == .ready)
        try await store.discardSources()
        #expect(!hasSources(store))
        #expect(await store.status() == .ready)
    }
    @Test(arguments: [nil, "short"]) func aDamagedCompiledModelNeedsItsSourcesAgain(content: String?) async throws {
        defer { cleanUp() }
        let store = try await shrunk()
        if let content { try compile(store, content) } else {
            try FileManager.default.removeItem(at: store.compiledCache.appending(path: "enc.mlmodelc"))
        }
        #expect(await store.status() == .partial(5))
        // Only the sources are missing on the server too, so fetching anything else would fail.
        server { $0.files["r1/tokenizer.model"] = nil }
        try await store.download { _ in }
        #expect(await store.status() == .ready)
        #expect(hasSources(store))
        // The damaged copy must not be loaded instead of the new files.
        #expect(!FileManager.default.fileExists(atPath: store.compiledCache.appending(path: "enc.mlmodelc").path))
    }
    @Test func anotherRevisionIsNotReady() async throws {
        defer { cleanUp() }
        _ = try await shrunk()
        #expect(await packagedStore(revision: "r2").status() == .partial(5))
    }
    @Test func downloadingAgainStartsFromTheSources() async throws {
        defer { cleanUp() }
        let store = try await shrunk()
        #expect(await store.sizeToDownloadAgain() == 12)
        try await store.discardCompiled()
        #expect(await store.status() == .partial(5))
        try await store.download { _ in }
        #expect(await store.sizeToDownloadAgain() == nil)
        #expect(await store.status() == .ready)
    }
    @Test func aModelWithoutCompiledFilesKeepsEverything() async throws {
        defer { cleanUp() }
        let store = makeStore(folder: "plain", keepsCompiledCopy: false)
        try await store.download { _ in }
        try await store.discardSources()
        #expect(await store.status() == .ready)
        #expect(read(store, "a/weights.bin") != nil)
        #expect(await store.sizeToDownloadAgain() == nil)
    }
}
