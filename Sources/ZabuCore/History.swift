import Darwin
import Foundation
import Synchronization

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

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        date = try c.decode(Date.self, forKey: .date)
        transcript = try c.decode(String.self, forKey: .transcript)
        replacements = try c.decode([Correction].self, forKey: .replacements)
        rewrite = try c.decodeIfPresent(String.self, forKey: .rewrite)
        // A newer version may have modes this one does not know.
        mode = try? c.decodeIfPresent(RewriteMode.self, forKey: .mode)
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
    public struct Loaded: Sendable {
        public var entries: [HistoryEntry]
        /// A history that could not be read is kept under another name.
        public var isSetAside: Bool
    }

    private let url: URL
    private let now: @Sendable () -> Date
    /// The newest version on disk. Holding it also keeps two saves apart.
    private let saved = Mutex(0)

    public init(url: URL, now: @escaping @Sendable () -> Date = { Date() }) {
        self.url = url
        self.now = now
    }

    private var folder: URL { url.deletingLastPathComponent() }
    private var backup: URL { folder.appending(path: "history.corrupt.json") }

    /// Never fails: an unreadable file is set aside. What is over the limit is removed from disk as well.
    public func load(days: Int) -> Loaded {
        saved.withLock { _ in
            for draft in drafts { try? FileManager.default.removeItem(at: draft) }
            var entries: [HistoryEntry] = []
            if FileManager.default.fileExists(atPath: url.path) {
                if let data = try? Data(contentsOf: url), let all = try? JSONDecoder().decode([HistoryEntry].self, from: data) {
                    entries = all.recent(days: days, now: now())
                    if entries.count < all.count { try? write(entries) }
                } else {
                    // Replaces an older one.
                    rename(url.path, backup.path)
                }
            }
            return Loaded(entries: entries, isSetAside: keepsBackup(days: days, now: now()))
        }
    }

    /// Removes the file that was set aside once everything in it is over the limit. Returns whether it is still there.
    @discardableResult public func keepsBackup(days: Int, now: Date) -> Bool {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: backup.path) else { return false }
        // It was last written when its newest entry was added, or later.
        guard let date = attributes[.modificationDate] as? Date, date <= now.addingTimeInterval(-Double(days) * 86_400) else { return true }
        return (try? FileManager.default.removeItem(at: backup)) == nil
    }

    /// Saving nothing removes every file. A version older than the one on disk is ignored.
    public func save(_ entries: [HistoryEntry], version: Int? = nil) throws {
        try saved.withLock { saved in
            let version = version ?? saved + 1
            guard version >= saved else { return }
            if entries.isEmpty { try deleteAll() } else { try write(entries) }
            saved = version
        }
    }

    private func write(_ entries: [HistoryEntry]) throws {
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

    private func deleteAll() throws {
        for file in [url, backup] + drafts where FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.removeItem(at: file)
        }
    }

    /// Left behind when the app stopped in the middle of saving.
    private var drafts: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("history.") && $0.pathExtension == "tmp" }
    }
}
