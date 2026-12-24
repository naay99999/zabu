import Testing
@testable import ZabuCore

@Suite struct WordListTests {
    private func entries(_ terms: String...) -> [VocabularyEntry] { terms.map { .init(term: $0, aliases: ["คำ" + $0]) } }

    @Test func taughtWordsComeFirstNewestFirst() {
        let list = WordList.words(user: entries("old", "new"), builtIn: entries("commit"), disabledBuiltIn: [])
        #expect(list.map(\.term) == ["new", "old", "commit"])
    }
    @Test func atMost150AndTaughtWordsStay() {
        let builtIn = (1...200).map { VocabularyEntry(term: "w\($0)", aliases: []) }
        let list = WordList.words(user: entries("mine"), builtIn: builtIn, disabledBuiltIn: [])
        #expect(list.count == 150)
        #expect(list.first?.term == "mine")
        #expect(list.last?.term == "w149")
    }
    @Test func switchedOffWordsAreAbsent() {
        #expect(WordList.words(user: [], builtIn: entries("commit", "push"), disabledBuiltIn: ["commit"]).map(\.term) == ["push"])
    }
    @Test func sameTermInBothListsAppearsOnceInTheUsersSpelling() {
        let list = WordList.words(
            user: [.init(term: "Commit", aliases: ["คอมหมิด"])], builtIn: [.init(term: "commit", aliases: ["คอมมิต"])],
            disabledBuiltIn: [])
        #expect(list.map(\.term) == ["Commit"])
        #expect(list[0].spellings.starts(with: ["Commit", "คอมหมิด", "คอมมิต"]))
    }
    @Test func emptyWordsAreDropped() {
        let list = WordList.words(user: [.init(term: " ", aliases: ["", " "]), .init(term: "ok", aliases: ["", "โอเค"])],
                                  builtIn: [], disabledBuiltIn: [])
        #expect(list.map(\.term) == ["ok"])
        #expect(!list[0].spellings.contains { $0.trimmingCharacters(in: .whitespaces).isEmpty })
    }
    @Test func everyTermHasAThaiSpelling() {
        #expect(WordList.words(user: [.init(term: "SCB", aliases: [])], builtIn: [], disabledBuiltIn: [])[0].spellings.contains("เอสซีบี"))
        #expect(ThaiSpelling.of("Warorot") == ["วาร์ออร์ออต"])
        #expect(ThaiSpelling.of("Line") == ["ลิน"])
        #expect(ThaiSpelling.of("GPT4") == ["จีพีทีสี่", "กปทสี่"])
        #expect(ThaiSpelling.of("S3") == ["เอสสาม", "สสาม"])
    }
    @Test func thaiTermsNeedNoOtherSpelling() {
        #expect(ThaiSpelling.of("ซาบู").isEmpty)
    }
    @Test func aWordThatNeedsContextIsNotListenedFor() {
        let list = WordList.words(user: [.init(term: "branch", aliases: ["บ้าน", "บ๊าน"])], builtIn: [], disabledBuiltIn: [])
        #expect(list[0].term == "branch")
        #expect(list[0].spellings.contains("บ๊าน") && !list[0].spellings.contains("บ้าน"))
    }
    @Test func ordinaryWordsAreMarked() {
        #expect(WordList.ordinary.contains { $0.term == "แคชเชียร์" })
        #expect(WordList.ordinary.allSatisfy { $0.isOrdinary })
    }
}
