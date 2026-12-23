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
}
