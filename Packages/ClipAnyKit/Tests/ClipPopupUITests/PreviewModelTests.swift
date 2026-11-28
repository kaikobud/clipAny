import AppKit
import Carbon.HIToolbox
import ClipHotkeys
import ClipMonitor
import ClipShared
import ClipTestSupport
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ClipPopupUI

/// The preview panel's state and content (F-31, I-09, EC-01, EC-04).
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct PreviewModelTests {
    private static let firstCopy = Date(timeIntervalSince1970: 1_800_000_000)
    private static let lastCopy = Date(timeIntervalSince1970: 1_800_086_400)

    private static func summary(
        _ id: Int64,
        kind: ItemKind = .text,
        title: String,
        bytes: Int,
        pixelSize: PixelSize? = nil
    ) -> ClipSummary {
        ClipSummary(
            id: ItemID(id), kind: kind, title: title, copyCount: 3, firstCopiedAt: firstCopy, lastCopiedAt: lastCopy,
            source: AppIdentity(bundleID: "com.apple.Safari", name: "Safari"), pixelSize: pixelSize, byteSize: Int64(bytes)
        )
    }

    private static func content(_ id: Int64, _ kind: ItemKind, _ representations: [(String, Data)]) -> ClipContent {
        ClipContent(
            id: ItemID(id),
            kind: kind,
            representations: representations.map { Representation(pasteboardItemIndex: 0, type: $0.0, data: $0.1) }
        )
    }

    /// Opens the preview with ⌃Space and waits for its content.
    private static func openPreview(_ harness: Harness) async {
        await harness.send(.togglePreview)
        await harness.viewModel.preview.waitForContent()
    }

    /// Lets the timer's task run after the clock moved.
    private static func settle() async {
        for _ in 0 ..< 50 {
            await Task.yield()
        }
    }

    /// F-31 AC1: a 200-line text item shows all 200 lines (scrollable), the source app,
    /// the first and last copy times and the copy count.
    @Test func testTextPreviewShowsAllLinesAndMetadata() async throws {
        let text = (1 ... 200).map { "line \($0)" }.joined(separator: "\n")
        let harness = await Harness([Self.summary(1, title: "line 1", bytes: text.utf8.count)])
        await harness.history.setContent(Self.content(1, .text, [(PasteboardType.plainText, Data(text.utf8))]))

        await Self.openPreview(harness)

        let preview = harness.viewModel.preview
        #expect(harness.viewModel.isPreviewOpen)
        #expect(preview.item == ItemID(1))
        guard case let .text(shown, truncated) = preview.body else {
            Issue.record("expected text, got \(String(describing: preview.body))")
            return
        }
        #expect(shown.split(separator: "\n").count == 200)
        #expect(shown == text)
        #expect(!truncated)
        let metadata = try #require(preview.metadata)
        #expect(metadata.source == "Safari")
        #expect(metadata.firstCopied == Self.firstCopy)
        #expect(metadata.lastCopied == Self.lastCopy)
        #expect(metadata.copyCount == 3)
        #expect(metadata.dimensionsText == nil)
    }

    /// F-06 AC3: a native colour item (from the colour panel) previews as its hex, as text.
    @Test func testColorItemPreviewShowsHex() async throws {
        let orange = NSColor(srgbRed: 1, green: 136.0 / 255, blue: 0, alpha: 1)
        let data = try NSKeyedArchiver.archivedData(withRootObject: orange, requiringSecureCoding: true)
        let harness = await Harness([Self.summary(1, kind: .color, title: "#FF8800", bytes: data.count)])
        await harness.history.setContent(Self.content(1, .color, [("com.apple.cocoa.pasteboard.color", data)]))

        await Self.openPreview(harness)

        guard case let .text(shown, truncated) = harness.viewModel.preview.body else {
            Issue.record("expected text, got \(String(describing: harness.viewModel.preview.body))")
            return
        }
        #expect(shown == "#FF8800")
        #expect(!truncated)
    }

    /// F-18 AC2: the preview of an image with recognised text offers "Copy text";
    /// clicking it puts "Quarterly Report" on the pasteboard (written the way the
    /// app's coordinator writes it, as the image item's own write). Images without
    /// OCR text and text items offer no button.
    @Test func testCopyTextButtonPutsOCRTextOnPasteboard() async throws {
        let png = try Self.png(width: 64, height: 32)
        let harness = await Harness([
            Self.summary(1, kind: .image, title: "Image", bytes: png.count, pixelSize: PixelSize(width: 64, height: 32)),
            Self.summary(2, kind: .image, title: "Image", bytes: png.count, pixelSize: PixelSize(width: 64, height: 32)),
            Self.summary(3, title: "Quarterly Report", bytes: 16),
        ])
        let image = Representation(pasteboardItemIndex: 0, type: PasteboardType.png, data: png)
        await harness.history.setContent(ClipContent(id: ItemID(1), kind: .image, representations: [image], ocrText: "Quarterly Report"))
        await harness.history.setContent(ClipContent(id: ItemID(2), kind: .image, representations: [image]))
        await harness.history.setContent(Self.content(3, .text, [(PasteboardType.plainText, Data("Quarterly Report".utf8))]))
        let fake = FakePasteboard()
        let pasteboard = PasteboardService { fake }
        harness.actions.pasteboard = pasteboard

        await Self.openPreview(harness)
        let preview = harness.viewModel.preview
        #expect(preview.item == ItemID(1))
        #expect(preview.ocrText == "Quarterly Report")
        await preview.copyOCRText()

        #expect(harness.actions.copiedTexts.map(\.text) == ["Quarterly Report"])
        #expect(harness.actions.copiedTexts.map(\.id) == [ItemID(1)])
        let written = fake.items.flatMap(\.self).first { $0.type == PasteboardType.plainText }
        #expect(written.flatMap { String(bytes: $0.data, encoding: .utf8) } == "Quarterly Report")
        #expect(await pasteboard.selfWrite(changeCount: fake.changeCount)?.itemID == ItemID(1), "clipAny's own write of the image")

        await harness.send(.moveDown)
        await preview.waitForContent()
        #expect(preview.item == ItemID(2))
        #expect(preview.ocrText == nil, "no OCR text, no button")
        await harness.send(.moveDown)
        await preview.waitForContent()
        #expect(preview.ocrText == nil, "text items have no Copy text")
        await preview.copyOCRText()
        #expect(harness.actions.copiedTexts.count == 1)
    }

    /// F-31 AC2: a 1920×1080 PNG is shown scaled (downsampled with ImageIO) with
    /// "1920 × 1080" and its byte size.
    @Test func testImagePreviewShowsDimensionsAndBytes() async throws {
        let png = try Self.png(width: 1920, height: 1080)
        let harness = await Harness([Self.summary(
            1,
            kind: .image,
            title: "Image",
            bytes: png.count,
            pixelSize: PixelSize(width: 1920, height: 1080)
        )])
        await harness.history.setContent(Self.content(1, .image, [(PasteboardType.png, png)]))

        await Self.openPreview(harness)

        let preview = harness.viewModel.preview
        guard case let .image(data) = preview.body else {
            Issue.record("expected an image, got \(String(describing: preview.body))")
            return
        }
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(image.width == PreviewModel.imageMaxPixelSize, "downsampled for the panel")
        #expect(image.height == 900, "aspect ratio kept")
        let metadata = try #require(preview.metadata)
        #expect(metadata.dimensionsText == "1920 × 1080")
        #expect(metadata.byteSize == Int64(png.count))
        #expect(metadata.sizeText == ByteCountFormatter.string(fromByteCount: Int64(png.count), countStyle: .file))
    }

    /// F-31 AC3: with auto-open on and a 1,500 ms delay, an item that stays selected
    /// for 1.6 s opens the preview. I-09: every selection change restarts the timer.
    @Test func testAutoOpenAfterDelay() async {
        let harness = await Harness(items("a", "b", "c"))
        let preview = harness.viewModel.preview
        #expect(harness.settings.previewAutoOpen)
        #expect(harness.settings.previewDelayMs == 1500)
        #expect(preview.isTimerRunning)
        await harness.clock.waitForSleepers()

        harness.clock.advance(by: .milliseconds(1499))
        await Self.settle()
        #expect(!preview.isOpen)
        harness.clock.advance(by: .milliseconds(101)) // 1.6 s
        await Self.settle()
        #expect(preview.isOpen)
        #expect(preview.item == ItemID(1))

        // Closed with ⌃Space: it stays closed until the selection changes (I-09).
        await harness.send(.togglePreview)
        #expect(!preview.isOpen)
        await harness.send(.moveDown) // "b"
        await harness.clock.waitForSleepers()
        harness.clock.advance(by: .milliseconds(1000))
        await harness.send(.moveDown) // "c": the timer starts again
        await harness.clock.waitForSleepers()
        harness.clock.advance(by: .milliseconds(1000))
        await Self.settle()
        #expect(!preview.isOpen, "2 s in total, but only 1 s on \"c\"")
        harness.clock.advance(by: .milliseconds(500))
        await Self.settle()
        #expect(preview.isOpen)
        #expect(preview.item == ItemID(3))

        // An open preview follows the selection without a timer.
        await harness.send(.moveUp)
        #expect(preview.item == ItemID(2))
        #expect(!preview.isTimerRunning)

        // Closing the popup closes it and stops everything.
        harness.viewModel.didClose()
        #expect(!preview.isOpen)
        #expect(preview.body == nil)
        await Self.settle()
        #expect(harness.clock.sleeperCount == 0)
    }

    /// F-31 AC3: with auto-open off the preview never opens on its own; ⌃Space still works.
    @Test func testAutoOpenOffNeverOpens() async {
        let harness = await Harness(items("a", "b"))
        harness.viewModel.didClose()
        harness.settings.previewAutoOpen = false

        harness.viewModel.willOpen()
        await harness.send(.moveDown)
        harness.clock.advance(by: .seconds(60))
        await Self.settle()

        let preview = harness.viewModel.preview
        #expect(!preview.isOpen)
        #expect(!preview.isTimerRunning)
        #expect(harness.clock.sleeperCount == 0)
        await harness.send(.togglePreview)
        #expect(preview.isOpen)
    }

    /// F-31 AC4: ⌃Space opens the preview and ⌃Space again closes it. Without a
    /// selected item it doesn't open.
    @Test func testControlSpaceToggles() async {
        let space = KeyPress(keyCode: UInt16(kVK_Space), charactersIgnoringModifiers: " ", modifiers: .control)
        #expect(LocalShortcutMatcher(bindings: .defaults).command(for: space, context: MatchContext()) == .togglePreview)
        let harness = await Harness(items("a"))
        let preview = harness.viewModel.preview
        var changes: [Bool] = []
        preview.onOpenChange = { changes.append($0) }

        await harness.send(.togglePreview)
        #expect(harness.viewModel.isPreviewOpen)
        await harness.send(.togglePreview)
        #expect(!harness.viewModel.isPreviewOpen)
        #expect(changes == [true, false])

        await harness.type("nothing matches")
        await harness.send(.togglePreview)
        #expect(!harness.viewModel.isPreviewOpen, "no selected item, nothing to preview")
    }

    /// EC-04 / I-05: HTML is shown as its plain text, never rendered, so nothing it
    /// references is fetched. Plain text wins when the item has it; RTF is rendered.
    @Test func testHTMLShownAsPlainTextNoNetwork() async {
        let html = #"<html><body><p>Hello <b>world</b></p><img src="https://example.invalid/tracker.png"></body></html>"#
        let htmlOnly = Self.content(1, .richText, [(PasteboardType.html, Data(html.utf8))])
        #expect(await PreviewModel.body(for: htmlOnly) == .text("Hello world", truncated: false))

        let withPlain = Self.content(
            2,
            .richText,
            [(PasteboardType.html, Data(html.utf8)), (PasteboardType.plainText, Data("Hello world!".utf8))]
        )
        #expect(await PreviewModel.body(for: withPlain) == .text("Hello world!", truncated: false))

        let rtf = Data(#"{\rtf1\ansi {\b bold} text}"#.utf8)
        let rich = await PreviewModel.body(for: Self.content(
            3,
            .richText,
            [(PasteboardType.rtf, rtf), (PasteboardType.html, Data(html.utf8))]
        ))
        guard case let .richText(attributed) = rich else {
            Issue.record("RTF is rendered, got \(rich)")
            return
        }
        #expect(String(attributed.characters) == "bold text")

        // Through the model: the same plain text.
        let harness = await Harness([Self.summary(1, kind: .richText, title: "Hello world", bytes: html.utf8.count)])
        await harness.history.setContent(htmlOnly)
        await Self.openPreview(harness)
        #expect(harness.viewModel.preview.body == .text("Hello world", truncated: false))
    }

    /// EC-01: a huge text shows its first 2 MB, cut at a character boundary, with
    /// `truncated` set (the view says "Showing the first 2 MB"). Loading is lazy and
    /// off the main actor: the body is empty until the content arrives.
    @Test func testLargeTextShowsFirst2MB() async {
        // 3 MB with a 3-byte character straddling the 2 MB boundary.
        let head = String(repeating: "a", count: PreviewModel.textLimit - 1)
        let text = head + "€" + String(repeating: "b", count: 1_048_576)
        let harness = await Harness([Self.summary(1, title: "aaa", bytes: text.utf8.count)])
        await harness.history.setContent(Self.content(1, .text, [(PasteboardType.plainText, Data(text.utf8))]))

        await harness.send(.togglePreview)
        #expect(harness.viewModel.preview.body == nil, "loaded lazily")
        await harness.viewModel.preview.waitForContent()

        guard case let .text(shown, truncated) = harness.viewModel.preview.body else {
            Issue.record("expected text")
            return
        }
        #expect(truncated)
        #expect(shown == head, "cut before the character that crosses 2 MB")
        #expect(shown.utf8.count <= PreviewModel.textLimit)
        #expect(PreviewModel.cappedText(Data("short".utf8)) == .text("short", truncated: false))
    }

    // MARK: Fixtures

    private static func png(width: Int, height: Int) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }
}
