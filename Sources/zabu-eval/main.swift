import AVFoundation
import CoreML
import Foundation
import ZabuCore
import ZabuSpeech

let usage = """
    usage: zabu-eval <wavdir> --model DIR [--mode accurate|fast] [--raw] [--sentences FILE]
           zabu-eval <wavdir> --model DIR --sentences FILE --boost LISTS [--teach WORDS] [--perfect] [--units ne|gpu|cpu] [--texts]
           zabu-eval --rewrite CASES --model DIR --split tune|held|long [--mode prompt|polite|casual|formal]
           zabu-eval --rewrite CASES --model DIR --translator DIR --split tune|held|long --mode translate
               (both: [--examples FILE], results the user corrected)
    """

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(2)
}

func readWav(_ url: URL) throws -> [Float] {
    let file = try AVAudioFile(forReading: url)
    guard file.processingFormat.sampleRate == 16000, file.processingFormat.channelCount == 1,
          let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))
    else { fail("\(url.lastPathComponent): need 16 kHz mono") }
    try file.read(into: buffer)
    return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
}

var arguments = Array(CommandLine.arguments.dropFirst())
@MainActor func option(_ name: String) -> String? {
    guard let i = arguments.firstIndex(of: name) else { return nil }
    guard i + 1 < arguments.count else { fail(usage) }
    defer { arguments.removeSubrange(i...i + 1) }
    return arguments[i + 1]
}
let model = option("--model")
if let cases = option("--rewrite") {
    let split = option("--split") ?? "tune", mode = option("--mode"), translator = option("--translator"), examples = option("--examples")
    let modes = mode.map { [RewriteMode(rawValue: $0)] } ?? RewriteMode.allCases.filter { $0 != .translate }
    guard let model, translator != nil || !modes.contains(.translate), !modes.contains(nil), arguments.isEmpty else { fail(usage) }
    try await evaluateRewriting(casesFile: cases, model: model, translator: translator, examplesFile: examples, split: split, modes: modes.compactMap(\.self))
    exit(0)
}
let mode = EngineMode(rawValue: option("--mode") ?? "accurate")
let sentences = try option("--sentences").map {
    try String(contentsOfFile: $0, encoding: .utf8).split(separator: "\n").filter { !$0.allSatisfy(\.isWhitespace) }
}
let boostLists = option("--boost")
let taught = try option("--teach").map { try JSONDecoder().decode([VocabularyEntry].self, from: Data(contentsOf: URL(filePath: $0))) } ?? []
let units: MLComputeUnits = switch option("--units") {
case "ne": .cpuAndNeuralEngine
case "cpu": .cpuOnly
default: .cpuAndGPU
}
let showsTexts = arguments.contains("--texts")
arguments.removeAll { $0 == "--texts" }
let isPerfect = arguments.contains("--perfect")
arguments.removeAll { $0 == "--perfect" }
let raw = arguments.contains("--raw")
arguments.removeAll { $0 == "--raw" }
guard let model, let mode, arguments.count == 1 else { fail(usage) }

let folder = URL(filePath: arguments[0])
let wavs = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
    .filter { $0.pathExtension == "wav" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
guard !wavs.isEmpty else { fail("no .wav files in \(folder.path)") }

let modelURL = URL(filePath: model)
let engine = VisaiEngine(
    modelDirectory: modelURL,
    compiledCache: modelURL.deletingLastPathComponent().deletingLastPathComponent().appending(path: "compiled"),
    mode: mode)
let vocabulary = Vocabulary(user: [], builtIn: try DevVocabulary.load(), disabledBuiltIn: [])
let clock = ContinuousClock()
print("load \(try await clock.measure { try await engine.prepare() })")

if let boostLists {
    guard let sentences else { fail(usage) }
    try await evaluateBoosting(
        listsFile: boostLists, taught: taught, engine: engine, recordings: wavs.map { ($0.lastPathComponent, try readWav($0)) },
        sentences: sentences.map(String.init), units: units, isPerfect: isPerfect, showsTexts: showsTexts)
    exit(0)
}

var times: [Double] = []
var found = 0, total = 0
for (i, wav) in wavs.enumerated() {
    let samples = try readWav(wav)
    var text = ""
    let elapsed = try await clock.measure { text = try await engine.transcribe(samples).text }
    times.append(elapsed / .milliseconds(1))
    if !raw { text = vocabulary.apply(to: FillerFilter.apply(to: text)) }
    print("\(wav.lastPathComponent) \(Int(times[i])) ms  \(text)")

    if let sentences, i < sentences.count {
        let flat = text.lowercased().filter { !$0.isWhitespace }
        let terms = sentences[i].matches(of: /[A-Za-z]+/).map { $0.output.lowercased() }
        let missing = terms.filter { !flat.contains($0) }
        total += terms.count
        found += terms.count - missing.count
        if !missing.isEmpty { print("    missing: \(missing.joined(separator: ", "))") }
    }
}
print("median \(Int(times.sorted()[times.count / 2])) ms, max \(Int(times.max()!)) ms")
if total > 0 { print("terms \(found)/\(total)") }
