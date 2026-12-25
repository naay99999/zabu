import Foundation
import Testing
import ZabuCore
@testable import Zabu

@Suite(.language(.thai)) @MainActor struct PracticeSessionTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "zabu-\(UUID().uuidString)")

    private func make(_ kind: PracticeSession.Kind = .again) -> (AppModel, PracticeSession) {
        let model = AppModel(folder: folder)
        model.update { $0.useDevVocabulary = true }
        let session = PracticeSession(model: model, kind: kind)
        session.isFront = { true }
        model.practice = session
        return (model, session)
    }
    private func cleanUp() { try? FileManager.default.removeItem(at: folder) }
    private func say(_ entry: HistoryEntry, to session: PracticeSession) throws {
        let receive = try #require(session.receiver())
        receive.take(entry)
    }
    private let misheard = HistoryEntry(transcript: "จองคล้าซโยคะแล้วดู package ที่คุ้มสุด")

    @Test func onlyThePracticePagesReceive() throws {
        defer { cleanUp() }
        let (model, session) = make(.firstRun)
        func receives() -> Bool { model.controller.receiver?() != nil }
        #expect(session.page == .checklist && !receives())
        session.skipPage()
        #expect(session.page == .hello && receives())
        session.skipPage()
        #expect(session.page == .tryOut && receives())
        session.skipPage()
        #expect(session.page == .style && !receives())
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
        receive.take(misheard)
        receive.fail("ไม่ได้ยินเสียงพูด")
        #expect(session.problem == nil)
        #expect(session.heard == nil && session.result == nil)
    }

    @Test func confirmedWordsAreSavedAtOnce() throws {
        defer { cleanUp() }
        let (model, session) = make()
        try say(misheard, to: session)
        #expect(session.heard == misheard)
        #expect(session.result == .misheard([Correction(heard: "คล้าซ", wanted: "class")]))
        session.learnAndContinue()
        #expect(model.settings.vocabulary == [VocabularyEntry(term: "class", aliases: ["คล้าซ"])])
        #expect(AppModel(folder: folder).settings.vocabulary == model.settings.vocabulary)
        #expect(session.learned == [Correction(heard: "คล้าซ", wanted: "class")])
        #expect(session.index == 1 && session.heard == nil && session.result == nil && session.rejected.isEmpty)
        // Stays out of the history.
        #expect(model.history.isEmpty && model.lastEntry == nil)
    }

    @Test func untickedWordsAreNotSaved() throws {
        defer { cleanUp() }
        let (model, session) = make()
        try say(misheard, to: session)
        session.rejected = ["คล้าซ"]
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
        for page in [PracticeSession.Page.hello, .tryOut, .style, .practice] {
            first.next()
            #expect(first.page == page && first.index == 0)
        }
        for _ in 1..<PracticeSentence.all.count { first.next() }
        #expect(first.page == .practice && first.index == PracticeSentence.all.count - 1)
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
        while session.page != .ai { session.skipPage() }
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

    @Test func theChatOnlyGetsTextWithTheCursorInIt() throws {
        defer { cleanUp() }
        let (model, session) = make(.firstRun)
        while session.page != .tryOut { session.skipPage() }
        try say(HistoryEntry(transcript: "ก๋วยเตี๋ยว"), to: session)
        #expect(session.draft.isEmpty && session.missedField)
        session.isInField = true
        try say(HistoryEntry(transcript: "ก๋วยเตี๋ยว"), to: session)
        #expect(session.draft == "ก๋วยเตี๋ยว" && !session.missedField)
        #expect(model.history.isEmpty && model.lastEntry == nil)
    }

    @Test func aProblemStaysUntilTheNextTry() throws {
        defer { cleanUp() }
        let (_, session) = make()
        let receive = try #require(session.receiver())
        receive.fail("ไม่ได้ยินเสียงพูด")
        #expect(session.problem == "ไม่ได้ยินเสียงพูด" && session.heard == nil)
        try say(misheard, to: session)
        #expect(session.problem == nil && session.heard == misheard)
    }

    @Test func theKeyIsOnlyTriedOutOnTheChecklistInFront() {
        defer { cleanUp() }
        let (_, session) = make(.firstRun)
        #expect(session.takesKeyTest())
        // Pressed, but not registered in this test.
        #expect(!session.keyWorks)
        session.isFront = { false }
        #expect(!session.takesKeyTest())
        session.isFront = { true }
        session.skipPage()
        #expect(!session.takesKeyTest())
    }

    @Test func skippingTheSetupStillShowsHowToUseIt() {
        defer { cleanUp() }
        let (_, session) = make(.firstRun)
        session.skipToSummary()
        #expect(session.page == .summary)
    }

    @Test func theHowToLeavesOutSetupAndPractice() {
        defer { cleanUp() }
        let (_, session) = make(.howTo)
        #expect(session.page == .hello && session.pageNumber == 1)
        session.next()
        #expect(session.page == .tryOut)
        session.next()
        #expect(session.page == .summary && session.pageNumber == 3)
    }

    @Test func plainWritingLeavesOutPractice() {
        defer { cleanUp() }
        let (model, session) = make(.firstRun)
        while session.page != .style { session.skipPage() }
        #expect(session.pages.count == 8)
        model.update { $0.useDevVocabulary = false }
        #expect(session.pages.count == 7)
        session.next()
        #expect(session.page == .comfort)
    }
}
