import Foundation
import Testing
import TestSupport
@testable import ZabuCore

@Suite struct MelFrontendTests {
    @Test func lengths() {
        #expect(MelFrontend.frameCount(samples: 117675) == 736)
        #expect(MelFrontend.encoderLength(samples: 117675) == 92)
        #expect(MelFrontend.encoderLength(samples: 480000) == 376)
    }

    @Test func silenceIsConstant() throws {
        let mel = try MelFrontend().features([Float](repeating: 0, count: 16000))
        #expect(mel.count == 3001 * 80)
        #expect(abs(mel[0] - -1.3348567) < 1e-4)
        #expect((0..<3001).allSatisfy { mel[$0 * 80] == mel[0] && mel[$0 * 80 + 79] == mel[79] })
    }

    @Test(.enabled(if: LocalAssets.available)) func matchesReferenceMel() throws {
        let data = try Data(contentsOf: LocalAssets.root.appending(path: "golden/mel-01.f32"))
        let expected = data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        let actual = try MelFrontend().features(LocalAssets.wav("01"))
        try #require(actual.count == expected.count)
        let worst = zip(actual, expected).map { abs($0 - $1) }.max()!
        #expect(worst < 0.01)
    }

    @Test(.enabled(if: WordReference.available), arguments: ["01", "06"]) func matchesNemoMel(stem: String) throws {
        let data = try Data(contentsOf: WordReference.folder.appending(path: "\(stem).mel.f32"))
        let expected = data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        let samples = try LocalAssets.wav(stem)
        let actual = try MelFrontend(style: .nemo).features(samples)
        #expect(MelFrontend.nemoFrameCount(samples: samples.count) * 80 == expected.count)
        #expect(actual.count == 3001 * 80)
        #expect(zip(actual, expected).map { abs($0 - $1) }.max()! < 0.01)
        #expect(actual[expected.count...].allSatisfy { $0 == 0 })
    }

    @Test(arguments: [0, 1, 159, 480_000]) func nemoFeaturesAreAlwaysNumbers(count: Int) throws {
        let mel = try MelFrontend(style: .nemo).features([Float](repeating: 0.1, count: count))
        #expect(mel.count == 3001 * 80)
        #expect(mel.allSatisfy { $0.isFinite })
    }
}
