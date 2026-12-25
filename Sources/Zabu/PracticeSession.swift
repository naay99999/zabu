import Foundation
import Observation
import ZabuCore
import ZabuSystem

/// Where somebody is on the way from the checklist to the summary, and what Zabu heard on it.
@MainActor @Observable final class PracticeSession {
    enum Page { case checklist, hello, tryOut, style, practice, comfort, ai, summary }
    enum Kind {
        case firstRun
        /// Opened from the settings: only the sentences.
        case again
        /// Opened from the menu, for somebody who wants to see again how it works.
        case howTo

        var pages: [Page] {
            switch self {
            case .firstRun: [.checklist, .hello, .tryOut, .style, .practice, .comfort, .ai, .summary]
            case .again: [.practice, .summary]
            case .howTo: [.hello, .tryOut, .summary]
            }
        }
    }

    private let model: AppModel
    let kind: Kind
    private(set) var page: Page
    private(set) var index = 0
    /// Only kept until the next sentence.
    private(set) var heard: HistoryEntry?
    private(set) var result: PracticeResult?
    /// Why nothing was heard. Stays until the next try, unlike the notice in the bar.
    private(set) var problem: String?
    /// The key that has arrived here. Registering a key does not prove that this keyboard can send it.
    private var testedKey: Hotkey?
    /// What is in the pretend chat.
    var draft = ""
    /// Whether the cursor is in the pretend chat.
    var isInField = false
    /// Something was said without the cursor in the chat.
    private(set) var missedField = false
    /// Heard forms the user does not want Zabu to remember.
    var rejected: Set<String> = []
    private(set) var learned: [Correction] = []
    private var right: Set<Int> = []
    /// Whether the user is looking at the window with this session.
    @ObservationIgnored var isFront: () -> Bool = { false }

    init(model: AppModel, kind: Kind) {
        self.model = model
        self.kind = kind
        page = kind.pages[0]
    }

    /// Practice is about words written in English, so it is left out for people who want them in Thai.
    var pages: [Page] { kind.pages.filter { $0 != .practice || kind == .again || model.settings.useDevVocabulary } }
    var pageNumber: Int { (pages.firstIndex(of: page) ?? 0) + 1 }
    var sentence: PracticeSentence { PracticeSentence.all[index] }
    /// Every sentence was read and had its terms right.
    var heardEverything: Bool { right.count == PracticeSentence.all.count }

    var keyWorks: Bool { model.hotkeyIsActive && testedKey == model.settings.hotkey }

    /// Whether a press of the talk key was only meant to see if it works.
    func takesKeyTest() -> Bool {
        guard page == .checklist, isFront() else { return false }
        testedKey = model.settings.hotkey
        return true
    }

    /// Takes the next dictation, if it is meant for this window.
    func receiver() -> DictationReceiver? {
        guard [.hello, .tryOut, .practice, .ai].contains(page), isFront() else { return nil }
        let page = page, index = index
        // The user may have moved on in the meantime.
        func isStillHere(_ session: PracticeSession) -> Bool { session.page == page && session.index == index }
        return DictationReceiver { [weak self] entry in
            if let self, isStillHere(self) { show(entry) }
        } fail: { [weak self] message in
            guard let self, isStillHere(self) else { return }
            forgetHeard()
            problem = message
        }
    }

    private func show(_ entry: HistoryEntry) {
        forgetHeard()
        heard = entry
        if page == .tryOut {
            if isInField { draft += (draft.isEmpty ? "" : " ") + entry.text } else { missedField = true }
        }
        guard page == .practice else { return }
        let result = sentence.judge(transcript: entry.transcript, replacements: entry.replacements, dev: model.devVocabulary)
        self.result = result
        if result == .correct || result == .otherWords { right.insert(index) }
    }

    func retry() { forgetHeard() }

    func learnAndContinue() {
        if case .misheard(let corrections) = result {
            let wanted = corrections.filter { !rejected.contains($0.heard) }
            model.update { settings in for correction in wanted { settings.learn(correction) } }
            learned += wanted.filter { !learned.contains($0) }
        }
        next()
    }

    /// The next sentence, or the next page after the last one.
    func next() {
        guard page == .practice, index + 1 < PracticeSentence.all.count else { return skipPage() }
        forgetHeard()
        index += 1
    }

    func skipPage() {
        forgetHeard()
        let pages = pages
        if let position = pages.firstIndex(of: page), position + 1 < pages.count { page = pages[position + 1] }
    }

    /// Past everything that can be left out, but not past how to use Zabu.
    func skipToSummary() {
        forgetHeard()
        page = .summary
    }

    private func forgetHeard() {
        problem = nil
        missedField = false
        heard = nil
        result = nil
        rejected = []
    }
}
