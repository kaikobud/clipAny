// Draws clipAny's app icon at every macOS size (T-105). Original artwork: a clipboard
// card with a clip and text lines (the shape of clipAny's own menu bar glyph), in front
// of two stacked history cards, on a teal-to-blue rounded square. CoreGraphics and
// ImageIO only, no third-party tool.
//
//   swift scripts/make-app-icon.swift            write App/Resources/Assets.xcassets/AppIcon.appiconset
//   swift scripts/make-app-icon.swift --check    draw into a temporary folder and compare
//                                                the pixels with the committed PNGs
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct Variant {
    let points: Int
    let scale: Int
    var pixels: Int {
        points * scale
    }

    var filename: String {
        scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@\(scale)x.png"
    }
}

/// The icon's colours.
struct Palette {
    let tileEdge: UInt32
    let gradientTop: UInt32
    let gradientBottom: UInt32
    let card: UInt32
    let backCardAlpha: (CGFloat, CGFloat)
    let clip: UInt32
    let firstLine: UInt32
    let otherLines: UInt32

    static let light = Palette(
        tileEdge: 0x1E3A8A, gradientTop: 0x14B8A6, gradientBottom: 0x2563EB, card: 0xFFFFFF,
        backCardAlpha: (0.35, 0.6), clip: 0x1E293B, firstLine: 0x2563EB, otherLines: 0x14B8A6
    )
}

/// Writes a line to standard output (the lint rules keep `print` out of the code).
func say(_ line: String) {
    FileHandle.standardOutput.write(Data((line + "\n").utf8))
}

let variants = [16, 32, 128, 256, 512].flatMap { points in [1, 2].map { Variant(points: points, scale: $0) } }

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat(hex >> 16 & 0xFF) / 255,
        green: CGFloat(hex >> 8 & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

/// A rounded rectangle in the icon's 1024-unit space, y pointing up.
func roundedRect(_ context: CGContext, _ rect: CGRect, _ radius: CGFloat) {
    context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
}

func draw(_ context: CGContext, pixels: Int, palette: Palette) {
    let unit = CGFloat(pixels) / 1024
    context.scaleBy(x: unit, y: unit)

    // The rounded square of the macOS icon grid: 824 units with a 185-unit radius.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0x000000, 0.28))
    roundedRect(context, tile, 185)
    context.setFillColor(color(palette.tileEdge))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    roundedRect(context, tile, 185)
    context.clip()
    let colors = [color(palette.gradientTop), color(palette.gradientBottom)] as CFArray
    if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 1]) {
        context.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    }
    context.restoreGState()

    // Two history cards behind, offset up and to the right.
    for (offset, alpha) in [(CGFloat(76), palette.backCardAlpha.0), (CGFloat(38), palette.backCardAlpha.1)] {
        roundedRect(context, CGRect(x: 262 + offset, y: 196 + offset, width: 440, height: 540), 56)
        context.setFillColor(color(0xFFFFFF, alpha))
        context.fillPath()
    }

    // The clipboard card.
    let card = CGRect(x: 262, y: 196, width: 440, height: 540)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: color(0x0F172A, 0.3))
    roundedRect(context, card, 56)
    context.setFillColor(color(palette.card))
    context.fillPath()
    context.restoreGState()

    // The clip at the top of the card.
    roundedRect(context, CGRect(x: 392, y: 690, width: 180, height: 92), 30)
    context.setFillColor(color(palette.clip))
    context.fillPath()
    roundedRect(context, CGRect(x: 437, y: 728, width: 90, height: 26), 13)
    context.setFillColor(color(0xFFFFFF, 0.9))
    context.fillPath()

    // Three lines of text on the card.
    for (index, width) in [CGFloat(300), 300, 190].enumerated() {
        roundedRect(context, CGRect(x: 332, y: 560 - CGFloat(index) * 110, width: width, height: 44), 22)
        context.setFillColor(color(index == 0 ? palette.firstLine : palette.otherLines))
        context.fillPath()
    }
}

func render(_ variant: Variant) -> CGImage? {
    let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    guard let context = CGContext(
        data: nil,
        width: variant.pixels,
        height: variant.pixels,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }
    context.interpolationQuality = .high
    draw(context, pixels: variant.pixels, palette: .light)
    return context.makeImage()
}

func writePNG(_ image: CGImage, to url: URL) -> Bool {
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return false }
    CGImageDestinationAddImage(destination, image, nil)
    return CGImageDestinationFinalize(destination)
}

func pixels(of url: URL) -> [UInt8]? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
    let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
    let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
        guard let context = CGContext(
            data: buffer.baseAddress,
            width: image.width,
            height: image.height,
            bitsPerComponent: 8,
            bytesPerRow: image.width * 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return true
    }
    return drawn ? bytes : nil
}

func contentsJSON() -> String {
    let images = variants.map { variant in
        """
            {
              "filename" : "\(variant.filename)",
              "idiom" : "mac",
              "scale" : "\(variant.scale)x",
              "size" : "\(variant.points)x\(variant.points)"
            }
        """
    }
    let info = "  \"info\" : {\n    \"author\" : \"xcode\",\n    \"version\" : 1\n  }\n"
    return "{\n  \"images\" : [\n" + images.joined(separator: ",\n") + "\n  ],\n" + info + "}\n"
}

func write(into folder: URL) -> Bool {
    do {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try contentsJSON().write(to: folder.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
    } catch {
        FileHandle.standardError.write(Data("make-app-icon: \(error)\n".utf8))
        return false
    }
    for variant in variants {
        guard let image = render(variant), writePNG(image, to: folder.appendingPathComponent(variant.filename)) else {
            FileHandle.standardError.write(Data("make-app-icon: could not draw \(variant.filename)\n".utf8))
            return false
        }
    }
    return true
}

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let committed = root.appendingPathComponent("App/Resources/Assets.xcassets/AppIcon.appiconset")

if CommandLine.arguments.dropFirst().first == "--check" {
    let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("clipany-icon-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: temporary) }
    guard write(into: temporary) else { exit(1) }
    var differences: [String] = []
    for variant in variants {
        let fresh = pixels(of: temporary.appendingPathComponent(variant.filename))
        let saved = pixels(of: committed.appendingPathComponent(variant.filename))
        // One step per channel absorbs a different PNG encoder or rasteriser.
        let same = fresh.flatMap { fresh in saved.map { saved in
            fresh.count == saved.count && zip(fresh, saved).allSatisfy { abs(Int($0) - Int($1)) <= 1 }
        } } ?? false
        if !same {
            differences.append(variant.filename)
        }
    }
    let json = try? String(contentsOf: committed.appendingPathComponent("Contents.json"), encoding: .utf8)
    if json != contentsJSON() {
        differences.append("Contents.json")
    }
    if differences.isEmpty {
        say("make-app-icon: ok, the committed icon matches the script (\(variants.count) sizes)")
    } else {
        FileHandle.standardError
            .write(Data("make-app-icon: FAILED: differs from the script: \(differences.joined(separator: ", "))\n".utf8))
        exit(1)
    }
} else {
    guard write(into: committed) else { exit(1) }
    say("make-app-icon: wrote \(variants.count) sizes to \(committed.path)")
}
