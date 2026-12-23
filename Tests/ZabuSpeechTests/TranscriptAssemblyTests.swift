import Testing
@testable import ZabuSpeech

@Suite struct TranscriptAssemblyTests {
    @Test func collapse() {
        #expect(TranscriptAssembly.collapseCTC([0, 5, 5, 0, 5, 7, 7, 9], length: 7) == [5, 5, 7])
        #expect(TranscriptAssembly.collapseCTC([], length: 0) == [])
    }
    @Test func limitFallsBackToCTC() {
        #expect(TranscriptAssembly.choose(aed: [1, 1, 1], reachedLimit: true, ctc: [2]) == [2])
        #expect(TranscriptAssembly.choose(aed: [1], reachedLimit: false, ctc: [2]) == [1])
    }
    @Test func joinSkipsEmpty() {
        #expect(TranscriptAssembly.join(["ก", "", " b "]) == "ก b")
        #expect(TranscriptAssembly.join([]) == "")
    }
}
