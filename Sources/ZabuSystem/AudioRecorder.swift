import AVFoundation
import ZabuCore

/// Collects audio in any format as 16 kHz mono.
struct SampleBuffer {
    private static let format = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!

    private(set) var samples: [Float] = []
    private var converter: AVAudioConverter?
    private var energy: [Float] = []

    mutating func append(_ original: AVAudioPCMBuffer) throws {
        guard original.frameLength > 0 else { return }
        let buffer = try loudestChannel(of: original)
        if converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: Self.format)
            converter?.primeMethod = .none
        }
        let ratio = Self.format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
        guard let converter, let output = AVAudioPCMBuffer(pcmFormat: Self.format, frameCapacity: capacity) else {
            throw CocoaError(.featureUnsupported)
        }
        nonisolated(unsafe) var pending: AVAudioPCMBuffer? = buffer
        var failure: NSError?
        converter.convert(to: output, error: &failure) { _, status in
            defer { pending = nil }
            status.pointee = pending == nil ? .noDataNow : .haveData
            return pending
        }
        if let failure { throw failure }
        samples.append(contentsOf: UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
    }

    /// Audio interfaces often carry the voice on one input and silence on the rest, where mixing would only weaken it.
    private mutating func loudestChannel(of buffer: AVAudioPCMBuffer) throws -> AVAudioPCMBuffer {
        let channels = Int(buffer.format.channelCount), frames = Int(buffer.frameLength), stride = buffer.stride
        guard let source = buffer.floatChannelData,
              let format = AVAudioFormat(standardFormatWithSampleRate: buffer.format.sampleRate, channels: 1),
              let mono = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: buffer.frameLength),
              let target = mono.floatChannelData?[0]
        else { throw CocoaError(.featureUnsupported) }
        if energy.count != channels { energy = [Float](repeating: 0, count: channels) }
        for channel in 0..<channels {
            for i in 0..<frames { energy[channel] += source[channel][i * stride] * source[channel][i * stride] }
        }
        let loudest = energy.indices.max { energy[$0] < energy[$1] } ?? 0
        for i in 0..<frames { target[i] = source[loudest][i * stride] }
        mono.frameLength = buffer.frameLength
        return mono
    }
}

/// Receives buffers on the audio thread and hands them over to the main actor.
final class SampleSink: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = SampleBuffer()
    private var failure: (any Error)?
    private var meter = LevelMeter()

    var level: Float { lock.withLock { meter.level } }

    /// A copy of what has been recorded from a sample onwards.
    func samples(from start: Int) -> [Float] {
        lock.withLock { Array(buffer.samples.dropFirst(start)) }
    }

    func append(_ chunk: AVAudioPCMBuffer) {
        lock.withLock {
            let before = buffer.samples.count
            do { try buffer.append(chunk) } catch { failure = error }
            meter.add(buffer.samples[before...])
        }
    }

    /// Fails only when nothing at all could be read from the microphone.
    func take() throws -> [Float] {
        try lock.withLock {
            defer {
                buffer = SampleBuffer()
                failure = nil
            }
            if buffer.samples.isEmpty, let failure { throw failure }
            return buffer.samples
        }
    }
}

/// Records the default microphone into memory. Nothing is written to disk.
@MainActor public final class AudioRecorder {
    public enum Failure: Error { case noMicrophone, notAuthorized }
    public enum Interruption: Sendable { case noMicrophone, timeLimit }

    public static let maxDuration: TimeInterval = 300

    /// Recording ended by itself. `stop()` still returns what was recorded.
    public var onInterrupted: ((Interruption) -> Void)?

    private(set) var sink = SampleSink()
    private var engine: AVAudioEngine?
    private var observer: (any NSObjectProtocol)?
    private var limit: Task<Void, Never>?
    private var wasInterrupted = false

    public init() {}

    public func start() throws {
        // Without permission the system delivers silence instead of an error.
        guard Permissions.microphone == .authorized else { throw Failure.notAuthorized }
        tearDown()
        sink = SampleSink()
        wasInterrupted = false

        try startEngine()
        limit = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.maxDuration))
            if !Task.isCancelled { self?.handleInterruption(.timeLimit) }
        }
    }

    public func stop() throws -> [Float] {
        tearDown()
        return try sink.take()
    }

    public func discard() {
        _ = try? stop()
    }

    /// 16 kHz mono, without stopping.
    public func samples(from start: Int) -> [Float] { sink.samples(from: start) }

    /// How loud it is right now, from 0 to 1. Zero when not recording.
    public func level() -> Float {
        engine == nil ? 0 : sink.level
    }

    private func startEngine() throws {
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw Failure.noMicrophone }
        input.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.tap(into: sink))
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleDeviceChange() }
        }
        self.engine = engine
        do {
            try engine.start()
        } catch {
            stopEngine()
            throw error
        }
    }

    /// Bluetooth headsets also report a change when their microphone switches on, so keep recording with whatever
    /// microphone is available and give up only when there is none.
    private func handleDeviceChange() {
        guard let engine, !engine.isRunning else { return }
        stopEngine()
        do { try startEngine() } catch { handleInterruption(.noMicrophone) }
    }

    func handleInterruption(_ reason: Interruption) {
        guard !wasInterrupted else { return }
        wasInterrupted = true
        tearDown()
        onInterrupted?(reason)
    }

    /// Built outside the main actor because the audio thread calls it.
    private nonisolated static func tap(into sink: SampleSink) -> AVAudioNodeTapBlock {
        { buffer, _ in sink.append(buffer) }
    }

    private func tearDown() {
        limit?.cancel()
        limit = nil
        stopEngine()
    }

    private func stopEngine() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }
}
