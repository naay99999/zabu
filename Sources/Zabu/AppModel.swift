import AppKit
import Observation
import ZabuCore
import ZabuSpeech
import ZabuSystem

/// Owns every long-lived part of the app and keeps them in step with the settings.
@MainActor @Observable final class AppModel {
    enum Download: Equatable {
        case idle
        case running(Double)
        case failed(String)
    }

    let controller: DictationController
    let devVocabulary = (try? DevVocabulary.load()) ?? []

    private(set) var settings: UserSettings
    private(set) var download = Download.idle
    private(set) var modelStatus = ModelStore.Status.missing
    private(set) var hasMicrophone = false
    private(set) var hasAccessibility = false
    private(set) var hotkeyIsActive = false
    var hotkeyProblem: String?
    /// The latest change works now but will be gone after a restart.
    private(set) var settingsNotSaved = false
    private(set) var loginItemStatus: LoginItemStatus
    private(set) var loginItemFailed = false

    @ObservationIgnored private let loginItem: any LoginItem

    @ObservationIgnored private let settingsStore: SettingsStore
    @ObservationIgnored private let store: ModelStore
    @ObservationIgnored private let engine: VisaiEngine
    @ObservationIgnored private let recorder = AudioRecorder()
    @ObservationIgnored private let character: CharacterPanel
    @ObservationIgnored private let positionPicker = PositionPicker()
    @ObservationIgnored private let hotkeys = HotkeyCenter()
    @ObservationIgnored private let remapper = KeyRemapper()
    @ObservationIgnored private var downloadTask: Task<Void, Never>?

    var isSetUp: Bool { hasMicrophone && hasAccessibility && modelStatus == .ready && hotkeyIsActive }
    var modelSize: Int64 { store.manifest.totalSize }

    init(folder: URL = .applicationSupportDirectory.appending(path: "Zabu"), loginItem: any LoginItem = SystemLoginItem()) {
        self.loginItem = loginItem
        loginItemStatus = loginItem.status
        let settingsStore = SettingsStore(url: folder.appending(path: "settings.json"))
        let settings = settingsStore.load()
        let store = ModelStore(root: folder.appending(path: "Models"), manifest: .visaiOffline)
        let engine = VisaiEngine(modelDirectory: store.modelDirectory, compiledCache: store.compiledCache, mode: settings.mode)
        self.settingsStore = settingsStore
        self.settings = settings
        self.store = store
        self.engine = engine

        // The controller reads the settings of a model that does not exist yet, so it goes through a box.
        let current = SettingsBox(settings)
        settingsBox = current
        controller = DictationController(
            engine: engine, recorder: recorder, inserter: TextInserter(), settings: { current.value })

        character = CharacterPanel(stage: CharacterStage { [controller] in controller.level() })

        recorder.onInterrupted = { [controller] in controller.interrupted($0) }
        hotkeys.onPress = { [controller] in controller.press(at: $0) }
        hotkeys.onRelease = { [controller] in controller.release(at: $0) }
        hotkeys.onEscape = { [controller] in controller.cancel() }
        hotkeys.onFnChord = { [controller] in controller.usedInShortcut() }
        controller.onActivityChange = { [hotkeys, positionPicker] isActive in
            hotkeys.setEscapeEnabled(isActive)
            // The real bar takes over from the sample.
            if isActive { positionPicker.close() }
        }
        controller.onNotice = { CharacterPanel.announce($0) }
        applyBarSettings()
        character.prepare()
        character.follow { [weak self] in self?.presentation }
    }

    private var presentation: Presentation? {
        .on(
            controller.activity, keyName: Shortcut.shortName(of: settings.hotkey),
            showsCharacter: settings.showsCharacter, live: controller.liveText)
    }

    private func applyBarSettings() {
        character.stage.movesWithVoice = settings.movesWithVoice
        character.position = settings.barPosition
    }

    /// Lets the user drag a sample bar to where it should appear.
    func pickBarPosition() {
        positionPicker.show(at: settings.barPosition, owner: NSApp.keyWindow) { [weak self] position in
            self?.update { $0.barPosition = position }
        }
    }

    private final class SettingsBox {
        var value: UserSettings
        init(_ value: UserSettings) { self.value = value }
    }
    @ObservationIgnored private let settingsBox: SettingsBox

    func start() async {
        refreshPermissions()
        activateHotkey()
        modelStatus = await store.status()
        if modelStatus == .ready { await controller.load() }
    }

    /// Gives the mic key back. Safe to call more than once.
    func shutDown() {
        controller.cancel()
        remapper.restore()
        if settingsNotSaved { try? settingsStore.save(settings) }
    }

    func update(_ change: (inout UserSettings) -> Void) {
        var updated = settings
        change(&updated)
        guard updated != settings else { return }
        let modeChanged = updated.mode != settings.mode
        settings = updated
        settingsBox.value = updated
        applyBarSettings()
        do {
            try settingsStore.save(updated)
            settingsNotSaved = false
        } catch {
            settingsNotSaved = true
        }
        if modeChanged { Task { [engine] in await engine.setMode(updated.mode) } }
    }

    // MARK: Hotkey

    /// Switches keys and keeps the previous one when the new one is not available.
    func choose(_ hotkey: Hotkey) {
        let previous = settings
        update {
            $0.hotkey = hotkey
            if hotkey == .micKey { $0.micKeyConsent = true }
        }
        if !activateHotkey() {
            let problem = hotkeyProblem
            update { $0 = previous }
            activateHotkey()
            hotkeyProblem = problem
        }
    }

    @discardableResult private func activateHotkey() -> Bool {
        hotkeyProblem = nil
        let hotkey = settings.hotkey
        // The mic key is only taken over after the user agreed to it.
        if hotkey == .micKey, !settings.micKeyConsent {
            hotkeyIsActive = false
            return false
        }
        do {
            if hotkey == .micKey { try remapper.apply() }
            try hotkeys.register(hotkey)
            // Also clears a mapping left behind by a crash.
            if hotkey != .micKey { remapper.restore() }
            hotkeyIsActive = true
            return true
        } catch KeyRemap.Failure.conflict {
            hotkeyProblem = "มีแอปอื่นเปลี่ยนการทำงานของปุ่มไมค์ไว้แล้ว เลือกปุ่มอื่นแทน"
        } catch HotkeyError.accessibilityRequired {
            hotkeyProblem = "ปุ่ม Fn ต้องได้รับสิทธิ์ Accessibility ก่อน"
        } catch HotkeyError.unavailable {
            hotkeyProblem = "ปุ่มนี้ถูกแอปอื่นใช้อยู่ เลือกปุ่มอื่นแทน"
        } catch {
            hotkeyProblem = "ตั้งปุ่มนี้ไม่ได้ เลือกปุ่มอื่นแทน"
        }
        if hotkey == .micKey { remapper.restore() }
        hotkeyIsActive = false
        return false
    }

    // MARK: Login

    func setOpensAtLogin(_ on: Bool) {
        // Registering also throws when only the user's approval is missing, so the status decides what went wrong.
        try? loginItem.set(on)
        refreshLoginItem()
        loginItemFailed = on ? loginItemStatus == .off : loginItemStatus != .off
    }

    func refreshLoginItem() {
        loginItemStatus = loginItem.status
        loginItemFailed = false
    }

    // MARK: Permissions

    func refreshPermissions() {
        hasMicrophone = Permissions.microphone == .authorized
        let accessibility = Permissions.accessibility
        if accessibility != hasAccessibility {
            hasAccessibility = accessibility
            if accessibility, settings.hotkey == .fn, !hotkeyIsActive { activateHotkey() }
        }
    }

    func requestMicrophone() async {
        if Permissions.microphone == .notDetermined {
            _ = await Permissions.requestMicrophone()
        } else {
            openPrivacySettings("Privacy_Microphone")
        }
        refreshPermissions()
    }

    func requestAccessibility() {
        Permissions.requestAccessibility()
    }

    private func openPrivacySettings(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }

    // MARK: Model

    func startDownload() {
        guard downloadTask == nil else { return }
        download = .running(0)
        let total = Double(modelSize)
        let (progress, continuation) = AsyncStream.makeStream(of: Int64.self, bufferingPolicy: .bufferingNewest(1))
        downloadTask = Task {
            let display = Task {
                for await bytes in progress { download = .running(Double(bytes) / total) }
            }
            do {
                try await store.download { continuation.yield($0) }
                continuation.finish()
                await display.value
                download = .idle
            } catch {
                continuation.finish()
                await display.value
                download = Task.isCancelled ? .idle : .failed(Self.describe(error))
            }
            downloadTask = nil
            modelStatus = await store.status()
            if modelStatus == .ready { await controller.load() }
        }
    }

    func cancelDownload() {
        downloadTask?.cancel()
    }

    func deleteModel() async {
        controller.unload()
        await engine.unload()
        do {
            try await store.delete()
            download = .idle
        } catch {
            download = .failed("ลบโมเดลไม่สำเร็จ")
        }
        modelStatus = await store.status()
    }

    private static func describe(_ error: any Error) -> String {
        switch error {
        case ModelStoreError.checksumMismatch: "ไฟล์ที่ดาวน์โหลดเสียหาย กดดาวน์โหลดอีกครั้ง"
        case ModelStoreError.notEnoughDisk(let needed):
            "พื้นที่ว่างไม่พอ ต้องมีอย่างน้อย \(needed.formatted(.byteCount(style: .file)))"
        case ModelStoreError.http(let status): "เซิร์ฟเวอร์ตอบกลับผิดพลาด (\(status)) ลองใหม่ภายหลัง"
        default: "ดาวน์โหลดไม่สำเร็จ ตรวจอินเทอร์เน็ตแล้วลองใหม่ ระบบจะทำต่อจากเดิม"
        }
    }
}
