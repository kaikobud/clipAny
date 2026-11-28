import AppKit
import ClipMonitor
import ClipShared
import ClipTestSupport
import CoreGraphics
import Foundation
import os
import Testing
@testable import ClipPaster

/// A `Paster` over the real `PasteboardService` on a `FakePasteboard`, with fakes
/// for trust, key posting and the layout lookup. Nothing reaches the system.
@MainActor
private final class PasterHarness {
    let fake = FakePasteboard()
    let accessibility: SpyAccessibilityPermission
    let poster = FakeKeyEventPoster()
    let keyCodes = FakeKeyCodeResolver(keyCode: 9)
    let clock = ManualClock()
    let paster: Paster

    /// - Parameter missing: the names of the files that are gone; the others "are there",
    ///   whatever the Mac running the tests has at their paths.
    init(trusted: Bool, missing: Set<String> = [], files: FileAvailability? = nil) {
        let fake = fake
        accessibility = SpyAccessibilityPermission(trusted: trusted)
        paster = Paster(
            pasteboard: PasteboardService { fake },
            accessibility: accessibility,
            poster: poster,
            keyCodes: keyCodes,
            clock: clock,
            files: files ?? FileAvailability { missing.contains($0.lastPathComponent) }
        )
    }

    /// Runs `action`. A paste that will post sleeps for the 40 ms delay first: wait
    /// until it sleeps, then advance the clock past it.
    func perform(_ action: PasteAction, _ content: ClipContent, sleeps: Bool) async -> PasteOutcome {
        let paster = paster
        let task = Task { await paster.perform(action, content: content) }
        if sleeps {
            await waitUntilSleeping()
            clock.advance(by: .milliseconds(40))
        }
        return await task.value
    }

    /// Waits until the paster sleeps on the clock. Its delay task runs on the main
    /// actor and registers its sleeper without suspending, so a sleeper counted here
    /// is ready to be woken by `advance(by:)`. The suite's time limit stops a hang.
    func waitUntilSleeping() async {
        while clock.sleeperCount == 0 {
            await Task.yield()
        }
    }

    /// The items of the single pasteboard write.
    func writtenItems() throws -> [[TypedData]] {
        #expect(fake.writes.count == 1)
        return try #require(fake.writes.last)
    }
}

private let plainType = PasteboardType.plainText
private let rtfType = PasteboardType.rtf
private let fileURLType = PasteboardType.fileURL

private func textContent(_ text: String) -> ClipContent {
    ClipContent(id: ItemID(1), kind: .text, representations: [
        Representation(pasteboardItemIndex: 0, type: plainType, data: Data(text.utf8)),
    ])
}

private func richContent() -> ClipContent {
    ClipContent(id: ItemID(2), kind: .richText, representations: [
        Representation(pasteboardItemIndex: 0, type: rtfType, data: Data(#"{\rtf1 {\b bold}}"#.utf8)),
        Representation(pasteboardItemIndex: 0, type: plainType, data: Data("bold".utf8)),
    ])
}

private let colorType = "com.apple.cocoa.pasteboard.color"
private let legacyColorType = "NSColor pasteboard type"

/// The orange #FF8800 as `NSColor` puts it on the pasteboard: a keyed archive under both
/// of its types, plus `extra` on the same pasteboard item.
private func colorContent(extra: [Representation] = []) throws -> (ClipContent, Data) {
    let data = try NSKeyedArchiver.archivedData(
        withRootObject: NSColor(srgbRed: 1, green: 136.0 / 255, blue: 0, alpha: 1),
        requiringSecureCoding: true
    )
    let colors = [colorType, legacyColorType].map { Representation(pasteboardItemIndex: 0, type: $0, data: data) }
    return (ClipContent(id: ItemID(4), kind: .color, representations: colors + extra), data)
}

private func fileContent() -> ClipContent {
    let urls = ["/tmp/a.txt", "/tmp/b.txt"].map { URL(fileURLWithPath: $0) }
    return ClipContent(id: ItemID(3), kind: .file, representations: urls.enumerated().flatMap { index, url in
        [
            Representation(pasteboardItemIndex: index, type: fileURLType, data: url.dataRepresentation),
            Representation(pasteboardItemIndex: index, type: "com.apple.finder.node", data: Data([UInt8(index)])),
        ]
    })
}

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct PasterTests {
    /// EC-03: copying or pasting a file item leaves out the files that were moved or
    /// deleted, with every representation of their pasteboard items, and Finder's legacy
    /// list, which names them too.
    @Test func testMissingFilesSkipped() async throws {
        let harness = PasterHarness(trusted: true, missing: ["a.txt"])
        let files = fileContent()
        let legacy = Representation(pasteboardItemIndex: 1, type: PasteboardType.legacyFilenames, data: Data("list".utf8))
        let content = ClipContent(id: files.id, kind: .file, representations: files.representations + [legacy])
        var closed = 0

        #expect(await harness.paster.perform(.copy, content: content) { closed += 1 } == .copied)

        let items = try harness.writtenItems()
        #expect(items.map { $0.map(\.type) } == [[fileURLType, "com.apple.finder.node"]])
        #expect(items.first?.first?.data == URL(fileURLWithPath: "/tmp/b.txt").dataRepresentation)
        #expect(closed == 1)
        #expect(await harness.perform(.paste, content, sleeps: true) == .pasted)
        #expect(await harness.perform(.pastePlain, content, sleeps: true) == .pasted)
        #expect(harness.fake.writes.allSatisfy { write in
            !write.flatMap(\.self).contains { $0.data == URL(fileURLWithPath: "/tmp/a.txt").dataRepresentation }
        })
    }

    /// EC-03: with every file gone nothing is written or posted, the popup isn't closed,
    /// and the outcome tells the caller to say so.
    @Test func testAllMissingShowsNotice() async {
        let harness = PasterHarness(trusted: true, missing: ["a.txt", "b.txt"])
        var closed = 0

        for action in [PasteAction.copy, .paste, .pastePlain] {
            #expect(await harness.paster.perform(action, content: fileContent()) { closed += 1 } == .filesMissing)
        }

        #expect(harness.fake.writes.isEmpty)
        #expect(harness.poster.strokes.isEmpty)
        #expect(closed == 0)
    }

    /// Only a file item is checked: an image copied with a link to a temporary file is
    /// still an image when that file is gone.
    @Test func testOtherKindsIgnoreMissingFiles() async throws {
        let harness = PasterHarness(trusted: true, missing: ["a.txt", "b.txt"])
        let content = ClipContent(id: ItemID(9), kind: .image, representations: fileContent().representations)

        #expect(await harness.perform(.copy, content, sleeps: false) == .copied)

        #expect(try harness.writtenItems().count == 2)
    }

    /// A newer action wins over one whose files are still being checked: only the newer
    /// one is written.
    @Test func testNewerActionSupersedesFileCheck() async {
        let gate = DispatchSemaphore(value: 0)
        let started = OSAllocatedUnfairLock(initialState: false)
        let harness = PasterHarness(trusted: true, files: FileAvailability(timeout: .seconds(30)) { _ in
            started.withLock { $0 = true }
            gate.wait()
            return false
        })
        let paster = harness.paster
        let older = Task { await paster.perform(.copy, content: fileContent()) }
        while !started.withLock({ $0 }) {
            await Task.yield()
        }

        #expect(await paster.perform(.copy, content: textContent("newer")) == .copied)
        gate.signal()
        gate.signal()

        #expect(await older.value == .abandoned)
        #expect(harness.fake.writes == [[[TypedData(type: plainType, data: Data("newer".utf8))]]])
    }

    /// F-21: ↩ copies. The pasteboard gets every representation; no key event, no trust check.
    @Test func testCopyWritesPasteboardOnly() async throws {
        let harness = PasterHarness(trusted: true)

        let outcome = await harness.perform(.copy, richContent(), sleeps: false)

        #expect(outcome == .copied)
        #expect(try harness.writtenItems().first?.map(\.type) == [rtfType, plainType])
        #expect(harness.poster.strokes.isEmpty)
        #expect(harness.keyCodes.callCount == 0)
        #expect(harness.accessibility.trustReadCount == 0)
        #expect(harness.accessibility.promptRequests.isEmpty)
    }

    /// F-22 AC1: trusted ⌥↩ writes, waits the post delay, then posts ⌘V once.
    @Test func testPasteWhenTrustedPostsCommandV() async throws {
        let harness = PasterHarness(trusted: true)
        harness.keyCodes.keyCode = 47
        let paster = harness.paster
        let task = Task { await paster.perform(.paste, content: textContent("beta")) }

        await harness.waitUntilSleeping()
        // Written before the delay; nothing posted yet.
        #expect(harness.fake.writes.count == 1)
        #expect(harness.poster.strokes.isEmpty)
        harness.clock.advance(by: .milliseconds(40))

        #expect(await task.value == .pasted)
        #expect(harness.poster.strokes == [KeyStroke(keyCode: 47, command: true)])
        #expect(try harness.writtenItems() == [[TypedData(type: plainType, data: Data("beta".utf8))]])
        #expect(harness.accessibility.promptRequests.isEmpty)
    }

    /// F-22 AC2 / EC-29: untrusted, the item is still copied and the caller is told
    /// to explain; the system prompt is never requested.
    @Test func testPasteWhenUntrustedCopiesAndReturnsNeedsAccessibility() async {
        let harness = PasterHarness(trusted: false)

        for action in [PasteAction.paste, .pastePlain] {
            #expect(await harness.perform(action, textContent("beta"), sleeps: false) == .copiedNeedsAccessibility)
        }

        #expect(harness.fake.writes.count == 2)
        #expect(harness.fake.writes.allSatisfy { $0 == [[TypedData(type: plainType, data: Data("beta".utf8))]] })
        #expect(harness.accessibility.promptRequests.isEmpty)
    }

    /// ADR-0014 §3: untrusted, no key event is created: the poster and the layout
    /// lookup are never reached, and the paster never sleeps toward a post.
    @Test func testUntrustedCreatesNoEvent() async {
        let harness = PasterHarness(trusted: false)

        let outcome = await harness.paster.perform(.paste, content: textContent("beta"))

        #expect(outcome == .copiedNeedsAccessibility)
        #expect(harness.poster.strokes.isEmpty)
        #expect(harness.keyCodes.callCount == 0)
        #expect(harness.clock.sleeperCount == 0)
    }

    /// Trust revoked during the post delay: still no event (EC-29).
    @Test func testTrustRevokedDuringDelayPostsNothing() async {
        let harness = PasterHarness(trusted: true)
        let paster = harness.paster
        let task = Task { await paster.perform(.paste, content: textContent("beta")) }
        await harness.waitUntilSleeping()

        harness.accessibility.trusted = false
        harness.clock.advance(by: .milliseconds(40))

        #expect(await task.value == .copiedNeedsAccessibility)
        #expect(harness.poster.strokes.isEmpty)
        #expect(harness.keyCodes.callCount == 0)
    }

    /// F-23 AC1: ⌥⇧↩ writes plain text only (no RTF), then pastes.
    @Test func testPastePlainWritesOnlyPlainText() async throws {
        let harness = PasterHarness(trusted: true)

        let outcome = await harness.perform(.pastePlain, richContent(), sleeps: true)

        #expect(outcome == .pasted)
        #expect(try harness.writtenItems() == [[TypedData(type: plainType, data: Data("bold".utf8))]])
        #expect(harness.poster.strokes == [KeyStroke(keyCode: 9, command: true)])
    }

    /// F-23 AC2 / F-05 AC2: plain paste of files keeps every file URL, one item each.
    @Test func testPastePlainKeepsFileURLs() async throws {
        let harness = PasterHarness(trusted: true)
        let content = fileContent()

        let outcome = await harness.perform(.pastePlain, content, sleeps: true)

        #expect(outcome == .pasted)
        let items = try harness.writtenItems()
        #expect(items.map { $0.map(\.type) } == [[fileURLType], [fileURLType]])
        #expect(items.flatMap(\.self).compactMap { URL(dataRepresentation: $0.data, relativeTo: nil) } == content.fileURLs)
    }

    /// F-03 AC1: a normal paste keeps the rich representation.
    @Test func testPasteKeepsRichText() async throws {
        let harness = PasterHarness(trusted: true)

        #expect(await harness.perform(.paste, richContent(), sleeps: true) == .pasted)
        #expect(try harness.writtenItems().first?.map(\.type) == [rtfType, plainType])
    }

    /// F-06 AC3: copying or pasting a colour item writes its colour types with their
    /// original bytes, so the target app receives a colour.
    @Test func testColorItemWritesOriginalColorType() async throws {
        let (content, data) = try colorContent()
        let expected = [[TypedData(type: colorType, data: data), TypedData(type: legacyColorType, data: data)]]
        for action in [PasteAction.copy, .paste] {
            let harness = PasterHarness(trusted: true)
            _ = await harness.perform(action, content, sleeps: action == .paste)
            #expect(try harness.writtenItems() == expected, "\(action)")
        }
    }

    /// Paste without formatting of a colour item writes its hex as plain text, also when
    /// the copy carried text of its own (the row shows the hex).
    @Test func testPastePlainColorWritesHexText() async throws {
        let text = Representation(pasteboardItemIndex: 0, type: plainType, data: Data("Orange".utf8))
        for extra in [[], [text]] {
            let (content, _) = try colorContent(extra: extra)
            let harness = PasterHarness(trusted: true)

            let outcome = await harness.perform(.pastePlain, content, sleeps: true)

            #expect(outcome == .pasted)
            #expect(try harness.writtenItems() == [[TypedData(type: plainType, data: Data("#FF8800".utf8))]])
        }
    }

    /// The posted stroke is ⌘ only, and the CGEvents carry exactly `.maskCommand`, so a
    /// held ⌥ or ⇧ never reaches the target app. The events are created, not posted.
    @Test func testFlagsAreExactlyCommand() async throws {
        let harness = PasterHarness(trusted: true)
        #expect(await harness.perform(.pastePlain, textContent("x"), sleeps: true) == .pasted)
        let stroke = try #require(harness.poster.strokes.first)
        #expect(stroke.command)

        let events = try CGEventKeyPoster.makeEvents(for: stroke)
        #expect(events.count == 2)
        #expect(events.map(\.flags) == [.maskCommand, .maskCommand])
        #expect(events.map { $0.getIntegerValueField(.keyboardEventKeycode) } == [9, 9])
        #expect(events.map(\.type) == [.keyDown, .keyUp])
        #expect(CGEventKeyPoster.flags(for: KeyStroke(keyCode: 9, command: false)) == [])
    }

    /// The 40 ms post delay can be abandoned (reopening the popup): nothing is
    /// posted and the outcome is a copy.
    @Test func testPostDelayCancellable() async {
        let harness = PasterHarness(trusted: true)
        let paster = harness.paster
        let task = Task { await paster.perform(.paste, content: textContent("beta")) }
        await harness.waitUntilSleeping()

        paster.cancelPendingPaste()

        #expect(await task.value == .copied)
        harness.clock.advance(by: .milliseconds(40))
        #expect(harness.poster.strokes.isEmpty)
        #expect(harness.fake.writes.count == 1)
    }

    /// Cancelling the caller's task abandons the paste too.
    @Test func testCallerCancellationAbandonsPaste() async {
        let harness = PasterHarness(trusted: true)
        let paster = harness.paster
        let task = Task { await paster.perform(.paste, content: textContent("beta")) }
        await harness.waitUntilSleeping()

        task.cancel()

        #expect(await task.value == .copied)
        #expect(harness.poster.strokes.isEmpty)
    }

    /// A newer action replaces a paste that is still waiting.
    @Test func testNewActionSupersedesPendingPaste() async {
        let harness = PasterHarness(trusted: true)
        let paster = harness.paster
        let first = Task { await paster.perform(.paste, content: textContent("old")) }
        await harness.waitUntilSleeping()

        let second = Task { await paster.perform(.paste, content: textContent("new")) }
        // The newer paste abandons the first one, then sleeps itself.
        #expect(await first.value == .copied)
        await harness.waitUntilSleeping()
        harness.clock.advance(by: .milliseconds(40))

        #expect(await second.value == .pasted)
        #expect(harness.poster.strokes.count == 1)
        #expect(harness.fake.writes.last == [[TypedData(type: plainType, data: Data("new".utf8))]])
    }

    /// A failed post leaves the item copied.
    @Test func testPostFailureReportsCopied() async {
        let harness = PasterHarness(trusted: true)
        harness.poster.fail(with: PasteError.eventCreationFailed)

        #expect(await harness.perform(.paste, textContent("beta"), sleeps: true) == .copied)
        #expect(harness.fake.writes.count == 1)
    }
}
