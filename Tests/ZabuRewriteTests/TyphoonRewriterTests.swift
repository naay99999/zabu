import Foundation
import MLX
import TestSupport
import Testing
import ZabuCore
@testable import ZabuRewrite

private final class Here {}

/// Needs the 2.3 GB model in local/models/typhoon, and MLX's shaders next to the test binary (test-all.sh puts them there).
private let model = LocalAssets.root.appending(path: "models/typhoon")
private let canRun = FileManager.default.fileExists(atPath: model.appending(path: "model.safetensors").path)
    && FileManager.default.fileExists(
        atPath: Bundle(for: Here.self).executableURL!.deletingLastPathComponent().appending(path: "mlx.metallib").path)

extension ModelTests {
    @Suite(.enabled(if: canRun)) struct TyphoonRewriterTests {
        @Test func rewritesReusesThePromptAndGivesMemoryBack() async throws {
            let rewriter = TyphoonRewriter(modelDirectory: model)
            try await rewriter.prepare(for: .prompt)
            let clock = ContinuousClock()
            var results: [String] = []
            var times: [Duration] = []
            for _ in 0..<2 {
                times.append(try await clock.measure {
                    results.append(try await rewriter.rewrite(RewriteRequest(text: "ช่วยแก้ เอ่อ file login หน่อย", mode: .prompt)).text)
                })
            }
            #expect(results[0].contains("login") && !results[0].contains("เอ่อ") && !results[0].contains("<"))
            #expect(results[0] == results[1])
            #expect(times[1] < times[0])
            #expect(Memory.activeMemory > 1_000_000_000)
            await rewriter.unload()
            #expect(Memory.activeMemory < 200_000_000)
        }

        @Test func stopsWhenCancelled() async throws {
            let rewriter = TyphoonRewriter(modelDirectory: model)
            _ = try await rewriter.rewrite(RewriteRequest(text: "แก้โค้ด", mode: .prompt))
            let long = String(repeating: "ช่วยแก้หน้า login แล้วเพิ่มปุ่ม logout ด้วยนะ ", count: 30)
            let task = Task { try await rewriter.rewrite(RewriteRequest(text: long, mode: .prompt)) }
            try await Task.sleep(for: .milliseconds(300))
            let clock = ContinuousClock()
            let stop = await clock.measure {
                task.cancel()
                _ = await task.result
            }
            #expect(stop < .seconds(3))
            await #expect(throws: CancellationError.self) { try await task.value }
            #expect(try await rewriter.rewrite(RewriteRequest(text: "แก้โค้ด", mode: .prompt)).text.isEmpty == false)
            await rewriter.unload()
        }
    }
}
