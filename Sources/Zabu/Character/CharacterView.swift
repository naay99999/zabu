import SwiftUI
import ZabuCore

/// The bar in its window, held at the same relative spot as the window has on the screen.
struct CharacterView: View {
    /// Fixed, so the window never has to resize while the user speaks.
    static let size = CGSize(width: 520, height: 124)
    static let margin: CGFloat = 12

    let stage: CharacterStage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        PositionLayout(position: stage.position) {
            if stage.isUp, let presentation = stage.presentation {
                StatusBar(
                    presentation: presentation, level: CGFloat(stage.level),
                    earLift: stage.movesWithVoice && !reduceMotion ? CGFloat(stage.level) : 1)
                    .transition(reduceMotion ? .identity : .scale(scale: 0.85).combined(with: .opacity))
            }
        }
        .padding(Self.margin)
        .animation(reduceMotion ? nil : .spring(duration: 0.25, bounce: 0.15), value: stage.isUp)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: stage.presentation)
    }
}

/// Places one view at a share of the free space.
struct PositionLayout: Layout {
    var position: BarPosition

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(bounds.size))
            view.place(
                at: CGPoint(
                    x: bounds.minX + position.x * (bounds.width - size.width),
                    y: bounds.minY + position.y * (bounds.height - size.height)),
                proposal: ProposedViewSize(size))
        }
    }
}

/// Zabu's face, the sound level and what is being said, on glass.
struct StatusBar: View {
    let presentation: Presentation
    var level: CGFloat = 0
    var earLift: CGFloat = 1

    var body: some View {
        HStack(spacing: 10) {
            ZabuHead(presentation.pose, earLift: earLift).frame(height: 38)
                .animation(.easeOut(duration: 0.08), value: earLift)
            if presentation.showsLevel {
                LevelBars(level: level).animation(.easeOut(duration: 0.08), value: level)
            }
            // Two lines are visible, so there is no need to lay out a whole speech.
            BarText(
                text: (presentation.live ?? LiveText(settled: presentation.message)).end(keeping: 300, step: 200),
                hint: presentation.hint, badge: presentation.badge
            ).equatable()
        }
        .padding(EdgeInsets(top: 7, leading: 10, bottom: 7, trailing: 18))
        .frame(minHeight: 52)
        .zabuGlass()
        .fixedSize()
    }
}

/// Apart from the bar, because measuring a long text on every change of the sound level would be wasteful.
struct BarText: View, Equatable {
    static let maxWidth: CGFloat = 340
    private static let font = NSFont.systemFont(ofSize: 14, weight: .medium)
    private static let lineHeight = size(of: "ก ปู่ที่ Ag", width: .infinity).height

    let text: LiveText
    let hint: String?
    var badge: String?

    var body: some View {
        let size = Self.size(of: text.settled + text.tentative, width: Self.maxWidth)
        VStack(alignment: .leading, spacing: 1) {
            Text("\(text.settled)\(Text(text.tentative).foregroundStyle(.secondary))")
                .font(Font(Self.font))
                .fixedSize(horizontal: false, vertical: true)
                // The newest words are at the end, so older lines leave at the top.
                .frame(width: size.width, height: min(size.height, 2 * Self.lineHeight), alignment: .bottomLeading)
                .clipped()
            if hint != nil || badge != nil {
                HStack(spacing: 6) {
                    if let badge { Label(badge, systemImage: "sparkles").labelStyle(.titleAndIcon) }
                    if let hint { Text(hint) }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// As wide as the text needs up to `width`, and as tall as all of its lines.
    static func size(of text: String, width: CGFloat) -> CGSize {
        let bounds = (text as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin],
            attributes: [.font: font])
        // A little spare room, because SwiftUI may break lines a hair earlier than AppKit.
        return CGSize(width: min(width, bounds.width.rounded(.up) + 2), height: bounds.height.rounded(.up))
    }
}

extension View {
    /// Liquid Glass where the system has it.
    @ViewBuilder func zabuGlass() -> some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        if #available(macOS 26, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape).overlay(shape.strokeBorder(.separator))
        }
    }
}

/// How loud the microphone hears the user. Flat means silence.
struct LevelBars: View {
    private static let weights: [CGFloat] = [0.45, 0.8, 1, 0.7, 0.4]
    @Environment(\.colorScheme) private var colorScheme
    let level: CGFloat

    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(Self.weights.indices, id: \.self) { index in
                Capsule().frame(width: 3, height: 3 + 19 * level * Self.weights[index])
            }
        }
        .frame(height: 22)
        .foregroundStyle(colorScheme == .dark ? Color.zabuCoat : .zabuLine)
        .accessibilityHidden(true)
    }
}
