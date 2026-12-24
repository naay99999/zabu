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

/// Rewrites the made-up cases in every mode and reports what the automatic checks find.
func evaluateRewriting(casesFile: String, model: String, split: String, modes: [RewriteMode]) async throws {
    let cases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: URL(filePath: casesFile))).filter { $0.split == split }
    let rewriter = TyphoonRewriter(modelDirectory: URL(filePath: model))
    let clock = ContinuousClock()
    print("load \(try await clock.measure { try await rewriter.prepare() })")

    var summary: [String] = []
    for mode in modes {
        print("\n## \(mode.rawValue)")
        var times: [Double] = [], flagged = 0, unusable = 0, noticed = 0
        // The first text also reads the examples, which later ones reuse.
        _ = try await rewriter.rewrite("ทดสอบ", mode: mode, ending: .khrap)
        for test in cases {
            var result = ""
            let time = try await clock.measure {
                do { result = try await rewriter.rewrite(test.text, mode: mode, ending: .khrap) } catch RewriteError.tooLong {}
            }
            if test.text.count <= 100 || split == "long" { times.append(time / .seconds(1)) }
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
            + String(format: "median %.2fs max %.2fs", times[times.count / 2], times.last!))
    }
    print("\n" + summary.joined(separator: "\n"))
}
