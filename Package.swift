// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Zabu",
    platforms: [.macOS(.v15)],
    // Pinned: `scripts/fetch-metallib.sh` has to match the MLX inside mlx-swift-lm.
    dependencies: [
        .package(url: "https://github.com/ml-explore/mlx-swift-lm", exact: "3.33.0"),
        .package(url: "https://github.com/huggingface/swift-transformers", exact: "1.4.0"),
    ],
    targets: [
        .target(name: "ZabuCore", resources: [.process("Resources")]),
        .target(name: "ZabuSpeech", dependencies: ["ZabuCore"], resources: [
            .copy("Resources/typhoon-edge.mlmodelc"), .copy("Resources/typhoon-edge.model"),
        ]),
        .target(name: "ZabuRewrite", dependencies: [
            "ZabuCore",
            .product(name: "MLXLLM", package: "mlx-swift-lm"),
            .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
            .product(name: "Tokenizers", package: "swift-transformers"),
        ]),
        .target(name: "ZabuSystem", dependencies: ["ZabuCore", "ZabuSpeech"]),
        .executableTarget(name: "Zabu", dependencies: ["ZabuCore", "ZabuSpeech", "ZabuRewrite", "ZabuSystem"]),
        .executableTarget(name: "zabu-eval", dependencies: ["ZabuCore", "ZabuSpeech", "ZabuRewrite"]),
        .target(name: "TestSupport", path: "Tests/TestSupport"),
        .testTarget(name: "ZabuCoreTests", dependencies: ["ZabuCore", "TestSupport"]),
        .testTarget(name: "ZabuSpeechTests", dependencies: ["ZabuSpeech", "TestSupport"]),
        .testTarget(name: "ZabuRewriteTests", dependencies: ["ZabuRewrite", "ZabuCore", "TestSupport"]),
        .testTarget(name: "ZabuSystemTests", dependencies: ["ZabuSystem"]),
        .testTarget(name: "ZabuTests", dependencies: ["Zabu"]),
    ]
)
