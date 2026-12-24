import Foundation
import Testing
import TestSupport
import ZabuCore
@testable import ZabuSpeech

private let folder = LocalAssets.root.appending(path: "golden/edge")
private let hasGolden = FileManager.default.fileExists(atPath: folder.appending(path: "long.logp.f32").path)

@Suite(.serialized) struct EdgeModelTests {
    static let model = EdgeModel()

    @Test(.enabled(if: hasGolden), arguments: [["06"], ["01", "02", "03", "04"]]) func agreesWithTheOriginal(stems: [String]) async throws {
        let samples = try stems.flatMap { try LocalAssets.wav($0) }
        let name = stems.count > 1 ? "long" : stems[0]
        let data = try Data(contentsOf: folder.appending(path: "\(name).logp.f32"))
        let expected = data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        let actual = try await Self.model.frames(samples)
        #expect(actual.pieces == 2049)
        try #require(actual.logProbabilities.count == expected.count)
        func best(_ values: [Float], _ frame: Int) -> Int {
            let row = values[frame * 2049..<(frame + 1) * 2049]
            return row.indices.max { row[$0] < row[$1] }! - row.startIndex
        }
        let same = (0..<actual.frames).count { best(actual.logProbabilities, $0) == best(expected, $0) }
        #expect(Double(same) / Double(actual.frames) >= 0.98)
    }
    @Test func piecesMatchTheModel() throws {
        #expect(try EdgeModel.pieces().count == 2048)
    }
    @Test func canBeFreedAndUsedAgain() async throws {
        await Self.model.unload()
        #expect(try await Self.model.frames([Float](repeating: 0, count: 16000)).frames == 13)
    }
}
