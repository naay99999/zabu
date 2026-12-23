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
    /// Shown instead of the message once there is something to show.
    public var live: LiveText?
    /// How to finish, when live text took the place of the message that said it.
    public var hint: String?

    public init(pose: Pose, message: String, showsLevel: Bool, live: LiveText? = nil, hint: String? = nil) {
        self.pose = pose
        self.message = message
        self.showsLevel = showsLevel
        self.live = live
        self.hint = hint
    }

    /// Nil when nothing should be on screen. Notices always show, because they say what went wrong.
    public static func on(
        _ activity: Activity, keyName: String, showsCharacter: Bool, live: LiveText = LiveText()
    ) -> Presentation? {
        switch activity {
        case .notice(let message): return Presentation(pose: .problem, message: message, showsLevel: false)
        case .idle: return nil
        case .listening, .transcribing: guard showsCharacter else { return nil }
        }
        if case .listening(let handsFree) = activity {
            let message = handsFree ? "แตะ \(keyName) เมื่อพูดจบ" : "กำลังฟัง"
            return Presentation(
                pose: .listening, message: message, showsLevel: true, live: live.isEmpty ? nil : live,
                hint: handsFree && !live.isEmpty ? message : nil)
        }
        return Presentation(pose: .writing, message: "กำลังเขียน", showsLevel: false)
    }
}
