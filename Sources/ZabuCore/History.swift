import Darwin
import Foundation

/// One dictation. Holds neither the sound nor the app it was meant for.
public struct HistoryEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var date: Date
    /// What was said, after the vocabulary.
    public var transcript: String
    /// What the vocabulary changed in it.
    public var replacements: [Correction]
    /// What was pasted instead, when the AI key was used.
    public var rewrite: String?
    public var mode: RewriteMode?

    /// What the user got.
    public var text: String { rewrite ?? transcript }

    public init(
        id: UUID = UUID(), date: Date = Date(), transcript: String, replacements: [Correction] = [],
        rewrite: String? = nil, mode: RewriteMode? = nil
    ) {
        self.id = id
        self.date = date
        self.transcript = transcript
        self.replacements = replacements
        self.rewrite = rewrite
        self.mode = mode
    }
}

extension [HistoryEntry] {
    /// Newest first, without what is older than the limit.
    public func recent(days: Int, now: Date) -> [HistoryEntry] {
        filter { $0.date > now.addingTimeInterval(-Double(days) * 86_400) }.sorted { $0.date > $1.date }
    }

    public func matching(_ query: String) -> [HistoryEntry] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return self }
        return filter { entry in
            [entry.transcript, entry.rewrite].contains { $0?.localizedCaseInsensitiveContains(query) == true }
        }
    }
}

/// Keeps the history in one file that only the user can read and that backups leave out.
public final class HistoryStore: Sendable {
    private let url: URL
    private let now: @Sendable () -> Date

    public init(url: URL, now: @escaping @Sendable () -> Date = { Date() }) {
        self.url = url
        self.now = now
    }

    private var folder: URL { url.deletingLastPathComponent() }
    private var backup: URL { folder.appending(path: "history.corrupt.json") }

    /// Never fails: an unreadable file is set aside. Entries over the limit are removed from the file as well.
    public func load(days: Int) -> [HistoryEntry] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        guard let entries = try? JSONDecoder().decode([HistoryEntry].self, from: data) else {
            try? FileManager.default.removeItem(at: backup)
            try? FileManager.default.moveItem(at: url, to: backup)
            return []
        }
        let recent = entries.recent(days: days, now: now())
        if recent.count < entries.count { try? save(recent) }
        return recent
    }

    public func save(_ entries: [HistoryEntry]) throws {
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(entries)
        // Private and marked before it holds anything, then swapped in.
        var draft = folder.appending(path: "history.\(UUID().uuidString).tmp")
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

    public func deleteAll() throws {
        for file in [url, backup] where FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.removeItem(at: file)
        }
    }
}
