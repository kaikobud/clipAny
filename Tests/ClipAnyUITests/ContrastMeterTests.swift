import CoreGraphics
import XCTest

/// `ContrastMeter`'s ink rule (T-116), on drawn images: no app, no screen.
@MainActor
final class ContrastMeterTests: XCTestCase {
    /// #595959 text on #EEEEEE drawn at 1×: most of the ink pixels are half-blended
    /// #868686 edges. The meter still measures the real ink, about 6:1.
    func testAntialiasedOneXTextMeasuresItsInk() throws {
        let image = try Self.image(background: 0xEE, pixels: [(0x86, 92), (0x59, 85), (0xA0, 40)])
        let ratio = try XCTUnwrap(ContrastMeter.ratio(of: image))
        XCTAssertGreaterThan(ratio, 5.5)
        XCTAssertLessThan(ratio, 6.5)
    }

    /// Light grey text that is really too faint stays under 4.5:1.
    func testFaintTextStaysBelowAA() throws {
        let image = try Self.image(background: 0xEE, pixels: [(0xA8, 120), (0xB8, 60)])
        let ratio = try XCTUnwrap(ContrastMeter.ratio(of: image))
        XCTAssertLessThan(ratio, 4.5)
    }

    /// A few dark stray pixels (under 2% of the non-background pixels) aren't the ink.
    func testStrayPixelsDontCountAsInk() throws {
        let image = try Self.image(background: 0xEE, pixels: [(0xA8, 300), (0x00, 3)])
        let ratio = try XCTUnwrap(ContrastMeter.ratio(of: image))
        XCTAssertLessThan(ratio, 4.5)
    }

    /// A 100×40 grey image of `background` with `count` pixels of each grey level.
    private static func image(background: UInt8, pixels: [(UInt8, Int)]) throws -> CGImage {
        let width = 100
        let height = 40
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for index in 0 ..< width * height {
            bytes[index * 4] = background
            bytes[index * 4 + 1] = background
            bytes[index * 4 + 2] = background
        }
        var index = 0
        for (grey, count) in pixels {
            for _ in 0 ..< count {
                bytes[index * 4] = grey
                bytes[index * 4 + 1] = grey
                bytes[index * 4 + 2] = grey
                index += 1
            }
        }
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let provider = try XCTUnwrap(CGDataProvider(data: Data(bytes) as CFData))
        return try XCTUnwrap(CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider,
            decode: nil, shouldInterpolate: false, intent: .defaultIntent
        ))
    }
}
