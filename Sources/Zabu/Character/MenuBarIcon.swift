import AppKit
import SwiftUI
import ZabuCore
import ZabuSystem

/// Zabu's head in one colour. The ears are always solid; the face says what is going on.
enum MenuBarIcon {
    private static let bounds = CGRect(x: 2, y: -6, width: 248, height: 222)

    static func image(for status: DictationController.Status) -> NSImage {
        let height: CGFloat = 18
        let scale = height / bounds.height
        let image = NSImage(size: NSSize(width: (bounds.width * scale).rounded(.up), height: height), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -bounds.minX, y: -bounds.minY)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            // A layer, so cutting out the face does not cut through the menu bar.
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            draw(status, in: context)
            context.endTransparencyLayer()
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func draw(_ status: DictationController.Status, in context: CGContext) {
        func solid(_ path: Path, edge: CGFloat = 0) {
            context.addPath(path.cgPath)
            context.setLineWidth(edge)
            context.drawPath(using: edge > 0 ? .fillStroke : .fill)
        }
        func line(_ path: Path, width: CGFloat) {
            context.addPath(path.cgPath)
            context.setLineWidth(width)
            context.strokePath()
        }
        func face() {
            solid(ZabuShapes.dots(y: 120, radius: 13, x: [96, 156]))
            solid(Path(ellipseIn: CGRect(x: 108, y: 142, width: 36, height: 28)))
        }

        let ears: ZabuShapes.Ears
        switch status {
        case .ready:
            ears = ZabuShapes.ears(.ready)
            line(ZabuShapes.head, width: 18)
            face()
        case .listening:
            ears = ZabuShapes.ears(.listening)
            solid(ZabuShapes.head, edge: 18)
            context.setBlendMode(.clear)
            face()
            context.setBlendMode(.normal)
        case .transcribing, .loadingModel:
            ears = ZabuShapes.ears(.writing)
            line(ZabuShapes.head, width: 18)
            solid(ZabuShapes.dots(y: 128, radius: 13, x: [94, 126, 158]))
        case .needsSetup, .loadFailed, .notice:
            ears = ZabuShapes.ears(.problem)
            line(ZabuShapes.head, width: 18)
            line(Path(svg: "M126 92V132"), width: 22)
            solid(ZabuShapes.dots(y: 166, radius: 13, x: [126]))
        }
        solid(ears.left, edge: 10)
        solid(ears.right, edge: 10)
    }
}
