import ClipHistory
import ClipShared
import ClipTestSupport
import Foundation
import ImageIO
import Testing
@testable import ClipMonitor

/// Monitor → filter → builder → on-disk store in a temporary data directory
/// (architecture §11), with the real `PasteboardService` over a `FakePasteboard`.
@Suite(.timeLimit(.minutes(1)))
struct CaptureIntegrationTests {
    @Test func testCopyToOnDiskStoreEndToEnd() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let store = try await HistoryStore.openOnDisk(paths: temp.paths)
        let safari = AppIdentity(bundleID: "com.apple.Safari", name: "Safari")
        let harness = try MonitorHarness(store: store, frontmost: safari) { $0 == "com.apple.TextEdit" ? "TextEdit" : nil }
        await harness.monitor.start()

        // Rich text declared as coming from TextEdit while Safari is frontmost (F-32 AC3).
        let rtf = Data("{\\rtf1\\ansi {\\b Bold} move}".utf8)
        let richItems = [[
            TypedData(type: PasteboardType.rtf, data: rtf),
            TypedData(type: PasteboardType.plainText, data: Data("Bold move".utf8)),
            TypedData(type: SourceAppResolver.sourceType, data: Data("com.apple.TextEdit".utf8)),
        ]]
        harness.fake.copy(richItems)
        await harness.advance(.milliseconds(500))
        guard case let .recorded(richID, kind: .richText) = await harness.nextEvent() else {
            Issue.record("rich text was not recorded")
            return
        }

        // A large image (a blob on disk) from the frontmost app (F-32 AC1).
        let png = try #require(Self.noisePNG(width: 900, height: 675))
        #expect(png.count > 256 * 1024)
        harness.fake.copy([[TypedData(type: PasteboardType.png, data: png)]])
        await harness.advance(.milliseconds(500))
        guard case let .recorded(imageID, kind: .image) = await harness.nextEvent() else {
            Issue.record("image was not recorded")
            return
        }

        // The same text again merges (F-37).
        harness.fake.copy(richItems)
        await harness.advance(.milliseconds(500))
        #expect(await harness.nextEvent() == .merged(richID))
        await harness.monitor.stop()
        try await store.close()

        // Everything survived on disk.
        let reopened = try await HistoryStore.openOnDisk(paths: temp.paths)
        let summaries = try await reopened.summaries(sort: .lastCopied)
        #expect(summaries.map(\.id) == [richID, imageID])
        let rich = summaries[0]
        #expect(rich.title == "Bold move")
        #expect(rich.kind == .richText)
        #expect(rich.copyCount == 2)
        #expect(rich.source == AppIdentity(bundleID: "com.apple.TextEdit", name: "TextEdit"))
        let image = summaries[1]
        #expect(image.source == safari)
        #expect(image.thumbnailPNG != nil)
        #expect(image.pixelSize.map { max($0.width, $0.height) } == 900)
        let richContent = try await reopened.content(for: richID)
        #expect(richContent.representations.map(\.type) == [PasteboardType.rtf, PasteboardType.plainText])
        #expect(richContent.firstRepresentation(of: PasteboardType.rtf)?.data == rtf)
        #expect(try await reopened.content(for: imageID).representations.first?.data == png)
        #expect(try await reopened.integrityCheck())
        try await reopened.close()
    }

    /// EC-33: A + B, then A + C, then A alone are three items, each with all its images.
    @Test func testImagesSharingFirstImageStaySeparate() async throws {
        let copies = [["a", "b"], ["a", "c"], ["a"]].map { names in names.map { Data("image \($0)".utf8) } }
        let store = try HistoryStore.inMemory()
        let harness = try MonitorHarness(store: store)
        await harness.monitor.start()
        for images in copies {
            harness.fake.copy(images.map { [TypedData(type: PasteboardType.png, data: $0)] })
            await harness.advance(.milliseconds(500))
            guard case .recorded(_, kind: .image) = await harness.nextEvent() else {
                Issue.record("not recorded as an item of its own: \(images.count) images")
                return
            }
        }
        await harness.monitor.stop()

        var stored: [[Data]] = []
        for summary in try await store.summaries(sort: .firstCopied) {
            let content = try await store.content(for: summary.id)
            stored.append(content.representations.sorted { $0.pasteboardItemIndex < $1.pasteboardItemIndex }.map(\.data))
        }
        #expect(Set(stored) == Set(copies))
        #expect(stored.count == 3)
    }

    /// EC-11: the same multi-image copy again merges.
    @Test func testSameMultiImageCopyMerges() async throws {
        let store = try HistoryStore.inMemory()
        let harness = try MonitorHarness(store: store)
        await harness.monitor.start()
        let items = ["image a", "image b"].map { [TypedData(type: PasteboardType.png, data: Data($0.utf8))] }
        harness.fake.copy(items)
        await harness.advance(.milliseconds(500))
        guard case let .recorded(id, kind: .image) = await harness.nextEvent() else {
            Issue.record("the images were not recorded")
            return
        }
        harness.fake.copy(items)
        await harness.advance(.milliseconds(500))
        #expect(await harness.nextEvent() == .merged(id))
        await harness.monitor.stop()
        #expect(try await store.summaries(sort: .lastCopied).count == 1)
        #expect(try await store.content(for: id).representations.count == 2)
    }

    /// A PNG of random pixels, large enough (> 256 KB) to be stored as a blob.
    static func noisePNG(width: Int, height: Int) -> Data? {
        var generator = SystemRandomNumberGenerator()
        var pixels = (0 ..< width * height * 4).map { _ in UInt8.random(in: 0 ... 255, using: &generator) }
        let image: CGImage? = pixels.withUnsafeMutableBytes { buffer in
            CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            )?.makeImage()
        }
        guard let image else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output as CFMutableData, PasteboardType.png as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }
}
