#!/usr/bin/env swift
// Regenerates assets/AppIcon.icns from the SF Symbol gamecontroller.fill.
// Usage: swift assets/make-icon.swift

import AppKit
import Foundation

let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
let assetsDir = scriptURL.deletingLastPathComponent()
let iconsetDir = assetsDir.appendingPathComponent("AppIcon.iconset", isDirectory: true)
let icnsURL = assetsDir.appendingPathComponent("AppIcon.icns")

let entries: [(name: String, pixels: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("make-icon: \(message)\n".utf8))
    exit(1)
}

func renderIcon(pixels: Int) -> NSBitmapImageRep {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        fail("could not allocate \(pixels)x\(pixels) bitmap")
    }
    rep.size = NSSize(width: pixels, height: pixels)

    NSGraphicsContext.saveGraphicsState()
    guard let context = NSGraphicsContext(bitmapImageRep: rep) else {
        fail("could not create graphics context for \(pixels)x\(pixels)")
    }
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    context.shouldAntialias = true

    let canvas = NSRect(x: 0, y: 0, width: pixels, height: pixels)
    NSColor.clear.setFill()
    canvas.fill()

    let inset = max(1.0, CGFloat(pixels) * 0.06)
    let plate = canvas.insetBy(dx: inset, dy: inset)
    let radius = plate.width * 0.2237
    let background = NSBezierPath(roundedRect: plate, xRadius: radius, yRadius: radius)
    NSColor.black.setFill()
    background.fill()

    let pointSize = CGFloat(pixels) * 0.52
    let symbolConfig = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
        .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
    guard let symbol = NSImage(systemSymbolName: "gamecontroller.fill", accessibilityDescription: nil)?
        .withSymbolConfiguration(symbolConfig) else {
        fail("SF Symbol gamecontroller.fill is unavailable")
    }

    let symbolSize = symbol.size
    let symbolRect = NSRect(
        x: (CGFloat(pixels) - symbolSize.width) / 2.0,
        y: (CGFloat(pixels) - symbolSize.height) / 2.0,
        width: symbolSize.width,
        height: symbolSize.height
    )
    symbol.draw(
        in: symbolRect,
        from: .zero,
        operation: .sourceOver,
        fraction: 1.0,
        respectFlipped: true,
        hints: [.interpolation: NSImageInterpolation.high]
    )

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

func writePNG(_ rep: NSBitmapImageRep, to url: URL) {
    guard let data = rep.representation(using: .png, properties: [:]) else {
        fail("could not encode PNG \(url.lastPathComponent)")
    }
    do {
        try data.write(to: url, options: .atomic)
    } catch {
        fail("could not write \(url.path): \(error.localizedDescription)")
    }
}

let fileManager = FileManager.default
do {
    if fileManager.fileExists(atPath: iconsetDir.path) {
        try fileManager.removeItem(at: iconsetDir)
    }
    try fileManager.createDirectory(at: iconsetDir, withIntermediateDirectories: true)
} catch {
    fail("could not prepare iconset directory: \(error.localizedDescription)")
}

for entry in entries {
    let pngURL = iconsetDir.appendingPathComponent(entry.name)
    writePNG(renderIcon(pixels: entry.pixels), to: pngURL)
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconsetDir.path, "-o", icnsURL.path]
do {
    try iconutil.run()
    iconutil.waitUntilExit()
} catch {
    fail("could not run iconutil: \(error.localizedDescription)")
}
guard iconutil.terminationStatus == 0 else {
    fail("iconutil exited with status \(iconutil.terminationStatus)")
}

do {
    try fileManager.removeItem(at: iconsetDir)
} catch {
    fail("icon was written, but the iconset directory could not be removed: \(error.localizedDescription)")
}

print(icnsURL.path)
