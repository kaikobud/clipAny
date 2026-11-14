import ClipShared
import ClipTestSupport
import Foundation
import Testing
@testable import ClipMonitor

struct PasteboardServiceTests {
    private func makeService(_ fake: FakePasteboard) -> PasteboardService {
        PasteboardService { fake }
    }

    private func typed(_ type: String, _ text: String) -> TypedData {
        TypedData(type: type, data: Data(text.utf8))
    }

    @Test func testSnapshotReadsAllTypesOfAllItems() async {
        let fake = FakePasteboard()
        let first = [typed(PasteboardType.plainText, "one"), typed(PasteboardType.rtf, "{\\rtf1 one}")]
        let second = [typed(PasteboardType.fileURL, "file:///tmp/a"), typed(PasteboardType.plainText, "a")]
        fake.copy([first, second + [typed("dyn.ah62d4rv4gu8y", "skipped"), typed("com.apple.pasteboard.promised-file-url", "x")]])
        let service = makeService(fake)

        let result = await service.snapshot(limits: .unlimited)

        guard case let .snapshot(snapshot) = result else {
            Issue.record("expected a snapshot, got \(result)")
            return
        }
        #expect(snapshot.changeCount == 1)
        #expect(snapshot.items == [first, second])
        // The type set lists everything on the pasteboard, read or not.
        #expect(snapshot.types.contains("dyn.ah62d4rv4gu8y"))
        #expect(snapshot.types.isSuperset(of: [PasteboardType.plainText, PasteboardType.rtf, PasteboardType.fileURL]))
        // Only the four readable types were read: dynamic and promised types are not.
        #expect(fake.dataReadCount == 4)
    }

    @Test func testRetriesOnceWhenChangeCountMovesMidRead() async {
        let fake = FakePasteboard()
        fake.copyText("first")
        let final = [[typed(PasteboardType.plainText, "second")]]
        fake.scheduleChangesDuringRead(1, replacingWith: final)
        let service = makeService(fake)

        let result = await service.snapshot(limits: .unlimited)

        guard case let .snapshot(snapshot) = result else {
            Issue.record("expected a snapshot after one retry, got \(result)")
            return
        }
        #expect(snapshot.changeCount == 2)
        #expect(snapshot.items == final)
        #expect(fake.dataReadCount == 2)
    }

    @Test func testGivesUpAfterTwoUnstableReads() async {
        let fake = FakePasteboard()
        fake.copyText("moving")
        fake.scheduleChangesDuringRead(5)
        let service = makeService(fake)

        let result = await service.snapshot(limits: .unlimited)

        #expect(result == .unstable)
        // Exactly two passes, one data read each, then it gave up.
        #expect(fake.dataReadCount == 2)
    }

    @Test func testWriteRecordsSelfChangeCount() async {
        let fake = FakePasteboard()
        let service = makeService(fake)
        let content = ClipContent(
            id: ItemID(7),
            kind: .text,
            representations: [Representation(pasteboardItemIndex: 0, type: PasteboardType.plainText, data: Data("hi".utf8))]
        )

        let count = await service.write(content, mode: .full)

        #expect(count == fake.changeCount)
        #expect(await service.isSelfWrite(changeCount: count))
        #expect(await service.selfWrite(changeCount: count) == SelfWrite(changeCount: count, itemID: ItemID(7)))
        #expect(fake.items == [[typed(PasteboardType.plainText, "hi")]])
        // An external copy is not a self-write.
        let external = fake.copyText("someone else")
        #expect(await !service.isSelfWrite(changeCount: external))

        // The ring keeps the last 8 writes only.
        for _ in 0 ..< PasteboardService.selfWriteCapacity {
            _ = await service.write(content, mode: .full)
        }
        #expect(await !service.isSelfWrite(changeCount: count))
        #expect(await service.isSelfWrite(changeCount: fake.changeCount))
    }

    @Test func testPlainTextWriteKeepsFileURLs() async {
        let fake = FakePasteboard()
        let service = makeService(fake)
        let files = ClipContent(
            id: ItemID(1),
            kind: .file,
            representations: [
                Representation(pasteboardItemIndex: 0, type: PasteboardType.fileURL, data: Data("file:///tmp/a.txt".utf8)),
                Representation(pasteboardItemIndex: 0, type: PasteboardType.plainText, data: Data("a.txt".utf8)),
                Representation(pasteboardItemIndex: 0, type: "com.apple.icns", data: Data([1, 2, 3])),
                Representation(pasteboardItemIndex: 1, type: PasteboardType.fileURL, data: Data("file:///tmp/b.txt".utf8)),
            ]
        )

        _ = await service.write(files, mode: .plainTextKeepingFiles)

        #expect(fake.items == [
            [typed(PasteboardType.fileURL, "file:///tmp/a.txt"), typed(PasteboardType.plainText, "a.txt")],
            [typed(PasteboardType.fileURL, "file:///tmp/b.txt")],
        ])

        // Rich text loses its formatting types; pure RTF gets its derived plain text.
        let rich = ClipContent(
            id: ItemID(2),
            kind: .richText,
            representations: [
                Representation(pasteboardItemIndex: 0, type: PasteboardType.rtf, data: Data("{\\rtf1\\ansi {\\b bold}}".utf8)),
            ]
        )
        _ = await service.write(rich, mode: .plainTextKeepingFiles)
        #expect(fake.items == [[typed(PasteboardType.plainText, "bold")]])

        // Content with nothing textual is written in full rather than emptied.
        let image = ClipContent(
            id: ItemID(3),
            kind: .image,
            representations: [Representation(pasteboardItemIndex: 0, type: PasteboardType.png, data: Data([0x89, 0x50]))]
        )
        _ = await service.write(image, mode: .plainTextKeepingFiles)
        #expect(fake.items == [[TypedData(type: PasteboardType.png, data: Data([0x89, 0x50]))]])
    }

    @Test func testClearContents() async {
        let fake = FakePasteboard()
        fake.copyText("secret")
        let service = makeService(fake)

        let count = await service.clearContents()

        #expect(fake.items.isEmpty)
        #expect(fake.clearCount == 1)
        #expect(count == 2)
        #expect(await service.selfWrite(changeCount: count) == SelfWrite(changeCount: count, itemID: nil))
        #expect(await service.snapshot(limits: .unlimited) == .empty)
    }

    @Test func testSnapshotStopsWhenLargerThanLimit() async {
        let fake = FakePasteboard()
        fake.copy([[
            TypedData(type: PasteboardType.plainText, data: Data(count: 600)),
            TypedData(type: PasteboardType.rtf, data: Data(count: 600)),
        ]])
        let service = makeService(fake)

        #expect(await service.snapshot(limits: SnapshotLimits(maxTotalBytes: 1000)) == .tooLarge(bytes: 1200))
        #expect(await service.snapshot(limits: SnapshotLimits(maxTotalBytes: 1200)) != .tooLarge(bytes: 1200))
    }

    @Test func testChangeCountReadsNoContent() async {
        let fake = FakePasteboard()
        fake.copyText("x")
        let service = makeService(fake)

        #expect(await service.changeCount() == 1)
        #expect(fake.dataReadCount == 0)
        #expect(fake.typeReadCount == 0)
    }
}
