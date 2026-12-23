import Foundation
import ZabuCore
import ZabuSpeech

/// Transcribes what has been said so far, again and again, until its task is cancelled.
@MainActor struct LiveTranscriber {
    let engine: any TranscriptionEngine
    let interval: Duration
    /// The recording from a sample onwards.
    let audio: (Int) -> [Float]
    let show: (String) -> Void

    func run() async {
        /// Speech before this is finished with, so a long recording costs no more per round than a short one.
        var start = 0
        var finished: [String] = []
        while true {
            try? await Task.sleep(for: interval)
            guard !Task.isCancelled else { return }
            let samples = audio(start)
            guard AudioSegmenter.hasSpeech(samples) else { continue }
            var latest = ""
            let parts = AudioSegmenter.split(samples)
            for (i, part) in parts.enumerated() {
                // Live text is an extra: a failed round is skipped and the final text reports real problems.
                guard let text = try? await engine.preview(Array(samples[part])) else { break }
                guard !Task.isCancelled else { return }
                if i < parts.count - 1 {
                    finished.append(text)
                    start += part.count
                } else {
                    latest = text
                }
            }
            show((finished + [latest]).filter { !$0.isEmpty }.joined(separator: " "))
        }
    }
}
