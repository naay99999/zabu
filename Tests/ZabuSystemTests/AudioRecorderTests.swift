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

    @Test(arguments: [(2, 1), (4, 0), (4, 3)]) func hearsAVoiceOnAnyChannel(channels: Int, voice: Int) throws {
        let layout = AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | UInt32(channels))!
        let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channelLayout: layout)
        let source = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 48000)!
        source.frameLength = 48000
        for channel in 0..<channels {
            for i in 0..<48000 {
                source.floatChannelData![channel][i] = channel == voice ? 0.5 * sin(2 * .pi * 440 * Float(i) / 48000) : 0
            }
        }
        var buffer = SampleBuffer()
        try buffer.append(source)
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

    @Test @MainActor func interruptionKeepsAudio() throws {
        let recorder = AudioRecorder()
        var interruptions = 0
        recorder.onInterrupted = {
            #expect($0 == .noMicrophone)
            interruptions += 1
        }
        for chunk in sine(rate: 16000, channels: 1) { recorder.sink.append(chunk) }
        recorder.handleInterruption(.noMicrophone)
        recorder.handleInterruption(.timeLimit)
        #expect(interruptions == 1)
        #expect(abs(try recorder.stop().count - 16000) <= 200)
        #expect(try recorder.stop().isEmpty)
    }

    @Test func sinkReportsLoudness() {
        let sink = SampleSink()
        #expect(sink.level == 0)
        for chunk in sine(rate: 48000, channels: 1) { sink.append(chunk) }
        #expect(sink.level > 0.9)
    }

    @Test @MainActor func idleRecorderHasNoLevel() {
        let recorder = AudioRecorder()
        for chunk in sine(rate: 16000, channels: 1) { recorder.sink.append(chunk) }
        #expect(recorder.level() == 0)
    }

    @Test @MainActor func discardDropsAudio() throws {
        let recorder = AudioRecorder()
        for chunk in sine(rate: 16000, channels: 1) { recorder.sink.append(chunk) }
        recorder.discard()
        #expect(try recorder.stop().isEmpty)
    }
}
