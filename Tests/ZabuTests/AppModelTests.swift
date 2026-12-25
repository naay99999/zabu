import AppKit
import SwiftUI
import Testing
import ZabuCore
import ZabuSpeech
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

@Suite(.language(.thai)) @MainActor struct AppModelTests {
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

    // MARK: AI key

    @Test func theAIKeyMustDifferFromTheTalkKey() {
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(folder: folder, loginItem: login)
        let before = model.settings.aiHotkey
        model.chooseAIKey(model.settings.hotkey)
        #expect(model.aiHotkeyProblem == "ปุ่มนี้ใช้พูดอยู่แล้ว" && model.settings.aiHotkey == before)
    }

    @Test func startsWithoutModelsAndDownloadsNothing() async {
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(folder: folder, loginItem: login)
        await model.speech.refresh()
        await model.rewriting.refresh()
        await model.translating.refresh()
        for downloads in [model.speech, model.rewriting, model.translating] {
            #expect(downloads.status == .missing && downloads.state == .idle)
        }
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "Models").path))
    }

    @Test func everyModeKnowsItsModel() {
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(folder: folder, loginItem: login)
        #expect(model.downloads(for: .translate) === model.translating)
        for mode in RewriteMode.allCases where mode != .translate { #expect(model.downloads(for: mode) === model.rewriting) }
    }

    @Test func oneDownloadAtATime() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        // A file where the models belong makes the download fail before it reaches the network.
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data().write(to: folder.appending(path: "Models"))
        let model = AppModel(folder: folder, loginItem: login)
        model.rewriting.start()
        #expect(model.rewriting.isRunning && model.translating.isBlocked() && !model.rewriting.isBlocked())
        model.translating.start()
        #expect(model.translating.state == .idle)
        while model.rewriting.isRunning { try await Task.sleep(for: .milliseconds(5)) }
        #expect(!model.translating.isBlocked())
        model.translating.start()
        #expect(model.translating.isRunning)
        while model.translating.isRunning { try await Task.sleep(for: .milliseconds(5)) }
    }

    @Test func deletingAModelStopsOnlyWhatNeedsIt() {
        #expect(AppModel.needsTranslator(.translate) && !AppModel.needsTranslator(.prompt) && !AppModel.needsTranslator(nil))
        #expect(AppModel.needsRewriter(.polite) && !AppModel.needsRewriter(.translate) && !AppModel.needsRewriter(nil))
    }

    // MARK: Examples

    @Test func examplesStayAcrossStartsAndReachTheModel() {
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(folder: folder, loginItem: login)
        let mine = RewriteExample(mode: .formal, spoken: "ก", written: "ข")
        model.remember(mine)
        #expect(model.examples == [mine] && !model.examplesNotSaved)
        #expect(model.examplesForNextRun(.formal, .none) == [mine] && model.examplesForNextRun(.prompt, .none).isEmpty)
        // The history is something else.
        model.deleteAllHistory()
        let next = AppModel(folder: folder, loginItem: login)
        #expect(next.examples.map(\.id) == [mine.id] && next.examplesForNextRun(.formal, .none).map(\.id) == [mine.id])
        next.forgetExample(mine.id)
        #expect(next.examples.isEmpty && next.examplesForNextRun(.formal, .none).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "examples.json").path))
    }

    @Test(arguments: [
        ("ข ใหม่", nil), ("ข", "ยังไม่ได้แก้อะไร"), (" ข\n", "ยังไม่ได้แก้อะไร"), (" ", "ข้อความว่างใช้เป็นตัวอย่างไม่ได้"),
        (String(repeating: "ก", count: 501), "ยาวเกิน 500 ตัวอักษร ใช้เป็นตัวอย่างไม่ได้"),
    ] as [(String, String?)])
    func saysWhyAResultCannotBeAnExample(edited: String, problem: String?) {
        #expect(ExampleView.problem(spoken: "ก", result: "ข", edited: edited) == problem)
    }

    @Test func deletingTheHistorySaysThatExamplesStay() {
        #expect(!HistorySettings.warning("กู้คืนไม่ได้", hasExamples: false).contains("ตัวอย่าง"))
        #expect(HistorySettings.warning("กู้คืนไม่ได้", hasExamples: true).contains("ลบได้ในแท็บปุ่ม AI"))
    }

    @Test func aLongDictationCannotBeAnExample() {
        #expect(ExampleView.problem(spoken: String(repeating: "ก", count: 501), result: "ข", edited: "ค") != nil)
    }

    @Test func examplesThatCannotBeSavedAreMentioned() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(folder: folder, loginItem: login)
        try? FileManager.default.removeItem(at: folder)
        try Data().write(to: folder)
        model.remember(RewriteExample(mode: .formal, spoken: "ก", written: "ข"))
        #expect(model.examplesNotSaved && model.examples.count == 1)
        try FileManager.default.removeItem(at: folder)
        model.forgetAllExamples()
        #expect(!model.examplesNotSaved && model.examples.isEmpty)
    }

    @Test func quittingTriesAgainToSaveExamples() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(folder: folder, loginItem: login)
        try? FileManager.default.removeItem(at: folder)
        try Data().write(to: folder)
        model.remember(RewriteExample(mode: .formal, spoken: "ก", written: "ข"))
        try FileManager.default.removeItem(at: folder)
        model.shutDown()
        #expect(AppModel(folder: folder, loginItem: login).examples.map(\.spoken) == ["ก"])
    }

    @Test func onlyDeletingAllExamplesRemovesADamagedFile() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: folder.appending(path: "examples.json"))
        let model = AppModel(folder: folder, loginItem: login)
        let mine = RewriteExample(mode: .formal, spoken: "ก", written: "ข")
        model.remember(mine)
        model.forgetExample(mine.id)
        #expect(model.examplesAreSetAside)
        model.forgetAllExamples()
        #expect(!model.examplesAreSetAside)
    }

    @Test func politeExamplesShowTheirEnding() {
        func label(_ mode: RewriteMode, _ ending: PoliteEnding) -> String {
            RewriteExample(mode: mode, ending: ending, spoken: "ก", written: "ข").label
        }
        #expect(label(.polite, .khrap) == "สุภาพ · ครับ" && label(.polite, .kha) == "สุภาพ · ค่ะ")
        #expect(label(.polite, .none) == "สุภาพ" && label(.casual, .khrap) == RewriteMode.casual.name)
    }

    // MARK: Start

    @Test func startingDoesNotWaitForTheModel() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        for file in ModelManifest.visaiOffline.files {
            let url = folder.appending(path: "Models/visai-offline").appending(path: file.path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: url.path, contents: nil)
            // Sparse, so it takes no space.
            let handle = try FileHandle(forWritingTo: url)
            try handle.truncate(atOffset: UInt64(file.size))
            try handle.close()
        }
        let model = AppModel(folder: folder, loginItem: login)
        await model.start()
        // The setup window can open now.
        #expect(model.speech.status == .ready && model.wordsUpdate == nil)
        await model.loadSpeech()
        #expect(model.wordsUpdate != nil)
    }

    /// ⌥ with the mic key exists only while the mic key is Zabu's.
    @Test func theMicKeyWithOptionCannotBeTheTalkKey() {
        let model = AppModel(folder: folder, loginItem: login)
        let before = model.settings.hotkey
        model.choose(.optionMicKey)
        #expect(model.settings.hotkey == before && model.hotkeyProblem != nil)
        model.chooseAIKey(.optionMicKey)
        #expect(model.aiHotkeyProblem != nil)
    }

    // MARK: History

    private func entry(_ text: String) -> HistoryEntry { HistoryEntry(transcript: text) }
    private var historyFile: URL { folder.appending(path: "history.json") }

    @Test func remembersEntriesAcrossStarts() async {
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(folder: folder, loginItem: login)
        model.remember(entry("หนึ่ง"))
        model.remember(entry("สอง"))
        #expect(model.history.map(\.transcript) == ["สอง", "หนึ่ง"])
        await model.historySaving?.value
        let again = AppModel(folder: folder, loginItem: login)
        #expect(again.history.map(\.transcript) == ["สอง", "หนึ่ง"])
        again.delete(again.history[0].id)
        await again.historySaving?.value
        #expect(AppModel(folder: folder, loginItem: login).history.map(\.transcript) == ["หนึ่ง"])
        again.deleteAllHistory()
        await again.historySaving?.value
        #expect(again.history.isEmpty && !FileManager.default.fileExists(atPath: historyFile.path))
    }

    @Test(arguments: [true, false]) func turningHistoryOffStopsNewEntries(deletes: Bool) async {
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(folder: folder, loginItem: login)
        model.remember(entry("เก่า"))
        model.setKeepsHistory(false, deleteExisting: deletes)
        model.remember(entry("ใหม่"))
        await model.historySaving?.value
        #expect(model.history.map(\.transcript) == (deletes ? [] : ["เก่า"]))
        #expect(AppModel(folder: folder, loginItem: login).history.count == (deletes ? 0 : 1))
    }

    @Test func aHistoryThatCannotBeSavedIsKeptInMemory() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data().write(to: folder)
        let model = AppModel(folder: folder, loginItem: login)
        model.remember(entry("ยังเห็นอยู่"))
        await model.historySaving?.value
        #expect(model.historyNotSaved && model.history.count == 1)
        try FileManager.default.removeItem(at: folder)
        model.remember(entry("อีกอัน"))
        await model.historySaving?.value
        #expect(!model.historyNotSaved)
    }

    @Test func shorteningTheLimitForgetsOldEntries() async {
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(folder: folder, loginItem: login)
        model.remember(HistoryEntry(date: .now.addingTimeInterval(-10 * 86_400), transcript: "เก่า"))
        model.remember(entry("ใหม่"))
        model.update { $0.historyDays = 7 }
        #expect(model.history.map(\.transcript) == ["ใหม่"])
        await model.historySaving?.value
    }

    @Test func aDamagedHistoryIsMentionedUntilEverythingIsDeleted() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: historyFile)
        let model = AppModel(folder: folder, loginItem: login)
        #expect(model.historyIsSetAside && model.hasStoredHistory && model.history.isEmpty)
        model.deleteAllHistory()
        #expect(!model.historyIsSetAside && !model.hasStoredHistory)
        await model.historySaving?.value
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "history.corrupt.json").path))
    }

    @Test func deletingTheLastEntryKeepsADamagedHistory() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: historyFile)
        let model = AppModel(folder: folder, loginItem: login)
        let new = entry("ก")
        model.remember(new)
        model.delete(new.id)
        await model.historySaving?.value
        #expect(model.historyIsSetAside && model.history.isEmpty)
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "history.corrupt.json").path))
    }

    @Test func oldEntriesAreForgottenWhileTheAppKeepsRunning() async {
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(folder: folder, loginItem: login)
        model.remember(entry("เก่า"))
        model.setKeepsHistory(false, deleteExisting: false)
        model.forgetOldHistory(now: .now.addingTimeInterval(29 * 86_400))
        #expect(model.history.count == 1)
        model.forgetOldHistory(now: .now.addingTimeInterval(31 * 86_400))
        #expect(model.history.isEmpty)
        await model.historySaving?.value
        #expect(!FileManager.default.fileExists(atPath: historyFile.path))
    }

    @Test func deletingAlsoForgetsTheLatestText() async {
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(folder: folder, loginItem: login)
        model.remember(entry("ก"))
        #expect(model.lastEntry?.text == "ก")
        model.delete(model.history[0].id)
        #expect(model.lastEntry == nil)
        model.remember(entry("ข"))
        model.deleteAllHistory()
        #expect(model.lastEntry == nil)
        await model.historySaving?.value
    }

    @Test func quittingRightAfterDeletingLeavesNothing() {
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(folder: folder, loginItem: login)
        model.remember(entry("ลับ"))
        model.deleteAllHistory()
        model.shutDown()
        #expect(!FileManager.default.fileExists(atPath: historyFile.path))
    }

    // MARK: Boosting

    @Test func theEngineFollowsTheWordLists() async {
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(folder: folder, loginItem: login)
        func terms() async -> [String]? {
            await model.wordsUpdate?.value
            return await model.engine.listenedWords?.map(\.term)
        }
        await model.loadSpeech()
        #expect(await terms() == nil)
        model.update { $0.useDevVocabulary = true }
        #expect(await terms()?.count == model.devVocabulary.count)
        model.update { $0.learn(Correction(heard: "รีดัก", wanted: "Reduxx")) }
        #expect(await terms()?.first == "Reduxx")
        model.update { $0.disabledBuiltIn = ["commit"] }
        #expect(await terms()?.contains("commit") == false)
        model.update { $0.vocabulary = [] }
        #expect(await terms()?.contains("Reduxx") == false)
        model.update { $0.boostsWords = false }
        #expect(await terms() == nil)
        model.update { $0.boostsWords = true }
        #expect(await terms()?.isEmpty == false)
    }
}
