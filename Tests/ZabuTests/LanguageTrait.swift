import Testing
import ZabuCore

/// Runs tests in one language of the app, whatever the Mac is set to.
struct LanguageTrait: SuiteTrait, TestTrait, TestScoping {
    let language: Language
    var isRecursive: Bool { true }

    func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
        try await Language.$current.withValue(language) { try await function() }
    }
}

extension Trait where Self == LanguageTrait {
    static func language(_ language: Language) -> Self { LanguageTrait(language: language) }
}
