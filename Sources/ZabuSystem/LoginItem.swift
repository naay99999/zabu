import ServiceManagement

public enum LoginItemStatus: Sendable {
    case off, on
    /// Turned on, but the user has switched it off in System Settings.
    case needsApproval
}

/// Opening the app when the user logs in. macOS keeps the setting, not the app.
@MainActor public protocol LoginItem: AnyObject {
    var status: LoginItemStatus { get }
    func set(_ on: Bool) throws
}

@MainActor public final class SystemLoginItem: LoginItem {
    public init() {}

    public var status: LoginItemStatus {
        switch SMAppService.mainApp.status {
        case .enabled: .on
        case .requiresApproval: .needsApproval
        default: .off
        }
    }

    public func set(_ on: Bool) throws {
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }

    public static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
