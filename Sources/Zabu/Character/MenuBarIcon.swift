import AppKit
import SwiftUI
import ZabuCore
import ZabuSystem

/// Zabu's head in one colour: chubby, tilted and with uneven ears, so it stays easy to spot.
/// The face says what is going on.
enum MenuBarIcon {
    private static let height: CGFloat = 20
    private static let bounds = CGRect(x: -18, y: -34, width: 346, height: 262)

    private static let head = Path(svg: "M40 118 C40 58 90 26 154 26 C222 26 268 62 268 120 C268 178 222 206 154 206 C86 206 40 178 40 118 Z")
    private static let bigEar = Path(svg: "M92 28 C56 4 6 38 2 96 C-2 148 22 180 52 172 C86 162 74 104 110 66 C122 50 110 38 92 28 Z")
    private static let smallEar = Path(svg: "M214 30 C240 6 288 22 302 66 C314 106 300 136 278 134 C254 130 256 96 230 76 C208 62 200 44 214 30 Z")
    private static let raisedEar = Path(svg: "M202 46 C196 14 218 -10 246 -10 C280 -8 288 32 262 70 C246 88 210 76 202 46 Z")

    static func image(for status: DictationController.Status) -> NSImage {
        let scale = height / bounds.height
        let size = NSSize(width: (bounds.width * scale).rounded(.up), height: height)
        let image = NSImage(size: size, flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -bounds.minX, y: -bounds.minY)
            // Tilted around the middle of the head.
            context.translateBy(x: 154, y: 116)
            context.rotate(by: -5 * .pi / 180)
            context.translateBy(x: -154, y: -116)

            context.addPath(head.cgPath)
            context.setLineWidth(22)
            context.strokePath()
            for shape in [bigEar, status == .listening ? raisedEar : smallEar, face(status)] {
                context.addPath(shape.cgPath)
                context.fillPath()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func face(_ status: DictationController.Status) -> Path {
        switch status {
        case .ready:
            var path = ZabuShapes.dots(y: 104, radius: 17, x: [126, 202])
            path.addEllipse(in: CGRect(x: 138, y: 127, width: 52, height: 38))
            return path
        case .listening:
            return Path { path in
                for (x, height) in [(112, 34), (148, 96), (184, 66), (220, 30)] as [(CGFloat, CGFloat)] {
                    path.addRoundedRect(
                        in: CGRect(x: x - 10, y: 122 - height / 2, width: 20, height: height),
                        cornerSize: CGSize(width: 10, height: 10))
                }
            }
        case .transcribing, .rewriting, .loadingModel:
            return ZabuShapes.dots(y: 122, radius: 17, x: [114, 164, 214])
        case .needsSetup, .loadFailed, .notice:
            var path = ZabuShapes.dots(y: 160, radius: 17, x: [164])
            path.addRoundedRect(
                in: CGRect(x: 149, y: 58, width: 30, height: 72), cornerSize: CGSize(width: 15, height: 15))
            return path
        }
    }
}
