import Foundation
import Testing
@testable import ZabuCore

@Suite struct UserSettingsTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "zabu-\(UUID().uuidString)")
    private var url: URL { folder.appending(path: "settings.json") }

    @Test func learnAddsAliasToExistingTerm() {
        var s = UserSettings()
        s.vocabulary = [.init(term: "Stripe", aliases: ["skype"])]
        s.learn(.init(heard: "สไตร", wanted: "stripe"))
        #expect(s.vocabulary == [.init(term: "Stripe", aliases: ["skype", "สไตร"])])
    }
    @Test func learnCreatesTerm() {
        var s = UserSettings()
        s.learn(.init(heard: "versatile", wanted: "Vercel"))
        #expect(s.vocabulary == [.init(term: "Vercel", aliases: ["versatile"])])
    }
    @Test func learnTwiceDoesNotDuplicate() {
        var s = UserSettings()
        s.learn(.init(heard: "skype", wanted: "Stripe"))
        s.learn(.init(heard: "Skype", wanted: "Stripe"))
        #expect(s.vocabulary == [.init(term: "Stripe", aliases: ["skype"])])
    }
    @Test func undoingABuiltInTermKeepsTheSpokenWord() {
        var s = UserSettings()
        s.learn(.init(heard: "class", wanted: "คลาส"), replacements: [.init(heard: "คลาส", wanted: "class")])
        let vocabulary = Vocabulary(
            user: s.vocabulary, builtIn: [.init(term: "class", aliases: ["คลาส"])], disabledBuiltIn: [])
        #expect(vocabulary.apply(to: "เรียนคลาสนี้") == "เรียนคลาสนี้")
    }
    @Test func correctingALearnedTermChangesWhatWasHeard() {
        var s = UserSettings()
        s.learn(.init(heard: "skype", wanted: "Stripe"))
        s.learn(.init(heard: "Stripe", wanted: "Skype"), replacements: [.init(heard: "skype", wanted: "Stripe")])
        #expect(s.vocabulary == [.init(term: "Skype", aliases: ["skype"])])
    }
    @Test func newestCorrectionWins() {
        var s = UserSettings()
        s.learn(.init(heard: "skype", wanted: "Stripe"))
        s.learn(.init(heard: "skype", wanted: "Slack"))
        #expect(s.vocabulary == [.init(term: "Slack", aliases: ["skype"])])
    }
    @Test func settingsRoundTrip() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var s = UserSettings()
        s.changeHotkey(to: .combo(keyCode: 49, carbonModifiers: 2048))
        s.mode = .fast
        s.disabledBuiltIn = ["cache"]
        s.learn(.init(heard: "skype", wanted: "Stripe"))
        let store = SettingsStore(url: url)
        try store.save(s)
        #expect(store.load() == s)
    }
    @Test func olderFileKeepsWordsAndTurnsCharacterOn() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(#"{"vocabulary":[{"term":"Stripe","aliases":["skype"]}]}"#.utf8).write(to: url)
        let s = SettingsStore(url: url).load()
        #expect(s.showsCharacter && s.movesWithVoice && s.showsLiveText && s.barPosition == .bottom)
        #expect(s.vocabulary == [.init(term: "Stripe", aliases: ["skype"])])
    }
    @Test func aBadPositionDoesNotLoseTaughtWords() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(#"{"barPosition":{"x":"left"},"vocabulary":[{"term":"Stripe","aliases":["skype"]}]}"#.utf8).write(to: url)
        let s = SettingsStore(url: url).load()
        #expect(s.barPosition == .bottom && s.vocabulary.count == 1)
    }
    @Test func olderFileGetsTheAIDefaults() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(#"{"hotkey":{"fn":{}},"vocabulary":[{"term":"Stripe","aliases":["skype"]}]}"#.utf8).write(to: url)
        let s = SettingsStore(url: url).load()
        #expect(s.rewriteMode == .prompt && s.politeEnding == .none && s.keepsHistory && s.historyDays == 30)
        // ⌥F5 needs the mic key to be Zabu's.
        #expect(s.hotkey == .fn && s.aiHotkey == .aiDefault(besides: .fn))
        #expect(UserSettings().aiHotkey == .optionMicKey)
    }
    @Test func unreadableAISettingsDoNotLoseTaughtWords() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(#"{"aiHotkey":7,"rewriteMode":"klingon","politeEnding":"x","vocabulary":[{"term":"Stripe","aliases":["skype"]}]}"#.utf8).write(to: url)
        let s = SettingsStore(url: url).load()
        #expect(s.aiHotkey == .optionMicKey && s.rewriteMode == .prompt && s.vocabulary.count == 1)
    }
    @Test func theAIKeyFollowsTheTalkKeyUntilItIsChosen() {
        let space = Hotkey.combo(keyCode: 49, carbonModifiers: 2048 | 512), own = Hotkey.combo(keyCode: 97, carbonModifiers: 0)
        var s = UserSettings()
        s.changeHotkey(to: .fn)
        #expect(s.hotkey == .fn && s.aiHotkey == space)
        s.changeHotkey(to: .micKey)
        #expect(s.aiHotkey == .optionMicKey)
        s.aiHotkey = own
        s.changeHotkey(to: .fn)
        #expect(s.aiHotkey == own)
        // The talk key wins when both would be the same.
        s.changeHotkey(to: own)
        #expect(s.hotkey == own && s.aiHotkey == space)
        s.changeHotkey(to: space)
        #expect(s.aiHotkey != space)
    }
    @Test func characterSwitchesAreSaved() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var s = UserSettings()
        s.showsCharacter = false
        s.movesWithVoice = false
        s.showsLiveText = false
        s.barPosition = BarPosition(x: 0.2, y: 0.7)
        try SettingsStore(url: url).save(s)
        #expect(SettingsStore(url: url).load() == s)
    }
    @Test func countsOnlyWordsTheUserTaught() {
        var s = UserSettings()
        #expect(s.learnedWordCount == 0)
        s.vocabulary = [.init(term: "branch", aliases: ["บาส", "บรานช์"]), .init(term: "Redux", aliases: ["รีดัก"])]
        #expect(s.learnedWordCount == 3)
    }
    @Test func missingFileGivesDefaults() {
        let s = SettingsStore(url: url).load()
        #expect(s == UserSettings())
        #expect(s.hotkey == .micKey && s.mode == .accurate && !s.micKeyConsent && s.removeFillers && !s.useDevVocabulary)
    }
    @Test func corruptFileGivesDefaultsAndKeepsBackup() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: url)
        #expect(SettingsStore(url: url).load() == UserSettings())
        let backup = try Data(contentsOf: folder.appending(path: "settings.corrupt.json"))
        #expect(backup == Data("not json".utf8))
    }
    @Test func missingKeysKeepOtherValues() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(#"{"mode":"fast","futureKey":1}"#.utf8).write(to: url)
        var expected = UserSettings()
        expected.mode = .fast
        #expect(SettingsStore(url: url).load() == expected)
    }

    // MARK: Boosting

    private let dev = [VocabularyEntry(term: "commit", aliases: ["คอมมิต"]), VocabularyEntry(term: "push", aliases: ["พุช"])]

    @Test func olderFileTurnsBoostingOnAndOffIsKept() throws {
        #expect(try JSONDecoder().decode(UserSettings.self, from: Data(#"{"mode":"fast"}"#.utf8)).boostsWords)
        var settings = UserSettings()
        settings.boostsWords = false
        #expect(try !JSONDecoder().decode(UserSettings.self, from: JSONEncoder().encode(settings)).boostsWords)
    }
    @Test func listensForTheWordsThatAreOn() {
        var settings = UserSettings()
        settings.useDevVocabulary = true
        settings.vocabulary = [.init(term: "Redux", aliases: ["รีดัก"])]
        settings.disabledBuiltIn = ["push"]
        #expect(settings.wordsToListenFor(dev: dev)?.map(\.term) == ["Redux", "commit"])
        settings.useDevVocabulary = false
        #expect(settings.wordsToListenFor(dev: dev)?.map(\.term) == ["Redux"])
        settings.vocabulary = []
        #expect(settings.wordsToListenFor(dev: dev) == nil)
    }
    @Test func listensForNothingWhenSwitchedOff() {
        var settings = UserSettings()
        settings.useDevVocabulary = true
        settings.boostsWords = false
        #expect(settings.wordsToListenFor(dev: dev) == nil)
    }
    @Test func countsTheWordsThatDoNotFit() {
        var settings = UserSettings()
        settings.useDevVocabulary = true
        #expect(settings.wordsLeftOut(dev: dev) == 0)
        settings.vocabulary = (1...149).map { .init(term: "w\($0)", aliases: ["a\($0)"]) }
        #expect(settings.wordsLeftOut(dev: dev) == 1)
    }
}
