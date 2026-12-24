import Foundation
import Observation
import ZabuCore

/// Where somebody is on the way from the checklist to the summary, and what Zabu heard on it.
@MainActor @Observable final class PracticeSession {
    enum Page { case checklist, practice, comfort, ai, summary }
    enum Kind {
        case firstRun
        /// Opened from the settings: only the sentences.
        case again

        var pages: [Page] { self == .firstRun ? [.checklist, .practice, .comfort, .ai, .summary] : [.practice, .summary] }
    }

    private let model: AppModel
    private let kind: Kind
    private(set) var page: Page
    private(set) var index = 0
    /// Only kept until the next sentence.
    private(set) var heard: HistoryEntry?
    private(set) var result: PracticeResult?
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

    var sentence: PracticeSentence { PracticeSentence.all[index] }
    /// Every sentence was read and had its terms right.
    var heardEverything: Bool { right.count == PracticeSentence.all.count }

    /// Takes the next dictation, if it is meant for this window.
    func receiver() -> ((HistoryEntry) -> Void)? {
        guard page == .practice || page == .ai, isFront() else { return nil }
        let page = page, index = index
        return { [weak self] entry in
            // The user may have moved on in the meantime.
            guard let self, self.page == page, self.index == index else { return }
            show(entry)
        }
    }

    private func show(_ entry: HistoryEntry) {
        forgetHeard()
        heard = entry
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
        let pages = kind.pages
        if let position = pages.firstIndex(of: page), position + 1 < pages.count { page = pages[position + 1] }
    }

    private func forgetHeard() {
        heard = nil
        result = nil
        rejected = []
    }
}
