import Foundation
import Testing
import TestSupport
import ZabuCore
@testable import ZabuSpeech

@Suite(.serialized, .enabled(if: LocalAssets.available)) struct VisaiEngineTests {
    /// Loading takes several seconds, so every test shares one engine.
    static let engine = VisaiEngine(
        modelDirectory: LocalAssets.root.appending(path: "models/visai/offline"),
        compiledCache: LocalAssets.root.appending(path: "models/compiled"),
        mode: .accurate)

    @Test(arguments: [(EngineMode.accurate, "aed"), (.fast, "ctc")])
    func matchesReference(mode: EngineMode, name: String) async throws {
        await Self.engine.setMode(mode)
        for (stem, reference) in try LocalAssets.references(name).sorted(by: { $0.key < $1.key }) {
            let text = try await Self.engine.transcribe(LocalAssets.wav(stem)).text
            #expect(text == reference.text, "\(name) \(stem)")
        }
    }

    @Test func longAudioKeepsAllSegments() async throws {
        await Self.engine.setMode(.accurate)
        var audio: [Float] = []
        for stem in ["01", "02", "03", "04", "05"] {
            audio += try LocalAssets.wav(stem) + [Float](repeating: 0, count: 16000)
        }
        #expect(audio.count > 480_000)
        let text = try await Self.engine.transcribe(audio).text
        #expect(text.contains("logic") && text.contains("status"))
    }

    @Test func previewIsTheFastTextWhateverTheMode() async throws {
        await Self.engine.setMode(.accurate)
        let (stem, reference) = try #require(try LocalAssets.references("ctc").min { $0.key < $1.key })
        #expect(try await Self.engine.preview(LocalAssets.wav(stem)) == reference.text)
    }

    @Test func emptyAudioIsEmptyText() async throws {
        #expect(try await Self.engine.transcribe([]).text == "")
    }

    @Test func cancellationThrows() async throws {
        let audio = try LocalAssets.wav("01")
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await Self.engine.transcribe(audio)
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}
