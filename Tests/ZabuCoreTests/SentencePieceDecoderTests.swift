import Foundation
import Testing
import TestSupport
@testable import ZabuCore

@Suite struct SentencePieceDecoderTests {
    @Test func decodesPiecesBytesAndControls() {
        let decoder = SentencePieceDecoder(pieces: [
            ("<pad>", 3), ("▁ชื่อ", 1), ("▁status", 1), ("<0xE0>", 6), ("<0xB8>", 6), ("<0x81>", 6),
        ])
        #expect(decoder.decode([0, 1, 2, 0]) == "ชื่อ status")
        #expect(decoder.decode([3, 4, 5]) == "ก")
        #expect(decoder.decode([1, 99, -1]) == "ชื่อ")
        #expect(decoder.decode([]) == "")
    }

    @Test func dropsEveryLeadingSpace() {
        let decoder = SentencePieceDecoder(pieces: [("▁", 1), ("▁deploy", 1)])
        #expect(decoder.decode([0, 1, 0, 1]) == "deploy  deploy")
    }

    @Test func rejectsTruncatedModel() {
        // Field 1, length 100, but only two bytes follow.
        #expect(throws: (any Error).self) { try SentencePieceDecoder(modelData: Data([0x0A, 100, 1, 2])) }
    }

    @Test(.enabled(if: LocalAssets.available)) func matchesReferenceText() throws {
        let model = LocalAssets.root.appending(path: "models/visai/offline/tokenizer.model")
        let decoder = try SentencePieceDecoder(modelData: Data(contentsOf: model))
        for name in ["aed", "ctc"] {
            for (stem, reference) in try LocalAssets.references(name) {
                #expect(decoder.decode(reference.ids) == reference.text, "\(name) \(stem)")
            }
        }
    }

    @Test func textsById() {
        let decoder = SentencePieceDecoder(pieces: [("<unk>", 2), ("▁co", 1), ("<s>", 3), ("<0x41>", 6), ("mmit", 1)])
        #expect(decoder.texts == ["", " co", "", "", "mmit"])
    }
}
