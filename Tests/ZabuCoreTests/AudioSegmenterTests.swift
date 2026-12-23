import Foundation
import Testing
@testable import ZabuCore

@Suite struct AudioSegmenterTests {
    private func sine(_ seconds: Double, amplitude: Float = 0.1) -> [Float] {
        (0..<Int(seconds * 16000)).map { amplitude * sin(Float($0) * 0.17) }
    }

    @Test func silenceAndNoiseHaveNoSpeech() {
        var random = SystemRandomNumberGenerator()
        #expect(!AudioSegmenter.hasSpeech([]))
        #expect(!AudioSegmenter.hasSpeech([Float](repeating: 0, count: 16000)))
        #expect(!AudioSegmenter.hasSpeech((0..<16000).map { _ in Float.random(in: -0.002...0.002, using: &random) }))
        #expect(!AudioSegmenter.hasSpeech(sine(0.1)))
        #expect(AudioSegmenter.hasSpeech(sine(1)))
    }

    @Test func upTo30sIsOneSegment() {
        #expect(AudioSegmenter.split(sine(2)) == [0..<32000])
        #expect(AudioSegmenter.split(sine(30)) == [0..<480000])
        #expect(AudioSegmenter.split([]) == [])
    }

    @Test func splitsAtQuietSpot() {
        var audio = sine(40)
        for i in 384000..<392000 { audio[i] = 0 }
        let parts = AudioSegmenter.split(audio)
        #expect(parts.count == 2)
        #expect((384000..<392000).contains(parts[0].upperBound))
    }

    @Test func segmentsCoverAllAudio() {
        let audio = sine(95)
        let parts = AudioSegmenter.split(audio)
        #expect(parts.first?.lowerBound == 0 && parts.last?.upperBound == audio.count)
        #expect(zip(parts, parts.dropFirst()).allSatisfy { $0.upperBound == $1.lowerBound })
        #expect(parts.allSatisfy { !$0.isEmpty && $0.count <= 480000 })
    }
}
