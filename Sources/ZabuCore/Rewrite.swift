import Foundation

/// What the AI key turns speech into.
public enum RewriteMode: String, Codable, Sendable, CaseIterable {
    /// A clear instruction for an AI assistant.
    case prompt
    case polite, casual, formal
    /// English.
    case translate

    /// Did not reach the quality bar in `Tests/RewriteCases`.
    public var isExperimental: Bool { !Self.passed.contains(self) }
    private static let passed: Set<RewriteMode> = []

    /// Whether results the user corrected are shown to the model. Decided by the measurements in `Tests/RewriteCases`.
    public var learnsFromExamples: Bool { self != .translate }

    public var name: String {
        switch self {
        case .prompt: L("คำสั่ง AI", "AI prompt")
        case .polite: L("สุภาพ", "Polite")
        case .casual: L("กันเอง", "Casual")
        case .formal: L("ทางการ", "Formal")
        case .translate: L("แปลอังกฤษ", "To English")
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

/// A result the user corrected, which shows the model what they want in one mode.
public struct RewriteExample: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var date: Date
    public var mode: RewriteMode
    /// Matters in the polite mode only.
    public var ending: PoliteEnding
    public var spoken: String
    public var written: String

    public init(
        id: UUID = UUID(), date: Date = Date(), mode: RewriteMode, ending: PoliteEnding = .none, spoken: String, written: String
    ) {
        self.id = id
        self.date = date
        self.mode = mode
        self.ending = ending
        self.spoken = spoken
        self.written = written
    }
}

public struct RewriteRequest: Sendable, Equatable {
    public var text: String
    public var mode: RewriteMode
    public var ending: PoliteEnding
    /// Oldest first.
    public var examples: [RewriteExample]

    public init(text: String, mode: RewriteMode, ending: PoliteEnding = .none, examples: [RewriteExample] = []) {
        self.text = text
        self.mode = mode
        self.ending = ending
        self.examples = examples
    }
}

public struct RewriteOutput: Sendable, Equatable {
    public var text: String
    /// The speaker took something back, and nothing resolved that before translating.
    public var mayKeepCorrection: Bool

    public init(text: String, mayKeepCorrection: Bool = false) {
        self.text = text
        self.mayKeepCorrection = mayKeepCorrection
    }
}

public protocol TextRewriter: Sendable {
    /// Loads the model, so that the first rewrite does not wait for it.
    func prepare(for mode: RewriteMode) async throws
    func rewrite(_ request: RewriteRequest) async throws -> RewriteOutput
    /// Gives the memory back. The next call loads the model again.
    func unload() async
}
