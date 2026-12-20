#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

// Draws the Helm app icon: an eight-spoke ship's wheel with a cursor at its
// hub on an ocean-dusk tile. Run from the repository root:
//   swift scripts/generate_app_icon.swift

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iosDir = root.appendingPathComponent("Client/Assets.xcassets/AppIcon.appiconset")
let macDir = root.appendingPathComponent("Host/Assets.xcassets/AppIcon.appiconset")
let fm = FileManager.default
try fm.createDirectory(at: iosDir, withIntermediateDirectories: true)
try fm.createDirectory(at: macDir, withIntermediateDirectories: true)

func rgba(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
        components: [
            CGFloat((hex >> 16) & 0xFF) / 255,
            CGFloat((hex >> 8) & 0xFF) / 255,
            CGFloat(hex & 0xFF) / 255,
            alpha
        ]
    )!
}

func gradient(_ colors: [CGColor], _ locations: [CGFloat]? = nil) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors as CFArray, locations: locations)!
}

func strokeWithGradient(
    _ ctx: CGContext,
    path: CGPath,
    lineWidth: CGFloat,
    colors: [CGColor],
    start: CGPoint,
    end: CGPoint,
    lineCap: CGLineCap = .round,
    shadow: Bool = true
) {
    ctx.saveGState()
    if shadow {
        ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 36, color: rgba(0x02090F, 0.46))
    }
    ctx.addPath(path)
    ctx.setLineWidth(lineWidth)
    ctx.setLineCap(lineCap)
    ctx.setLineJoin(.round)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    ctx.drawLinearGradient(gradient(colors), start: start, end: end, options: [])
    ctx.restoreGState()
}

func fillWithGradient(_ ctx: CGContext, path: CGPath, colors: [CGColor], start: CGPoint, end: CGPoint, shadow: Bool = false) {
    ctx.saveGState()
    if shadow {
        ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 36, color: rgba(0x02090F, 0.46))
    }
    ctx.addPath(path)
    ctx.clip()
    ctx.drawLinearGradient(gradient(colors), start: start, end: end, options: [])
    ctx.restoreGState()
}

func drawArtwork(in ctx: CGContext, rect: CGRect, rounded: Bool, size: Int) {
    let s = rect.width / 1024.0
    ctx.saveGState()

    let shapePath = CGPath(
        roundedRect: rect,
        cornerWidth: rounded ? rect.width * 0.224 : 0,
        cornerHeight: rounded ? rect.width * 0.224 : 0,
        transform: nil
    )
    ctx.addPath(shapePath)
    ctx.clip()

    // Ocean-dusk gradient.
    let topLeft = CGPoint(x: rect.minX, y: rect.maxY)
    let bottomRight = CGPoint(x: rect.maxX, y: rect.minY)
    ctx.drawLinearGradient(
        gradient([rgba(0x22C7B5), rgba(0x0D5872), rgba(0x071C30)], [0, 0.48, 1]),
        start: CGPoint(x: rect.minX + rect.width * 0.08, y: rect.maxY),
        end: CGPoint(x: rect.maxX - rect.width * 0.08, y: rect.minY),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )

    let center = CGPoint(x: rect.midX, y: rect.midY + rect.height * 0.015)

    // Warm glow behind the wheel.
    ctx.drawRadialGradient(
        gradient([rgba(0xFFB454, 0.46), rgba(0xFFB454, 0.10), rgba(0xFFB454, 0)]),
        startCenter: center,
        startRadius: 0,
        endCenter: center,
        endRadius: rect.width * 0.56,
        options: []
    )

    // Liquid-glass highlight in the top-left.
    ctx.drawRadialGradient(
        gradient([rgba(0x9CF7EA, 0.30), rgba(0x9CF7EA, 0)]),
        startCenter: CGPoint(x: rect.minX + rect.width * 0.18, y: rect.maxY - rect.height * 0.12),
        startRadius: 0,
        endCenter: CGPoint(x: rect.minX + rect.width * 0.18, y: rect.maxY - rect.height * 0.12),
        endRadius: rect.width * 0.48,
        options: []
    )

    // Slow swell lines near the bottom.
    for line in 0..<3 {
        let baseY = rect.minY + rect.height * (0.11 + CGFloat(line) * 0.045)
        let wave = CGMutablePath()
        wave.move(to: CGPoint(x: rect.minX, y: baseY))
        var x: CGFloat = 0
        while x <= rect.width {
            let px = rect.minX + x
            let py = baseY + sin((x / rect.width) * .pi * 4 + CGFloat(line) * 0.9) * rect.height * 0.012
            wave.addLine(to: CGPoint(x: px, y: py))
            x += rect.width / 48
        }
        ctx.addPath(wave)
        ctx.setStrokeColor(rgba(0xFFFFFF, 0.13 - CGFloat(line) * 0.03))
        ctx.setLineWidth(3 * s)
        ctx.setLineCap(.round)
        ctx.strokePath()
    }

    let gold = [rgba(0xFFE3B3), rgba(0xFFC170), rgba(0xF5A33F)]
    let goldStart = CGPoint(x: center.x - 210 * s, y: center.y + 260 * s)
    let goldEnd = CGPoint(x: center.x + 210 * s, y: center.y - 260 * s)

    let rimRadius: CGFloat = 228 * s
    let hubRadius: CGFloat = 92 * s
    let handleCenterRadius: CGFloat = 352 * s
    let gripRadius: CGFloat = 43 * s
    let rimWidth: CGFloat = 48 * s
    let spokeWidth: CGFloat = 30 * s

    // Spokes and handles.
    for index in 0..<8 {
        let angle = CGFloat.pi / 8 + CGFloat(index) * .pi / 4
        let direction = CGPoint(x: cos(angle), y: sin(angle))
        let spoke = CGMutablePath()
        spoke.move(to: CGPoint(x: center.x + direction.x * hubRadius * 0.74, y: center.y + direction.y * hubRadius * 0.74))
        spoke.addLine(to: CGPoint(x: center.x + direction.x * (handleCenterRadius - gripRadius * 0.35), y: center.y + direction.y * (handleCenterRadius - gripRadius * 0.35)))
        strokeWithGradient(ctx, path: spoke, lineWidth: spokeWidth, colors: gold, start: goldStart, end: goldEnd)

        let gripCenter = CGPoint(x: center.x + direction.x * handleCenterRadius, y: center.y + direction.y * handleCenterRadius)
        let grip = CGPath(ellipseIn: CGRect(x: gripCenter.x - gripRadius, y: gripCenter.y - gripRadius, width: gripRadius * 2, height: gripRadius * 2), transform: nil)
        fillWithGradient(ctx, path: grip, colors: gold, start: goldStart, end: goldEnd, shadow: true)
    }

    // Rim.
    let rim = CGPath(ellipseIn: CGRect(x: center.x - rimRadius, y: center.y - rimRadius, width: rimRadius * 2, height: rimRadius * 2), transform: nil)
    strokeWithGradient(ctx, path: rim, lineWidth: rimWidth, colors: gold, start: goldStart, end: goldEnd)

    // Hub.
    let hub = CGPath(ellipseIn: CGRect(x: center.x - hubRadius, y: center.y - hubRadius, width: hubRadius * 2, height: hubRadius * 2), transform: nil)
    fillWithGradient(ctx, path: hub, colors: gold, start: goldStart, end: goldEnd, shadow: true)

    let innerRadius = hubRadius * 0.78
    let inner = CGPath(ellipseIn: CGRect(x: center.x - innerRadius, y: center.y - innerRadius, width: innerRadius * 2, height: innerRadius * 2), transform: nil)
    fillWithGradient(ctx, path: inner, colors: [rgba(0x0B4257), rgba(0x072A3C)], start: CGPoint(x: center.x, y: center.y + innerRadius), end: CGPoint(x: center.x, y: center.y - innerRadius))

    // Cursor at the hub: remote control meets the helm.
    let k = s
    let cursor = CGMutablePath()
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: center.x + x * k, y: center.y + y * k)
    }
    cursor.move(to: p(-14, 46))
    cursor.addLine(to: p(-14, -40))
    cursor.addLine(to: p(2, -24))
    cursor.addLine(to: p(19, -48))
    cursor.addLine(to: p(32, -39))
    cursor.addLine(to: p(15, -15))
    cursor.addLine(to: p(37, -8))
    cursor.closeSubpath()
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -5 * k), blur: 10 * k, color: rgba(0x001018, 0.55))
    ctx.addPath(cursor)
    ctx.setFillColor(rgba(0xF9F6EE))
    ctx.fillPath()
    ctx.restoreGState()
    ctx.addPath(cursor)
    ctx.setStrokeColor(rgba(0x062334, 0.92))
    ctx.setLineWidth(7 * k)
    ctx.setLineJoin(.round)
    ctx.strokePath()

    // Inner bevel highlight on the tile.
    ctx.addPath(shapePath)
    ctx.setStrokeColor(rgba(0xFFFFFF, 0.22))
    ctx.setLineWidth(10 * s)
    ctx.strokePath()

    ctx.restoreGState()
    _ = size
}

func renderPNG(size: Int, rounded: Bool) -> Data {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))
    ctx.interpolationQuality = .high
    let inset = rounded ? CGFloat(size) * 0.082 : 0
    let rect = CGRect(x: inset, y: inset, width: CGFloat(size) - inset * 2, height: CGFloat(size) - inset * 2)
    drawArtwork(in: ctx, rect: rect, rounded: rounded, size: size)
    let image = ctx.makeImage()!
    let rep = NSBitmapImageRep(cgImage: image)
    return rep.representation(using: .png, properties: [:])!
}

// iOS: one opaque, full-bleed 1024 px icon.
try renderPNG(size: 1024, rounded: false).write(to: iosDir.appendingPathComponent("icon-ios-1024.png"))

// macOS: rounded tile with a transparent margin, all required sizes.
for size in [16, 32, 64, 128, 256, 512, 1024] {
    try renderPNG(size: size, rounded: true).write(to: macDir.appendingPathComponent("icon-mac-\(size).png"))
}

let iosContents = """
{
  "images" : [
    {
      "filename" : "icon-ios-1024.png",
      "idiom" : "universal",
      "platform" : "ios",
      "size" : "1024x1024"
    }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
"""
try iosContents.write(to: iosDir.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)

let macImages: [(String, String, String)] = [
    ("16x16", "1x", "icon-mac-16.png"),
    ("16x16", "2x", "icon-mac-32.png"),
    ("32x32", "1x", "icon-mac-32.png"),
    ("32x32", "2x", "icon-mac-64.png"),
    ("128x128", "1x", "icon-mac-128.png"),
    ("128x128", "2x", "icon-mac-256.png"),
    ("256x256", "1x", "icon-mac-256.png"),
    ("256x256", "2x", "icon-mac-512.png"),
    ("512x512", "1x", "icon-mac-512.png"),
    ("512x512", "2x", "icon-mac-1024.png")
]
let entries = macImages.map { size, scale, file in
    """
        {
          "filename" : "\(file)",
          "idiom" : "mac",
          "scale" : "\(scale)",
          "size" : "\(size)"
        }
    """
}.joined(separator: ",\n")
let macContents = """
{
  "images" : [
\(entries)
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
"""
try macContents.write(to: macDir.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)

for assetsDir in [
    root.appendingPathComponent("Client/Assets.xcassets"),
    root.appendingPathComponent("Host/Assets.xcassets")
] {
    let contents = """
    {
      "info" : {
        "author" : "xcode",
        "version" : 1
      }
    }
    """
    try contents.write(to: assetsDir.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
}

print("Generated iOS and macOS app icons.")
