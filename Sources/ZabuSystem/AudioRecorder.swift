import AVFoundation

/// Collects audio in any format as 16 kHz mono.
struct SampleBuffer {
    private static let format = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!

    private(set) var samples: [Float] = []
    private var converter: AVAudioConverter?

    mutating func append(_ buffer: AVAudioPCMBuffer) throws {
        guard buffer.frameLength > 0 else { return }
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
}

/// Receives buffers on the audio thread and hands them over to the main actor.
final class SampleSink: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = SampleBuffer()

    func append(_ chunk: AVAudioPCMBuffer) {
        lock.withLock { try? buffer.append(chunk) }
    }

    func take() -> [Float] {
        lock.withLock {
            defer { buffer = SampleBuffer() }
            return buffer.samples
        }
    }
}

/// Records the default microphone into memory. Nothing is written to disk.
@MainActor public final class AudioRecorder {
    public enum Failure: Error { case noMicrophone, notAuthorized }

    public static let maxDuration: TimeInterval = 300

    /// No microphone is left or the time limit was reached. `stop()` still returns what was recorded.
    public var onInterrupted: (() -> Void)?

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
            if !Task.isCancelled { self?.handleInterruption() }
        }
    }

    public func stop() -> [Float] {
        tearDown()
        return sink.take()
    }

    public func discard() {
        _ = stop()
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
        do { try startEngine() } catch { handleInterruption() }
    }

    func handleInterruption() {
        guard !wasInterrupted else { return }
        wasInterrupted = true
        tearDown()
        onInterrupted?()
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
