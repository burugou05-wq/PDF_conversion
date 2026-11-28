import AppKit
import CoreGraphics
import Foundation

// Generates an Apple-authentic macOS Tahoe style iconset without emojis or clichés:
// clean squircle background, subtle layered glass document & image stack, crisp PDF fold.
let iconsetDir = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "AppIcon.iconset"

let fm = FileManager.default
try fm.createDirectory(atPath: iconsetDir, withIntermediateDirectories: true)

func drawIcon(pixelSize: Int) -> NSImage {
    let size = CGFloat(pixelSize)
    let rep = NSBitmapImageRep(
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
    )!
    rep.size = NSSize(width: size, height: size)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    guard let ctx = NSGraphicsContext.current?.cgContext else {
        fatalError("No CGContext")
    }

    let pad = size * 0.08
    let tileRect = CGRect(x: pad, y: pad, width: size - pad * 2, height: size - pad * 2)
    let corner = tileRect.width * 0.225
    let squircle = CGPath(roundedRect: tileRect, cornerWidth: corner, cornerHeight: corner, transform: nil)

    // Subtle drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.025), blur: size * 0.045, color: CGColor(gray: 0, alpha: 0.28))
    ctx.setFillColor(CGColor(srgbRed: 0.94, green: 0.95, blue: 0.97, alpha: 1))
    ctx.addPath(squircle)
    ctx.fillPath()
    ctx.restoreGState()

    // Base Apple cool slate / silver metallic gradient
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()
    let bgColors = [
        CGColor(srgbRed: 0.96, green: 0.97, blue: 0.99, alpha: 1),
        CGColor(srgbRed: 0.84, green: 0.87, blue: 0.92, alpha: 1),
    ] as CFArray
    let bgGrad = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: bgColors, locations: [0, 1])!
    ctx.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: size * 0.5, y: tileRect.maxY),
        end: CGPoint(x: size * 0.5, y: tileRect.minY),
        options: []
    )
    ctx.restoreGState()

    // Subtle top specular highlight
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.85))
    ctx.setLineWidth(max(1.0, size * 0.012))
    ctx.strokePath()
    ctx.restoreGState()

    // Back tilted photo card
    ctx.saveGState()
    ctx.translateBy(x: size * 0.44, y: size * 0.52)
    ctx.rotate(by: 0.11)
    let photoRect = CGRect(x: -size * 0.21, y: -size * 0.24, width: size * 0.42, height: size * 0.48)
    let photoPath = CGPath(roundedRect: photoRect, cornerWidth: size * 0.04, cornerHeight: size * 0.04, transform: nil)
    ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.015), blur: size * 0.03, color: CGColor(gray: 0, alpha: 0.16))
    ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.94))
    ctx.addPath(photoPath)
    ctx.fillPath()
    ctx.restoreGState()

    // Front frosted glass document card
    let docRect = CGRect(x: size * 0.29, y: size * 0.22, width: size * 0.44, height: size * 0.55)
    let docPath = CGPath(roundedRect: docRect, cornerWidth: size * 0.045, cornerHeight: size * 0.045, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.02), blur: size * 0.04, color: CGColor(gray: 0, alpha: 0.18))
    ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.88))
    ctx.addPath(docPath)
    ctx.fillPath()
    ctx.restoreGState()

    // Inner image frame inside document
    let innerRect = CGRect(
        x: docRect.minX + docRect.width * 0.13,
        y: docRect.minY + docRect.height * 0.30,
        width: docRect.width * 0.74,
        height: docRect.height * 0.52
    )
    let innerPath = CGPath(roundedRect: innerRect, cornerWidth: size * 0.024, cornerHeight: size * 0.024, transform: nil)
    ctx.saveGState()
    ctx.addPath(innerPath)
    ctx.clip()
    let skyColors = [
        CGColor(srgbRed: 0.20, green: 0.52, blue: 0.96, alpha: 1),
        CGColor(srgbRed: 0.36, green: 0.72, blue: 0.98, alpha: 1),
    ] as CFArray
    let skyGrad = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: skyColors, locations: [0, 1])!
    ctx.drawLinearGradient(
        skyGrad,
        start: CGPoint(x: innerRect.midX, y: innerRect.maxY),
        end: CGPoint(x: innerRect.midX, y: innerRect.minY),
        options: []
    )
    // Minimal mountain silhouette
    ctx.setFillColor(CGColor(srgbRed: 0.11, green: 0.29, blue: 0.58, alpha: 0.55))
    ctx.move(to: CGPoint(x: innerRect.minX, y: innerRect.minY))
    ctx.addLine(to: CGPoint(x: innerRect.minX + innerRect.width * 0.36, y: innerRect.minY + innerRect.height * 0.54))
    ctx.addLine(to: CGPoint(x: innerRect.minX + innerRect.width * 0.62, y: innerRect.minY + innerRect.height * 0.28))
    ctx.addLine(to: CGPoint(x: innerRect.minX + innerRect.width * 0.82, y: innerRect.minY + innerRect.height * 0.46))
    ctx.addLine(to: CGPoint(x: innerRect.maxX, y: innerRect.minY + innerRect.height * 0.22))
    ctx.addLine(to: CGPoint(x: innerRect.maxX, y: innerRect.minY))
    ctx.closePath()
    ctx.fillPath()
    ctx.restoreGState()

    // Crisp PDF crimson accent bar at bottom of document card
    let badgeRect = CGRect(
        x: docRect.minX + docRect.width * 0.13,
        y: docRect.minY + docRect.height * 0.12,
        width: docRect.width * 0.42,
        height: docRect.height * 0.095
    )
    let badgePath = CGPath(roundedRect: badgeRect, cornerWidth: badgeRect.height * 0.45, cornerHeight: badgeRect.height * 0.45, transform: nil)
    ctx.setFillColor(CGColor(srgbRed: 0.86, green: 0.22, blue: 0.20, alpha: 0.92))
    ctx.addPath(badgePath)
    ctx.fillPath()

    NSGraphicsContext.restoreGraphicsState()

    let img = NSImage(size: NSSize(width: size, height: size))
    img.addRepresentation(rep)
    return img
}

let specs: [(String, Int)] = [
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

for (filename, px) in specs {
    let image = drawIcon(pixelSize: px)
    let tiff = image.tiffRepresentation!
    let rep = NSBitmapImageRep(data: tiff)!
    let png = rep.representation(using: .png, properties: [:])!
    try png.write(to: URL(fileURLWithPath: iconsetDir).appendingPathComponent(filename))
}
