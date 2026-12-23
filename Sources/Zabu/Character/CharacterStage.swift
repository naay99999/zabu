import Observation
import SwiftUI
import ZabuCore
import ZabuSystem

/// Decides when the character is on screen and what it is doing there.
@MainActor @Observable final class CharacterStage {
    private(set) var presentation: Presentation?
    /// False while it is on its way out.
    private(set) var isUp = false
    private(set) var level: Float = 0
    private(set) var stretch: CGFloat = 0
    var movesWithVoice = true

    @ObservationIgnored private(set) var isOnScreen = false
    @ObservationIgnored private(set) var exit: Task<Void, Never>?
    @ObservationIgnored var onScreenChange: ((Bool) -> Void)?
    /// Time to choose the screen: on appearing, and when a dictation starts while something else is showing.
    @ObservationIgnored var onPlace: (() -> Void)?
    @ObservationIgnored private var listening: Task<Void, Never>?
    @ObservationIgnored private let exitTime: Duration
    @ObservationIgnored private let readLevel: () -> Float

    init(exitTime: Duration = .milliseconds(250), level: @escaping () -> Float) {
        self.exitTime = exitTime
        readLevel = level
    }

    func present(_ next: Presentation?) {
        guard let next else { return leave() }
        exit?.cancel()
        exit = nil
        let isSameDictation = isUp && presentation?.showsLevel == true
        if !isOnScreen || (next.showsLevel && !isSameDictation) { onPlace?() }
        presentation = next
        if next.showsLevel { listen() } else { stopListening() }
        if !isOnScreen {
            isOnScreen = true
            onScreenChange?(true)
        }
        isUp = true
    }

    private func leave() {
        guard isUp else { return }
        isUp = false
        stopListening()
        exit = Task { [weak self, exitTime] in
            try? await Task.sleep(for: exitTime)
            guard !Task.isCancelled, let self else { return }
            isOnScreen = false
            presentation = nil
            onScreenChange?(false)
        }
    }

    private func listen() {
        guard listening == nil else { return }
        let start = ContinuousClock.now
        listening = Task { [weak self] in
            while !Task.isCancelled, let self {
                level = readLevel()
                stretch = PanelPlacement.stretch(after: start.duration(to: .now) / .seconds(1))
                try? await Task.sleep(for: .milliseconds(33))
            }
        }
    }

    private func stopListening() {
        listening?.cancel()
        listening = nil
        level = 0
        stretch = 0
    }
}
