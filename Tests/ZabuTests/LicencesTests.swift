import Foundation
import Testing

@Suite struct LicencesTests {
    private struct Resolved: Decodable {
        struct Pin: Decodable {
            struct State: Decodable { let version: String }
            let identity: String, location: String, state: State
        }
        let pins: [Pin]
    }

    /// After an update of a package: `scripts/third-party-licenses.sh`.
    @Test func everyPackageInTheAppIsListed() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let resolved = try JSONDecoder().decode(Resolved.self, from: Data(contentsOf: root.appending(path: "Package.resolved")))
        let text = try String(contentsOf: root.appending(path: "Licenses/THIRD-PARTY.txt"), encoding: .utf8)
        #expect(resolved.pins.count > 5)
        // Only runs while building.
        for pin in resolved.pins where pin.identity != "swift-syntax" {
            #expect(text.contains("\(pin.identity) \(pin.state.version)\n"), "\(pin.identity)")
        }
        #expect(text.contains("MLX shaders 0.32.5\n") && !text.contains(root.path))
    }
}
