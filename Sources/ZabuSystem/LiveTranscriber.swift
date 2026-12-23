import Foundation
import ZabuCore
import ZabuSpeech

/// Transcribes what has been said so far, again and again, until its task is cancelled.
@MainActor struct LiveTranscriber {
    let engine: any TranscriptionEngine
    let interval: Duration
    /// The recording from a sample onwards.
    let audio: (Int) -> [Float]
    /// Applied to each piece once, because cleaning everything again would take longer and longer.
    let clean: (String) -> String
    let show: (String) -> Void

    func run() async {
        /// Speech before this is finished with, so a long recording costs no more per round than a short one.
        var start = 0
        var finished: [String] = []
        rounds: while true {
            try? await Task.sleep(for: interval)
            guard !Task.isCancelled else { return }
            let samples = audio(start)
            guard AudioSegmenter.hasSpeech(samples) else { continue }
            var latest = ""
            let parts = AudioSegmenter.split(samples)
            for (i, part) in parts.enumerated() {
                let text = try? await engine.preview(Array(samples[part]))
                guard !Task.isCancelled else { return }
                // Live text is an extra: a failed round is skipped and the final text reports real problems.
                guard let text else { continue rounds }
                if i < parts.count - 1 {
                    finished.append(clean(text))
                    start += part.count
                } else {
                    latest = clean(text)
                }
            }
            show((finished + [latest]).filter { !$0.isEmpty }.joined(separator: " "))
        }
    }
}
