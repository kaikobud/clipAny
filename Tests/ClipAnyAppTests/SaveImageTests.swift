import AppKit
import Carbon.HIToolbox
import ClipShared
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ClipAnyApp

/// A save panel and an alert that never appear: records what was asked and answers
/// with ``answer`` (`nil` = Cancel).
@MainActor
final class FakeImageSaveUI: ImageSaveUI {
    var answer: URL?
    private(set) var suggestedNames: [String] = []
    private(set) var failures: [String] = []
    private(set) var finishCount = 0

    func chooseDestination(suggestedName: String) async -> URL? {
        suggestedNames.append(suggestedName)
        return answer
    }

    func showFailure(_ error: any Error) {
        failures.append(String(describing: error))
    }

    func finish() {
        finishCount += 1
    }
}

extension EnvironmentHarness {
    /// Another app copies the JPEG `jpeg`; the monitor's next poll records it.
    func copyJPEG(_ jpeg: Data) async -> ItemID? {
        let handled = environment.capture.handledEventCount
        _ = pasteboard.copy([[TypedData(type: PasteboardType.jpeg, data: jpeg)]])
        await environment.monitor?.tick()
        await waitUntil { self.environment.capture.handledEventCount > handled }
        let summaries = try? await environment.history.summaries(sort: .lastCopied)
        return summaries?.first { $0.kind == .image }?.id
    }

    /// Opens the popup and its preview on the newest item, then presses ⌘S as AppKit would.
    func pressCommandSInPreview() async {
        await openPopup()
        await environment.viewModel.handle(.togglePreview)
        await waitUntil { self.environment.viewModel.preview.body != nil }
        pressKey(UInt16(kVK_ANSI_S), "s", modifiers: .command)
    }
}

/// F-68 (T-100): ⌘S in an image item's preview saves the image as a PNG through the
/// save panel; a fake panel answers, and a throwaway folder receives the file.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SaveImageTests {
    /// A JPEG of `width` × `height` pixels.
    static func jpeg(width: Int, height: Int) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.6, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    /// A new, empty folder for one test; removed by ``removeFolder(_:)``.
    static func makeFolder() throws -> URL {
        let name = "clipany-T100-\(UUID().uuidString)"
        let folder = FileManager.default.temporaryDirectory.appending(path: name, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        return folder
    }

    static func removeFolder(_ folder: URL) {
        try? FileManager.default.removeItem(at: folder)
    }

    /// Starts the app with the fake save panel and alert.
    static func start() async -> (EnvironmentHarness, FakeImageSaveUI) {
        let harness = EnvironmentHarness(trusted: true)
        await harness.start()
        let fake = FakeImageSaveUI()
        harness.environment.popupCoordinator.imageSaveUI = fake
        return (harness, fake)
    }

    /// F-68 AC1: a 37 × 23 JPEG item, ⌘S in its preview, a location chosen → a PNG of
    /// 37 × 23 pixels is written there; the popup closed for the panel.
    @Test func testCommandSWritesPNGWithIdenticalDimensions() async throws {
        let (harness, fake) = await Self.start()
        let folder = try Self.makeFolder()
        defer { Self.removeFolder(folder) }
        let destination = folder.appending(path: "saved.png")
        fake.answer = destination
        _ = try #require(await harness.copyJPEG(Self.jpeg(width: 37, height: 23)))

        await harness.pressCommandSInPreview()
        await harness.waitUntil { FileManager.default.fileExists(atPath: destination.path) }
        // Focus goes back in a `defer`, just after the write.
        await harness.waitUntil { fake.finishCount == 1 }

        #expect(fake.suggestedNames.count == 1)
        #expect(fake.suggestedNames.first?.hasSuffix(".png") == true)
        #expect(fake.failures.isEmpty)
        #expect(fake.finishCount == 1, "focus goes back after Save")
        #expect(!harness.popup.isOpen)
        let source = try #require(CGImageSourceCreateWithURL(destination as CFURL, nil))
        #expect(CGImageSourceGetType(source) as String? == UTType.png.identifier)
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(properties[kCGImagePropertyPixelWidth] as? Int == 37)
        #expect(properties[kCGImagePropertyPixelHeight] as? Int == 23)
        await harness.tearDown()
    }

    /// ⌘S in a text item's preview shows no panel and leaves the popup open; the app
    /// refuses a non-image item even when asked directly.
    @Test func testCommandSIgnoredForNonImages() async throws {
        let (harness, fake) = await Self.start()
        let folder = try Self.makeFolder()
        defer { Self.removeFolder(folder) }
        fake.answer = folder.appending(path: "saved.png")
        await harness.copy("hello")

        await harness.pressCommandSInPreview()
        try? await Task.sleep(for: .milliseconds(300))
        let text = try #require(harness.environment.viewModel.rows.first?.id)
        await harness.environment.popupCoordinator.saveImage(text, suggestedName: "hello.png")

        #expect(fake.suggestedNames.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
        #expect(harness.popup.isOpen)
        await harness.tearDown()
    }

    /// Cancel in the save panel writes nothing and shows no alert.
    @Test func testCancelWritesNothing() async throws {
        let (harness, fake) = await Self.start()
        let folder = try Self.makeFolder()
        defer { Self.removeFolder(folder) }
        fake.answer = nil
        _ = try #require(await harness.copyJPEG(Self.jpeg(width: 8, height: 8)))

        await harness.pressCommandSInPreview()
        await harness.waitUntil { fake.suggestedNames.count == 1 }
        try? await Task.sleep(for: .milliseconds(300))

        #expect(fake.suggestedNames.count == 1, "the panel was shown")
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
        #expect(fake.failures.isEmpty)
        #expect(fake.finishCount == 1, "focus goes back after Cancel")
        await harness.tearDown()
    }

    /// A location that can't be written (its folder is gone) shows one alert with the error.
    @Test func testWriteFailureShowsAlert() async throws {
        let (harness, fake) = await Self.start()
        let folder = try Self.makeFolder()
        defer { Self.removeFolder(folder) }
        fake.answer = folder.appending(path: "missing", directoryHint: .isDirectory).appending(path: "saved.png")
        _ = try #require(await harness.copyJPEG(Self.jpeg(width: 8, height: 8)))

        await harness.pressCommandSInPreview()
        await harness.waitUntil { fake.failures.count == 1 }

        #expect(fake.failures.count == 1)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
        await harness.tearDown()
    }
}
