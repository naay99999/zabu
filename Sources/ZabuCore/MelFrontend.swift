import Accelerate
import Foundation

/// Log-mel features exactly as VISAI OpenSpeech was trained on. Input is 16 kHz mono, at most 30 s.
public struct MelFrontend: Sendable {
    public static let maxSamples = 480_000
    public static let frames = 3001
    public static let bins = 80

    private static let fftSize = 512
    private static let hop = 160
    private static let logGuard: Float = 5.960464477539063e-08

    private struct Stats: Decodable { let mean: [Float]; let std: [Float] }
    private struct Filter: Sendable { let start: Int; let weights: [Float] }

    private let stats: (mean: [Float], std: [Float])
    private let filters: [Filter]
    private let window: [Float]

    public init() throws {
        guard let url = Bundle.module.url(forResource: "visai-mel-stats", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let stats = try JSONDecoder().decode(Stats.self, from: Data(contentsOf: url))
        guard stats.mean.count == Self.bins, stats.std.count == Self.bins else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.stats = (stats.mean, stats.std)
        filters = Self.slaneyFilters()
        // Periodic Hann over 400 samples, centred in the 512-sample frame.
        window = (0..<Self.fftSize).map { i in
            (56..<456).contains(i) ? Float(0.5 - 0.5 * cos(2 * Double.pi * Double(i - 56) / 400)) : 0
        }
    }

    public static func frameCount(samples: Int) -> Int { samples / hop + 1 }
    public static func encoderLength(samples: Int) -> Int { (frameCount(samples: samples) + 7) / 8 }

    /// Returns 3001 × 80 values, row by row. Frames past the end of the audio hold the value of silence.
    public func features(_ samples: [Float]) -> [Float] {
        let samples = samples.prefix(Self.maxSamples)
        let pad = Self.fftSize / 2
        var signal = [Float](repeating: 0, count: Self.maxSamples + 2 * pad)
        var previous: Float = 0
        for (i, sample) in samples.enumerated() {
            signal[pad + i] = sample - 0.97 * previous
            previous = sample
        }

        let silence = normalized([Float](repeating: 0, count: Self.bins))
        var output: [Float] = []
        output.reserveCapacity(Self.frames * Self.bins)

        let setup = vDSP_DFT_zrop_CreateSetup(nil, vDSP_Length(Self.fftSize), .FORWARD)!
        defer { vDSP_DFT_DestroySetup(setup) }
        let half = Self.fftSize / 2
        var frame = [Float](repeating: 0, count: Self.fftSize)
        var evens = [Float](repeating: 0, count: half), odds = evens, real = evens, imaginary = evens
        var power = [Float](repeating: 0, count: half + 1)

        for t in 0..<Self.frames {
            let start = t * Self.hop
            guard start < pad + samples.count else {
                output.append(contentsOf: silence)
                continue
            }
            signal.withUnsafeBufferPointer { vDSP_vmul($0.baseAddress! + start, 1, window, 1, &frame, 1, vDSP_Length(Self.fftSize)) }
            for i in 0..<half {
                evens[i] = frame[2 * i]
                odds[i] = frame[2 * i + 1]
            }
            vDSP_DFT_Execute(setup, evens, odds, &real, &imaginary)
            // The packed real transform returns twice the mathematical value, and Nyquist in imaginary[0].
            power[0] = real[0] * real[0] / 4
            power[half] = imaginary[0] * imaginary[0] / 4
            for k in 1..<half {
                power[k] = (real[k] * real[k] + imaginary[k] * imaginary[k]) / 4
            }
            output.append(contentsOf: normalized(filters.map { filter in
                var sum: Float = 0
                for (i, weight) in filter.weights.enumerated() { sum += power[filter.start + i] * weight }
                return sum
            }))
        }
        return output
    }

    private func normalized(_ energies: [Float]) -> [Float] {
        energies.indices.map { (log(energies[$0] + Self.logGuard) - stats.mean[$0]) / stats.std[$0] }
    }

    /// Slaney-scale triangular filters with Slaney area normalisation, 0–8000 Hz.
    private static func slaneyFilters() -> [Filter] {
        let step = 200.0 / 3, logStart = 1000.0, melLogStart = 15.0, logStep = log(6.4) / 27
        func mel(_ hz: Double) -> Double { hz < logStart ? hz / step : melLogStart + log(hz / logStart) / logStep }
        func hertz(_ mel: Double) -> Double { mel < melLogStart ? mel * step : logStart * exp(logStep * (mel - melLogStart)) }

        let top = mel(8000)
        let edges = (0..<bins + 2).map { hertz(top * Double($0) / Double(bins + 1)) }
        return (0..<bins).map { b in
            let (low, centre, high) = (edges[b], edges[b + 1], edges[b + 2])
            let weights = (0...fftSize / 2).map { k -> Float in
                let hz = Double(k) * 16000 / Double(fftSize)
                return Float(max(0, min((hz - low) / (centre - low), (high - hz) / (high - centre))) * 2 / (high - low))
            }
            let start = weights.firstIndex { $0 > 0 } ?? 0
            let end = weights.lastIndex { $0 > 0 } ?? 0
            return Filter(start: start, weights: Array(weights[start...end]))
        }
    }
}
