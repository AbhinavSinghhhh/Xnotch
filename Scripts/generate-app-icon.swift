import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: generate-app-icon.swift <iconset-directory>\n", stderr)
    exit(EXIT_FAILURE)
}

let outputDirectory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

let representations: [(pixels: Int, filename: String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png")
]

func renderIcon(pixels: Int) throws -> Data {
    guard let bitmap = NSBitmapImageRep(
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
        throw NSError(domain: "XNotchIcon", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "Could not create an app icon bitmap."
        ])
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    defer { NSGraphicsContext.restoreGraphicsState() }
    guard let context = NSGraphicsContext.current?.cgContext else {
        throw NSError(domain: "XNotchIcon", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "Could not create an app icon graphics context."
        ])
    }

    let size = CGFloat(pixels)
    let bounds = CGRect(x: 0, y: 0, width: size, height: size)
    context.setAllowsAntialiasing(true)
    context.setShouldAntialias(true)

    let colors: [CGColor] = [
        NSColor(calibratedRed: 0.12, green: 0.08, blue: 0.25, alpha: 1).cgColor,
        NSColor(calibratedRed: 0.08, green: 0.14, blue: 0.30, alpha: 1).cgColor,
        NSColor(calibratedRed: 0.10, green: 0.24, blue: 0.30, alpha: 1).cgColor
    ]
    let background = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: colors as CFArray,
        locations: [0, 0.55, 1]
    )!
    context.drawLinearGradient(
        background,
        start: CGPoint(x: 0, y: size),
        end: CGPoint(x: size, y: 0),
        options: []
    )

    let glow = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [
            NSColor(calibratedRed: 0.42, green: 0.34, blue: 0.92, alpha: 0.48).cgColor,
            NSColor(calibratedRed: 0.35, green: 0.30, blue: 0.85, alpha: 0).cgColor
        ] as CFArray,
        locations: [0, 1]
    )!
    context.drawRadialGradient(
        glow,
        startCenter: CGPoint(x: size * 0.5, y: size * 0.57),
        startRadius: 0,
        endCenter: CGPoint(x: size * 0.5, y: size * 0.57),
        endRadius: size * 0.62,
        options: []
    )

    let innerRect = bounds.insetBy(dx: size * 0.055, dy: size * 0.055)
    let innerPath = CGPath(
        roundedRect: innerRect,
        cornerWidth: size * 0.22,
        cornerHeight: size * 0.22,
        transform: nil
    )
    context.addPath(innerPath)
    context.setStrokeColor(NSColor.white.withAlphaComponent(0.16).cgColor)
    context.setLineWidth(max(1, size * 0.003))
    context.strokePath()

    let baseSymbol = NSImage(systemSymbolName: "sparkle", accessibilityDescription: "XNotch")
    guard let symbol = baseSymbol?.withSymbolConfiguration(
        NSImage.SymbolConfiguration(pointSize: size * 0.47, weight: .medium)
    ) else {
        throw NSError(domain: "XNotchIcon", code: 2, userInfo: [
            NSLocalizedDescriptionKey: "The XNotch sparkle symbol is unavailable."
        ])
    }

    let mark = NSImage(size: NSSize(width: size * 0.5, height: size * 0.5))
    let markBounds = CGRect(x: 0, y: 0, width: size * 0.5, height: size * 0.5)
    mark.lockFocus()
    symbol.draw(in: markBounds)
    NSColor(calibratedRed: 1, green: 0.91, blue: 0.38, alpha: 1).set()
    NSGraphicsContext.current?.compositingOperation = .sourceAtop
    NSBezierPath(rect: markBounds).fill()
    mark.unlockFocus()

    context.saveGState()
    context.setShadow(
        offset: .zero,
        blur: size * 0.045,
        color: NSColor(calibratedRed: 1, green: 0.78, blue: 0.18, alpha: 0.48).cgColor
    )
    mark.draw(
        in: CGRect(x: size * 0.25, y: size * 0.25, width: size * 0.5, height: size * 0.5),
        from: .zero,
        operation: .sourceOver,
        fraction: 1
    )
    context.restoreGState()

    guard let data = bitmap.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "XNotchIcon", code: 3, userInfo: [
            NSLocalizedDescriptionKey: "Could not encode an app icon PNG."
        ])
    }
    return data
}

for representation in representations {
    let data = try renderIcon(pixels: representation.pixels)
    try data.write(to: outputDirectory.appendingPathComponent(representation.filename), options: .atomic)
}
