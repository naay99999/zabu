import AppKit
import Testing
import ZabuCore
@testable import ZabuSystem

@Suite @MainActor struct TextInserterTests {
    private let pasteboard = NSPasteboard.withUniqueName()

    private func inserter(
        trusted: Bool = true, secureField: Bool? = false, secureInput: Bool = false, frontmost: pid_t? = 5, onPaste: @escaping @MainActor () -> Void = {}
    ) -> TextInserter {
        TextInserter(
            pasteboard: pasteboard, sendPaste: onPaste, restoreDelay: .milliseconds(1),
            environment: .init(isTrusted: { trusted }, isSecureField: { secureField }, secureInput: { secureInput }, frontmostPID: { frontmost }))
    }

    /// Password fields turn on secure input, but so does a terminal, whose field can be asked.
    @Test(arguments: [(true, false, true), (false, true, false), (nil, true, true), (nil, false, false)] as [(Bool?, Bool, Bool)])
    func secureInputDecidesWhenTheFieldCannotBeAsked(field: Bool?, input: Bool, isSecure: Bool) async {
        let inserter = inserter(secureField: field, secureInput: input)
        #expect(inserter.focusIsSecure() == isSecure)
        // Pasting into a terminal has to keep working.
        #expect(await inserter.insert("ก", targetPID: 5) == .paste || field == true)
    }

    private func put(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    @Test func restoresAllTypes() async {
        let first = NSPasteboardItem(), second = NSPasteboardItem()
        first.setData(Data([1, 2, 3]), forType: .png)
        first.setString("รูป", forType: .string)
        second.setString("file:///tmp/a.txt", forType: .fileURL)
        pasteboard.clearContents()
        pasteboard.writeObjects([first, second])

        var pasted: String?
        let result = await inserter { [pasteboard] in pasted = pasteboard.string(forType: .string) }
            .insert("ทดสอบ", targetPID: 5)

        #expect(result == .paste)
        #expect(pasted == "ทดสอบ")
        let items = pasteboard.pasteboardItems ?? []
        #expect(items.count == 2)
        #expect(items.first?.data(forType: .png) == Data([1, 2, 3]))
        #expect(items.first?.string(forType: .string) == "รูป")
        #expect(items.last?.string(forType: .fileURL) == "file:///tmp/a.txt")
    }

    @Test func emptyClipboardStaysEmpty() async {
        pasteboard.clearContents()
        _ = await inserter().insert("ทดสอบ", targetPID: 5)
        #expect(pasteboard.string(forType: .string) == nil)
    }

    @Test func doesNotOverwriteUserCopy() async {
        put("เดิม")
        _ = await inserter { self.put("ใหม่") }.insert("ทดสอบ", targetPID: 5)
        #expect(pasteboard.string(forType: .string) == "ใหม่")
    }

    @Test func trimsTrailingNewline() async {
        var pasted: String?
        _ = await inserter { [pasteboard] in pasted = pasteboard.string(forType: .string) }
            .insert(" ทดสอบ\n", targetPID: 5)
        #expect(pasted == "ทดสอบ")
    }

    @Test func emptyTextDoesNothing() async {
        put("เดิม")
        var pastes = 0
        _ = await inserter { pastes += 1 }.insert(" \n", targetPID: 5)
        #expect(pastes == 0)
        #expect(pasteboard.string(forType: .string) == "เดิม")
    }

    @Test func leavesTextOnClipboardWhenItCannotPaste() async {
        put("เดิม")
        var pastes = 0
        let result = await inserter(frontmost: 6) { pastes += 1 }.insert("ทดสอบ", targetPID: 5)
        #expect(result == .clipboardOnly(.appChanged))
        #expect(pastes == 0)
        #expect(pasteboard.string(forType: .string) == "ทดสอบ")
    }

    @Test func overlappingInsertsKeepTheOriginalClipboard() async {
        put("เดิม")
        let inserter = inserter()
        async let one = inserter.insert("หนึ่ง", targetPID: 5)
        async let two = inserter.insert("สอง", targetPID: 5)
        _ = await (one, two)
        #expect(pasteboard.string(forType: .string) == "เดิม")
    }
}
