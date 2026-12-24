import AppKit
import SwiftUI
import Testing
import ZabuCore
import ZabuSystem
@testable import Zabu

@Suite @MainActor struct FigureTests {
    private func bitmap(_ view: some View) throws -> NSBitmapImageRep {
        NSBitmapImageRep(cgImage: try #require(ImageRenderer(content: view).cgImage))
    }
    private func bitmap(_ image: NSImage) throws -> NSBitmapImageRep {
        NSBitmapImageRep(cgImage: try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil)))
    }
    /// Does not depend on the screen of the Mac that runs the test.
    private func bitmap(_ image: NSImage, scale: CGFloat) throws -> NSBitmapImageRep {
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(image.size.width * scale), pixelsHigh: Int(image.size.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh))
        return rep
    }
    private func edgeIsClear(_ b: NSBitmapImageRep) -> Bool {
        let clear = { (x: Int, y: Int) in (b.colorAt(x: x, y: y)?.alphaComponent ?? 0) < 0.02 }
        return (0..<b.pixelsWide).allSatisfy { clear($0, 0) && clear($0, b.pixelsHigh - 1) }
            && (0..<b.pixelsHigh).allSatisfy { clear(0, $0) && clear(b.pixelsWide - 1, $0) }
    }
    private func pixels(_ b: NSBitmapImageRep) -> Data { b.tiffRepresentation ?? Data() }

    @Test func pathReaderFollowsEveryCommand() {
        let box = Path(svg: "M10 20 H50 V60 C50 70 30 70 30 60 Q20 60 10 50 L10 40 Z").boundingRect
        #expect(box.minX == 10 && box.maxX == 50 && box.minY == 20)
        #expect(Path(svg: "M1 1l2 -3q1 2 3 4").currentPoint == CGPoint(x: 6, y: 2))
    }
    @Test func headsDifferAndFit() throws {
        let heads = try Pose.allCases.map { try bitmap(ZabuHead($0).frame(height: 100)) }
        #expect(Set(heads.map(pixels)).count == Pose.allCases.count)
        #expect(heads.allSatisfy(edgeIsClear))
    }
    @Test func menuBarIconsAreDistinctTemplates() throws {
        let icons = [DictationController.Status.ready, .listening, .transcribing, .notice("x")].map(MenuBarIcon.image)
        #expect(icons.allSatisfy { $0.isTemplate && $0.size.height == 20 && $0.size.width > 24 })
        #expect(Set(try icons.map { pixels(try bitmap($0)) }).count == 4)
        // At 1x, a soft pixel at the edge would look the same as a shape that is cut off.
        #expect(try icons.allSatisfy { edgeIsClear(try bitmap($0, scale: 4)) })
    }
    @Test func waitingAndProblemStatesShareIcons() throws {
        func same(_ a: DictationController.Status, _ b: DictationController.Status) throws -> Bool {
            try pixels(bitmap(MenuBarIcon.image(for: a))) == pixels(bitmap(MenuBarIcon.image(for: b)))
        }
        #expect(try same(.loadingModel, .transcribing))
        #expect(try same(.needsSetup, .notice("x")) && same(.loadFailed, .notice("x")))
    }
}
