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

    /// Shows the real panel in each state and photographs only that window.
    @Test func panel() async throws {
        let stage = CharacterStage { 0.7 }
        let panel = CharacterPanel(stage: stage)
        let states: [(String, Presentation)] = [
            ("1-hold", .init(pose: .listening, message: "กำลังฟัง", showsLevel: true)),
            ("2-handsfree", .init(pose: .listening, message: "แตะ F5 เมื่อพูดจบ", showsLevel: true)),
            ("3-writing", .init(pose: .writing, message: "กำลังเขียน", showsLevel: false)),
            ("4-problem", .init(pose: .problem, message: "โหลดโมเดลไม่สำเร็จ เปิดเมนู Zabu เพื่อลองใหม่", showsLevel: false)),
        ]
        for (name, presentation) in states {
            stage.present(presentation)
            try await Task.sleep(for: .seconds(name == "2-handsfree" ? 4 : 1))
            let capture = try Process.run(
                URL(filePath: "/usr/sbin/screencapture"),
                arguments: ["-x", "-o", "-l\(panel.panel.windowNumber)", folder.appending(path: "\(name).png").path()])
            while capture.isRunning { try await Task.sleep(for: .milliseconds(20)) }
            #expect(!panel.panel.isKeyWindow && panel.panel.ignoresMouseEvents)
        }
        print("PANEL", panel.panel.frame, NSScreen.main?.visibleFrame ?? .zero)
        stage.present(nil)
        await stage.exit?.value
        #expect(!panel.panel.isVisible)
    }
}
