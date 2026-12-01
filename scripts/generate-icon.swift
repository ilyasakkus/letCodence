#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

let outputIconsetPath = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "AppIcon.iconset"

let fm = FileManager.default
try? fm.removeItem(atPath: outputIconsetPath)
try fm.createDirectory(atPath: outputIconsetPath, withIntermediateDirectories: true)

func renderIcon(pixelSize: Int, pointSize: Int) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }
    rep.size = NSSize(width: pointSize, height: pointSize)

    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext
    // Scale drawing coordinates from points to pixels if @2x — or draw directly in pointSize!
    let s = CGFloat(pointSize)

    cg.clear(CGRect(x: 0, y: 0, width: s, height: s))

    // Apple HIG macOS squircle geometry (~80.5% of canvas with smooth corner radius)
    let inset = s * 0.095
    let box = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let corner = box.width * 0.225

    // Subtle outer drop shadow
    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -s * 0.02),
        blur: s * 0.045,
        color: NSColor.black.withAlphaComponent(0.45).cgColor
    )
    let squirclePath = CGPath(roundedRect: box, cornerWidth: corner, cornerHeight: corner, transform: nil)
    cg.addPath(squirclePath)
    cg.setFillColor(NSColor(calibratedRed: 0.10, green: 0.11, blue: 0.15, alpha: 1.0).cgColor)
    cg.fillPath()
    cg.restoreGState()

    // Deep obsidian -> midnight indigo gradient fill
    cg.saveGState()
    cg.addPath(squirclePath)
    cg.clip()

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bgColors = [
        NSColor(calibratedRed: 0.16, green: 0.19, blue: 0.27, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.13, alpha: 1.0).cgColor,
    ] as CFArray
    if let bgGrad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
        cg.drawLinearGradient(
            bgGrad,
            start: CGPoint(x: box.minX, y: box.maxY),
            end: CGPoint(x: box.maxX, y: box.minY),
            options: []
        )
    }

    // Subtle top-left blue ambient glow
    let glowColors = [
        NSColor(calibratedRed: 0.21, green: 0.46, blue: 0.94, alpha: 0.32).cgColor,
        NSColor(calibratedRed: 0.21, green: 0.46, blue: 0.94, alpha: 0.0).cgColor,
    ] as CFArray
    if let glowGrad = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
        cg.drawRadialGradient(
            glowGrad,
            startCenter: CGPoint(x: box.minX + box.width * 0.28, y: box.maxY - box.height * 0.24),
            startRadius: 0,
            endCenter: CGPoint(x: box.minX + box.width * 0.28, y: box.maxY - box.height * 0.24),
            endRadius: box.width * 0.65,
            options: []
        )
    }

    // Draw bold `< / >` IDE emblem in Cobalt Blue -> Violet -> Coral gradient
    let strokeWidth = max(1.6, s * 0.062)
    let glyphPath = CGMutablePath()

    // Left chevron `<`
    glyphPath.move(to: CGPoint(x: s * 0.37, y: s * 0.66))
    glyphPath.addLine(to: CGPoint(x: s * 0.22, y: s * 0.50))
    glyphPath.addLine(to: CGPoint(x: s * 0.37, y: s * 0.34))

    // Right chevron `>`
    glyphPath.move(to: CGPoint(x: s * 0.63, y: s * 0.66))
    glyphPath.addLine(to: CGPoint(x: s * 0.78, y: s * 0.50))
    glyphPath.addLine(to: CGPoint(x: s * 0.63, y: s * 0.34))

    let stroked = glyphPath.copy(
        strokingWithWidth: strokeWidth,
        lineCap: .round,
        lineJoin: .round,
        miterLimit: 10
    )

    cg.saveGState()
    cg.addPath(stroked)
    cg.clip()
    let accentColors = [
        NSColor(calibratedRed: 0.34, green: 0.76, blue: 0.98, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.24, green: 0.48, blue: 0.96, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.86, green: 0.46, blue: 0.72, alpha: 1.0).cgColor,
    ] as CFArray
    if let accentGrad = CGGradient(colorsSpace: colorSpace, colors: accentColors, locations: [0.0, 0.55, 1.0]) {
        cg.drawLinearGradient(
            accentGrad,
            start: CGPoint(x: s * 0.20, y: s * 0.70),
            end: CGPoint(x: s * 0.80, y: s * 0.30),
            options: []
        )
    }
    cg.restoreGState()

    // Center slash `/` in crisp bright ice white
    let slashPath = CGMutablePath()
    slashPath.move(to: CGPoint(x: s * 0.545, y: s * 0.70))
    slashPath.addLine(to: CGPoint(x: s * 0.455, y: s * 0.30))
    cg.addPath(slashPath)
    cg.setStrokeColor(NSColor(calibratedRed: 0.95, green: 0.97, blue: 1.0, alpha: 0.96).cgColor)
    cg.setLineWidth(strokeWidth * 0.88)
    cg.setLineCap(.round)
    cg.strokePath()

    cg.restoreGState()

    // Crisp inner glass rim border
    cg.addPath(squirclePath)
    cg.setStrokeColor(NSColor.white.withAlphaComponent(0.18).cgColor)
    cg.setLineWidth(max(1.0, s * 0.012))
    cg.strokePath()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let specs: [(String, Int, Int)] = [
    ("icon_16x16.png", 16, 16),
    ("icon_16x16@2x.png", 32, 16),
    ("icon_32x32.png", 32, 32),
    ("icon_32x32@2x.png", 64, 32),
    ("icon_128x128.png", 128, 128),
    ("icon_128x128@2x.png", 256, 128),
    ("icon_256x256.png", 256, 256),
    ("icon_256x256@2x.png", 512, 256),
    ("icon_512x512.png", 512, 512),
    ("icon_512x512@2x.png", 1024, 512),
]

for (filename, px, pt) in specs {
    if let data = renderIcon(pixelSize: px, pointSize: pt) {
        let url = URL(fileURLWithPath: outputIconsetPath).appendingPathComponent(filename)
        try data.write(to: url)
    }
}
print("Generated iconset at \(outputIconsetPath)")
