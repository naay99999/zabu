// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Zabu",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "ZabuCore", resources: [.process("Resources")]),
        .target(name: "ZabuSpeech", dependencies: ["ZabuCore"]),
        .target(name: "ZabuSystem", dependencies: ["ZabuCore", "ZabuSpeech"]),
        .executableTarget(name: "Zabu", dependencies: ["ZabuCore", "ZabuSpeech", "ZabuSystem"]),
        .executableTarget(name: "zabu-eval", dependencies: ["ZabuCore", "ZabuSpeech"]),
        .target(name: "TestSupport", path: "Tests/TestSupport"),
        .testTarget(name: "ZabuCoreTests", dependencies: ["ZabuCore", "TestSupport"]),
        .testTarget(name: "ZabuSpeechTests", dependencies: ["ZabuSpeech", "TestSupport"]),
        .testTarget(name: "ZabuSystemTests", dependencies: ["ZabuSystem"]),
        .testTarget(name: "ZabuTests", dependencies: ["Zabu"]),
    ]
)
