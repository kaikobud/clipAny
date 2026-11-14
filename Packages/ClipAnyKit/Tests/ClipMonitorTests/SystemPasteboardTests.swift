import AppKit
import ClipShared
import Foundation
import Testing
@testable import ClipMonitor

/// Uses a uniquely named private pasteboard, never the general one.
struct SystemPasteboardTests {
    @Test func testRoundTripOnPrivatePasteboard() async {
        let name = "com.clipany.tests.\(UUID().uuidString)"
        defer { NSPasteboard(name: NSPasteboard.Name(name)).releaseGlobally() }
        let service = PasteboardService { SystemPasteboard(NSPasteboard(name: NSPasteboard.Name(name))) }
        let content = ClipContent(
            id: ItemID(42),
            kind: .file,
            representations: [
                Representation(pasteboardItemIndex: 0, type: PasteboardType.fileURL, data: Data("file:///tmp/a.txt".utf8)),
                Representation(pasteboardItemIndex: 0, type: PasteboardType.plainText, data: Data("a.txt".utf8)),
                Representation(pasteboardItemIndex: 1, type: PasteboardType.fileURL, data: Data("file:///tmp/b.txt".utf8)),
            ]
        )
        let before = await service.changeCount()

        let written = await service.write(content, mode: .full)

        #expect(written != before)
        #expect(await service.changeCount() == written)
        #expect(await service.isSelfWrite(changeCount: written))
        let result = await service.snapshot(limits: .unlimited)
        guard case let .snapshot(snapshot) = result else {
            Issue.record("expected a snapshot, got \(result)")
            return
        }
        #expect(snapshot.changeCount == written)
        #expect(snapshot.items.count == 2)
        #expect(snapshot.items[0].first { $0.type == PasteboardType.fileURL }?.data == Data("file:///tmp/a.txt".utf8))
        #expect(snapshot.items[0].first { $0.type == PasteboardType.plainText }?.data == Data("a.txt".utf8))
        #expect(snapshot.items[1].first { $0.type == PasteboardType.fileURL }?.data == Data("file:///tmp/b.txt".utf8))

        let cleared = await service.clearContents()
        #expect(cleared != written)
        #expect(await service.snapshot(limits: .unlimited) == .empty)
    }

    @Test func testAdapterReadsItemsAndIgnoresOutOfRangeIndex() {
        let name = NSPasteboard.Name("com.clipany.tests.\(UUID().uuidString)")
        let pasteboard = NSPasteboard(name: name)
        defer { pasteboard.releaseGlobally() }
        let adapter = SystemPasteboard(pasteboard)

        let count = adapter.write([[TypedData(type: PasteboardType.plainText, data: Data("hello".utf8))]])

        #expect(count == adapter.changeCount)
        #expect(adapter.types?.contains(PasteboardType.plainText) == true)
        #expect(adapter.itemTypeLists.count == 1)
        #expect(adapter.data(itemIndex: 0, type: PasteboardType.plainText) == Data("hello".utf8))
        #expect(adapter.data(itemIndex: 5, type: PasteboardType.plainText) == nil)
        _ = adapter.write([])
        #expect(adapter.itemTypeLists.isEmpty)
    }
}
