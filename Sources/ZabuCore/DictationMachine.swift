import Foundation

/// Decides what a key press, release or cancel means. Pure: callers perform the returned effect.
public struct DictationMachine: Sendable, Equatable {
    public enum State: Sendable, Equatable {
        case idle
        case held(since: TimeInterval)
        case latched
        case transcribing
    }

    public enum Event: Sendable {
        case press(TimeInterval)
        case release(TimeInterval)
        case cancel
        /// The recording hit its time limit or the microphone went away.
        case stopRequested
        case finished
    }

    public enum Effect: Sendable, Equatable {
        case none
        case startRecording
        case stopAndTranscribe
        case discardRecording
        case cancelTranscription
        case notifyBusy
        case notifyNotReady
    }

    /// Releasing sooner than this keeps recording hands-free until the next press.
    public static let tapThreshold: TimeInterval = 0.3

    public private(set) var state: State = .idle
    public var isReady: Bool

    public init(isReady: Bool = false) {
        self.isReady = isReady
    }

    public mutating func handle(_ event: Event) -> Effect {
        switch (state, event) {
        case (.idle, .press(let time)):
            guard isReady else { return .notifyNotReady }
            state = .held(since: time)
            return .startRecording

        case (.held(let since), .release(let time)) where time - since < Self.tapThreshold:
            state = .latched
            return .none

        case (.held, .release), (.held, .stopRequested), (.latched, .press), (.latched, .stopRequested):
            state = .transcribing
            return .stopAndTranscribe

        case (.held, .cancel), (.latched, .cancel):
            state = .idle
            return .discardRecording

        case (.transcribing, .cancel):
            state = .idle
            return .cancelTranscription

        case (.transcribing, .press):
            return .notifyBusy

        case (.transcribing, .finished):
            state = .idle
            return .none

        default:
            return .none
        }
    }
}
