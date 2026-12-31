#!/usr/bin/env swift
// Renders Switcher's app icon at every size macOS needs and assembles Resources/AppIcon.icns.
// Usage: swift Scripts/make-icon.swift  (run from the project root)

import AppKit

let projectDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

func roundedRect(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

/// Draws on a 1024-point canvas following the macOS icon grid (824-point body, 100-point inset).
func drawIcon(in ctx: CGContext) {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!

    // Body with drop shadow.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let bodyPath = roundedRect(body, 185)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.35))
    ctx.addPath(bodyPath)
    ctx.setFillColor(color(0x1B2340))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(bodyPath)
    ctx.clip()
    let background = CGGradient(colorsSpace: space, colors: [color(0x2B3A6B), color(0x111729)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(background, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    ctx.restoreGState()

    func window(_ rect: CGRect, fill: [CGColor], bar: CGColor, stroke: CGColor?, strokeWidth: CGFloat) {
        let path = roundedRect(rect, 44)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: color(0x000000, 0.45))
        ctx.addPath(path)
        ctx.setFillColor(fill.last!)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        let gradient = CGGradient(colorsSpace: space, colors: fill as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(gradient, start: CGPoint(x: rect.midX, y: rect.maxY), end: CGPoint(x: rect.midX, y: rect.minY), options: [])
        // Title bar and traffic lights.
        ctx.setFillColor(bar)
        ctx.fill(CGRect(x: rect.minX, y: rect.maxY - 72, width: rect.width, height: 72))
        for (index, light) in [0xFF5F57, 0xFEBC2E, 0x28C840].enumerated() {
            ctx.setFillColor(color(UInt32(light)))
            ctx.fillEllipse(in: CGRect(x: rect.minX + 36 + CGFloat(index) * 40, y: rect.maxY - 50, width: 26, height: 26))
        }
        ctx.restoreGState()

        if let stroke {
            ctx.addPath(roundedRect(rect.insetBy(dx: -strokeWidth / 2, dy: -strokeWidth / 2), 44 + strokeWidth / 2))
            ctx.setStrokeColor(stroke)
            ctx.setLineWidth(strokeWidth)
            ctx.strokePath()
        }
    }

    // Back window, then the selected front window with the switcher's blue highlight.
    window(
        CGRect(x: 214, y: 404, width: 456, height: 352),
        fill: [color(0x5A6788), color(0x3D4866)],
        bar: color(0x6C7999),
        stroke: nil,
        strokeWidth: 0
    )
    window(
        CGRect(x: 354, y: 268, width: 456, height: 352),
        fill: [color(0xF4F6FB), color(0xD9DFEC)],
        bar: color(0xFFFFFF),
        stroke: color(0x3B82F6),
        strokeWidth: 22
    )
}

func render(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0
    )!
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    ctx.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    drawIcon(in: ctx)
    return rep.representation(using: .png, properties: [:])!
}

for points in [16, 32, 128, 256, 512] {
    try render(pixels: points).write(to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
    try render(pixels: points * 2).write(to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
try render(pixels: 1024).write(to: projectDir.appendingPathComponent("Resources/Icon/AppIcon-1024.png"))

let output = projectDir.appendingPathComponent("Resources/AppIcon.icns")
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else { exit(iconutil.terminationStatus) }
print(output.path)
