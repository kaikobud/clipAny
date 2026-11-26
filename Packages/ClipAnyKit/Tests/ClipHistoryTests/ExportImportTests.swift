import ClipShared
import ClipTestSupport
import Foundation
import Testing
@testable import ClipHistory

/// JSON export and import (F-62).
struct ExportImportTests {
    /// 10 text items and 2 pins (with keys); one of the texts has two lines.
    private static func populated() async throws -> (HistoryStore, [ItemID]) {
        let store = try HistoryStore.inMemory()
        var ids = try await Fixtures.recordTexts(store, count: 9)
        var multiLine = Fixtures.text("first line\nsecond line", at: 9)
        multiLine.hasMoreLines = true // as a capture sets it (F-50 AC2)
        try await ids.append(store.record(multiLine, policy: Fixtures.policy200).id)
        try await ids.append(contentsOf: Fixtures.recordTexts(store, count: 2, prefix: "pin", start: 20))
        try await store.setPinned(true, for: ids[11], key: PinKey(rawValue: "K"))
        try await store.setPinned(true, for: ids[10], key: PinKey(rawValue: "M"))
        _ = try await store.record(Fixtures.text("item3", at: 30), policy: Fixtures.policy200)
        try await store.setCustomTitle("Third", for: ids[3])
        return (store, ids)
    }

    private static func json(_ data: Data) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    /// What the popup shows, and what it doesn't show but must survive.
    private static func state(_ store: HistoryStore) async throws -> [String] {
        try await store.summaries(sort: .lastCopied).map {
            "\($0.displayTitle)|\($0.title)|pin=\($0.isPinned),\($0.pinKey?.rawValue ?? "-"),\($0.pinOrder ?? -1)"
                + "|\($0.copyCount)|\($0.firstCopiedAt.timeIntervalSince1970)|\($0.lastCopiedAt.timeIntervalSince1970)"
                + "|\($0.collection.rawValue)|\($0.isProtected)|\($0.hasMoreLines)"
        }
    }

    /// A malformed file, and the error it must give.
    private struct Case {
        let label: String
        let data: Data
        let error: HistoryImportError

        init(_ label: String, _ data: Data, _ error: HistoryImportError) {
            self.label = label
            self.data = data
            self.error = error
        }
    }

    private static func blobs(_ temp: TempDataDirectory) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: temp.paths.blobsDirectory.path)) ?? []
    }

    /// F-62 AC1: a UTF-8 JSON file with 12 records: content, types, timestamps, pin flag and key.
    @Test func testExportsTwelveRecordsWithFields() async throws {
        let (store, _) = try await Self.populated()
        let data = try await store.exportData()
        #expect(String(data: data, encoding: .utf8) != nil)
        let file = try Self.json(data)
        #expect(file["format"] as? String == "clipany-export")
        #expect(file["version"] as? Int == 1)
        let items = try #require(file["items"] as? [[String: Any]])
        #expect(items.count == 12)
        let pins = items.filter { $0["pinned"] as? Bool == true }
        #expect(Set(pins.compactMap { $0["pinKey"] as? String }) == ["K", "M"])
        for item in items {
            let types = try #require(item["types"] as? [[String: Any]])
            #expect(types.first?["type"] as? String == PasteboardType.plainText)
            let base64 = try #require(types.first?["base64"] as? String)
            #expect(Data(base64Encoded: base64).flatMap { String(data: $0, encoding: .utf8) }?.isEmpty == false)
            #expect(item["firstCopiedAt"] is Double && item["lastCopiedAt"] is Double)
            #expect(item["expiresAt"] == nil, "expiry isn't exported")
        }
        let third = try #require(items.first { $0["customTitle"] as? String == "Third" })
        #expect(third["copyCount"] as? Int == 2)
    }

    /// F-62 AC2: into an empty history, the 12 items appear identical in order and pin
    /// state (keys, order, titles, counts, timestamps); "more lines" is worked out again.
    @Test func testImportRestoresOrderAndPins() async throws {
        let (source, _) = try await Self.populated()
        let data = try await source.exportData()
        let target = try HistoryStore.inMemory()
        let summary = try await target.importData(data)
        #expect(summary == HistoryImportSummary(imported: 12, skipped: 0))
        let imported = try await Self.state(target)
        let original = try await Self.state(source)
        #expect(imported == original)
        #expect(try await Fixtures.titles(target, sort: .firstCopied) == Fixtures.titles(source, sort: .firstCopied))
        let multiLine = try #require(try await target.summaries(sort: .lastCopied).first { $0.title == "first line" })
        #expect(multiLine.hasMoreLines)
        #expect(try await target.content(for: multiLine.id).plainText == "first line\nsecond line")
        #expect(try await target.searchDocuments().count == 12)
    }

    /// F-62 AC3: a malformed file throws and changes nothing: no item, no pin, no blob.
    @Test func testMalformedFileChangesNothing() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let (source, _) = try await Self.populated()
        let valid = try await Self.json(source.exportData())
        let store = try await HistoryStore.openOnDisk(paths: temp.paths, clock: ManualClock())
        try await Fixtures.recordTexts(store, count: 3, prefix: "kept")
        let before = try await Self.state(store)
        let blobsBefore = Self.blobs(temp)

        func file(_ change: (inout [String: Any], inout [[String: Any]]) -> Void) throws -> Data {
            var root = valid
            var items = root["items"] as? [[String: Any]] ?? []
            change(&root, &items)
            root["items"] = items
            return try JSONSerialization.data(withJSONObject: root)
        }
        let big = Data(repeating: 7, count: 300_000).base64EncodedString()
        let cases: [Case] = try [
            Case("not JSON", Data("{ nope".utf8), .notAnExport),
            Case("another format", file { root, _ in root["format"] = "other" }, .notAnExport),
            Case("a newer version", file { root, _ in root["version"] = 2 }, .unsupportedVersion(2)),
            Case("bad base64 in the last item, after a large one", file { _, items in
                items[0]["types"] = [["item": 0, "type": "public.png", "base64": big]]
                items[11]["types"] = [["item": 0, "type": PasteboardType.plainText, "base64": "%%%"]]
            }, .invalidItem(12, "content of \(PasteboardType.plainText)")),
            Case("a bad pin key", file { _, items in items[4]["pinKey"] = "A" }, .invalidItem(5, "pin key A")),
            Case("a bad hash", file { _, items in items[2]["contentHash"] = "abc" }, .invalidItem(3, "content hash")),
            Case("an unknown kind", file { _, items in items[1]["kind"] = "video" }, .invalidItem(2, "kind video")),
            Case("an item without content", file { _, items in items[0]["types"] = [] }, .invalidItem(1, "no content")),
        ]
        for (label, data, error) in cases.map({ ($0.label, $0.data, $0.error) }) {
            await #expect(throws: error, "\(label)") { try await store.importData(data) }
            #expect(try await Self.state(store) == before, "\(label): nothing changed")
            #expect(Self.blobs(temp) == blobsBefore, "\(label): no blob left")
        }
        #expect(HistoryImportError.notAnExport.errorDescription == "The file isn’t a clipAny export.")
        try await store.close()
    }

    /// Binary representations round-trip byte for byte through base64, a large one
    /// through a blob file, with the image's thumbnail, size and the copy's order of types.
    @Test func testBinaryRepresentationsBase64RoundTrip() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let png = Data((0 ..< 400_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        let tiff = Data([0x4D, 0x4D, 0x00, 0x2A, 0x00, 0xFF, 0x80])
        let clip = NewClip(
            kind: .image,
            title: "Image (2×2)",
            searchText: "",
            contentHash: .image(png),
            representations: [
                Representation(pasteboardItemIndex: 0, type: PasteboardType.png, data: png),
                Representation(pasteboardItemIndex: 0, type: PasteboardType.tiff, data: tiff),
                Representation(pasteboardItemIndex: 1, type: PasteboardType.png, data: Data([0, 1, 2, 255])),
            ],
            thumbnailPNG: Data([9, 8, 7]),
            pixelSize: PixelSize(width: 2, height: 2),
            capturedAt: Fixtures.time(5)
        )
        let source = try HistoryStore.inMemory()
        let id = try await source.record(clip, policy: Fixtures.policy200).id
        let data = try await source.exportData()

        let target = try await HistoryStore.openOnDisk(paths: temp.paths, clock: ManualClock())
        #expect(try await target.importData(data) == HistoryImportSummary(imported: 1, skipped: 0))
        let imported = try #require(try await target.summaries(sort: .lastCopied).first)
        #expect(try await target.content(for: imported.id).representations == source.content(for: id).representations)
        #expect(imported.thumbnailPNG == Data([9, 8, 7]) && imported.pixelSize == PixelSize(width: 2, height: 2))
        #expect(try !FileManager.default.contentsOfDirectory(atPath: temp.paths.blobsDirectory.path).isEmpty, "the large one is a blob")
        try await target.close()
    }

    /// The export file is owner-only (0600), also when it replaces a readable file.
    @Test func testExportFileIsOwnerOnly() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let file = temp.paths.dataDirectory.appendingPathComponent("export.json")
        try Data("old, longer content than the export".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        let (store, _) = try await Self.populated()
        let data = try await store.exportData()
        try HistoryStore.writeExport(data, to: file)
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber
        #expect(mode?.intValue == 0o600)
        #expect(try Data(contentsOf: file) == data)
    }

    /// Content already stored isn't added twice (F-37), nor content repeated in the
    /// file; a pin key another pin holds is dropped, the pin kept, after the existing pins.
    @Test func testImportDedupsAgainstExisting() async throws {
        let (source, _) = try await Self.populated()
        let data = try await source.exportData()
        let target = try HistoryStore.inMemory()
        let existing = try await target.record(Fixtures.text("item0", at: 500), policy: Fixtures.policy200).id
        let other = try await target.record(Fixtures.text("mine", at: 501), policy: Fixtures.policy200).id
        try await target.setPinned(true, for: other, key: PinKey(rawValue: "K"))

        #expect(try await target.importData(data) == HistoryImportSummary(imported: 11, skipped: 1))
        let summaries = try await target.summaries(sort: .lastCopied)
        #expect(summaries.count == 13)
        #expect(summaries.filter { $0.title == "item0" }.map(\.id) == [existing])
        #expect(summaries.prefix(3).map(\.title) == ["mine", "pin1", "pin0"], "imported pins after the existing one, in their order")
        #expect(summaries.prefix(3).map(\.pinKey?.rawValue) == ["K", nil, "M"], "K stays with the existing pin")

        #expect(try await target.importData(data) == HistoryImportSummary(imported: 0, skipped: 12), "a second import adds nothing")
    }
}
