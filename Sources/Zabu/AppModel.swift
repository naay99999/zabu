import AppKit
import Observation
import ZabuCore
import ZabuRewrite
import ZabuSpeech
import ZabuSystem

/// Owns every long-lived part of the app and keeps them in step with the settings.
@MainActor @Observable final class AppModel {
    enum SettingsTab { case general, ai, words, models, history }

    let controller: DictationController
    let devVocabulary = (try? DevVocabulary.load()) ?? []

    private(set) var settings: UserSettings
    let speech: ModelDownloads
    let rewriting: ModelDownloads
    let translating: ModelDownloads
    var settingsTab = SettingsTab.general
    private(set) var hasMicrophone = false
    private(set) var hasAccessibility = false
    private(set) var hotkeyIsActive = false
    private(set) var aiHotkeyIsActive = false
    var hotkeyProblem: String?
    private(set) var aiHotkeyProblem: String?
    /// Newest first.
    private(set) var history: [HistoryEntry]
    private(set) var historyNotSaved = false
    /// A history that could not be read is still on disk.
    private(set) var historyIsSetAside: Bool
    var hasStoredHistory: Bool { !history.isEmpty || historyIsSetAside }
    /// Stays available with the history turned off.
    private(set) var lastEntry: HistoryEntry?
    /// AI results the user corrected, oldest first.
    private(set) var examples: [RewriteExample]
    private(set) var examplesNotSaved = false
    private(set) var examplesAreSetAside: Bool
    /// Until it worked.
    @ObservationIgnored private var forgetsSetAside = false
    /// The latest change works now but will be gone after a restart.
    private(set) var settingsNotSaved = false
    private(set) var loginItemStatus: LoginItemStatus
    private(set) var loginItemFailed = false

    @ObservationIgnored private let loginItem: any LoginItem

    @ObservationIgnored private let settingsStore: SettingsStore
    @ObservationIgnored private let historyStore: HistoryStore
    @ObservationIgnored private let exampleStore: ExampleStore
    @ObservationIgnored private(set) var historySaving: Task<Void, Never>?
    @ObservationIgnored private var historyIsUnsaved = false
    /// Stays set, in case it did not work the first time.
    @ObservationIgnored private var forgetsOldHistoryFile = false
    @ObservationIgnored private var historyVersion = 0
    /// Called when the user needs to see the models page.
    @ObservationIgnored var showModels: (() -> Void)?
    /// The practice window that is open, which gets what is said while it is in front.
    @ObservationIgnored weak var practice: PracticeSession?
    @ObservationIgnored private let visai: VisaiEngine
    @ObservationIgnored let engine: BoostingEngine
    @ObservationIgnored private(set) var wordsUpdate: Task<Void, Never>?
    @ObservationIgnored private let rewriter: RewriterPair
    @ObservationIgnored private let recorder = AudioRecorder()
    @ObservationIgnored private let character: CharacterPanel
    @ObservationIgnored private let positionPicker = PositionPicker()
    @ObservationIgnored private let hotkeys = HotkeyCenter()
    @ObservationIgnored private let remapper = KeyRemapper()

    var isSetUp: Bool { hasMicrophone && hasAccessibility && speech.status == .ready && hotkeyIsActive }

    init(folder: URL = .applicationSupportDirectory.appending(path: "Zabu"), loginItem: any LoginItem = SystemLoginItem()) {
        self.loginItem = loginItem
        loginItemStatus = loginItem.status
        let settingsStore = SettingsStore(url: folder.appending(path: "settings.json"))
        let settings = settingsStore.load()
        let store = ModelStore(root: folder.appending(path: "Models"), manifest: .visaiOffline)
        let visai = VisaiEngine(modelDirectory: store.modelDirectory, compiledCache: store.compiledCache, mode: settings.mode)
        let engine = BoostingEngine(base: visai)
        self.settingsStore = settingsStore
        self.settings = settings
        self.visai = visai
        self.engine = engine
        speech = ModelDownloads(store: store)
        let historyStore = HistoryStore(url: folder.appending(path: "history.json"))
        self.historyStore = historyStore
        let loaded = historyStore.load(days: settings.historyDays)
        history = loaded.entries
        historyIsSetAside = loaded.isSetAside
        exampleStore = ExampleStore(url: folder.appending(path: "examples.json"))
        let examples = exampleStore.load()
        self.examples = examples
        examplesAreSetAside = exampleStore.hasSetAside

        let typhoon = ModelStore(
            root: folder.appending(path: "Models"), folder: "typhoon2.5-4b", keepsCompiledCopy: false, manifest: .typhoon)
        let rewriting = ModelDownloads(store: typhoon)
        self.rewriting = rewriting
        let chinda = ModelStore(
            root: folder.appending(path: "Models"), folder: "chindamt-4b", keepsCompiledCopy: false, manifest: .chinda)
        let translating = ModelDownloads(store: chinda)
        self.translating = translating
        let rewriter = RewriterPair(
            rewriter: RewriterHost(TyphoonRewriter(modelDirectory: typhoon.modelDirectory)),
            translator: RewriterHost(ChindaTranslator(modelDirectory: chinda.modelDirectory)),
            canRewrite: { await rewriting.status == .ready })
        self.rewriter = rewriter

        // The controller reads the settings of a model that does not exist yet, so it goes through a box.
        let current = Box(settings), known = Box(examples)
        settingsBox = current
        exampleBox = known
        controller = DictationController(
            engine: engine, recorder: recorder, inserter: TextInserter(), settings: { current.value },
            rewriter: rewriter, rewriterStatus: { ($0 == .translate ? translating : rewriting).status == .ready ? .ready : .missing },
            examples: { known.value.fitting($0, ending: $1) })

        character = CharacterPanel(stage: CharacterStage { [controller] in controller.level() })

        recorder.onInterrupted = { [controller] in controller.interrupted($0) }
        hotkeys.onPress = { [weak self] in self?.press($0, at: $1) }
        hotkeys.onRelease = { [controller] in controller.release($0, at: $1) }
        hotkeys.onEscape = { [controller] in controller.cancel() }
        hotkeys.onFnChord = { [controller] in controller.usedInShortcut() }
        controller.onActivityChange = { [hotkeys, positionPicker] isActive in
            hotkeys.setEscapeEnabled(isActive)
            // The real bar takes over from the sample.
            if isActive { positionPicker.close() }
        }
        controller.onNotice = { CharacterPanel.announce($0) }
        controller.onEntry = { [weak self] in self?.remember($0) }
        controller.receiver = { [weak self] in self?.practice?.receiver() }
        controller.onRewriterMissing = { [weak self] in self?.showModels?() }
        speech.onReady = { [weak self] in await self?.loadSpeech() }
        speech.willDelete = { [controller, engine, visai] in
            controller.unload()
            await engine.unload()
            await visai.unload()
        }
        rewriting.willDelete = { [controller] in
            if Self.needsRewriter(controller.activeMode) { controller.cancel() }
            await rewriter.unload()
        }
        translating.willDelete = { [controller] in
            if Self.needsTranslator(controller.activeMode) { controller.cancel() }
            await rewriter.unload()
        }
        let models = [speech, rewriting, translating]
        for downloads in models {
            downloads.isBlocked = { [unowned downloads] in models.contains { $0 !== downloads && $0.isRunning } }
        }
        applyBarSettings()
        character.prepare()
        character.follow { [weak self] in self?.presentation }
    }

    static func needsRewriter(_ mode: RewriteMode?) -> Bool { mode != nil && mode != .translate }
    static func needsTranslator(_ mode: RewriteMode?) -> Bool { mode == .translate }

    func downloads(for mode: RewriteMode) -> ModelDownloads { mode == .translate ? translating : rewriting }

    private var presentation: Presentation? {
        .on(
            controller.activity,
            keyName: Shortcut.shortName(of: controller.activeMode == nil ? settings.hotkey : settings.aiHotkey),
            showsCharacter: settings.showsCharacter, live: controller.liveText, mode: controller.activeMode)
    }

    private func applyBarSettings() {
        character.stage.movesWithVoice = settings.movesWithVoice
        character.position = settings.barPosition
    }

    func choose(_ position: BarPosition) {
        // The latest choice wins over a sample bar that is still open.
        positionPicker.discard()
        update { $0.barPosition = position }
    }

    /// Lets the user drag a sample bar to where it should appear.
    func pickBarPosition() {
        positionPicker.show(at: settings.barPosition, owner: NSApp.keyWindow) { [weak self] position in
            self?.update { $0.barPosition = position }
        }
    }

    private final class Box<Value> {
        var value: Value
        init(_ value: Value) { self.value = value }
    }
    @ObservationIgnored private let settingsBox: Box<UserSettings>
    @ObservationIgnored private let exampleBox: Box<[RewriteExample]>

    /// Everything except loading the model, which can take a while.
    func start() async {
        refreshPermissions()
        activateHotkey()
        activateAIKey()
        Task.detached { ThaiWords.preload() }
        Task { [weak self] in
            while let self {
                forgetOldHistory(now: .now)
                try? await Task.sleep(for: .seconds(3600))
            }
        }
        await rewriting.refresh()
        await translating.refresh()
        await speech.refresh()
    }

    func loadSpeech() async {
        updateListenedWords()
        await controller.load()
        if controller.isLoaded { await speech.discardSources() }
    }

    /// Gives the mic key back. Safe to call more than once.
    func shutDown() {
        controller.cancel()
        positionPicker.close()
        remapper.restore()
        if settingsNotSaved { try? settingsStore.save(settings) }
        // An older version that is still being saved can no longer replace this one.
        if examplesNotSaved { try? saveExamples() }
        if historyIsUnsaved { try? historyStore.save(history, version: historyVersion + 1, forgetsSetAside: forgetsOldHistoryFile) }
    }

    func update(_ change: (inout UserSettings) -> Void) {
        var updated = settings
        change(&updated)
        guard updated != settings else { return }
        let modeChanged = updated.mode != settings.mode, daysChanged = updated.historyDays != settings.historyDays
        let previous = settings
        settings = updated
        settingsBox.value = updated
        applyBarSettings()
        do {
            try settingsStore.save(updated)
            settingsNotSaved = false
        } catch {
            settingsNotSaved = true
        }
        if daysChanged { forgetOldHistory(now: .now) }
        if updated.wordsToListenFor(dev: devVocabulary) != previous.wordsToListenFor(dev: devVocabulary) {
            updateListenedWords()
        }
        if modeChanged { Task { [visai] in await visai.setMode(updated.mode) } }
    }

    /// One update after the other, so the engine ends up with the latest words.
    private func updateListenedWords() {
        let words = settings.wordsToListenFor(dev: devVocabulary), previous = wordsUpdate
        wordsUpdate = Task { [engine] in
            await previous?.value
            await engine.setWords(words)
        }
    }

    // MARK: Hotkey

    func press(_ purpose: Purpose, at time: TimeInterval) {
        // While somebody tries out the key it does not record. A recording that is going on can still be ended.
        if purpose == .dictate, !controller.isActive, practice?.takesKeyTest() == true { return }
        controller.press(purpose, at: time)
    }

    /// Switches keys and keeps the previous one when the new one is not available.
    func choose(_ hotkey: Hotkey) {
        // Without the mic key as the talk key it would never arrive.
        guard hotkey != .optionMicKey else {
            hotkeyProblem = Self.describe(HotkeyError.unsupported)
            return
        }
        let previous = settings
        // The new key may be the one the AI key has now.
        try? hotkeys.register(nil, for: .rewrite)
        update {
            $0.changeHotkey(to: hotkey)
            if hotkey == .micKey { $0.micKeyConsent = true }
        }
        if !activateHotkey() {
            let problem = hotkeyProblem
            update { $0 = previous }
            activateHotkey()
            hotkeyProblem = problem
        }
        activateAIKey()
    }

    func chooseAIKey(_ hotkey: Hotkey) {
        guard hotkey != settings.hotkey else {
            aiHotkeyProblem = L("ปุ่มนี้ใช้พูดอยู่แล้ว", "This key is already used for dictation")
            return
        }
        guard hotkey != .optionMicKey || hotkeyIsActive && settings.hotkey == .micKey else {
            aiHotkeyProblem = Self.describe(HotkeyError.unsupported)
            return
        }
        let previous = settings.aiHotkey
        update { $0.aiHotkey = hotkey }
        if !activateAIKey() {
            let problem = aiHotkeyProblem
            update { $0.aiHotkey = previous }
            activateAIKey()
            aiHotkeyProblem = problem
        }
    }

    /// A problem here never affects the talk key.
    @discardableResult private func activateAIKey() -> Bool {
        aiHotkeyProblem = nil
        let hotkey = settings.aiHotkey
        // ⌥F5 exists only once the mic key is Zabu's.
        if hotkey == .optionMicKey, !(hotkeyIsActive && settings.hotkey == .micKey) {
            try? hotkeys.register(nil, for: .rewrite)
            aiHotkeyIsActive = false
            return true
        }
        do {
            try hotkeys.register(hotkey, for: .rewrite)
            aiHotkeyIsActive = true
            return true
        } catch {
            aiHotkeyProblem = Self.describe(error)
            aiHotkeyIsActive = false
            return false
        }
    }

    private static func describe(_ error: any Error) -> String {
        switch error {
        case KeyRemap.Failure.conflict: L("มีแอปอื่นเปลี่ยนการทำงานของปุ่มไมค์ไว้แล้ว เลือกปุ่มอื่นแทน", "Another app has changed the mic key. Choose a different key.")
        case HotkeyError.accessibilityRequired: L("ต้องให้ซาบูพิมพ์แทนคุณ (Accessibility) ก่อน จึงใช้ปุ่ม Fn ได้", "Let Zabu type for you (Accessibility) first to use the Fn key")
        case HotkeyError.unavailable: L("ปุ่มนี้ถูกแอปอื่นใช้อยู่ เลือกปุ่มอื่นแทน", "Another app uses this key. Choose a different one.")
        default: L("ตั้งปุ่มนี้ไม่ได้ เลือกปุ่มอื่นแทน", "This key cannot be used. Choose a different one.")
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
            try hotkeys.register(hotkey, for: .dictate)
            // Also clears a mapping left behind by a crash.
            if hotkey != .micKey { remapper.restore() }
            hotkeyIsActive = true
            return true
        } catch {
            hotkeyProblem = Self.describe(error)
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
            if accessibility, settings.aiHotkey == .fn, !aiHotkeyIsActive { activateAIKey() }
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

    /// For release checks: whether this copy of the app has everything that ships inside it.
    func selfTestResources() async -> Bool {
        let frames = try? await EdgeModel().frames([Float](repeating: 0, count: 16000))
        let isGood = frames?.pieces == 2049 && (try? EdgeModel.pieces().count) == 2048 && !devVocabulary.isEmpty
            && Bundle.main.url(forResource: "THIRD-PARTY", withExtension: "txt") != nil
        print("resources", isGood ? "ok" : "failed")
        return isGood
    }

    /// For release checks: rewrites one made-up sentence with the files and shaders this copy of the app would use.
    func selfTestRewriting() async -> Bool {
        let started = ContinuousClock.now
        let result = try? await rewriter.rewrite(RewriteRequest(text: "ช่วยแก้ เอ่อ file login หน่อย", mode: .prompt))
        let isGood = result?.text.contains("login") == true
        print(isGood ? "ok" : "failed", ContinuousClock.now - started)
        return isGood
    }

    // MARK: Examples

    func remember(_ example: RewriteExample) { changeExamples { $0.remember(example) } }
    func forgetExample(_ id: RewriteExample.ID) { changeExamples { $0.removeAll { $0.id == id } } }
    func forgetAllExamples() {
        forgetsSetAside = true
        changeExamples { $0 = [] }
    }
    func examplesForNextRun(_ mode: RewriteMode, _ ending: PoliteEnding) -> [RewriteExample] {
        exampleBox.value.fitting(mode, ending: ending)
    }

    private func changeExamples(_ change: (inout [RewriteExample]) -> Void) {
        change(&examples)
        exampleBox.value = examples
        examplesNotSaved = (try? saveExamples()) == nil
        examplesAreSetAside = exampleStore.hasSetAside
    }

    private func saveExamples() throws {
        if forgetsSetAside { try exampleStore.deleteAll() }
        forgetsSetAside = false
        try exampleStore.save(examples)
    }

    // MARK: History

    func remember(_ entry: HistoryEntry) {
        lastEntry = entry
        guard settings.keepsHistory else { return }
        changeHistory { $0 = ([entry] + $0).recent(days: settings.historyDays, now: .now) }
    }

    func delete(_ id: HistoryEntry.ID) {
        if lastEntry?.id == id { lastEntry = nil }
        changeHistory { $0.removeAll { $0.id == id } }
    }

    func deleteAllHistory() {
        lastEntry = nil
        historyIsSetAside = false
        forgetsOldHistoryFile = true
        changeHistory { $0 = [] }
    }

    /// The limit also holds while the app keeps running and nothing new is said.
    func forgetOldHistory(now: Date) {
        let recent = history.recent(days: settings.historyDays, now: now)
        if recent.count < history.count { changeHistory { $0 = recent } }
        if historyIsSetAside { historyIsSetAside = historyStore.keepsBackup(days: settings.historyDays, now: now) }
    }

    func setKeepsHistory(_ on: Bool, deleteExisting: Bool) {
        update { $0.keepsHistory = on }
        if deleteExisting { deleteAllHistory() }
    }

    /// Saves in the background, one version after the other.
    private func changeHistory(_ change: (inout [HistoryEntry]) -> Void) {
        change(&history)
        historyIsUnsaved = true
        historyVersion += 1
        let entries = history, version = historyVersion, previous = historySaving, forgets = forgetsOldHistoryFile
        historySaving = Task { [historyStore] in
            await previous?.value
            let isSaved = await Task.detached {
                (try? historyStore.save(entries, version: version, forgetsSetAside: forgets)) != nil
            }.value
            historyNotSaved = !isSaved
            if isSaved, entries == history { historyIsUnsaved = false }
        }
    }
}
