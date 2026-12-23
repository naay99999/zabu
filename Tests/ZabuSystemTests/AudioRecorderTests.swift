import AVFoundation
import Testing
@testable import ZabuSystem

@Suite struct AudioRecorderTests {
    private func sine(rate: Double, channels: AVAudioChannelCount, seconds: Double = 1) -> [AVAudioPCMBuffer] {
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: channels)!
        let total = Int(rate * seconds), chunk = 4096
        return stride(from: 0, to: total, by: chunk).map { start in
            let count = min(chunk, total - start)
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count))!
            buffer.frameLength = AVAudioFrameCount(count)
            for channel in 0..<Int(channels) {
                for i in 0..<count {
                    buffer.floatChannelData![channel][i] = 0.5 * sin(2 * .pi * 440 * Float(start + i) / Float(rate))
                }
            }
            return buffer
        }
    }

    private func rms(_ samples: some Collection<Float>) -> Float {
        (samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)).squareRoot()
    }

    @Test func converts48kStereoTo16kMono() throws {
        var buffer = SampleBuffer()
        for chunk in sine(rate: 48000, channels: 2) { try buffer.append(chunk) }
        #expect(abs(buffer.samples.count - 16000) <= 200)
        #expect(abs(rms(buffer.samples[1000..<15000]) - 0.3536) < 0.018)
    }

    @Test func appendsAcrossFormatChange() throws {
        var buffer = SampleBuffer()
        for chunk in sine(rate: 48000, channels: 1) { try buffer.append(chunk) }
        let first = buffer.samples
        for chunk in sine(rate: 24000, channels: 1) { try buffer.append(chunk) }
        #expect(buffer.samples.starts(with: first))
        #expect(abs(buffer.samples.count - 32000) <= 400)
    }

    @Test @MainActor func interruptionKeepsAudio() {
        let recorder = AudioRecorder()
        var interruptions = 0
        recorder.onInterrupted = { interruptions += 1 }
        for chunk in sine(rate: 16000, channels: 1) { recorder.sink.append(chunk) }
        recorder.handleInterruption()
        recorder.handleInterruption()
        #expect(interruptions == 1)
        #expect(abs(recorder.stop().count - 16000) <= 200)
        #expect(recorder.stop().isEmpty)
    }

    @Test @MainActor func discardDropsAudio() {
        let recorder = AudioRecorder()
        for chunk in sine(rate: 16000, channels: 1) { recorder.sink.append(chunk) }
        recorder.discard()
        #expect(recorder.stop().isEmpty)
    }
}
