import Foundation
import Testing
import ZabuCore
import ZabuSystem
@testable import Zabu

@MainActor private final class FakeLoginItem: LoginItem {
    var status = LoginItemStatus.off
    var fails = false
    func set(_ on: Bool) throws {
        if fails { throw CocoaError(.featureUnsupported) }
        status = on ? .on : .off
    }
}

@Suite @MainActor struct AppModelTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "zabu-\(UUID().uuidString)")
    private let login = FakeLoginItem()

    @Test func saysWhenSettingsCannotBeSaved() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        // A file where the folder belongs makes saving fail.
        try Data().write(to: folder)
        let model = AppModel(folder: folder, loginItem: login)
        model.update { $0.showsLiveText = false }
        #expect(model.settingsNotSaved && !model.settings.showsLiveText)
        try FileManager.default.removeItem(at: folder)
        model.update { $0.showsLiveText = true }
        #expect(!model.settingsNotSaved)
    }
    @Test func opensAtLogin() {
        let model = AppModel(folder: folder, loginItem: login)
        #expect(model.loginItemStatus == .off)
        model.setOpensAtLogin(true)
        #expect(model.loginItemStatus == .on && login.status == .on)
        login.fails = true
        model.setOpensAtLogin(false)
        // Shows what the system says, not what was asked for.
        #expect(model.loginItemStatus == .on && model.loginItemFailed)
    }
    @Test func noticesALoginItemChangedInSystemSettings() {
        let model = AppModel(folder: folder, loginItem: login)
        login.status = .needsApproval
        model.refreshLoginItem()
        #expect(model.loginItemStatus == .needsApproval)
    }
}
