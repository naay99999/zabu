import Foundation

public struct ModelFile: Sendable, Equatable {
    public let path: String
    public let size: Int64
    public let sha256: String
    /// Core ML turns packages into a compiled model and never reads them again.
    var isOnlyForCompiling: Bool { path.contains(".mlpackage/") }
}

/// A fixed set of files at a fixed revision, so every install gets the same model.
public struct ModelManifest: Sendable {
    public let baseURL: URL
    public let files: [ModelFile]
    public var totalSize: Int64 { files.reduce(0) { $0 + $1.size } }

    /// VISAI OpenSpeech by VISAI AI, converted to Core ML by tawankri. CC BY-SA 4.0.
    public static let visaiOffline = ModelManifest(
        baseURL: URL(string: "https://huggingface.co/tawankri/visai-openspeech-flash-coreml/resolve/ce0ec8bd956d4f569d7dac98aa25d4443b7c1bb3/offline/")!,
        files: [
            ModelFile(path: "decoder_cross_w8.mlpackage/Data/com.apple.CoreML/model.mlmodel", size: 27_764,
                      sha256: "a8e26afa71530b3dc2ad45c6164cea602256e2606f864d25f10b46ca77781c8d"),
            ModelFile(path: "decoder_cross_w8.mlpackage/Data/com.apple.CoreML/weights/weight.bin", size: 7_118_272,
                      sha256: "16d26b78134fde320b920616f35c6d7996be99ffb7783c99ab473c29142d97f3"),
            ModelFile(path: "decoder_cross_w8.mlpackage/Manifest.json", size: 617,
                      sha256: "a21ac451815c3dc3c1e416b7e2be0e86aaea50988f49004fe291af5af24e81c2"),
            ModelFile(path: "decoder_step_w8.mlpackage/Data/com.apple.CoreML/model.mlmodel", size: 125_510,
                      sha256: "c69b9f50eb3162c252732bec8f1330650e747522e00c53bd8faaa82be38c19bd"),
            ModelFile(path: "decoder_step_w8.mlpackage/Data/com.apple.CoreML/weights/weight.bin", size: 66_719_232,
                      sha256: "66e6569a7d7fb7d8ae4669876d05e6e6fe50412e49e1ccb924e003b4549dc08a"),
            ModelFile(path: "decoder_step_w8.mlpackage/Manifest.json", size: 617,
                      sha256: "4874ddbc2f2e71969f291bab62984695cd417031269e75db3e698df1ad333b18"),
            ModelFile(path: "encoder_w8.mlpackage/Data/com.apple.CoreML/model.mlmodel", size: 1_171_277,
                      sha256: "eca275fe9a538a9b8d30649574fa347747824a73dc10acf8135c299fe2a8c2f5"),
            ModelFile(path: "encoder_w8.mlpackage/Data/com.apple.CoreML/weights/weight.bin", size: 264_772_556,
                      sha256: "fadc66c3e3644a36149593d8bdea285579056e6421737876ebe5a3c7b6505fbc"),
            ModelFile(path: "encoder_w8.mlpackage/Manifest.json", size: 617,
                      sha256: "18d932c3a42721e1441cf2e0945938d2f973260aba50e1bfbda75b9de6541c55"),
            ModelFile(path: "emb.npy", size: 67_240_064,
                      sha256: "bbf384eda0407b88ea71f11381a2e2e604a9ccaf4ec105a3df9c7cbc77028696"),
            ModelFile(path: "pos.npy", size: 1_769_600,
                      sha256: "265e44f1199b50eed5a29761c4f7e9d8c041e59854deb925c1a3b8ff232d4a51"),
            ModelFile(path: "tokenizer.model", size: 437_113,
                      sha256: "09932f3fff6cd869cc91de5bfb4f76599bff373e22bc1d26fe334a21dba3775f"),
        ])

    /// Typhoon 2.5 4B by SCB 10X, converted to 4-bit MLX by tawankri. Apache 2.0.
    public static let typhoon = ModelManifest(
        baseURL: URL(string: "https://huggingface.co/tawankri/typhoon2.5-qwen3-4b-mlx-4Bit/resolve/f8188b241af94eee41a9657e570e477b88e3f475/")!,
        files: [
            ModelFile(path: "chat_template.jinja", size: 2_630,
                      sha256: "64f85b198065d0fba2a81f37e10ed68161ce2c19a754c7100e67e0ca2ee9c326"),
            ModelFile(path: "config.json", size: 1_981,
                      sha256: "e7b808eea0acead5f94ad244914928fb11353558ff2b882e092bf19b1020c44e"),
            ModelFile(path: "model.safetensors", size: 2_263_022_529,
                      sha256: "7fccda62538ef978a7c9bbd6c4372f3706854b9b27adba28614c32c51318718d"),
            ModelFile(path: "model.safetensors.index.json", size: 63_964,
                      sha256: "388d811b8b7c2608dd04cce1bcb04a8bf715d19b42790894e6d3427ff429a777"),
            ModelFile(path: "tokenizer.json", size: 11_422_650,
                      sha256: "be75606093db2094d7cd20f3c2f385c212750648bd6ea4fb2bf507a6a4c55506"),
            ModelFile(path: "tokenizer_config.json", size: 385,
                      sha256: "718cfc83625f552d9af7c9379ffc16163fb5f6fc968acbdcc9ba45f2c1d50232"),
        ])
}
