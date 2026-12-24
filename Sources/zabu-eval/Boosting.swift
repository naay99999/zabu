import CoreML
import Foundation
import ZabuCore
import ZabuSpeech

/// Answers with the right text, as if the first model never made a mistake.
private actor PerfectEngine: TranscriptionEngine {
    var text = ""
    func answer(_ text: String) { self.text = text }
    func prepare() async throws {}
    func transcribe(_ samples: [Float]) async throws -> Transcript { Transcript(text: text) }
    func preview(_ samples: [Float]) async throws -> String { text }
}

/// Characters to change to get from one text to the other, spaces and capitals aside.
private func distance(_ a: String, _ b: String) -> Int {
    let a = a.lowercased().unicodeScalars.filter { $0 != " " }, b = b.lowercased().unicodeScalars.filter { $0 != " " }
    var row = Array(0...b.count)
    for (i, x) in a.enumerated() {
        var diagonal = row[0]
        row[0] = i + 1
        for (j, y) in b.enumerated() {
            (diagonal, row[j + 1]) = (row[j + 1], min(row[j + 1] + 1, row[j] + 1, diagonal + (x == y ? 0 : 1)))
        }
    }
    return row[b.count]
}

/// Counts what boosting finds and what it writes wrongly, for every list of words in a JSON file: {"name": ["term"]}.
/// "Worse" counts recordings whose text ends up further from the sentence, which also catches doubled words and lost
/// letters. With `isPerfect` the first model is replaced by the sentence itself: whatever boosting changes then is a mistake.
/// `taught` words only count for the boosted text, so harm they do shows up as "worse".
/// Prints totals only, because recordings and lists are private; `showsTexts` prints the texts too.
func evaluateBoosting(
    listsFile: String, taught: [VocabularyEntry], engine: VisaiEngine, recordings: [(name: String, samples: [Float])], sentences: [String],
    units: MLComputeUnits, isPerfect: Bool, showsTexts: Bool
) async throws {
    let lists = try JSONDecoder().decode([String: [String]].self, from: Data(contentsOf: URL(filePath: listsFile)))
    let dev = try DevVocabulary.load()
    let untaught = Vocabulary(user: [], builtIn: dev, disabledBuiltIn: []), vocabulary = Vocabulary(user: taught, builtIn: dev, disabledBuiltIn: [])
    func finished(_ text: String, with vocabulary: Vocabulary = untaught) -> String { vocabulary.apply(to: FillerFilter.apply(to: text)) }
    func latinWords(_ text: String) -> Set<String> { Set(text.lowercased().matches(of: /[a-z]+/).map { String($0.output) }) }
    func milliseconds(_ work: () async throws -> Transcript) async throws -> (Transcript, Double) {
        let start = ContinuousClock.now
        let result = try await work()
        return (result, (ContinuousClock.now - start) / .milliseconds(1))
    }
    func median(_ values: [Double]) -> Int { Int(values.sorted()[values.count / 2]) }

    let perfect = PerfectEngine(), base: any TranscriptionEngine = isPerfect ? perfect : engine
    let expected = sentences.map { $0.matches(of: /[A-Za-z]+/).map { $0.output.lowercased() } }
    for (name, terms) in lists.sorted(by: { $0.key < $1.key }) {
        let known = Set(dev.map(\.term)), wanted = Set(terms)
        let words = WordList.words(
            user: taught + terms.filter { !known.contains($0) }.map { VocabularyEntry(term: $0, aliases: []) },
            builtIn: dev, disabledBuiltIn: known.subtracting(wanted))
        let boosted = BoostingEngine(base: base, model: EdgeModel(units: units))
        await boosted.setWords(words)
        try await boosted.prepare()
        await boosted.finishLoading()

        var found = 0, total = 0, wrong = 0, worse = 0
        var plainTimes: [Double] = [], boostedTimes: [Double] = [], added: [Double] = []
        for (i, recording) in recordings.enumerated() where i < expected.count {
            await perfect.answer(sentences[i])
            // Taking turns, so that both see the machine in the same state. The fastest of three is the least disturbed.
            var best = (plain: Double.infinity, boosted: Double.infinity)
            var plain = Transcript(text: ""), result = plain
            for _ in 0..<(recordings.count > 20 ? 1 : 3) {
                let a = try await milliseconds { try await base.transcribe(recording.samples) }
                let b = try await milliseconds { try await boosted.transcribe(recording.samples) }
                (plain, result) = (a.0, b.0)
                best = (min(best.plain, a.1), min(best.boosted, b.1))
            }
            plainTimes.append(best.plain)
            boostedTimes.append(best.boosted)
            added.append(best.boosted - best.plain)

            let text = finished(result.text, with: vocabulary)
            let flat = text.lowercased().filter { !$0.isWhitespace }
            let missing = expected[i].filter { !flat.contains($0) }
            let allowed = Set(expected[i]).union(latinWords(finished(plain.text)))
            let mistakes = result.replacements.map(\.wanted).filter { !latinWords($0).isSubset(of: allowed) }
            let isWorse = distance(text, sentences[i]) > distance(finished(plain.text), sentences[i])
            if isWorse { worse += 1 }
            total += expected[i].count
            found += expected[i].count - missing.count
            wrong += mistakes.count
            if showsTexts, isWorse || !missing.isEmpty || !mistakes.isEmpty {
                print("\(recording.name) \(plain.text) → \(text)\n    missing: \(missing), wrong: \(mistakes)\(isWorse ? ", worse" : "")")
            }
        }
        print("\(name) (\(words.count) words): terms \(found)/\(total), wrong \(wrong), worse \(worse), "
            + "median \(median(plainTimes)) → \(median(boostedTimes)) ms, added \(median(added)) ms, at most \(Int(added.max()!)) ms")
    }
}
