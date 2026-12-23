import AVFoundation
import Foundation

/// Private recordings and reference outputs that never leave the developer's machine.
public enum LocalAssets {
    public static let root = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "local")

    public static let available = ["voice-samples/01.wav", "golden/aed.json", "golden/mel-01.f32"]
        .allSatisfy { FileManager.default.fileExists(atPath: root.appending(path: $0).path) }

    public static func wav(_ stem: String) throws -> [Float] {
        let file = try AVAudioFile(forReading: root.appending(path: "voice-samples/\(stem).wav"))
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }

    public struct Reference: Decodable, Sendable { public let ids: [Int]; public let text: String }

    public static func references(_ name: String) throws -> [String: Reference] {
        try JSONDecoder().decode([String: Reference].self, from: Data(contentsOf: root.appending(path: "golden/\(name).json")))
    }
}
