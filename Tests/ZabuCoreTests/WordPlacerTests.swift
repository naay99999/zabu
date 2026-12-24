import Testing
@testable import ZabuCore

@Suite struct WordPlacerTests {
    /// What the second model heard, one character per frame.
    private func heard(_ text: String) -> [HeardScalar] {
        text.unicodeScalars.enumerated().map { HeardScalar(scalar: $1, frame: $0) }
    }
    private func place(
        _ words: [(term: String, spelling: String, sounds: String)], heard said: String, in text: String, score: Float = -0.5,
        ordinary: Set<String> = []
    ) -> (text: String, replacements: [Correction]) {
        let all = Array(said.unicodeScalars)
        let finds = words.map { word -> WordFind in
            let part = Array(word.sounds.unicodeScalars)
            let start = (0...all.count - part.count).first { all[$0..<$0 + part.count].elementsEqual(part) }!
            return WordFind(term: word.term, spelling: word.spelling, score: score, worst: score * 2, length: part.count,
                            frames: start...start + part.count - 1)
        }
        let listened = words.map { ListenedWord(term: $0.term, spellings: [$0.term, $0.spelling], isOrdinary: ordinary.contains($0.term)) }
        return WordPlacer.place(finds, words: listened, heard: heard(said), in: text)
    }

    @Test func replacesTheMatchingPart() {
        let result = place([("commit", "คอมมิต", "คอมมิต")], heard: "ช่วยคอมมิตโค้ด", in: "ช่วยคอมมิดโค้ด")
        #expect(result.text == "ช่วย commit โค้ด")
        #expect(result.replacements == [Correction(heard: "คอมมิด", wanted: "commit")])
    }
    @Test func replacesSeveralWordsInOrder() {
        let result = place([("deploy", "ดีพลอย", "ดีพลอย"), ("commit", "คอมมิต", "คอมมิต")],
                           heard: "คอมมิตแล้วดีพลอยเลย", in: "คอมมิดแล้วดีพอยเลย", score: -0.1)
        #expect(result.text == "commit แล้ว deploy เลย")
        #expect(result.replacements.map(\.wanted) == ["commit", "deploy"])
    }
    @Test func neighbouringWordsKeepASpace() {
        let result = place([("frontend", "ฟรอนต์เอนด์", "ฟรอนต์เอนด์"), ("commit", "คอมมิต", "คอมมิต")],
                           heard: "ฟรอนต์เอนด์คอมมิต", in: "ฟรอนเอ็นคอมมิด", score: -0.1)
        #expect(result.text == "frontend commit")
    }
    @Test func leavesAPartThatSoundsDifferent() {
        let result = place([("deploy", "ดีพลอย", "ดีพลอย")], heard: "ให้ดีพลอยเลย", in: "ให้กลับบ้านเลย", score: -1.5)
        #expect(result.text == "ให้กลับบ้านเลย")
        #expect(result.replacements.isEmpty)
    }
    @Test func leavesAShortWordInsideALongerOne() {
        #expect(place([("test", "เทส", "เทศ")], heard: "ไปเทศบาล", in: "ไปเทศบาล").text == "ไปเทศบาล")
    }
    @Test func neverCutsAnEnglishWord() {
        #expect(place([("test", "test", "test")], heard: "the latest one", in: "the latest one").text == "the latest one")
    }
    @Test func neverLeavesHalfASyllable() {
        // Cutting after คอมมิ or before ต์ would leave ต์ behind.
        #expect(place([("commit", "คอมมิต", "คอมมิต")], heard: "คอมมิตไป", in: "คอมมิตต์ไป").text == "commit ไป")
    }
    @Test func theBetterOfTwoWordsWins() {
        let result = place([("webhook", "เว็บฮุก", "เว็บฮุก"), ("hook", "ฮุก", "ฮุก")],
                           heard: "ตั้งเว็บฮุกให้แจ้ง", in: "ตั้งเว็บฮุบให้แจ้ง", score: -0.1)
        #expect(result.text == "ตั้ง webhook ให้แจ้ง")
    }
    @Test func anOrdinaryWordKeepsItsPlace() {
        let result = place([("cache", "แคช", "แคช"), ("แคชเชียร์", "แคชเชียร์", "แคชเชียร์")],
                           heard: "ถามแคชเชียร์ดู", in: "ถามแคชเชียร์ดู", score: 0, ordinary: ["แคชเชียร์"])
        #expect(result.text == "ถามแคชเชียร์ดู")
        #expect(result.replacements.isEmpty)
    }
    @Test func aWordAlreadyInPlaceIsNotAReplacement() {
        let result = place([("commit", "คอมมิต", "commit")], heard: "ให้ commit ก่อน", in: "ให้ commit ก่อน")
        #expect(result.text == "ให้ commit ก่อน")
        #expect(result.replacements.isEmpty)
    }
    @Test func theUsersCapitalsWin() {
        #expect(place([("GitHub", "กิตฮับ", "github")], heard: "ใน github นะ", in: "ใน github นะ").text == "ใน GitHub นะ")
    }
    // MARK: Text that is already right

    /// Both models agree on an everyday word, so a listed word that sounds the same has no case.
    @Test(arguments: [
        ("branch", "แบรนช์", "แบรนด์", "ลูกค้าชอบแบรนด์ของเรา"), ("build", "บิลด์", "บิล", "ส่งบิลให้ลูกค้าหรือยัง"),
        ("prompt", "พรอมต์", "พร้อม", "ทุกคนพร้อมแล้ว"), ("migration", "ไมเกรชัน", "ไมเกรนขึ้น", "วันนี้ไมเกรนขึ้น"),
        ("loop", "ลูปเปอร์", "รูปเปอร์", "ส่งรูปเปอร์ให้ดู"),
    ]) func whatBothModelsHeardStays(term: String, spelling: String, sounds: String, text: String) {
        let result = place([(term, spelling, sounds)], heard: text, in: text, score: 0)
        #expect(result.text == text)
        #expect(result.replacements.isEmpty)
    }
    /// The second model alone heard the listed word, but the text has an everyday word there.
    @Test(arguments: [("branch", "แบรนช์", "ชอบแบรนช์ของเรา", "ชอบแบรนด์ของเรา"), ("build", "บิลด์", "จ่ายบิลด์ค่าน้ำ", "จ่ายบิลค่าน้ำ"),
                      ("prompt", "พรอมต์", "ทุกคนพรอมต์แล้ว", "ทุกคนพร้อมแล้ว")])
    func anEverydayWordInTheTextStays(term: String, spelling: String, said: String, text: String) {
        #expect(place([(term, spelling, spelling)], heard: said, in: text, score: 0).text == text)
    }
    /// Both models tend to drop the end of a foreign word, which is no sign of another word.
    @Test(arguments: [("checkout", "เช็คเอาท์", "เช็คเอา", "กลับไปที่เช็คเอาตัวเมื่อวาน", "กลับไปที่ checkout ตัวเมื่อวาน"),
                      ("prompt", "พรอมต์", "พรอม", "ปรับพรอมให้สั้นลง", "ปรับ prompt ให้สั้นลง")])
    func aWordWithoutItsEndIsStillFound(term: String, spelling: String, sounds: String, text: String, wanted: String) {
        #expect(place([(term, spelling, sounds)], heard: text, in: text, score: 0).text == wanted)
    }
    @Test func theUsersOwnSpellingIsNotAnEverydayWord() {
        // Taught: บิล means build.
        #expect(place([("build", "บิล", "บิล")], heard: "สั่ง บิล ใหม่", in: "สั่ง บิล ใหม่", score: 0).text == "สั่ง build ใหม่")
    }
    @Test func aTermThatIsAlreadyWrittenIsNotDoubled() {
        for (term, spelling, said, text) in [
            ("pull request", "พูลรีเควสต์", "เปิดพูลรีเควสต์ให้หน่อย", "เปิด pull request ให้หน่อย"),
            ("state management", "สเตทแมเนจเมนต์", "ใช้สเตทแมเนจเมนต์ตัวไหน", "ใช้ state management ตัวไหน"),
            ("unit test", "ยูนิตเทสต์", "เขียนยูนิตเทสต์เพิ่ม", "เขียน unit test เพิ่ม"),
        ] {
            for shift in 0...3 {
                // The two texts share no letters here, so the found place may be off by a few characters.
                let padded = said + String(repeating: "ๆ", count: shift)
                #expect(place([(term, spelling, spelling)], heard: padded, in: text, score: 0).text == text)
            }
        }
    }
    @Test func aLongerTermMayReplaceAShorterOneInsideIt() {
        let result = place([("state", "สเตท", "state"), ("state management", "state แมเนจเมนต์", "state แมเนจเมนต์")],
                           heard: "ใช้ state แมเนจเมนต์ ตัวไหน", in: "ใช้ state แมเนจเม้น ตัวไหน", score: 0)
        #expect(result.text == "ใช้ state management ตัวไหน")
    }
    @Test func aWrittenTermGetsTheUsersCapitals() {
        let result = place([("GitHub", "กิตฮับ", "กิตฮับ")], heard: "ใน กิตฮับ นะ", in: "ใน github นะ", score: -3)
        #expect(result.text == "ใน GitHub นะ")
        #expect(result.replacements == [Correction(heard: "github", wanted: "GitHub")])
    }

    @Test func aThaiTermGetsNoSpaces() {
        #expect(place([("ซาบู", "ซาบู", "ซาบู")], heard: "เรียกซาบูมา", in: "เรียกซาบุมา").text == "เรียกซาบูมา")
    }
    @Test func aPoorScoreIsNotEnough() {
        #expect(place([("commit", "คอมมิต", "คอมมิต")], heard: "ช่วยคอมมิตโค้ด", in: "ช่วยคอมมิดโค้ด", score: -3).replacements.isEmpty)
    }
    @Test func shortWordsNeedABetterScore() {
        // Fits its place exactly, so only the score decides: -2 for long words, -0.5 for a word of three.
        #expect(place([("cache", "แคช", "แคช")], heard: "ล้าง แคช ใหม่", in: "ล้าง แคช ใหม่", score: -0.8).replacements.isEmpty)
        #expect(!place([("cache", "แคช", "แคช")], heard: "ล้าง แคช ใหม่", in: "ล้าง แคช ใหม่", score: -0.3).replacements.isEmpty)
    }
    @Test func emptyInput() {
        #expect(WordPlacer.place([], words: [], heard: [], in: "ข้อความ").text == "ข้อความ")
        #expect(place([("commit", "คอมมิต", "คอมมิต")], heard: "คอมมิต", in: "").text == "")
    }
    @Test func soundsAlikeAcrossSpellings() {
        #expect(WordPlacer.similarity("รีเบส", "ลีเบศ") == 1)
        #expect(WordPlacer.similarity("เทสต์", "เทส") == 1)
        #expect(WordPlacer.similarity("ก", "") == 0)
        #expect(WordPlacer.similarity("commit", "Com-mit") == 1)
    }
}

@Suite(.enabled(if: WordReference.available)) struct WordPlacerReferenceTests {
    @Test func readingAgreesWithTheMeasuredOne() throws {
        let reference = try WordReference.load(), pieces = try WordReference.pieces()
        for (name, clip) in reference.clips {
            let frames = try reference.frames(name)
            let heard = HeardScalar.read(frames, pieces: pieces)
            #expect(String(String.UnicodeScalarView(heard.map(\.scalar))) == clip.heard, "clip \(name)")
        }
    }
}
