import Foundation
import Testing
import ZabuCore
@testable import Zabu

@Suite(.language(.thai)) @MainActor struct PracticeSessionTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "zabu-\(UUID().uuidString)")

    private func make(_ kind: PracticeSession.Kind = .again) -> (AppModel, PracticeSession) {
        let model = AppModel(folder: folder)
        let session = PracticeSession(model: model, kind: kind)
        session.isFront = { true }
        model.practice = session
        return (model, session)
    }
    private func cleanUp() { try? FileManager.default.removeItem(at: folder) }
    private func say(_ entry: HistoryEntry, to session: PracticeSession) throws {
        let receive = try #require(session.receiver())
        receive(entry)
    }
    private let misheard = HistoryEntry(transcript: "สร้างบ้านใหม่แล้ว push ขึ้น GitHub")

    @Test func onlyThePracticePagesReceive() throws {
        defer { cleanUp() }
        let (model, session) = make(.firstRun)
        func receives() -> Bool { model.controller.receiver?() != nil }
        #expect(session.page == .checklist && !receives())
        session.skipPage()
        #expect(session.page == .practice && receives())
        session.isFront = { false }
        #expect(!receives())
        session.isFront = { true }
        session.skipPage()
        #expect(session.page == .comfort && !receives())
        session.skipPage()
        #expect(session.page == .ai && receives())
        session.skipPage()
        #expect(session.page == .summary && !receives())
        model.practice = nil
        #expect(!receives())
    }

    @Test func aLateResultDoesNotReachTheNextSentence() throws {
        defer { cleanUp() }
        let (_, session) = make()
        let receive = try #require(session.receiver())
        session.next()
        receive(misheard)
        #expect(session.heard == nil && session.result == nil)
    }

    @Test func confirmedWordsAreSavedAtOnce() throws {
        defer { cleanUp() }
        let (model, session) = make()
        try say(misheard, to: session)
        #expect(session.heard == misheard)
        #expect(session.result == .misheard([Correction(heard: "บ้าน", wanted: "branch")]))
        session.learnAndContinue()
        #expect(model.settings.vocabulary == [VocabularyEntry(term: "branch", aliases: ["บ้าน"])])
        #expect(AppModel(folder: folder).settings.vocabulary == model.settings.vocabulary)
        #expect(session.learned == [Correction(heard: "บ้าน", wanted: "branch")])
        #expect(session.index == 1 && session.heard == nil && session.result == nil && session.rejected.isEmpty)
        // Stays out of the history.
        #expect(model.history.isEmpty && model.lastEntry == nil)
    }

    @Test func untickedWordsAreNotSaved() throws {
        defer { cleanUp() }
        let (model, session) = make()
        try say(misheard, to: session)
        session.rejected = ["บ้าน"]
        session.learnAndContinue()
        #expect(model.settings.vocabulary.isEmpty && session.learned.isEmpty)
        #expect(session.index == 1 && session.rejected.isEmpty)
    }

    @Test func retryKeepsTheSentence() throws {
        defer { cleanUp() }
        let (_, session) = make()
        session.next()
        try say(misheard, to: session)
        session.retry()
        #expect(session.index == 1 && session.heard == nil && session.result == nil)
    }

    @Test func pagesInOrder() {
        defer { cleanUp() }
        let (_, first) = make(.firstRun)
        first.next()
        #expect(first.page == .practice && first.index == 0)
        for _ in 1..<PracticeSentence.all.count { first.next() }
        #expect(first.page == .practice && first.index == 5)
        first.next()
        #expect(first.page == .comfort)
        first.next()
        first.next()
        #expect(first.page == .summary)
        first.next()
        #expect(first.page == .summary)

        let (_, again) = make()
        #expect(again.page == .practice)
        again.next()
        again.skipPage()
        #expect(again.page == .summary)
    }

    @Test func praisesOnlyWhenEverySentenceWasRight() throws {
        defer { cleanUp() }
        let (_, all) = make()
        for sentence in PracticeSentence.all {
            try say(HistoryEntry(transcript: sentence.text), to: all)
            all.next()
        }
        #expect(all.page == .summary && all.heardEverything)
        let (_, some) = make()
        try say(HistoryEntry(transcript: PracticeSentence.all[0].text), to: some)
        some.skipPage()
        #expect(!some.heardEverything)
    }

    @Test func theAIPageOnlyShowsWhatCameOut() throws {
        defer { cleanUp() }
        let (_, session) = make(.firstRun)
        for _ in 0..<3 { session.skipPage() }
        try say(HistoryEntry(transcript: "ส่งงานวันจันทร์ เอ้ย วันอังคาร", rewrite: "ส่งงานวันอังคาร", mode: .prompt), to: session)
        #expect(session.heard?.rewrite == "ส่งงานวันอังคาร" && session.result == nil)
    }

    /// Teaching บ้าน as a name changes it in every sentence, so that takes a decision.
    @Test func anOrdinaryWordStartsUnticked() {
        func starts(_ heard: String, _ wanted: String, _ replacements: [Correction] = []) -> Bool {
            CorrectionView.isChosenAtFirst(Correction(heard: heard, wanted: wanted), replacements: replacements)
        }
        #expect(!starts("บ้าน", "Baan"))
        #expect(starts("บ้าน", "branch"))
        #expect(starts("skype", "Stripe"))
        // Counted as the model heard it.
        #expect(!starts("Bass", "Baas", [Correction(heard: "บาส", wanted: "Bass")]))
    }
}
