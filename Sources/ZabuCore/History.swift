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
    /// The ending that was chosen for the polite mode.
    public var ending: PoliteEnding?

    /// What the user got.
    public var text: String { rewrite ?? transcript }

    public enum Correctable: Sendable {
        /// Words that were heard wrong.
        case words
        /// What the AI made of them.
        case result
    }
    /// What the user can teach with this entry.
    public var corrections: [Correctable] {
        rewrite != nil && mode?.learnsFromExamples == true ? [.words, .result] : [.words]
    }

    public init(
        id: UUID = UUID(), date: Date = Date(), transcript: String, replacements: [Correction] = [],
        rewrite: String? = nil, mode: RewriteMode? = nil, ending: PoliteEnding? = nil
    ) {
        self.id = id
        self.date = date
        self.transcript = transcript
        self.replacements = replacements
        self.rewrite = rewrite
        self.mode = mode
        self.ending = ending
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
        ending = try? c.decodeIfPresent(PoliteEnding.self, forKey: .ending)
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

    private let file: PrivateFile
    private let now: @Sendable () -> Date
    /// The newest version on disk. Holding it also keeps two saves apart.
    private let saved = Mutex(0)

    public init(url: URL, now: @escaping @Sendable () -> Date = { Date() }) {
        file = PrivateFile(url: url)
        self.now = now
    }

    /// Never fails: an unreadable file is set aside. What is over the limit is removed from disk as well.
    public func load(days: Int) -> Loaded {
        saved.withLock { _ in
            file.removeDrafts()
            var entries: [HistoryEntry] = []
            if file.exists {
                if let data = try? Data(contentsOf: file.url), let all = try? JSONDecoder().decode([HistoryEntry].self, from: data) {
                    entries = all.recent(days: days, now: now())
                    if entries.count < all.count { try? write(entries) }
                } else {
                    file.setAside()
                }
            }
            return Loaded(entries: entries, isSetAside: keepsBackup(days: days, now: now()))
        }
    }

    /// Removes the file that was set aside once everything in it is over the limit. Returns whether it is still there.
    @discardableResult public func keepsBackup(days: Int, now: Date) -> Bool {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: file.backup.path) else { return false }
        // It was last written when its newest entry was added, or later.
        guard let date = attributes[.modificationDate] as? Date, date <= now.addingTimeInterval(-Double(days) * 86_400) else { return true }
        return (try? FileManager.default.removeItem(at: file.backup)) == nil
    }

    /// A file that was set aside stays, unless `forgetsSetAside`. A version older than the one on disk is ignored.
    public func save(_ entries: [HistoryEntry], version: Int? = nil, forgetsSetAside: Bool = false) throws {
        try saved.withLock { saved in
            let version = version ?? saved + 1
            guard version >= saved else { return }
            if forgetsSetAside { try file.deleteBackup() }
            if entries.isEmpty { try file.delete() } else { try write(entries) }
            saved = version
        }
    }

    private func write(_ entries: [HistoryEntry]) throws {
        try file.write(JSONEncoder().encode(entries))
    }
}
