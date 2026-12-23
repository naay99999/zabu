import Testing
@testable import ZabuCore

@Suite struct DictationMachineTests {
    private func ready() -> DictationMachine { DictationMachine(isReady: true) }

    @Test func holdThenRelease() {
        var m = ready()
        #expect(m.handle(.press(10)) == .startRecording)
        #expect(m.handle(.release(11)) == .stopAndTranscribe)
        #expect(m.state == .transcribing)
        #expect(m.handle(.finished) == .none)
        #expect(m.state == .idle)
    }

    @Test func tapLatchesThenTapStops() {
        var m = ready()
        _ = m.handle(.press(10))
        #expect(m.handle(.release(10.29)) == .none)
        #expect(m.state == .latched)
        #expect(m.handle(.press(20)) == .stopAndTranscribe)
        #expect(m.handle(.release(20.1)) == .none)
        #expect(m.state == .transcribing)
    }

    @Test func releaseAtThresholdIsHold() {
        var m = ready()
        _ = m.handle(.press(0))
        #expect(m.handle(.release(0.3)) == .stopAndTranscribe)
    }

    @Test func cancelWhileHeldIgnoresLaterRelease() {
        var m = ready()
        _ = m.handle(.press(0))
        #expect(m.handle(.cancel) == .discardRecording)
        #expect(m.handle(.release(2)) == .none)
        #expect(m.state == .idle)
    }

    @Test func cancelWhileLatched() {
        var m = ready()
        _ = m.handle(.press(0))
        _ = m.handle(.release(0.1))
        #expect(m.handle(.cancel) == .discardRecording)
        #expect(m.state == .idle)
    }

    @Test func cancelWhileTranscribing() {
        var m = ready()
        _ = m.handle(.press(0))
        _ = m.handle(.release(1))
        #expect(m.handle(.cancel) == .cancelTranscription)
        #expect(m.state == .idle)
    }

    @Test func pressWhileTranscribingIsBusy() {
        var m = ready()
        _ = m.handle(.press(0))
        _ = m.handle(.release(1))
        #expect(m.handle(.press(2)) == .notifyBusy)
        #expect(m.state == .transcribing)
    }

    @Test func pressWhenNotReady() {
        var m = DictationMachine()
        #expect(m.handle(.press(0)) == .notifyNotReady)
        #expect(m.state == .idle)
    }

    @Test func stopRequestedEndsHeldAndLatched() {
        var held = ready()
        _ = held.handle(.press(0))
        #expect(held.handle(.stopRequested) == .stopAndTranscribe)
        #expect(held.state == .transcribing)

        var latched = ready()
        _ = latched.handle(.press(0))
        _ = latched.handle(.release(0.1))
        #expect(latched.handle(.stopRequested) == .stopAndTranscribe)
        #expect(latched.state == .transcribing)
    }

    @Test func idleIgnoresReleaseCancelStopFinished() {
        var m = ready()
        for event in [DictationMachine.Event.release(1), .cancel, .stopRequested, .finished] {
            #expect(m.handle(event) == .none)
            #expect(m.state == .idle)
        }
    }
}
