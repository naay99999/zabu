/// How the character looks.
public enum Pose: Sendable, CaseIterable {
    case ready, listening, writing, greeting, problem
}

/// What the app is doing, as far as the user needs to know.
public enum Activity: Sendable, Equatable {
    case idle
    case listening(handsFree: Bool)
    case transcribing
    case notice(String)
}

/// What the character shows on screen.
public struct Presentation: Sendable, Equatable {
    public var pose: Pose
    public var message: String
    public var showsLevel: Bool

    public init(pose: Pose, message: String, showsLevel: Bool) {
        self.pose = pose
        self.message = message
        self.showsLevel = showsLevel
    }

    /// Nil when nothing should be on screen. Notices always show, because they say what went wrong.
    public static func on(_ activity: Activity, keyName: String, showsCharacter: Bool) -> Presentation? {
        switch activity {
        case .notice(let message): return Presentation(pose: .problem, message: message, showsLevel: false)
        case .idle: return nil
        case .listening, .transcribing: guard showsCharacter else { return nil }
        }
        if case .listening(let handsFree) = activity {
            return Presentation(
                pose: .listening, message: handsFree ? "แตะ \(keyName) เมื่อพูดจบ" : "กำลังฟัง", showsLevel: true)
        }
        return Presentation(pose: .writing, message: "กำลังเขียน", showsLevel: false)
    }
}
