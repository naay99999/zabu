import Foundation

public enum EngineMode: String, Codable, Sendable, CaseIterable {
    case accurate
    case fast
}

public struct UserSettings: Codable, Sendable, Equatable {
    public var hotkey: Hotkey = .micKey
    /// The user agreed that the mic key stops opening Dictation and Siri while Zabu runs.
    public var micKeyConsent = false
    public var mode: EngineMode = .accurate
    public var removeFillers = true
    /// Writes words from the bundled list in English: "จอง class โยคะ" instead of "จองคลาสโยคะ". The model itself writes
    /// them in Thai, which is what most people expect.
    public var useDevVocabulary = false
    public var disabledBuiltIn: Set<String> = []
    public var vocabulary: [VocabularyEntry] = []
    public var showsCharacter = true
    public var movesWithVoice = true
    public var showsLiveText = true
    public var barPosition = BarPosition.bottom
    public var aiHotkey: Hotkey = .optionMicKey
    /// The last one used.
    public var rewriteMode: RewriteMode = .prompt
    public var politeEnding: PoliteEnding = .none
    public var keepsHistory = true
    public var historyDays = 30
    /// Listens for the words on the lists with a second model.
    public var boostsWords = true

    /// How many heard forms the user has taught, not counting the bundled list.
    public var learnedWordCount: Int { vocabulary.reduce(0) { $0 + $1.aliases.count } }

    /// Nil when there is nothing to listen for.
    public func wordsToListenFor(dev: [VocabularyEntry]) -> [ListenedWord]? {
        guard boostsWords else { return nil }
        let words = WordList.words(user: vocabulary, builtIn: useDevVocabulary ? dev : [], disabledBuiltIn: disabledBuiltIn)
        return words.isEmpty ? nil : words
    }
    /// How many words of the lists are too many to listen for.
    public func wordsLeftOut(dev: [VocabularyEntry]) -> Int {
        let mine = Set(vocabulary.map { $0.term.lowercased() })
        let others = useDevVocabulary
            ? dev.filter { !disabledBuiltIn.contains($0.term) && !mine.contains($0.term.lowercased()) } : []
        return max(0, mine.count + others.count - WordList.limit)
    }

    public init() {}

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hotkey = try c.decodeIfPresent(Hotkey.self, forKey: .hotkey) ?? hotkey
        micKeyConsent = try c.decodeIfPresent(Bool.self, forKey: .micKeyConsent) ?? micKeyConsent
        mode = try c.decodeIfPresent(EngineMode.self, forKey: .mode) ?? mode
        removeFillers = try c.decodeIfPresent(Bool.self, forKey: .removeFillers) ?? removeFillers
        useDevVocabulary = try c.decodeIfPresent(Bool.self, forKey: .useDevVocabulary) ?? useDevVocabulary
        disabledBuiltIn = try c.decodeIfPresent(Set<String>.self, forKey: .disabledBuiltIn) ?? disabledBuiltIn
        vocabulary = try c.decodeIfPresent([VocabularyEntry].self, forKey: .vocabulary) ?? vocabulary
        showsCharacter = try c.decodeIfPresent(Bool.self, forKey: .showsCharacter) ?? showsCharacter
        movesWithVoice = try c.decodeIfPresent(Bool.self, forKey: .movesWithVoice) ?? movesWithVoice
        showsLiveText = try c.decodeIfPresent(Bool.self, forKey: .showsLiveText) ?? showsLiveText
        // Not worth losing the taught words over.
        barPosition = (try? c.decodeIfPresent(BarPosition.self, forKey: .barPosition)) ?? barPosition
        aiHotkey = (try? c.decodeIfPresent(Hotkey.self, forKey: .aiHotkey)) ?? .aiDefault(besides: hotkey)
        if aiHotkey == .optionMicKey || aiHotkey == hotkey { aiHotkey = .aiDefault(besides: hotkey) }
        rewriteMode = (try? c.decodeIfPresent(RewriteMode.self, forKey: .rewriteMode)) ?? rewriteMode
        politeEnding = (try? c.decodeIfPresent(PoliteEnding.self, forKey: .politeEnding)) ?? politeEnding
        keepsHistory = (try? c.decodeIfPresent(Bool.self, forKey: .keepsHistory)) ?? keepsHistory
        boostsWords = (try? c.decodeIfPresent(Bool.self, forKey: .boostsWords)) ?? boostsWords
        historyDays = (try? c.decodeIfPresent(Int.self, forKey: .historyDays)) ?? historyDays
    }

    /// The AI key moves along as long as it is the default one, and never equals the talk key.
    public mutating func changeHotkey(to new: Hotkey) {
        let followed = aiHotkey == .aiDefault(besides: hotkey)
        hotkey = new
        if followed || aiHotkey == new || aiHotkey == .optionMicKey { aiHotkey = .aiDefault(besides: new) }
    }

    /// Remembers a correction made to text the vocabulary had already changed.
    public mutating func learn(_ correction: Correction, replacements: [Correction]) {
        for heard in Self.asHeard(correction, replacements: replacements) { learn(heard) }
    }

    /// The vocabulary sees the model's own words, so those are what must be remembered.
    public static func asHeard(_ correction: Correction, replacements: [Correction]) -> [Correction] {
        let exact = Set(replacements.filter { $0.wanted == correction.heard }.map(\.heard))
        if !exact.isEmpty { return exact.sorted().map { Correction(heard: $0, wanted: correction.wanted) } }
        let heard = replacements.reduce(correction.heard) { $0.replacingOccurrences(of: $1.wanted, with: $1.heard) }
        return [Correction(heard: heard, wanted: correction.wanted)]
    }

    /// Remembers a correction. A heard form belongs to one term only, so the newest correction wins.
    public mutating func learn(_ correction: Correction) {
        let heard = correction.heard.lowercased()
        let wanted = correction.wanted.lowercased()
        if let owner = vocabulary.first(where: { $0.aliases.contains { $0.lowercased() == heard } }) {
            if owner.term.lowercased() == wanted { return }
            for i in vocabulary.indices {
                vocabulary[i].aliases.removeAll { $0.lowercased() == heard }
            }
            vocabulary.removeAll { $0.aliases.isEmpty }
        }
        if let i = vocabulary.firstIndex(where: { $0.term.lowercased() == wanted }) {
            vocabulary[i].aliases.append(correction.heard)
        } else {
            vocabulary.append(VocabularyEntry(term: correction.wanted, aliases: [correction.heard]))
        }
    }
}

public final class SettingsStore: Sendable {
    private let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// Never fails: an unreadable file is set aside as `settings.corrupt.json` and defaults are used.
    public func load() -> UserSettings {
        guard let data = try? Data(contentsOf: url) else { return UserSettings() }
        if let settings = try? JSONDecoder().decode(UserSettings.self, from: data) { return settings }
        let backup = url.deletingLastPathComponent().appending(path: "settings.corrupt.json")
        try? FileManager.default.removeItem(at: backup)
        try? FileManager.default.moveItem(at: url, to: backup)
        return UserSettings()
    }

    public func save(_ settings: UserSettings) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(settings).write(to: url, options: .atomic)
    }
}
