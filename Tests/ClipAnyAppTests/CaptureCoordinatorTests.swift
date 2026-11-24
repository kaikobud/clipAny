import AppKit
import ClipHistory
import ClipMonitor
import ClipPopupUI
import ClipSearch
import ClipShared
import CoreText
import Foundation
import ImageIO
import os
import Testing
import UniformTypeIdentifiers
@testable import ClipAnyApp

/// Records every recognition and answers with a fixed text.
final class SpyRecognizer: TextRecognizing {
    private let calls = OSAllocatedUnfairLock(initialState: 0)
    private let text: String

    init(text: String = "recognised") {
        self.text = text
    }

    var callCount: Int {
        calls.withLock { $0 }
    }

    func recognize(imageData _: Data) async throws -> String {
        calls.withLock { $0 += 1 }
        return text
    }
}

/// Never finishes on its own: it waits until its task is cancelled.
final class BlockingRecognizer: TextRecognizing {
    private let state = OSAllocatedUnfairLock(initialState: (started: false, cancelled: false))

    var started: Bool {
        state.withLock { $0.started }
    }

    var cancelled: Bool {
        state.withLock { $0.cancelled }
    }

    func recognize(imageData _: Data) async throws -> String {
        state.withLock { $0.started = true }
        do {
            try await Task.sleep(for: .seconds(120))
        } catch {
            state.withLock { $0.cancelled = true }
            throw error
        }
        return "too late"
    }
}

/// OCR of new images through the composed app (F-18, requirements Q12, architecture §5).
@MainActor
@Suite(.serialized)
struct CaptureCoordinatorTests {
    /// "Quarterly Report" in black on white, drawn here (clipAny's own test image).
    static func quarterlyReportPNG() throws -> Data {
        let width = 640, height = 160
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 56, nil)
        let text = NSAttributedString(string: "Quarterly Report", attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1),
        ])
        context.textPosition = CGPoint(x: 40, y: 60)
        CTLineDraw(CTLineCreateWithAttributedString(text), context)
        return try png(context)
    }

    /// A blank light-grey 8-bit greyscale PNG.
    static func blankPNG(width: Int, height: Int) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ))
        context.setFillColor(gray: 0.9, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try png(context)
    }

    private static func png(_ context: CGContext) throws -> Data {
        let image = try #require(context.makeImage())
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }

    private func search(_ harness: EnvironmentHarness, _ query: String) async -> [ItemID] {
        await (try? harness.environment.index.search(query, mode: .exact).map(\.id)) ?? []
    }

    /// F-18 AC1: a screenshot of "Quarterly Report" is found by "quarterly" within
    /// 5 s of the copy, in the index and in the popup's list, with the real on-device
    /// OCR. (The first Vision request on a machine compiles its models once, which
    /// took about 25 s on the development Mac; one warm-up recognition runs before
    /// the clock starts, so the test measures the steady state the AC is about.)
    @Test func testOCRTextSearchableWithin5s() async throws {
        let image = try Self.quarterlyReportPNG()
        _ = try await OCRService().recognize(imageData: image)
        let harness = EnvironmentHarness()
        await harness.start()
        let start = ContinuousClock.now

        let id = try #require(await harness.copyImage(image))
        var found: [ItemID] = []
        while ContinuousClock.now - start < .seconds(5) {
            found = await search(harness, "quarterly")
            if found.contains(id) {
                break
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        let elapsed = ContinuousClock.now - start

        #expect(found == [id])
        #expect(elapsed < .seconds(5), "searchable after \(elapsed)")
        #expect(try await harness.environment.history.content(for: id).ocrText?.contains("Quarterly Report") == true)
        await harness.openPopup()
        harness.environment.viewModel.query = "quarterly"
        await harness.waitUntil { harness.environment.viewModel.rows.map(\.id) == [id] }
        #expect(harness.environment.viewModel.rows.map(\.id) == [id])
        await harness.tearDown()
    }

    /// Requirements Q12: an image over 20 megapixels is recorded, but never goes to
    /// OCR; a small image does.
    @Test func testSkipsImagesOver20MP() async throws {
        let spy = SpyRecognizer(text: "small image text")
        let harness = EnvironmentHarness(recognizer: spy)
        await harness.start()

        let large = try #require(await harness.copyImage(Self.blankPNG(width: 5000, height: 4001)))
        await harness.environment.capture.ocrTask(for: large)?.value
        #expect(spy.callCount == 0)
        #expect(try await harness.environment.history.content(for: large).ocrText == nil)
        #expect(harness.environment.capture.ocrTask(for: large) == nil)

        let small = try #require(await harness.copyImage(Self.blankPNG(width: 300, height: 200)))
        await harness.environment.capture.ocrTask(for: small)?.value
        #expect(spy.callCount == 1)
        #expect(try await harness.environment.history.content(for: small).ocrText == "small image text")
        #expect(await search(harness, "small image text") == [small])
        await harness.tearDown()
    }

    /// Requirements Q12: the size captured with the item decides first, so an oversized
    /// image is never read from the store (a history without content would fail here).
    @Test func testOversizedImageIsSkippedWithoutLoadingIt() async throws {
        let spy = SpyRecognizer(text: "text")
        let store = try HistoryStore.inMemory()
        func recognize(_ size: PixelSize?) async -> CaptureCoordinator.OCRResult {
            await CaptureCoordinator.recognize(ItemID(1), pixelSize: size, history: FakeHistory(), recognizer: spy, recorder: store)
        }
        #expect(await recognize(PixelSize(width: 5000, height: 4001)) == .skippedTooLarge)
        #expect(await recognize(PixelSize(width: 5000, height: 4000)) == .failed, "small enough: the image is read")
        #expect(await recognize(nil) == .failed, "no size known: the image is read")
        #expect(spy.callCount == 0)
    }

    /// Architecture §5: deleting an image while its OCR runs cancels the OCR; no
    /// text is stored or indexed. A clear cancels it too.
    @Test func testOCRCancelledWhenItemDeleted() async throws {
        let blocking = BlockingRecognizer()
        let harness = EnvironmentHarness(recognizer: blocking)
        await harness.start()
        let id = try #require(await harness.copyImage(Self.blankPNG(width: 300, height: 200)))
        let task = try #require(harness.environment.capture.ocrTask(for: id))
        await harness.waitUntil { blocking.started }
        #expect(blocking.started)

        try await harness.environment.history.delete([id])
        await harness.waitUntil { blocking.cancelled }

        #expect(blocking.cancelled)
        await task.value
        #expect(harness.environment.capture.ocrTask(for: id) == nil)
        #expect(await search(harness, "too late").isEmpty)

        // Clearing the history cancels a running OCR as well.
        let second = BlockingRecognizer()
        let cleared = EnvironmentHarness(recognizer: second)
        await cleared.start()
        let other = try #require(await cleared.copyImage(Self.blankPNG(width: 300, height: 200)))
        await cleared.waitUntil { second.started }
        _ = try await cleared.environment.history.clear(.unpinned)
        await cleared.waitUntil { second.cancelled }
        #expect(second.cancelled)
        #expect(cleared.environment.capture.ocrTask(for: other) == nil)
        await cleared.tearDown()
        await harness.tearDown()
    }

    /// F-48 through the composed app: with the option on the menu bar shows the
    /// current copy (AC1: 20 characters plus "…") and follows every pasteboard change
    /// that is recorded, merged or touched. A concealed copy is skipped and never
    /// shown (the title stays as it was); an image shows the icon alone; deleting the
    /// shown item removes its text.
    @Test func testRecentCopyFollowsPasteboardNeverPrivateCopies() async throws {
        let harness = EnvironmentHarness(recognizer: SpyRecognizer())
        await harness.start()
        harness.environment.settings.showRecentCopy = true
        let status = try #require(harness.environment.statusItem)

        await harness.copy("Lorem ipsum dolor sit amet, consectetur")
        await harness.waitUntil { status.shownRecentCopy != nil }
        #expect(status.shownRecentCopy == "Lorem ipsum dolor si…")

        let handled = harness.environment.capture.handledEventCount
        _ = harness.pasteboard.copyText("hunter2-secret", extraTypes: ["org.nspasteboard.ConcealedType"])
        await harness.poll()
        await harness.waitUntil { harness.environment.capture.handledEventCount > handled }
        #expect(harness.environment.capture.handledEventCount > handled, "the private copy was seen and skipped")
        #expect(status.shownRecentCopy == "Lorem ipsum dolor si…", "a skipped private copy doesn't update the title")
        #expect(status.statusItem?.button?.title.contains("hunter2") == false)

        await harness.copy("second copy")
        await harness.waitUntil { status.shownRecentCopy == "second copy" }
        #expect(status.shownRecentCopy == "second copy")
        _ = try await harness.copyImage(Self.blankPNG(width: 40, height: 20))
        await harness.waitUntil { status.shownRecentCopy == nil }
        #expect(status.shownRecentCopy == nil, "an image shows no text")

        await harness.copy("second copy")
        await harness.waitUntil { status.shownRecentCopy == "second copy" }
        #expect(status.shownRecentCopy == "second copy", "a merged re-copy shows again")
        let id = try #require(harness.environment.viewModel.rows.first { $0.title == "second copy" }?.id)
        try await harness.environment.history.delete([id])
        await harness.waitUntil { status.shownRecentCopy == nil }
        #expect(status.shownRecentCopy == nil, "a deleted item's text goes away")
        await harness.tearDown()
    }
}

/// Copies that could not be saved because the disk is full (EC-34). The events are
/// injected; the notification centre is a spy.
extension CaptureCoordinatorTests {
    /// One notice per run of failures, shown in the open popup or when it opens next,
    /// spoken by VoiceOver; again only after a later copy was saved.
    @Test func testDiskFullShowsOneNoticeUntilNextSave() async {
        let harness = EnvironmentHarness()
        await harness.start()
        var spoken: [String] = []
        harness.popup.announce = { spoken.append($0) }
        let capture = harness.environment.capture
        let viewModel = harness.environment.viewModel
        await harness.copy("saved before")

        await capture.handle(.diskFull)
        await capture.handle(.diskFull)
        #expect(viewModel.notice == nil, "the popup is closed")
        await harness.openPopup()
        #expect(viewModel.notice == .diskFull)
        await harness.waitUntil { spoken == [PopupNotice.diskFull.message] }
        #expect(spoken == [PopupNotice.diskFull.message])

        // Dismissed by a key; the same run of failures doesn't bring it back.
        #expect(viewModel.handleImmediately(.moveDown))
        #expect(viewModel.notice == nil)
        await capture.handle(.diskFull)
        #expect(viewModel.notice == nil)

        // After a saved copy, the next failure is said again.
        await harness.copy("saved again")
        await capture.handle(.diskFull)
        #expect(viewModel.notice == .diskFull)
        #expect(spoken.count == 2)
        #expect(harness.titles == ["saved again", "saved before"])
        await harness.tearDown()
    }

    /// F-59: with notifications on and permitted, one notification per run, without any
    /// content; with them off, none.
    @Test func testDiskFullNotifiesOnlyWhenNotificationsOn() async {
        let spy = SpyNotificationCenter()
        let harness = EnvironmentHarness(notifications: spy)
        await harness.start()
        let capture = harness.environment.capture
        await capture.handle(.diskFull)
        await harness.environment.notifications.waitUntilIdle()
        #expect(spy.delivered.isEmpty, "notifications are off")

        harness.environment.settings.notificationsEnabled = true
        await harness.copy("secret text")
        await harness.environment.notifications.waitUntilIdle()
        let before = spy.delivered.count
        await capture.handle(.diskFull)
        await capture.handle(.diskFull)
        await harness.environment.notifications.waitUntilIdle()
        #expect(spy.delivered.count == before + 1)
        #expect(spy.delivered.last?.title == "Copy not saved")
        #expect(spy.delivered.last?.body == PopupNotice.diskFull.message)

        spy.status = .denied
        await harness.copy("another")
        await capture.handle(.diskFull)
        await harness.environment.notifications.waitUntilIdle()
        #expect(spy.delivered.count == before + 1, "not permitted")
        await harness.tearDown()
    }
}
