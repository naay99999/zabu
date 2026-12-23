import SwiftUI
import ZabuCore

extension Color {
    static let zabuCoat = Color(red: 1, green: 0xBC / 255, blue: 0x42 / 255)
    static let zabuLine = Color(red: 0x17 / 255, green: 0x57 / 255, blue: 0x3F / 255)
}

/// Zabu's face. Give it a height.
struct ZabuHead: View {
    private static let bounds = CGRect(x: -6, y: -18, width: 264, height: 242)
    private let pose: Pose
    private let earLift: CGFloat

    /// `earLift` stretches the raised ear, from 0 to 1.
    init(_ pose: Pose, earLift: CGFloat = 1) {
        self.pose = pose
        self.earLift = earLift
    }

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / Self.bounds.width, y: size.height / Self.bounds.height)
            context.translateBy(x: -Self.bounds.minX, y: -Self.bounds.minY)
            draw(in: context)
        }
        .aspectRatio(Self.bounds.width / Self.bounds.height, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private static func round(_ width: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
    }

    private func draw(in context: GraphicsContext) {
        var ears = ZabuShapes.ears(pose)
        if ears.leftIsRaised {
            // Stretches from where the ear meets the head.
            ears.left = ears.left.applying(
                CGAffineTransform(translationX: 0, y: 98).scaledBy(x: 1, y: 0.8 + 0.2 * earLift).translatedBy(x: 0, y: -98))
        }
        let shapes = ears.leftIsRaised ? [ears.left, ZabuShapes.head, ears.right] : [ZabuShapes.head, ears.left, ears.right]
        // The white edge keeps the face visible on any background.
        for shape in shapes { context.stroke(shape, with: .color(.white), style: Self.round(36)) }
        for shape in shapes {
            context.fill(shape, with: .color(.zabuCoat))
            context.stroke(shape, with: .color(.zabuLine), style: Self.round(12))
        }
        context.fill(ZabuShapes.nose, with: .color(.zabuLine))
        let eyes = ZabuShapes.eyes(pose)
        context.fill(eyes.dots, with: .color(.zabuLine))
        context.stroke(eyes.lines, with: .color(.zabuLine), style: Self.round(eyes.lineWidth))
    }
}
