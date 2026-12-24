import Darwin
import Foundation

/// A file that only the user can read and that backups leave out. It is always replaced as a whole.
struct PrivateFile: Sendable {
    let url: URL

    private var folder: URL { url.deletingLastPathComponent() }
    private var name: String { url.deletingPathExtension().lastPathComponent }
    /// Where a file that could not be read is kept.
    var backup: URL { folder.appending(path: "\(name).corrupt.json") }
    var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

    func write(_ data: Data) throws {
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        // Private and marked before it holds anything, then swapped in.
        var draft = folder.appending(path: "\(name).\(UUID().uuidString).tmp")
        guard files.createFile(atPath: draft.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteNoPermission)
        }
        do {
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try draft.setResourceValues(values)
            let handle = try FileHandle(forWritingTo: draft)
            defer { try? handle.close() }
            try handle.write(contentsOf: data)
            guard rename(draft.path, url.path) == 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        } catch {
            try? files.removeItem(at: draft)
            throw error
        }
    }

    /// Replaces an older one that was set aside.
    func setAside() {
        rename(url.path, backup.path)
    }

    func delete() throws { try remove([url] + drafts) }

    func deleteBackup() throws { try remove([backup]) }

    func deleteAll() throws { try remove([url, backup] + drafts) }

    private func remove(_ all: [URL]) throws {
        for file in all where FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.removeItem(at: file)
        }
    }

    func removeDrafts() {
        for draft in drafts { try? FileManager.default.removeItem(at: draft) }
    }

    /// Left behind when the app stopped in the middle of saving.
    private var drafts: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("\(name).") && $0.pathExtension == "tmp" }
    }
}
