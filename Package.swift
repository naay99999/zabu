// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Zabu",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "ZabuCore", resources: [.process("Resources")]),
        .testTarget(name: "ZabuCoreTests", dependencies: ["ZabuCore"]),
    ]
)
