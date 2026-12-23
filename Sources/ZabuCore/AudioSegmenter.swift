import Foundation

public enum AudioSegmenter {
    private static let window = 1600 // 100 ms at 16 kHz
    private static let speechLevel: Float = 0.005
    private static let minSpeech = 3200
    private static let maxSegment = 480_000
    private static let earliestCut = 320_000

    public static func hasSpeech(_ samples: [Float]) -> Bool {
        guard samples.count >= minSpeech else { return false }
        return stride(from: 0, to: samples.count, by: window).contains {
            rms(samples[$0..<min($0 + window, samples.count)]) >= speechLevel
        }
    }

    /// Splits audio into pieces of at most 30 s, cutting at the quietest moment of each piece's last 10 s.
    public static func split(_ samples: [Float]) -> [Range<Int>] {
        var parts: [Range<Int>] = []
        var start = 0
        while samples.count - start > maxSegment {
            let candidates = stride(from: start + earliestCut, through: start + maxSegment - window, by: window)
            let quietest = candidates.min { rms(samples[$0..<$0 + window]) < rms(samples[$1..<$1 + window]) }!
            let cut = quietest + window / 2
            parts.append(start..<cut)
            start = cut
        }
        if start < samples.count { parts.append(start..<samples.count) }
        return parts
    }

    private static func rms(_ samples: ArraySlice<Float>) -> Float {
        (samples.reduce(0) { $0 + $1 * $1 } / Float(max(samples.count, 1))).squareRoot()
    }
}
