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
        s.hotkey = .combo(keyCode: 49, carbonModifiers: 2048)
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
        #expect(s.hotkey == .micKey && s.mode == .accurate && !s.micKeyConsent && s.removeFillers && s.useDevVocabulary)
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
}
