import SwiftUI
import ZabuCore

/// Zabu standing at the bottom of the screen, with the status written on its side.
struct CharacterView: View {
    static let size = CGSize(width: 720, height: ZabuDog<Never>.height + 16)
    private static let fontSize: CGFloat = 14
    private static let barsWidth: CGFloat = 36

    let stage: CharacterStage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let moves = stage.movesWithVoice && !reduceMotion
        GeometryReader { space in
            ZStack(alignment: .bottom) {
                Color.clear
                if let presentation = stage.presentation {
                    dog(presentation, moves: moves, available: space.size.width)
                        // Rises from behind the edge it stands on.
                        .offset(y: stage.isUp || reduceMotion ? 0 : space.size.height)
                        .opacity(stage.isUp || !reduceMotion ? 1 : 0)
                        .transition(reduceMotion ? .identity : .offset(y: space.size.height))
                }
            }
            .animation(reduceMotion ? nil : .spring(duration: 0.25, bounce: 0.2), value: stage.isUp)
        }
        .clipped()
    }

    private func dog(_ presentation: Presentation, moves: Bool, available: CGFloat) -> some View {
        let length = Self.bodyLength(
            message: presentation.message, showsLevel: presentation.showsLevel, stretch: moves ? stage.stretch : 0,
            available: available)
        return ZabuDog(presentation.pose, earLift: moves ? CGFloat(stage.level) : 0, bodyLength: length) {
            HStack(spacing: 8) {
                if presentation.showsLevel { LevelBars(level: CGFloat(stage.level)) }
                Text(presentation.message)
                    .font(.system(size: Self.fontSize, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        }
        .animation(moves ? .easeOut(duration: 0.2) : nil, value: length)
        .animation(moves ? .easeOut(duration: 0.08) : nil, value: stage.level)
    }

    static func textWidth(_ message: String) -> CGFloat {
        let font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        return (message as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
    }

    /// Room for the message plus the stretch, as far as the panel allows.
    static func bodyLength(message: String, showsLevel: Bool, stretch: CGFloat, available: CGFloat) -> CGFloat {
        let needed = textWidth(message) + 12 + (showsLevel ? barsWidth : 0) + stretch
        return max(0, min(needed, available - ZabuDog<Never>.width(bodyLength: 0)))
    }
}

/// How loud the microphone hears the user. Flat means silence.
struct LevelBars: View {
    private static let weights: [CGFloat] = [0.45, 0.8, 1, 0.7, 0.4]
    let level: CGFloat

    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(Self.weights.indices, id: \.self) { index in
                Capsule().frame(width: 3, height: 3 + 19 * level * Self.weights[index])
            }
        }
        .frame(height: 22)
    }
}
