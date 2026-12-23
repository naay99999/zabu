import SwiftUI
import ZabuCore

/// The outlines from docs/design/zabu-look.html, in its units.
enum ZabuShapes {
    static let head = Path(svg: "M54 118 C54 78 84 54 126 54 C168 54 198 78 198 118 V136 C198 178 168 200 126 200 C84 200 54 178 54 136 Z")

    struct Ears {
        var left: Path, right: Path
        /// A raised ear stands behind the head; a hanging one lies over it.
        var leftIsRaised = false
    }

    static func ears(_ pose: Pose) -> Ears {
        switch pose {
        case .listening: Ears(left: raisedEar, right: rightEar, leftIsRaised: true)
        case .problem: Ears(left: leftLowEar, right: rightLowEar)
        case .ready, .writing, .greeting: Ears(left: leftEar, right: rightEar)
        }
    }

    private static let leftEar = Path(svg: "M70 70 C44 54 18 76 18 112 C18 144 32 160 48 154 C66 146 64 108 82 84 C84 78 78 74 70 70 Z")
    private static let rightEar = Path(svg: "M182 70 C208 54 234 76 234 112 C234 144 220 160 204 154 C186 146 188 108 170 84 C168 78 174 74 182 70 Z")
    private static let raisedEar = Path(svg: "M62 98 C42 72 40 24 62 8 C82 -2 102 26 106 60 C90 66 72 80 62 98 Z")
    private static let leftLowEar = Path(svg: "M66 74 C42 66 20 92 20 130 C20 162 36 178 50 170 C66 160 62 118 80 90 C82 82 74 76 66 74 Z")
    private static let rightLowEar = Path(svg: "M186 74 C210 66 232 92 232 130 C232 162 216 178 202 170 C186 160 190 118 172 90 C170 82 178 76 186 74 Z")

    static let nose = Path(ellipseIn: CGRect(x: 109, y: 139, width: 34, height: 26))

    /// Filled eyes, or drawn lines with their width.
    static func eyes(_ pose: Pose) -> (dots: Path, lines: Path, lineWidth: CGFloat) {
        switch pose {
        case .ready: (dots(y: 120, radius: 11), Path(), 0)
        case .listening: (dots(y: 120, radius: 13), Path(), 0)
        case .writing: (Path(), Path(svg: "M84 122q12 11 24 0M144 122q12 11 24 0"), 10)
        case .greeting: (Path(), Path(svg: "M84 126q12 -15 24 0M144 126q12 -15 24 0"), 10)
        case .problem: (dots(y: 128, radius: 10), Path(svg: "M80 110l22 -8M172 110l-22 -8"), 8)
        }
    }

    static func dots(y: CGFloat, radius: CGFloat, x: [CGFloat] = [96, 156]) -> Path {
        Path { path in
            for x in x { path.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)) }
        }
    }

    /// How far the body and tail sit below their own coordinates, so the head stands clear of the legs.
    static let bodyDrop: CGFloat = 36

    /// The body with both legs, ending at `end`.
    static func body(end e: CGFloat) -> Path {
        Path(svg: """
            M\(e - 46) 114 H126 C108 114 100 130 100 150 V186 C100 204 100 214 90 217 C78 219 79 234 92 234 \
            H126 C136 234 138 226 138 216 V204 \
            H\(e - 74) C\(e - 70) 212 \(e - 72) 216 \(e - 78) 217 C\(e - 90) 219 \(e - 89) 234 \(e - 76) 234 \
            H\(e - 46) C\(e - 36) 234 \(e - 34) 226 \(e - 34) 216 C\(e - 32) 204 \(e) 194 \(e) 158 \
            C\(e) 128 \(e - 18) 114 \(e - 46) 114 Z
            """)
    }

    static func tail(_ pose: Pose, end e: CGFloat) -> Path {
        switch pose {
        case .listening, .greeting: Path(svg: "M\(e - 14) 136 C\(e + 16) 122 \(e + 24) 88 \(e + 14) 58")
        case .writing: Path(svg: "M\(e - 14) 138 C\(e + 18) 134 \(e + 34) 118 \(e + 40) 102")
        case .problem: Path(svg: "M\(e - 12) 158 C\(e + 16) 164 \(e + 22) 188 \(e + 16) 208")
        case .ready: Path(svg: "M\(e - 14) 138 C\(e + 16) 130 \(e + 30) 104 \(e + 30) 82")
        }
    }
}

extension Path {
    /// Reads the SVG path commands M, L, H, V, C, Q and Z, plus lowercase l and q.
    init(svg text: String) {
        self.init()
        let scanner = Scanner(string: text)
        var command: Character = "M"
        var at = CGPoint.zero
        func number() -> CGFloat { CGFloat(scanner.scanDouble() ?? 0) }
        func point(from origin: CGPoint = .zero) -> CGPoint {
            let x = number(), y = number()
            return CGPoint(x: origin.x + x, y: origin.y + y)
        }
        while !scanner.isAtEnd {
            if let next = scanner.scanCharacters(from: .letters)?.first { command = next }
            switch command {
            case "M": at = point(); move(to: at)
            case "L": at = point(); addLine(to: at)
            case "l": at = point(from: at); addLine(to: at)
            case "H": at.x = number(); addLine(to: at)
            case "V": at.y = number(); addLine(to: at)
            case "C":
                let first = point(), second = point()
                at = point()
                addCurve(to: at, control1: first, control2: second)
            case "Q":
                let control = point()
                at = point()
                addQuadCurve(to: at, control: control)
            case "q":
                let control = point(from: at)
                at = point(from: at)
                addQuadCurve(to: at, control: control)
            case "Z": closeSubpath()
            default: assertionFailure("Unsupported path command \(command)"); return
            }
        }
    }
}
