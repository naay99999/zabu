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
    @Test(arguments: Pose.allCases) func dogFitsAtAnyLength(pose: Pose) throws {
        for length in [0, 60, 400] as [CGFloat] {
            let dog = try bitmap(ZabuDog(pose, earLift: 1, bodyLength: length) { Text("x") })
            #expect(edgeIsClear(dog))
        }
    }
    @Test func dogIsAsLongAsItsBody() throws {
        let short = try bitmap(ZabuDog(.writing, bodyLength: 100) { EmptyView() })
        let long = try bitmap(ZabuDog(.writing, bodyLength: 250) { EmptyView() })
        #expect(long.pixelsWide - short.pixelsWide == 150)
    }
    @Test func menuBarIconsAreDistinctTemplates() throws {
        let icons = [DictationController.Status.ready, .listening, .transcribing, .notice("x")].map(MenuBarIcon.image)
        #expect(icons.allSatisfy { $0.isTemplate && $0.size.height == 20 && $0.size.width > 24 })
        #expect(Set(try icons.map { pixels(try bitmap($0)) }).count == 4)
        #expect(try icons.allSatisfy { edgeIsClear(try bitmap($0)) })
    }
    @Test func waitingAndProblemStatesShareIcons() throws {
        func same(_ a: DictationController.Status, _ b: DictationController.Status) throws -> Bool {
            try pixels(bitmap(MenuBarIcon.image(for: a))) == pixels(bitmap(MenuBarIcon.image(for: b)))
        }
        #expect(try same(.loadingModel, .transcribing))
        #expect(try same(.needsSetup, .notice("x")) && same(.loadFailed, .notice("x")))
    }
}
