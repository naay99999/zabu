import Foundation
import Testing
import ZabuCore
@testable import Zabu
@testable import ZabuSystem

@Suite struct LanguageTests {
    /// Thai that stays Thai in the English app.
    private static let onPurpose: Set<String> = [
        // Names of the language itself.
        "ไทย", "ภาษา / Language",
        // What somebody said, and what the four Thai modes make of it.
        "When you say “เออ ส่งงานวันจันทร์ เอ้ย วันอังคารนะ”", "ส่งงานวันอังคาร", "รบกวนส่งงานวันอังคาร", "รบกวนส่งงานวันอังคารนะครับ",
        "รบกวนส่งงานวันอังคารนะคะ", "ส่งงานวันอังคารนะ", "โปรดส่งงานภายในวันอังคาร", "ช่วยแก้ เอ่อ file login หน่อย",
        "Remove filler words (เอ่อ อืม เอิ่ม)", "ครับ", "ค่ะ", "นัดธิดา, นัดทิดา",
        // The two ways to write English words.
        "In Thai letters: จองคลาสโยคะวันเสาร์", "In English letters: จอง class โยคะวันเสาร์",
        "When you say “จองคลาสโยคะวันเสาร์”, what would you like to get?", "Plain (คลาส)",
        // The sentence for trying the AI key.
        "ส่งงานวันจันทร์ เอ้ย วันอังคาร",
        // The first sentence to say. Zabu listens for Thai.
        "พรุ่งนี้บ่ายสองเจอกันนะ",
        // Only measured, never shown.
        "ก ปู่ที่ Ag",
    ]

    @Test func everyThaiTextHasEnglish() throws {
        let sources = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Sources")
        let app = try #require(FileManager.default.enumerator(at: sources.appending(path: "Zabu"), includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        let others = ["ZabuSystem/DictationController", "ZabuSystem/Shortcut", "ZabuCore/BarPosition", "ZabuCore/Presentation", "ZabuCore/Rewrite"]
            .map { sources.appending(path: "\($0).swift") }
        #expect(app.count > 15)
        var missing: [String] = []
        for file in app + others {
            let text = try String(contentsOf: file, encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: false)
                .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
            for match in text.matches(of: /"((?:\\.|[^"\\\n])*)"/) {
                let literal = String(match.1)
                guard literal.unicodeScalars.contains(where: { (0x0E00...0x0E7F).contains($0.value) }), !Self.onPurpose.contains(literal) else { continue }
                let before = text[..<match.range.lowerBound].reversed().drop { $0.isWhitespace }.prefix(2)
                if String(before.reversed()) != "L(" { missing.append("\(file.lastPathComponent): \(literal)") }
            }
        }
        #expect(missing.isEmpty, "\(missing.count) texts, such as \(missing.prefix(5).joined(separator: " | "))")
    }

    /// The bar shows two lines. What went wrong with the text can follow "Copied", so it gets one.
    @Test @MainActor func noticesFitIntoTheBar() throws {
        let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Sources/ZabuSystem/DictationController.swift")
        let line = BarText.size(of: "ก ปู่ที่ Ag", width: .infinity).height
        var count = 0
        for match in try String(contentsOf: file, encoding: .utf8).matches(of: /L\("([^"]*)", "([^"]*)"\)/) {
            count += 1
            for text in [String(match.1), String(match.2)] where !text.contains("\\(") {
                let lines = (BarText.size(of: text, width: BarText.maxWidth).height / line).rounded()
                let isAboutTheResult = text.contains("ข้อความเดิม") || text.contains("original") || text.contains("มีการพูดแก้") || text.contains("corrected")
                #expect(lines <= (isAboutTheResult ? 1 : 2), "\(text)")
            }
        }
        #expect(count > 15)
    }

    @Test(arguments: [Language.thai, .english], [["README", "production", "staging", "webhook"], ["KUBERNETES-MIDDLEWARE-GATEWAY-CONFIGURATION-MWMWMWMWMWMWMWMW", "2569"]])
    @MainActor func wordsToCheckFitIntoTheBar(language: Language, words: [String]) {
        Language.$current.withValue(language) {
            let line = BarText.size(of: "ก ปู่ที่ Ag", width: .infinity).height
            func lines(_ text: String) -> Double { (BarText.size(of: text, width: BarText.maxWidth).height / line).rounded() }
            for wasCorrected in [true, false] {
                #expect(lines(DictationController.checkNotice(words, wasCorrected: wasCorrected)) <= 2)
                let second = DictationController.checkNotice(words, wasCorrected: wasCorrected, isSecondLine: true)
                #expect(lines(second) == 1, "\(second)")
                #expect(second.contains(words[0].prefix(6)))
            }
        }
    }

    @Test func choosingALanguage() throws {
        let domain = "zabu-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let setting = AppLanguage(defaults: defaults, domain: domain)
        // Without a choice, the language of the Mac must not look like one.
        #expect(setting.chosen == nil)
        setting.choose(.english)
        #expect(setting.chosen == .english && defaults.stringArray(forKey: "AppleLanguages") == ["en"])
        // As System Settings writes it.
        defaults.set(["th-TH", "en-US"], forKey: "AppleLanguages")
        #expect(setting.chosen == .thai)
        setting.choose(nil)
        #expect(setting.chosen == nil)
    }
}
