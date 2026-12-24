import CryptoKit
import Foundation

public enum ModelStoreError: Error, Equatable {
    case checksumMismatch(String)
    case notEnoughDisk(needed: Int64, available: Int64)
    case http(Int)
}

/// Downloads, verifies and deletes the model files.
public actor ModelStore {
    public enum Status: Sendable, Equatable {
        case missing
        case partial(Int64)
        case ready
    }

    public nonisolated let modelDirectory: URL
    public nonisolated let compiledCache: URL
    public nonisolated let manifest: ModelManifest
    private let keepsCompiledCopy: Bool
    private let session: URLSession
    private let availableBytes: @Sendable () -> Int64?

    /// Left free after every download, for the system and the user's own work.
    public static let reserve: Int64 = 2_000_000_000

    /// Core ML models keep a compiled copy next to the downloaded files.
    public init(
        root: URL, folder: String = "visai-offline", keepsCompiledCopy: Bool = true, manifest: ModelManifest,
        session: URLSession = .shared
    ) {
        self.init(
            root: root, folder: folder, keepsCompiledCopy: keepsCompiledCopy, manifest: manifest, session: session,
            availableBytes: Self.freeSpace)
    }

    init(
        root: URL, folder: String, keepsCompiledCopy: Bool, manifest: ModelManifest, session: URLSession,
        availableBytes: @escaping @Sendable () -> Int64?
    ) {
        modelDirectory = root.appending(path: folder)
        compiledCache = root.appending(path: folder + "-compiled")
        self.keepsCompiledCopy = keepsCompiledCopy
        self.manifest = manifest
        self.session = session
        self.availableBytes = availableBytes
    }

    /// Free space on the home volume. The model folder may not exist yet.
    public static func freeSpace() -> Int64? {
        try? URL.homeDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
    }

    public func status() -> Status {
        let isCompiled = hasCompiledModel()
        if manifest.files.allSatisfy({ isComplete($0) || (isCompiled && $0.isOnlyForCompiling) }) { return .ready }
        let bytes = downloadedBytes()
        return bytes == 0 ? .missing : .partial(bytes)
    }

    /// Free space a download has to find, for what is still missing.
    public func spaceNeeded() -> Int64 {
        (manifest.totalSize - downloadedBytes()) * (keepsCompiledCopy ? 2 : 1) + Self.reserve
    }

    /// Everything this model takes up, unfinished downloads and the compiled copy included.
    public func sizeOnDisk() -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey]
        return [modelDirectory, compiledCache].reduce(0) { total, folder in
            let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys))
            return (files?.allObjects as? [URL] ?? []).reduce(total) {
                $0 + Int64((try? $1.resourceValues(forKeys: keys).totalFileAllocatedSize) ?? 0)
            }
        }
    }

    /// Continues where an earlier download stopped. `progress` receives the total bytes on disk.
    public func download(progress: @escaping @Sendable (Int64) -> Void) async throws {
        let needed = spaceNeeded()
        if let available = availableBytes(), available < needed { throw ModelStoreError.notEnoughDisk(needed: needed, available: available) }

        let isCompiled = hasCompiledModel()
        // A damaged or older copy would be loaded instead of the new files.
        if !isCompiled, FileManager.default.fileExists(atPath: noteURL.path) { try discardCompiled() }

        var finished: Int64 = 0
        for file in manifest.files {
            if !isComplete(file), !(isCompiled && file.isOnlyForCompiling) {
                let base = finished
                try await fetch(file) { progress(base + $0) }
            }
            finished += file.size
            progress(finished)
        }
    }

    public func delete() throws {
        for url in [modelDirectory, compiledCache] where FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    // MARK: Compiled copy

    /// Written before the sources go, so that a compiled model without sources can be told from a damaged one.
    private struct Note: Codable, Equatable { let revision: String, sizes: [String: Int64] }

    private var noteURL: URL { compiledCache.appending(path: "compiled.json") }

    private var packages: Set<String> {
        Set(manifest.files.filter(\.isOnlyForCompiling).map { String($0.path.prefix { $0 != "/" }) })
    }

    /// What is in the compiled folder now. Nil when a model is missing.
    private func currentNote() -> Note? {
        var sizes: [String: Int64] = [:]
        for package in packages {
            let name = URL(filePath: package).deletingPathExtension().lastPathComponent + ".mlmodelc"
            let files = FileManager.default.enumerator(
                at: compiledCache.appending(path: name), includingPropertiesForKeys: [.fileSizeKey],
                options: .skipsHiddenFiles)
            let size = (files?.allObjects as? [URL] ?? []).reduce(Int64(0)) {
                $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
            guard size > 0 else { return nil }
            sizes[name] = size
        }
        return sizes.isEmpty ? nil : Note(revision: manifest.baseURL.absoluteString, sizes: sizes)
    }

    private func hasCompiledModel() -> Bool {
        guard let data = try? Data(contentsOf: noteURL), let note = try? JSONDecoder().decode(Note.self, from: data)
        else { return false }
        return note == currentNote()
    }

    /// Frees the space of the files that were only needed for compiling. Call it after the compiled model has loaded.
    public func discardSources() throws {
        guard !packages.isEmpty else { return }
        if !hasCompiledModel() {
            guard status() == .ready, let note = currentNote() else { throw CocoaError(.fileNoSuchFile) }
            try JSONEncoder().encode(note).write(to: noteURL, options: .atomic)
        }
        for package in packages {
            let url = modelDirectory.appending(path: package)
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        }
    }

    /// For a compiled model that does not load. The next download fetches its sources again.
    public func discardCompiled() throws {
        if FileManager.default.fileExists(atPath: compiledCache.path) { try FileManager.default.removeItem(at: compiledCache) }
    }

    /// Nil while the sources are there, because then the model can be compiled again without a download.
    public func sizeToDownloadAgain() -> Int64? {
        let missing = manifest.files.filter { $0.isOnlyForCompiling && !isComplete($0) }
        return missing.isEmpty || status() != .ready ? nil : missing.reduce(0) { $0 + $1.size }
    }

    private func fetch(_ file: ModelFile, progress: (Int64) -> Void) async throws {
        let target = modelDirectory.appending(path: file.path)
        let part = partURL(file)
        try FileManager.default.createDirectory(at: part.deletingLastPathComponent(), withIntermediateDirectories: true)

        var written = size(of: part) ?? 0
        if written > file.size {
            try FileManager.default.removeItem(at: part)
            written = 0
        }
        if written < file.size {
            var request = URLRequest(url: manifest.baseURL.appending(path: file.path))
            if written > 0 { request.setValue("bytes=\(written)-", forHTTPHeaderField: "Range") }
            let download = ChunkedDownload()
            let task = session.dataTask(with: request)
            task.delegate = download
            task.resume()
            defer { task.cancel() }

            var handle: FileHandle?
            defer { try? handle?.close() }
            for try await event in download.events {
                switch event {
                case .response(let status):
                    guard status == 200 || status == 206 else { throw ModelStoreError.http(status) }
                    if status == 200 { written = 0 }
                    if !FileManager.default.fileExists(atPath: part.path) {
                        FileManager.default.createFile(atPath: part.path, contents: nil)
                    }
                    handle = try FileHandle(forWritingTo: part)
                    try handle?.truncate(atOffset: UInt64(written))
                    try handle?.seekToEnd()
                case .data(let data):
                    try handle?.write(contentsOf: data)
                    written += Int64(data.count)
                    progress(min(written, file.size))
                }
            }
            try Task.checkCancellation()
        }

        guard try sha256(of: part) == file.sha256 else {
            try FileManager.default.removeItem(at: part)
            throw ModelStoreError.checksumMismatch(file.path)
        }
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: part, to: target)
    }

    private func partURL(_ file: ModelFile) -> URL { modelDirectory.appending(path: file.path + ".part") }

    private func isComplete(_ file: ModelFile) -> Bool {
        size(of: modelDirectory.appending(path: file.path)) == file.size
    }

    private func downloadedBytes() -> Int64 {
        let isCompiled = hasCompiledModel()
        return manifest.files.reduce(0) { total, file in
            total + (isComplete(file) || (isCompiled && file.isOnlyForCompiling) ? file.size : min(size(of: partURL(file)) ?? 0, file.size))
        }
    }

    private func size(of url: URL) -> Int64? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int64
    }

    private func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        while let chunk = try handle.read(upToCount: 4 << 20), !chunk.isEmpty {
            try Task.checkCancellation()
            hash.update(data: chunk)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// Delivers a response as it arrives, in the chunks the network hands over.
private final class ChunkedDownload: NSObject, URLSessionDataDelegate {
    enum Event: Sendable { case response(Int), data(Data) }

    let events: AsyncThrowingStream<Event, any Error>
    private let continuation: AsyncThrowingStream<Event, any Error>.Continuation

    override init() {
        (events, continuation) = AsyncThrowingStream.makeStream()
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse) async
        -> URLSession.ResponseDisposition {
        continuation.yield(.response((response as? HTTPURLResponse)?.statusCode ?? 0))
        return .allow
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        continuation.yield(.data(data))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        continuation.finish(throwing: error)
    }
}
