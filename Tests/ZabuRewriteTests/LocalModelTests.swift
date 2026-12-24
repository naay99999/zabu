import Foundation
import MLX
import TestSupport
import Testing
import ZabuCore
@testable import ZabuRewrite

private final class Here {}

/// Needs the 2.6 GB model in local/models/chinda, and MLX's shaders next to the test binary (test-all.sh puts them there).
private let model = LocalAssets.root.appending(path: "models/chinda")
private let canRun = FileManager.default.fileExists(atPath: model.appending(path: "model.safetensors").path)
    && FileManager.default.fileExists(
        atPath: Bundle(for: Here.self).executableURL!.deletingLastPathComponent().appending(path: "mlx.metallib").path)

/// The models share the memory that these tests measure, so only one runs at a time.
@Suite(.serialized) enum ModelTests {}

extension ModelTests {
    @Suite(.enabled(if: canRun)) struct LocalModelTests {
        @Test func translatesAndGivesMemoryBack() async throws {
            let translator = LocalModel(directory: model, reusesPrompt: false)
            try await translator.prepare()
            let messages = [ChatMessage(role: .user, content: "Translate Thai to English.\n\nTH: ช่วยแก้ไฟล์ login ให้หน่อย")]
            let first = try await translator.answer(to: messages, variant: messages, maxTokens: 100)
            let second = try await translator.answer(to: messages, variant: messages, maxTokens: 100)
            #expect(first.contains("login") && !first.contains("<"))
            #expect(!first.unicodeScalars.contains { ("\u{0E00}"..."\u{0E7F}").contains($0) })
            #expect(first == second)
            await translator.unload()
            #expect(Memory.activeMemory < 200_000_000)
        }
    }
}
