import Foundation

extension [RewriteExample] {
    /// Stored per mode, and per ending in the polite one.
    public static let limit = 3
    /// Of either text. The model reads every example again after it was loaded.
    public static let maxLength = 500
    /// Of all texts that are used together. A busy M4 needs up to 13 seconds for a short text after reading this much.
    static let maxTotal = 1000

    public mutating func remember(_ example: RewriteExample) {
        removeAll { $0.isUsed(with: example) && $0.spoken == example.spoken }
        append(example)
        let same = filter { $0.isUsed(with: example) }
        let old = Set(same.dropLast(Self.limit).map(\.id))
        removeAll { old.contains($0.id) }
    }

    /// Oldest first. Long ones leave less room for the older ones.
    public func fitting(_ mode: RewriteMode, ending: PoliteEnding) -> [RewriteExample] {
        guard mode.learnsFromExamples else { return [] }
        var room = Self.maxTotal
        let used = filter { $0.mode == mode && (mode != .polite || $0.ending == ending) }.reversed().prefix {
            room -= $0.spoken.count + $0.written.count
            return room >= 0
        }
        return used.reversed()
    }
}

private extension RewriteExample {
    func isUsed(with other: RewriteExample) -> Bool { mode == other.mode && (mode != .polite || ending == other.ending) }
}

/// Keeps the examples in one file that only the user can read and that backups leave out.
public final class ExampleStore: Sendable {
    private let file: PrivateFile

    public init(url: URL) {
        file = PrivateFile(url: url)
    }

    /// A file that could not be read is still on disk.
    public var hasSetAside: Bool { FileManager.default.fileExists(atPath: file.backup.path) }

    /// Never fails: an unreadable file is set aside.
    public func load() -> [RewriteExample] {
        file.removeDrafts()
        guard file.exists else { return [] }
        guard let data = try? Data(contentsOf: file.url), let all = try? JSONDecoder().decode([Entry].self, from: data),
              case let examples = all.compactMap(\.example), !examples.isEmpty || all.isEmpty else {
            file.setAside()
            return []
        }
        return examples
    }

    /// Never touches a file that was set aside.
    public func save(_ examples: [RewriteExample]) throws {
        if examples.isEmpty { try file.delete() } else { try file.write(JSONEncoder().encode(examples)) }
    }

    /// Also what was set aside.
    public func deleteAll() throws { try file.deleteAll() }

    /// Nil when a newer version wrote something this one does not know.
    private struct Entry: Decodable {
        var example: RewriteExample?
        init(from decoder: any Decoder) throws { example = try? RewriteExample(from: decoder) }
    }
}
