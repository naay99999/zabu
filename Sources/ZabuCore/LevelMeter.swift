import Accelerate

/// Turns sound into one number for display. It keeps nothing else.
public struct LevelMeter: Sendable {
    /// 0 is silence, 1 is a clear voice.
    public private(set) var level: Float = 0

    private static let quiet: Float = -50, loud: Float = -15
    /// How far the level falls per second once the sound stops.
    private static let fall: Float = 2.2

    public init() {}

    /// Takes 16 kHz samples. Rises at once and falls gradually, so short words stay visible.
    public mutating func add(_ samples: ArraySlice<Float>) {
        guard !samples.isEmpty else { return }
        let rms = samples.withUnsafeBufferPointer { vDSP.rootMeanSquare($0) }
        let decibels = 20 * log10(max(rms, 1e-7))
        let loudness = min(1, max(0, (decibels - Self.quiet) / (Self.loud - Self.quiet)))
        level = max(loudness, level - Self.fall * Float(samples.count) / 16000, 0)
    }
}
