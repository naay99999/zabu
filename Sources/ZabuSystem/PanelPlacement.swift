import CoreGraphics
import ZabuCore

/// Converts between a position and a frame inside the usable part of a screen.
public enum PanelPlacement {
    public static func frame(size: CGSize, at position: BarPosition, in visible: CGRect) -> CGRect {
        let width = min(size.width, visible.width), height = min(size.height, visible.height)
        return CGRect(
            x: visible.minX + position.x * (visible.width - width),
            y: visible.minY + (1 - position.y) * (visible.height - height), width: width, height: height)
    }

    /// Where a dragged frame is. The middle, when there is no room to move.
    public static func position(of frame: CGRect, in visible: CGRect) -> BarPosition {
        let roomX = visible.width - frame.width, roomY = visible.height - frame.height
        return BarPosition(
            x: roomX > 0 ? (frame.minX - visible.minX) / roomX : 0.5,
            y: roomY > 0 ? 1 - (frame.minY - visible.minY) / roomY : 0.5)
    }
}
