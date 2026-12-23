import AppKit
import SwiftUI
import Testing
import ZabuCore
@testable import Zabu

/// Writes pictures for checking by eye. Runs only when ZABU_RENDER names a folder.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["ZABU_RENDER"] != nil)) @MainActor struct RenderSheet {
    private let folder = URL(filePath: ProcessInfo.processInfo.environment["ZABU_RENDER"] ?? "/")

    private func write(_ view: some View, _ name: String) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let image = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
        try #require(image.representation(using: .png, properties: [:])).write(to: folder.appending(path: name))
    }

    @Test func character() throws {
        try write(VStack(alignment: .leading, spacing: 12) {
            HStack { ForEach(Pose.allCases, id: \.self) { ZabuHead($0).frame(height: 80) } }
            ForEach(Pose.allCases, id: \.self) { pose in
                ZabuDog(pose, earLift: 1, bodyLength: 130) { Text("กำลังฟัง").font(.system(size: 13, weight: .semibold)) }
            }
            HStack(spacing: 20) {
                ForEach([MenuBarIcon.image(for: .ready), MenuBarIcon.image(for: .listening), MenuBarIcon.image(for: .transcribing), MenuBarIcon.image(for: .loadFailed)], id: \.self) {
                    Image(nsImage: $0)
                }
            }
        }.padding().background(Color(white: 0.7)), "character.png")
    }
}
