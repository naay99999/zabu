// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Zabu",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "ZabuCore", resources: [.process("Resources")]),
        .target(name: "ZabuSpeech", dependencies: ["ZabuCore"]),
        .executableTarget(name: "zabu-eval", dependencies: ["ZabuCore", "ZabuSpeech"]),
        .target(name: "TestSupport", path: "Tests/TestSupport"),
        .testTarget(name: "ZabuCoreTests", dependencies: ["ZabuCore", "TestSupport"]),
        .testTarget(name: "ZabuSpeechTests", dependencies: ["ZabuSpeech", "TestSupport"]),
    ]
)
