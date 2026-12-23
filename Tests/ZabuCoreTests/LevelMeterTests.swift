import Foundation
import Testing
@testable import ZabuCore

@Suite struct LevelMeterTests {
    /// A square wave, whose RMS equals its amplitude.
    private func tone(dBFS: Float, count: Int = 512) -> ArraySlice<Float> {
        let amplitude = pow(10, dBFS / 20)
        return (0..<count).map { $0 % 2 == 0 ? amplitude : -amplitude }[...]
    }

    @Test(arguments: [(-50, 0), (-32.5, 0.5), (-15, 1), (0, 1), (-80, 0)] as [(Float, Float)])
    func mapsLoudness(dBFS: Float, expected: Float) {
        var meter = LevelMeter()
        meter.add(tone(dBFS: dBFS))
        #expect(abs(meter.level - expected) < 0.01)
    }
    @Test func silenceAndNothingAreZero() {
        var meter = LevelMeter()
        meter.add([])
        meter.add(ArraySlice(repeating: 0, count: 512))
        #expect(meter.level == 0)
    }
    @Test func fallsGraduallyWithinHalfASecond() {
        var meter = LevelMeter()
        meter.add(tone(dBFS: -15))
        for _ in 0..<15 {
            let before = meter.level
            meter.add(ArraySlice(repeating: 0, count: 512))
            #expect(meter.level < before || before == 0)
        }
        #expect(meter.level < 0.05)
    }
}
