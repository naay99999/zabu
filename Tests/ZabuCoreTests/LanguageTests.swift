import Testing
@testable import ZabuCore

@Suite struct LanguageTests {
    @Test(arguments: [
        (["th-TH"], .thai), (["en-US", "th-TH"], .english), (["ja-JP", "th-TH"], .thai), (["ja-JP"], .english), ([], .english),
        (["en"], .english), (["th"], .thai),
    ] as [([String], Language)])
    func theFirstLanguageZabuSpeaksWins(preferred: [String], expected: Language) {
        #expect(Language.best(of: preferred) == expected)
    }

    @Test(.language(.english)) func statusAndNamesInEnglish() {
        #expect(RewriteMode.allCases.map(\.name) == ["AI prompt", "Polite", "Casual", "Formal", "To English"])
        #expect(BarPosition.bottom.name == "Bottom center")
        let listening = Presentation.on(.listening(handsFree: true), keyName: "F5", showsCharacter: true)
        #expect(listening?.message == "Tap F5 when you are done")
    }

    @Test(.language(.thai)) func statusAndNamesInThai() {
        #expect(RewriteMode.translate.name == "แปลอังกฤษ" && BarPosition.bottom.name == "กลางล่าง")
    }
}
