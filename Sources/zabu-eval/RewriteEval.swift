import Foundation
import ZabuCore
import ZabuRewrite

private struct Case: Decodable {
    var id, split, group, text: String
    /// Every requirement lists the forms that satisfy it.
    var must: [[String]]
    var mustNot: [String]

    func problems(in result: String) -> [String] {
        let flat = Self.flat(result)
        return must.filter { forms in !forms.contains { flat.contains(Self.flat($0)) } }.map { "missing \($0[0])" }
            + mustNot.filter { flat.contains(Self.flat($0)) }.map { "has \($0)" }
    }
    private static func flat(_ text: String) -> String { text.lowercased().filter { !$0.isWhitespace } }
}

private struct Example: Decodable {
    var mode: RewriteMode
    var spoken, written: String
}

/// Rewrites the made-up cases in every mode and reports what the automatic checks find.
func evaluateRewriting(casesFile: String, model: String, translator: String?, examplesFile: String?, split: String, modes: [RewriteMode]) async throws {
    let cases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: URL(filePath: casesFile))).filter { $0.split == split }
    let rewriter = RewriterPair(
        rewriter: RewriterHost(TyphoonRewriter(modelDirectory: URL(filePath: model))),
        translator: RewriterHost(ChindaTranslator(modelDirectory: URL(filePath: translator ?? model))), canRewrite: { true })
    let examples = try examplesFile.map { try JSONDecoder().decode([Example].self, from: Data(contentsOf: URL(filePath: $0))) } ?? []
    let clock = ContinuousClock()
    var summary: [String] = []
    for mode in modes {
        print("\n## \(mode.rawValue)")
        print("load \(try await clock.measure { try await rewriter.prepare(for: mode) })")
        var times: [Double] = [], detours: [Double] = [], flagged = 0, unusable = 0, noticed = 0
        // The first text also reads the examples, which later ones reuse.
        _ = try await rewriter.rewrite(RewriteRequest(text: "ทดสอบ", mode: mode, ending: .khrap))
        let all = examples.filter { $0.mode == mode }.map {
            RewriteExample(mode: mode, ending: .khrap, spoken: $0.spoken, written: $0.written)
        }
        // As in the app, except for a mode that does not learn, to see what that would do.
        let corrected = mode.learnsFromExamples ? all.fitting(mode, ending: .khrap) : all
        for test in cases {
            var result = ""
            // As in the app. The other modes were measured without it.
            let spoken = mode == .translate ? FillerFilter.apply(to: test.text) : test.text
            // The next text would not wait for this switch either.
            try await rewriter.prepare(for: mode)
            let time = try await clock.measure {
                do { result = try await rewriter.rewrite(RewriteRequest(
                    text: spoken, mode: mode, ending: .khrap,
                    examples: corrected)).text } catch RewriteError.tooLong {}
            }
            if mode == .translate, SpokenCorrection.isIn(spoken) { detours.append(time / .seconds(1)) }
            else if test.text.count <= 100 || split == "long" { times.append(time / .seconds(1)) }
            var notes = test.problems(in: result)
            if !notes.isEmpty { flagged += 1 }
            switch RewriteCheck.judge(original: test.text, result: result, mode: mode) {
            case .good: break
            case .checkWords(_, let words): noticed += 1; notes.append("notice: \(words.joined(separator: " "))")
            case .unusable: unusable += 1; notes.append("UNUSABLE")
            }
            if time > RewritePrompt.timeLimit(for: test.text, mode: mode) { notes.append("TOO SLOW") }
            print("\(test.id) \(String(format: "%.2f", time / .seconds(1)))s\n  < \(test.text)\n  > \(result.replacing("\n", with: " ⏎ "))"
                + (notes.isEmpty ? "" : "\n  ! \(notes.joined(separator: "; "))"))
        }
        times.sort()
        summary.append("\(mode.rawValue): flagged \(flagged)/\(cases.count), unusable \(unusable), notices \(noticed), "
            + String(format: "median %.2fs max %.2fs", times[times.count / 2], times.last!)
            + (detours.isEmpty ? "" : String(format: ", %d through both models: median %.2fs max %.2fs", detours.count, detours.sorted()[detours.count / 2], detours.max()!)))
    }
    print("\n" + summary.joined(separator: "\n"))
}
