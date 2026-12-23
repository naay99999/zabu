#!/bin/bash
# Rebuilds Support/AppIcon.icns from Support/AppIcon.svg. Run it after changing the SVG.
set -euo pipefail
cd "$(dirname "$0")/.."

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/AppIcon.iconset"
cat > "$work/render.swift" <<'SWIFT'
import AppKit
let source = NSImage(contentsOfFile: CommandLine.arguments[1])!
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        source.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try! bitmap.representation(using: .png, properties: [:])!
            .write(to: URL(filePath: CommandLine.arguments[2]).appending(path: name))
    }
}
SWIFT
swift "$work/render.swift" Support/AppIcon.svg "$work/AppIcon.iconset"
iconutil --convert icns --output Support/AppIcon.icns "$work/AppIcon.iconset"
echo Support/AppIcon.icns
