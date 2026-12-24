import CoreML
import Foundation
import ZabuCore
import ZabuSpeech

/// Counts what boosting finds and what it writes wrongly, for every list of words in a JSON file: {"name": ["term"]}.
/// Prints totals only, because recordings and lists are private; `showsTexts` prints the texts too.
func evaluateBoosting(
    listsFile: String, engine: VisaiEngine, recordings: [(name: String, samples: [Float])], sentences: [String],
    units: MLComputeUnits, showsTexts: Bool
) async throws {
    let lists = try JSONDecoder().decode([String: [String]].self, from: Data(contentsOf: URL(filePath: listsFile)))
    let dev = try DevVocabulary.load()
    let vocabulary = Vocabulary(user: [], builtIn: dev, disabledBuiltIn: [])
    func finished(_ text: String) -> String { vocabulary.apply(to: FillerFilter.apply(to: text)) }
    func latinWords(_ text: String) -> Set<String> { Set(text.lowercased().matches(of: /[a-z]+/).map { String($0.output) }) }
    func milliseconds(_ work: () async throws -> Transcript) async throws -> (Transcript, Double) {
        let start = ContinuousClock.now
        let result = try await work()
        return (result, (ContinuousClock.now - start) / .milliseconds(1))
    }
    func median(_ values: [Double]) -> Int { Int(values.sorted()[values.count / 2]) }

    let expected = sentences.map { $0.matches(of: /[A-Za-z]+/).map { $0.output.lowercased() } }
    for (name, terms) in lists.sorted(by: { $0.key < $1.key }) {
        let known = Set(dev.map(\.term)), wanted = Set(terms)
        let words = WordList.words(
            user: terms.filter { !known.contains($0) }.map { VocabularyEntry(term: $0, aliases: []) },
            builtIn: dev, disabledBuiltIn: known.subtracting(wanted))
        let boosted = BoostingEngine(base: engine, model: EdgeModel(units: units))
        await boosted.setWords(words)
        try await boosted.prepare()
        await boosted.finishLoading()

        var found = 0, total = 0, wrong = 0
        var plainTimes: [Double] = [], boostedTimes: [Double] = [], added: [Double] = []
        for (i, recording) in recordings.enumerated() where i < expected.count {
            // Taking turns, so that both see the machine in the same state. The fastest of three is the least disturbed.
            var best = (plain: Double.infinity, boosted: Double.infinity)
            var plain = Transcript(text: ""), result = plain
            for _ in 0..<3 {
                let a = try await milliseconds { try await engine.transcribe(recording.samples) }
                let b = try await milliseconds { try await boosted.transcribe(recording.samples) }
                (plain, result) = (a.0, b.0)
                best = (min(best.plain, a.1), min(best.boosted, b.1))
            }
            plainTimes.append(best.plain)
            boostedTimes.append(best.boosted)
            added.append(best.boosted - best.plain)

            let text = finished(result.text)
            let flat = text.lowercased().filter { !$0.isWhitespace }
            let missing = expected[i].filter { !flat.contains($0) }
            let allowed = Set(expected[i]).union(latinWords(finished(plain.text)))
            let mistakes = result.replacements.map(\.wanted).filter { !latinWords($0).isSubset(of: allowed) }
            total += expected[i].count
            found += expected[i].count - missing.count
            wrong += mistakes.count
            if showsTexts { print("\(recording.name) \(text)\n    missing: \(missing), wrong: \(mistakes)") }
        }
        print("\(name) (\(words.count) words): terms \(found)/\(total), wrong \(wrong), "
            + "median \(median(plainTimes)) → \(median(boostedTimes)) ms, added \(median(added)) ms, at most \(Int(added.max()!)) ms")
    }
}
