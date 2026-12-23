import CoreGraphics
import Foundation

/// Where the character stands and how long it gets.
public enum PanelPlacement {
    /// Centred on the screen, standing on the Dock when it is at the bottom and on the screen edge otherwise.
    public static func frame(size: CGSize, screen: CGRect, visible: CGRect) -> CGRect {
        let reserved = visible.minY - screen.minY
        // A hidden Dock still reserves a few points.
        let bottom = reserved > 10 ? visible.minY : screen.minY
        let width = min(size.width, screen.width)
        return CGRect(x: screen.midX - width / 2, y: bottom, width: width, height: size.height)
    }

    /// Extra body length after speaking for this long.
    public static func stretch(after seconds: TimeInterval) -> CGFloat {
        min(180, max(0, seconds * 6))
    }
}
