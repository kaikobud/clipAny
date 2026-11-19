import ClipShared
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ClipMonitor

/// On-device text recognition (F-18, requirements Q12).
@Suite(.timeLimit(.minutes(1)))
struct OCRServiceTests {
    private func fixture(_ name: String) throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "png", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    /// A blank grey PNG of `width` × `height` pixels (8-bit greyscale, compresses well).
    private func blankPNG(width: Int, height: Int) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ))
        context.setFillColor(gray: 0.9, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }

    /// F-18 AC1: the text of a screenshot of "Quarterly Report" is recognised on the
    /// device (Vision, accurate level, language detected automatically).
    @Test func testRecognizesQuarterlyReport() async throws {
        let text = try await OCRService().recognize(imageData: fixture("quarterly-report"))
        #expect(text.contains("Quarterly Report"))
    }

    /// Requirements Q12: images over 20 megapixels are refused from their header,
    /// before Vision sees them; 20 MP exactly is fine.
    @Test func testRefusesImagesOver20MP() async throws {
        #expect(OCRService.accepts(PixelSize(width: 5000, height: 4000)))
        #expect(!OCRService.accepts(PixelSize(width: 5000, height: 4001)))
        #expect(!OCRService.accepts(nil))
        #expect(!OCRService.accepts(PixelSize(width: 0, height: 10)))

        let large = try blankPNG(width: 5000, height: 4001)
        #expect(OCRService.pixelSize(of: large) == PixelSize(width: 5000, height: 4001))
        await #expect(throws: OCRError.imageTooLarge) { try await OCRService().recognize(imageData: large) }
        await #expect(throws: OCRError.unreadableImage) { try await OCRService().recognize(imageData: Data("not an image".utf8)) }
    }

    /// A blank image has no text; a cancelled task never runs the request.
    @Test func testBlankImageAndCancellation() async throws {
        let blank = try blankPNG(width: 200, height: 80)
        let service = OCRService()
        #expect(try await service.recognize(imageData: blank).isEmpty)

        let report = try fixture("quarterly-report")
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await service.recognize(imageData: report)
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}
