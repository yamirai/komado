// SPDX-License-Identifier: Apache-2.0
// Renders the app icon and the menu bar images in app/Komado/Assets.xcassets from the SVG sources
// in app/resources/icon, with AppKit's SVG support. Run from the repository root:
//   swift scripts/render-icons.swift
import AppKit

let sources = URL(fileURLWithPath: "app/resources/icon")
let assets = URL(fileURLWithPath: "app/Komado/Assets.xcassets")

func render(_ svg: String, pixels: Int, to path: URL) throws {
    guard let image = NSImage(contentsOf: sources.appendingPathComponent(svg)) else {
        throw CocoaError(.fileReadCorruptFile)
    }
    guard
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0)
    else { throw CocoaError(.fileWriteUnknown) }
    bitmap.size = NSSize(width: pixels, height: pixels)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSGraphicsContext.current?.imageInterpolation = .high
    image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
    NSGraphicsContext.restoreGraphicsState()
    guard let png = bitmap.representation(using: .png, properties: [:]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    try png.write(to: path)
}

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
        try render("app-icon.svg", pixels: points * scale, to: assets.appendingPathComponent("AppIcon.appiconset/\(name)"))
    }
}
for (svg, set) in [("menubar-idle.svg", "MenubarIdle"), ("menubar-pending.svg", "MenubarPending")] {
    try render(svg, pixels: 18, to: assets.appendingPathComponent("\(set).imageset/\(set).png"))
    try render(svg, pixels: 36, to: assets.appendingPathComponent("\(set).imageset/\(set)@2x.png"))
}
