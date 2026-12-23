import Testing
@testable import ZabuCore

@Suite struct PasteDecisionTests {
    @Test func decisions() {
        #expect(PasteDecision.decide(trusted: true, secureField: false, targetPID: 5, frontmostPID: 5) == .paste)
        #expect(PasteDecision.decide(trusted: false, secureField: false, targetPID: 5, frontmostPID: 5) == .clipboardOnly(.noAccessibility))
        #expect(PasteDecision.decide(trusted: true, secureField: true, targetPID: 5, frontmostPID: 5) == .clipboardOnly(.secureField))
        #expect(PasteDecision.decide(trusted: true, secureField: false, targetPID: 5, frontmostPID: 6) == .clipboardOnly(.appChanged))
        #expect(PasteDecision.decide(trusted: true, secureField: false, targetPID: nil, frontmostPID: nil) == .clipboardOnly(.appChanged))
    }
}
