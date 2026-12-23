/// What the AI key turns speech into.
public enum RewriteMode: String, Codable, Sendable, CaseIterable {
    /// A clear instruction for an AI assistant.
    case prompt
    case polite, casual, formal

    /// Did not reach the quality bar in `Tests/RewriteCases`.
    public var isExperimental: Bool { !Self.passed.contains(self) }
    private static let passed: Set<RewriteMode> = []

    public var name: String {
        switch self {
        case .prompt: "คำสั่ง AI"
        case .polite: "สุภาพ"
        case .casual: "กันเอง"
        case .formal: "ทางการ"
        }
    }
}

/// Whether the AI key can work at all.
public enum RewriterStatus: Sendable, Equatable {
    case missing, ready
}

/// The particle that ends sentences in the polite mode.
public enum PoliteEnding: String, Codable, Sendable, CaseIterable {
    case none, khrap, kha
}

public struct ChatMessage: Sendable, Equatable {
    public enum Role: String, Sendable { case system, user, assistant }

    public var role: Role
    public var content: String

    public init(role: Role, content: String) {
        self.role = role
        self.content = content
    }
}

public protocol TextRewriter: Sendable {
    /// Loads the model, so that the first rewrite does not wait for it.
    func prepare() async throws
    func rewrite(_ text: String, mode: RewriteMode, ending: PoliteEnding) async throws -> String
    /// Gives the memory back. The next call loads the model again.
    func unload() async
}
