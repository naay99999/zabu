import Foundation
import Testing
@testable import ZabuCore

@Suite struct ResourceBundleTests {
    @Test func anAppWithoutItsResourcesDoesNotLookElsewhere() throws {
        let app = FileManager.default.temporaryDirectory.appending(path: "zabu-\(UUID().uuidString)/Zabu.app")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: app.deletingLastPathComponent()) }
        let main = try #require(Bundle(url: app))
        // `Bundle.module` ends the app when it finds nothing.
        #expect(ResourceBundle.named("Zabu_ZabuSpeech", in: main, else: .main) == nil)
        // Tests and command line tools have no app around them.
        #expect(ResourceBundle.named("Nothing", else: .main) == .main)
    }
}
