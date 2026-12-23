import SwiftUI
import ZabuCore

extension Color {
    static let zabuCoat = Color(red: 1, green: 0xBC / 255, blue: 0x42 / 255)
    static let zabuLine = Color(red: 0x17 / 255, green: 0x57 / 255, blue: 0x3F / 255)
}

/// Draws in design units. The white edge keeps the dog visible on any background.
private struct ZabuPainter {
    let pose: Pose
    var earLift: CGFloat = 0
    /// Nil draws only the head.
    var bodyEnd: CGFloat?

    private static func round(_ width: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
    }

    func draw(in context: GraphicsContext) {
        var ears = ZabuShapes.ears(pose)
        if ears.leftIsRaised {
            // Stretches from where the ear meets the head.
            ears.left = ears.left.applying(
                CGAffineTransform(translationX: 0, y: 98).scaledBy(x: 1, y: 0.8 + 0.2 * earLift).translatedBy(x: 0, y: -98))
        }
        let front = ears.leftIsRaised ? [ears.left, ZabuShapes.head, ears.right] : [ZabuShapes.head, ears.left, ears.right]
        let drop = CGAffineTransform(translationX: 0, y: ZabuShapes.bodyDrop)
        let body = bodyEnd.map { ZabuShapes.body(end: $0).applying(drop) }
        let tail = bodyEnd.map { ZabuShapes.tail(pose, end: $0).applying(drop) }

        if let tail { context.stroke(tail, with: .color(.white), style: Self.round(48)) }
        for shape in [body].compactMap(\.self) + front {
            context.stroke(shape, with: .color(.white), style: Self.round(36))
        }
        if let tail { context.stroke(tail, with: .color(.zabuLine), style: Self.round(30)) }
        if let body { outline(body, in: context) }
        if let tail { context.stroke(tail, with: .color(.zabuCoat), style: Self.round(8)) }
        for shape in front { outline(shape, in: context) }

        context.fill(ZabuShapes.nose, with: .color(.zabuLine))
        let eyes = ZabuShapes.eyes(pose)
        context.fill(eyes.dots, with: .color(.zabuLine))
        context.stroke(eyes.lines, with: .color(.zabuLine), style: Self.round(eyes.lineWidth))
    }

    private func outline(_ shape: Path, in context: GraphicsContext) {
        context.fill(shape, with: .color(.zabuCoat))
        context.stroke(shape, with: .color(.zabuLine), style: Self.round(12))
    }
}

/// Zabu's face, for windows. Give it a height.
struct ZabuHead: View {
    private static let bounds = CGRect(x: -6, y: -18, width: 264, height: 242)
    private let pose: Pose

    init(_ pose: Pose) { self.pose = pose }

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / Self.bounds.width, y: size.height / Self.bounds.height)
            context.translateBy(x: -Self.bounds.minX, y: -Self.bounds.minY)
            ZabuPainter(pose: pose, earLift: 1).draw(in: context)
        }
        .aspectRatio(Self.bounds.width / Self.bounds.height, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// The whole dog, with content written on its side.
struct ZabuDog<Content: View>: View, Animatable {
    private static var scale: CGFloat { 0.4 }
    private static var top: CGFloat { -28 }
    static var height: CGFloat { (256 + ZabuShapes.bodyDrop - top) * scale }

    /// Where the content starts, right of the ear, in design units.
    private static var start: CGFloat { 250 }
    private static func end(_ bodyLength: CGFloat) -> CGFloat { start + bodyLength / scale + 34 }
    static func width(bodyLength: CGFloat) -> CGFloat { (end(bodyLength) + 80) * scale }

    private let pose: Pose
    private var earLift: CGFloat
    private var bodyLength: CGFloat
    private let content: Content

    /// `bodyLength` is the room for the content, in points.
    init(_ pose: Pose, earLift: CGFloat = 0, bodyLength: CGFloat, @ViewBuilder content: () -> Content) {
        self.pose = pose
        self.earLift = earLift
        self.bodyLength = bodyLength
        self.content = content()
    }

    nonisolated var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { MainActor.assumeIsolated { AnimatablePair(earLift, bodyLength) } }
        set { MainActor.assumeIsolated { (earLift, bodyLength) = (newValue.first, newValue.second) } }
    }

    var body: some View {
        let end = Self.end(bodyLength)
        Canvas { context, _ in
            context.scaleBy(x: Self.scale, y: Self.scale)
            context.translateBy(x: 10, y: -Self.top)
            ZabuPainter(pose: pose, earLift: earLift, bodyEnd: end).draw(in: context)
        }
        .frame(width: Self.width(bodyLength: bodyLength), height: Self.height)
        .overlay(alignment: .topLeading) {
            content
                .foregroundStyle(Color.zabuLine)
                .frame(width: bodyLength, height: 90 * Self.scale)
                .offset(x: (Self.start + 10) * Self.scale, y: (114 + ZabuShapes.bodyDrop - Self.top) * Self.scale)
        }
    }
}
