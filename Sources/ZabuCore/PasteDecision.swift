import Darwin

/// Whether text may be pasted, or should only be left on the clipboard.
public enum PasteDecision: Sendable, Equatable {
    case paste
    case clipboardOnly(Reason)

    public enum Reason: Sendable, Equatable {
        case noAccessibility
        case secureField
        /// Another app is in front than the one the user was dictating into.
        case appChanged
    }

    public static func decide(trusted: Bool, secureField: Bool, targetPID: pid_t?, frontmostPID: pid_t?) -> PasteDecision {
        if !trusted { return .clipboardOnly(.noAccessibility) }
        guard let targetPID, targetPID == frontmostPID else { return .clipboardOnly(.appChanged) }
        return secureField ? .clipboardOnly(.secureField) : .paste
    }
}
