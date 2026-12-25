/// How the character looks.
public enum Pose: Sendable, CaseIterable {
    case ready, listening, writing, greeting, problem
}

/// What the app is doing, as far as the user needs to know.
public enum Activity: Sendable, Equatable {
    case idle
    case listening(handsFree: Bool)
    case transcribing
    case rewriting(RewriteMode, isSlow: Bool)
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
    /// The mode of the AI key, while it is in use.
    public var badge: String?

    public init(
        pose: Pose, message: String, showsLevel: Bool, live: LiveText? = nil, hint: String? = nil, badge: String? = nil
    ) {
        self.pose = pose
        self.message = message
        self.showsLevel = showsLevel
        self.live = live
        self.hint = hint
        self.badge = badge
    }

    /// Nil when nothing should be on screen. Notices always show, because they say what went wrong.
    public static func on(
        _ activity: Activity, keyName: String, showsCharacter: Bool, live: LiveText = LiveText(),
        mode: RewriteMode? = nil
    ) -> Presentation? {
        switch activity {
        case .notice(let message): return Presentation(pose: .problem, message: message, showsLevel: false)
        case .idle: return nil
        case .listening, .transcribing, .rewriting: guard showsCharacter else { return nil }
        }
        if case .rewriting(let mode, let isSlow) = activity {
            return Presentation(
                pose: .writing, message: mode == .translate ? L("กำลังแปล", "Translating") : L("กำลังเรียบเรียง", "Rewriting"), showsLevel: false,
                hint: isSlow ? L("กด Esc เพื่อยกเลิก", "Press Esc to cancel") : nil, badge: mode.name)
        }
        if case .listening(let handsFree) = activity {
            let message = handsFree
                ? L("แตะ \(keyName) เมื่อพูดจบ", "Tap \(keyName) when you are done")
                : L("ปล่อย \(keyName) เมื่อพูดจบ", "Let go of \(keyName) when you are done")
            return Presentation(
                pose: .listening, message: message, showsLevel: true, live: live.isEmpty ? nil : live,
                hint: live.isEmpty ? nil : message, badge: mode?.name)
        }
        return Presentation(pose: .writing, message: L("กำลังเขียน", "Writing"), showsLevel: false, badge: mode?.name)
    }
}
