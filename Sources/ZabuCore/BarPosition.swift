/// Where the bar sits, as a share of the usable screen, so it lands in the same place on any screen.
public struct BarPosition: Sendable, Hashable, Codable {
    /// 0 is left, 1 is right.
    public let x: Double
    /// 0 is top, 1 is bottom.
    public let y: Double

    public static let bottom = BarPosition(x: 0.5, y: 1)
    public static let presets = [0.0, 1.0].flatMap { y in [0.0, 0.5, 1.0].map { BarPosition(x: $0, y: y) } }

    public init(x: Double, y: Double) {
        self.x = x.isFinite ? min(1, max(0, x)) : 0.5
        self.y = y.isFinite ? min(1, max(0, y)) : 1
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(x: try c.decode(Double.self, forKey: .x), y: try c.decode(Double.self, forKey: .y))
    }

    public var name: String {
        switch (x, y) {
        case (0, 0): L("ซ้ายบน", "Top left")
        case (0.5, 0): L("กลางบน", "Top center")
        case (1, 0): L("ขวาบน", "Top right")
        case (0, 1): L("ซ้ายล่าง", "Bottom left")
        case (0.5, 1): L("กลางล่าง", "Bottom center")
        case (1, 1): L("ขวาล่าง", "Bottom right")
        default: L("กำหนดเอง", "Custom")
        }
    }
}
