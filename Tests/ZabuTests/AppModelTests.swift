import AppKit
import SwiftUI
import Testing
import ZabuCore
import ZabuSystem
@testable import Zabu

@MainActor private final class FakeLoginItem: LoginItem {
    var status = LoginItemStatus.off
    var fails = false, needsApproval = false
    func set(_ on: Bool) throws {
        if needsApproval { status = .needsApproval }
        if fails || needsApproval { throw CocoaError(.featureUnsupported) }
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
    @Test func waitingForApprovalIsNotAFailure() {
        let model = AppModel(folder: folder, loginItem: login)
        login.needsApproval = true
        model.setOpensAtLogin(true)
        #expect(model.loginItemStatus == .needsApproval && !model.loginItemFailed)
    }
    @Test func sampleBarCanBeDraggedWithoutActivatingTheApp() throws {
        let view = NSHostingView(rootView: SampleBar(done: {}, cancel: {}))
        view.frame.size = view.fittingSize
        view.layoutSubtreeIfNeeded()
        // The bar is in a window that never becomes key, so every click on it is a first click.
        for x in [0.15, 0.4, 0.9] {
            let point = NSPoint(x: view.frame.width * x, y: view.frame.midY)
            let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.contentView = view
            let event = try #require(NSEvent.mouseEvent(
                with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            #expect(view.acceptsFirstMouse(for: event), "at \(x)")
        }
    }
    @Test func noticesALoginItemChangedInSystemSettings() {
        let model = AppModel(folder: folder, loginItem: login)
        login.status = .needsApproval
        model.refreshLoginItem()
        #expect(model.loginItemStatus == .needsApproval)
    }
}
