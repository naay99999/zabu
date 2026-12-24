import Testing
@testable import ZabuCore

@Suite struct PracticeTests {
    private func judge(_ number: Int, _ transcript: String, replacements: [Correction] = []) throws -> PracticeResult {
        PracticeSentence.all[number - 1].judge(transcript: transcript, replacements: replacements, dev: try DevVocabulary.load())
    }

    @Test func rightInAnyCapitalsAndSpaces() throws {
        #expect(try judge(1, "สร้าง Branch ใหม่แล้ว push ขึ้น github") == .correct)
        for sentence in PracticeSentence.all { #expect(sentence.judge(transcript: sentence.text, replacements: [], dev: []) == .correct) }
    }
    @Test func findsMisheardTargets() throws {
        #expect(try judge(1, "สร้างบ้านใหม่แล้ว push ขึ้น GitHub") == .misheard([.init(heard: "บ้าน", wanted: "branch")]))
        #expect(try judge(1, "สร้างบ๊านใหม่แล้วพุธขึ้น GitHub")
            == .misheard([.init(heard: "บ๊าน", wanted: "branch"), .init(heard: "พุธ", wanted: "push")]))
    }
    @Test func findsATargetAtEitherEnd() throws {
        #expect(try judge(4, "รัน test ให้ผ่านก่อนแล้วค่อยพุธ") == .misheard([.init(heard: "พุธ", wanted: "push")]))
        #expect(try judge(5, "เมิดโค้ดล่าสุดแล้วรัน test อีกรอบ") == .misheard([.init(heard: "เมิด", wanted: "merge")]))
    }
    @Test func otherWordsAreNotOffered() throws {
        #expect(try judge(1, "สร้าง branch ใหม่แล้ว push ขึ้นกิ๊ฟฮับ") == .otherWords)
        #expect(try judge(6, "แก้ test ที่พังแล้ว merge เข้าโปรดักชัน") == .otherWords)
    }
    /// Reading aloud adds words. They belong to neither the term nor the mishearing.
    @Test func extraWordsBesideATargetAreNotOffered() throws {
        #expect(try judge(4, "รัน test ให้ผ่านก่อนแล้วค่อย push ครับ") == .otherWords)
        #expect(try judge(4, "รัน test ให้ผ่านก่อนแล้วค่อย push.") == .otherWords)
        #expect(try judge(1, "สร้าง branch ใหม่แล้วก็ push ขึ้น GitHub") == .otherWords)
        #expect(try judge(1, "สร้าง branch อันใหม่แล้ว push ขึ้น GitHub") == .otherWords)
        #expect(try judge(4, "รัน test ให้ผ่านก่อนแล้วค่อยพุธนะครับ") == .misheard([.init(heard: "พุธ", wanted: "push")]))
        #expect(try judge(1, "สร้าง branch ใหม่แล้วก็พุธขึ้น GitHub") == .misheard([.init(heard: "พุธ", wanted: "push")]))
    }
    @Test(arguments: [
        "วันนี้อากาศดีมากเลยอยากไปเที่ยวทะเล", "", " ",
        "สร้างใหม่แล้ว push ขึ้น GitHub",
        // One word for two targets.
        "สร้างบ้านใหม่แล้วบ้านขึ้น GitHub",
        // Learning this would break another listed term.
        "สร้าง branch ใหม่แล้ว bug ขึ้น GitHub",
        "สร้าง branch ใหม่แล้วไปเที่ยวทะเลกันดีกว่าขึ้น GitHub",
    ])
    func whatCannotBeComparedIsReadAgain(transcript: String) throws {
        #expect(try judge(1, transcript) == .tryAgain)
    }
    /// What the vocabulary changed is traced back to the model's own word.
    @Test func teachesTheWordTheModelWrote() throws {
        #expect(try judge(1, "สร้าง Bass ใหม่แล้ว push ขึ้น GitHub", replacements: [.init(heard: "บาส", wanted: "Bass")])
            == .misheard([.init(heard: "บาส", wanted: "branch")]))
        #expect(try judge(1, "สร้าง branch ใหม่แล้ว bug ขึ้น GitHub", replacements: [.init(heard: "บั๊ก", wanted: "bug")]) == .tryAgain)
    }

    @Test func everyTargetComesTwoOrThreeTimes() {
        let all = PracticeSentence.all
        #expect(all.count == 6)
        for term in ["branch", "push", "merge", "test"] {
            #expect((2...3).contains(all.flatMap(\.targets).filter { $0 == term }.count), "\(term)")
        }
        for sentence in all { for target in sentence.targets { #expect(sentence.text.contains(target)) } }
    }
    /// Every sentence has to be one where a taught ordinary word is replaced.
    @Test func whatPracticeTeachesWorksInTheSentence() throws {
        let ordinary = ["branch": "บ้าน", "push": "พุธ", "merge": "เมา", "test": "เท"], dev = try DevVocabulary.load()
        for sentence in PracticeSentence.all {
            for target in sentence.targets {
                let heard = sentence.text.replacing(target, with: try #require(ordinary[target])).filter { $0 != " " }
                guard case .misheard(let corrections) = sentence.judge(transcript: heard, replacements: [], dev: dev) else {
                    Issue.record("\(heard)")
                    continue
                }
                var settings = UserSettings()
                for correction in corrections { settings.learn(correction) }
                let text = Vocabulary(user: settings.vocabulary, builtIn: dev, disabledBuiltIn: []).apply(to: heard)
                #expect(text.filter { $0 != " " } == sentence.text.filter { $0 != " " })
            }
        }
    }

    /// Except in the fourth one, where nothing is left that says the talk is about code.
    @Test(arguments: [1, 2, 3, 5, 6]) func bothTargetsMisheardAreStillFixed(number: Int) throws {
        let ordinary = ["branch": "บ้าน", "push": "พุธ", "merge": "เมา", "test": "เท"], dev = try DevVocabulary.load()
        let sentence = PracticeSentence.all[number - 1]
        let heard = ordinary.reduce(sentence.text) { $0.replacing($1.key, with: $1.value) }.filter { $0 != " " }
        var settings = UserSettings()
        for (term, word) in ordinary { settings.learn(Correction(heard: word, wanted: term)) }
        let text = Vocabulary(user: settings.vocabulary, builtIn: dev, disabledBuiltIn: []).apply(to: heard)
        #expect(text.filter { $0 != " " } == sentence.text.filter { $0 != " " })
    }
}
