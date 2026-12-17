#!/usr/bin/env swift
// Generates Resources/Assets.xcassets/AppIcon.appiconset PNGs from one vector drawing.
// Run from the repo root: swift scripts/generate-icon.swift

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let outputDir = URL(fileURLWithPath: "Resources/Assets.xcassets/AppIcon.appiconset", isDirectory: true)
try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

func roundedRect(_ rect: CGRect, radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func drawIcon(in ctx: CGContext, pixels: Int) {
    let scale = CGFloat(pixels) / 1024
    ctx.translateBy(x: 0, y: CGFloat(pixels))
    ctx.scaleBy(x: scale, y: -scale)

    // Warm rounded-square background.
    let tile = roundedRect(CGRect(x: 100, y: 100, width: 824, height: 824), radius: 185)
    ctx.saveGState()
    ctx.addPath(tile)
    ctx.clip()

    let gradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [color(0xFFCB7C), color(0xF4925B), color(0xDD5A45)] as CFArray,
        locations: [0, 0.52, 1]
    )!
    ctx.drawLinearGradient(
        gradient,
        start: CGPoint(x: 220, y: 120),
        end: CGPoint(x: 840, y: 940),
        options: []
    )

    let glow = CGGradient(
        colorsSpace: colorSpace,
        colors: [color(0xFFFFFF, alpha: 0.26), color(0xFFFFFF, alpha: 0)] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawRadialGradient(
        glow,
        startCenter: CGPoint(x: 330, y: 230),
        startRadius: 0,
        endCenter: CGPoint(x: 330, y: 230),
        endRadius: 540,
        options: []
    )
    ctx.restoreGState()

    // Subtle inner rim.
    ctx.addPath(roundedRect(CGRect(x: 108, y: 108, width: 808, height: 808), radius: 178))
    ctx.setStrokeColor(color(0xFFFFFF, alpha: 0.22))
    ctx.setLineWidth(10)
    ctx.strokePath()

    // Ivory logbook page.
    let card = roundedRect(CGRect(x: 266, y: 226, width: 492, height: 564), radius: 68)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 20), blur: 46, color: color(0x5A1A0E, alpha: 0.30))
    ctx.addPath(card)
    ctx.setFillColor(color(0xFFFBF2))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(card)
    ctx.clip()
    let cardGradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [color(0xFFFEF9), color(0xF7E9D5)] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawLinearGradient(
        cardGradient,
        start: CGPoint(x: 512, y: 226),
        end: CGPoint(x: 512, y: 790),
        options: []
    )
    ctx.restoreGState()

    ctx.addPath(card)
    ctx.setStrokeColor(color(0xE7C7A9, alpha: 0.55))
    ctx.setLineWidth(6)
    ctx.strokePath()

    // Header lines on the page.
    let lineColor = color(0xE4C6AB)
    let softLineColor = color(0xEED9C4)
    for (rect, fill) in [
        (CGRect(x: 330, y: 290, width: 264, height: 30), lineColor),
        (CGRect(x: 330, y: 340, width: 176, height: 30), softLineColor),
    ] {
        ctx.addPath(roundedRect(rect, radius: 15))
        ctx.setFillColor(fill)
        ctx.fillPath()
    }

    // Terracotta checkmark.
    ctx.setStrokeColor(color(0xD4533C))
    ctx.setLineWidth(86)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.move(to: CGPoint(x: 350, y: 566))
    ctx.addLine(to: CGPoint(x: 468, y: 678))
    ctx.addLine(to: CGPoint(x: 674, y: 440))
    ctx.strokePath()
}

func makeContext(pixels: Int) -> CGContext {
    let ctx = CGContext(
        data: nil,
        width: pixels,
        height: pixels,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high
    return ctx
}

func writePNG(_ ctx: CGContext, to url: URL) throws {
    guard let image = ctx.makeImage() else { fatalError("Could not create image for \(url.lastPathComponent)") }
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        fatalError("Could not create PNG destination for \(url.lastPathComponent)")
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else {
        fatalError("Could not write \(url.lastPathComponent)")
    }
}

let outputs: [(String, Int)] = [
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

for (name, pixels) in outputs {
    let ctx = makeContext(pixels: pixels)
    drawIcon(in: ctx, pixels: pixels)
    try writePNG(ctx, to: outputDir.appendingPathComponent(name))
    print("wrote \(name) (\(pixels)x\(pixels))")
}
