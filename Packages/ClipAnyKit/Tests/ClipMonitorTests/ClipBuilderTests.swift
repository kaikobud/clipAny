import AppKit
import ClipShared
import Foundation
import Testing
@testable import ClipMonitor

/// The two types `NSColor` writes (the colour panel, colour wells), spelled out so the
/// tests don't depend on the constants they check.
private let colorType = "com.apple.cocoa.pasteboard.color"
private let legacyColorType = "NSColor pasteboard type"

/// An `NSColor` archived as it is on the pasteboard (a keyed archive).
private func colorData(_ color: NSColor) throws -> Data {
    try NSKeyedArchiver.archivedData(withRootObject: color, requiringSecureCoding: true)
}

struct ClipBuilderTests {
    private let builder = ClipBuilder()
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let safari = AppIdentity(bundleID: "com.apple.Safari", name: "Safari")

    private func fixture(_ name: String, _ ext: String) throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    private func typed(_ type: String, _ text: String) -> TypedData {
        TypedData(type: type, data: Data(text.utf8))
    }

    private func build(_ items: [[TypedData]], source: AppIdentity? = nil) throws -> NewClip {
        try #require(try builder.build(PasteboardSnapshot(changeCount: 1, items: items), source: source, now: now))
    }

    @Test func testPlainTextItem() throws {
        let clip = try build([[typed(PasteboardType.plainText, "hello world")]], source: safari)

        #expect(clip.kind == .text)
        #expect(clip.title == "hello world")
        #expect(clip.searchText == "hello world")
        #expect(clip.contentHash == ContentHash.text("hello world"))
        #expect(clip.representations == [Representation(
            pasteboardItemIndex: 0,
            type: PasteboardType.plainText,
            data: Data("hello world".utf8)
        )])
        #expect(clip.source == safari)
        #expect(clip.capturedAt == now)
        #expect(clip.byteSize == 11)
        #expect(clip.colorHex == nil)
        #expect(clip.thumbnailPNG == nil)
    }

    /// F-50 AC2: only text with line breaks has more lines; a file list has not.
    @Test func testMultiLineTextIsMarked() throws {
        #expect(try build([[typed(PasteboardType.plainText, "one\ntwo")]], source: safari).hasMoreLines)
        #expect(try !build([[typed(PasteboardType.plainText, "one")]], source: safari).hasMoreLines)
        #expect(try build([[typed(PasteboardType.html, "<p>one</p><p>two</p>")]], source: safari).hasMoreLines)
        let files = ["file:///tmp/a.txt", "file:///tmp/b.txt"].map { [typed(PasteboardType.fileURL, $0)] }
        #expect(try !build(files, source: safari).hasMoreLines)
    }

    @Test func testRTFKeepsRTFAndPlain() throws {
        let rtf = try fixture("bold", "rtf")
        let clip = try build([[TypedData(type: PasteboardType.rtf, data: rtf), typed(PasteboardType.plainText, "Make this bold please")]])

        #expect(clip.kind == .richText)
        #expect(clip.title == "Make this bold please")
        // The RTF bytes are kept unchanged, so pasting restores the bold (F-03 AC1).
        #expect(clip.representations.map(\.type) == [PasteboardType.rtf, PasteboardType.plainText])
        #expect(clip.representations[0].data == rtf)
        #expect(clip.contentHash == ContentHash.text("Make this bold please"))
    }

    @Test func testHTMLTitleFromPlainText() throws {
        let html = try fixture("page", "html")
        let plain = "Visit Example & Co today\nSecond paragraph"
        let clip = try build([[TypedData(type: PasteboardType.html, data: html), typed(PasteboardType.plainText, plain)]])

        #expect(clip.kind == .richText)
        #expect(clip.title == "Visit Example & Co today")
        #expect(clip.representations.first { $0.type == PasteboardType.html }?.data == html)

        // HTML alone: the title comes from the tag-stripped text, nothing fetched (EC-04).
        let htmlOnly = try build([[TypedData(type: PasteboardType.html, data: html)]])
        #expect(htmlOnly.kind == .richText)
        #expect(htmlOnly.title == "Visit Example & Co today")
        #expect(htmlOnly.searchText == plain)
    }

    @Test func testPureRTFDerivesPlainTitle() throws {
        let rtf = try fixture("bold", "rtf")
        let clip = try build([[TypedData(type: PasteboardType.rtf, data: rtf)]])

        #expect(clip.kind == .richText)
        #expect(clip.title == "Make this bold please")
        #expect(clip.searchText == "Make this bold please")
        // Same plain text as the RTF + plain copy, so the two merge (EC-12).
        #expect(clip.contentHash == ContentHash.text("Make this bold please"))
    }

    @Test func testImageItemHasThumbnailAndPixelSize() throws {
        let png = try fixture("shot", "png")
        let clip = try build([[TypedData(type: PasteboardType.png, data: png)]])

        #expect(clip.kind == .image)
        #expect(clip.pixelSize == PixelSize(width: 1200, height: 800))
        #expect(clip.contentHash == ContentHash.image(png))
        let thumbnail = try #require(clip.thumbnailPNG)
        #expect(thumbnail.starts(with: [0x89, 0x50, 0x4E, 0x47]))
        let thumbnailSize = try #require(Thumbnailer.pixelSize(of: thumbnail))
        #expect(max(thumbnailSize.width, thumbnailSize.height) == Thumbnailer.maxPixelSize)
        #expect(abs(thumbnailSize.height - 267) <= 1)
        #expect(clip.title.isEmpty)
    }

    @Test func testHEICImageKeepsOriginalBytes() throws {
        let heic = try fixture("photo", "heic")
        let clip = try build([[TypedData(type: PasteboardType.heic, data: heic)]])

        #expect(clip.kind == .image)
        #expect(clip.representations == [Representation(pasteboardItemIndex: 0, type: PasteboardType.heic, data: heic)])
        #expect(clip.pixelSize == PixelSize(width: 640, height: 480))
        #expect(clip.byteSize == Int64(heic.count))
        let thumbnail = try #require(clip.thumbnailPNG)
        #expect(Thumbnailer.pixelSize(of: thumbnail) == PixelSize(width: 400, height: 300))

        // PNG wins over HEIC for the hash when both are present (architecture §4.3).
        let png = try fixture("shot", "png")
        let both = try build([[TypedData(type: PasteboardType.heic, data: heic), TypedData(type: PasteboardType.png, data: png)]])
        #expect(both.contentHash == ContentHash.image(png))
    }

    /// One pasteboard item with an image in the given formats (bytes = "type:name").
    private func image(_ name: String, _ types: [String] = [PasteboardType.png]) -> [TypedData] {
        types.map { TypedData(type: $0, data: Data("\($0):\(name)".utf8)) }
    }

    /// EC-33: two multi-image copies that start with the same image are different items.
    @Test func testMultiImageHashCoversEveryImage() throws {
        let first = try build([image("a"), image("b")])
        let second = try build([image("a"), image("c")])
        let alone = try build([image("a")])
        #expect(Set([first.contentHash, second.contentHash, alone.contentHash]).count == 3)
        #expect(try build([image("a"), image("b")]).contentHash == first.contentHash)
        #expect(alone.contentHash == ContentHash.image(Data("\(PasteboardType.png):a".utf8)), "one image keeps its key")
        // Text between the images doesn't change which images there are.
        #expect(try build([image("a"), [], image("b")]).contentHash == first.contentHash)
    }

    /// EC-33: the same images in another order are another copy.
    @Test func testMultiImageHashDependsOnOrder() throws {
        let hashes = try [["a", "b", "c"], ["a", "c", "b"], ["b", "a", "c"]].map { names in
            try build(names.map { image($0) }).contentHash
        }
        #expect(Set(hashes).count == 3)
    }

    /// Several formats of one image on one pasteboard item are one image: the preferred
    /// format counts (PNG > TIFF > JPEG > HEIC), with one image and with several.
    @Test func testSeveralFormatsOfOneImageHashAsOne() throws {
        let both = [PasteboardType.tiff, PasteboardType.png]
        #expect(try build([image("a", both)]).contentHash == build([image("a")]).contentHash)
        #expect(try build([image("a", both), image("b", both)]).contentHash == build([image("a"), image("b")]).contentHash)
    }

    @Test func testThreeFilesOneItemTitlePlusTwo() throws {
        let paths = ["/Users/me/Documents/Quarterly report.pdf", "/Users/me/Documents/b.txt", "/Users/me/Pictures/c.png"]
        let urls = paths.map { URL(fileURLWithPath: $0) }
        let items = urls.map { [
            TypedData(type: PasteboardType.fileURL, data: $0.dataRepresentation),
            typed(PasteboardType.plainText, $0.lastPathComponent),
        ] }

        let clip = try build(items)

        #expect(clip.kind == .file)
        #expect(clip.title == "Quarterly report.pdf +2")
        #expect(clip.fileCount == 3)
        #expect(clip.contentHash == ContentHash.files(urls))
        #expect(clip.searchText == paths.joined(separator: "\n"))
        #expect(Set(clip.representations.map(\.pasteboardItemIndex)) == [0, 1, 2])

        let single = try build([items[1]])
        #expect(single.title == "b.txt")
        #expect(single.fileCount == 1)
    }

    @Test func testSafariURLAndTextProduceOneHash() throws {
        let link = "https://example.com/page?q=1"
        let safariCopy = try build([[typed(PasteboardType.url, link), typed(PasteboardType.plainText, link)]])
        let plainCopy = try build([[typed(PasteboardType.plainText, link)]])
        let urlOnly = try build([[typed(PasteboardType.url, link)]])

        #expect(safariCopy.contentHash == plainCopy.contentHash)
        #expect(urlOnly.contentHash == plainCopy.contentHash)
        #expect(safariCopy.kind == .text)
        #expect(safariCopy.title == link)
        // The richer set is the one with more representations (EC-12).
        #expect(safariCopy.representations.count == 2)
    }

    @Test func testSearchTextCappedAt100kChars() throws {
        let text = "first line\n" + String(repeating: "é", count: 150_000)
        let clip = try build([[typed(PasteboardType.plainText, text)]])

        #expect(clip.searchText.count == NewClip.searchTextLimit)
        #expect(text.hasPrefix(clip.searchText))
        #expect(clip.title == "first line")
        // The hash covers the whole text, not just the indexed prefix.
        #expect(clip.contentHash == ContentHash.text(text))
        #expect(clip.contentHash != ContentHash.text(clip.searchText))
    }

    @Test func testHundredObjectReplacementCharsDoNotHang() throws {
        let replacements = String(repeating: "\u{FFFC}", count: 100)
        let clock = ContinuousClock()
        let start = clock.now

        let clip = try build([[typed(PasteboardType.plainText, replacements + "caption")]])
        let only = try build([[typed(PasteboardType.plainText, replacements)]])

        #expect(clock.now - start < .seconds(2))
        #expect(clip.title == "caption")
        #expect(only.title.isEmpty)
        #expect(!only.title.contains("\u{FFFC}"))
    }

    @Test func testHexTextSetsColorHex() throws {
        let cases: [(String, String?)] = [
            ("#FF8800", "#FF8800"),
            ("#ff8800", "#FF8800"),
            ("ff8800cc", "#FF8800CC"),
            ("  #00aaFF\n", "#00AAFF"),
            ("#FF880", nil),
            ("#FF88001", nil),
            ("color #FF8800", nil),
            ("#GG8800", nil),
            (String(repeating: "a", count: 100), nil),
        ]
        for (text, expected) in cases {
            let clip = try build([[typed(PasteboardType.plainText, text)]])
            #expect(clip.colorHex == expected, "\(text)")
            #expect(clip.kind == .text)
        }
    }

    /// F-06 AC3: a colour from the colour panel (both types `NSColor` writes) is a colour
    /// item titled with its hex. Every representation is kept, so pasting gives back a
    /// colour. A colour outranks rich text and text; files and images outrank a colour.
    @Test func testNSColorPasteboardCreatesColorItemWithHexTitle() throws {
        let data = try colorData(NSColor(srgbRed: 1, green: 136.0 / 255, blue: 0, alpha: 1))
        let clip = try build([[TypedData(type: colorType, data: data), TypedData(type: legacyColorType, data: data)]])
        #expect(clip.kind == .color)
        #expect(clip.title == "#FF8800")
        #expect(clip.colorHex == "#FF8800")
        #expect(clip.searchText == "#FF8800")
        #expect(clip.contentHash == ContentHash.color("#FF8800"))
        #expect(clip.contentHash != ContentHash.text("#FF8800"), "not merged with the text #FF8800")
        #expect(clip.representations.map(\.type) == [colorType, legacyColorType])
        #expect(clip.representations.map(\.data) == [data, data])

        let rich = typed(PasteboardType.rtf, #"{\rtf1 Orange}"#)
        let withText = try build([[TypedData(type: colorType, data: data), rich, typed(PasteboardType.plainText, "Orange")]])
        #expect(withText.kind == .color)
        #expect(withText.title == "#FF8800")
        #expect(withText.representations.count == 3)

        #expect(KindClassifier.kind(ofTypes: [colorType, PasteboardType.plainText, PasteboardType.rtf]) == .color)
        #expect(KindClassifier.kind(ofTypes: [legacyColorType]) == .color)
        #expect(KindClassifier.kind(ofTypes: [colorType, PasteboardType.png]) == .image)
        #expect(KindClassifier.kind(ofTypes: [colorType, PasteboardType.fileURL]) == .file)
    }

    /// The hex is sRGB, each component rounded to the nearest 8-bit value; `#RRGGBBAA`
    /// only when alpha < 1. Colours in other spaces are converted first.
    @Test func testColorConvertsToSRGBHexWithAlpha() throws {
        let cases: [(NSColor, String)] = [
            (NSColor(srgbRed: 0.2, green: 0.4, blue: 0.6, alpha: 1), "#336699"),
            (NSColor(srgbRed: 0.2, green: 0.4, blue: 0.6, alpha: 0.25), "#33669940"),
            (NSColor(srgbRed: 0.999, green: 0.001, blue: 0.5, alpha: 1), "#FF0080"),
            (NSColor(displayP3Red: 1, green: 0, blue: 0, alpha: 0.5), "#FF000080"),
            (NSColor(colorSpace: .extendedSRGB, components: [0, 0, 1, 1], count: 4), "#0000FF"),
        ]
        for (color, expected) in cases {
            let data = try colorData(color)
            let clip = try build([[TypedData(type: colorType, data: data)]])
            #expect(clip.title == expected, "\(color)")
            #expect(clip.colorHex == expected, "\(color)")
        }
        let blue = try colorData(.systemBlue)
        let catalog = try build([[TypedData(type: colorType, data: blue)]])
        #expect(catalog.kind == .color)
        #expect(catalog.colorHex.flatMap(HexColor.init) != nil, "a catalogue colour converts too")
    }

    /// Colour data that doesn't decode to an `NSColor` is ignored: the copy is classified
    /// by its other types, with every representation kept; with none, nothing is recorded.
    @Test func testUndecodableColorFallsBackToOtherTypes() throws {
        let garbage = TypedData(type: colorType, data: Data("not a colour".utf8))
        let string = try NSKeyedArchiver.archivedData(withRootObject: "orange" as NSString, requiringSecureCoding: true)
        let notAColor = TypedData(type: colorType, data: string)
        for bad in [garbage, notAColor] {
            let text = try build([[bad, typed(PasteboardType.plainText, "hello")]])
            #expect(text.kind == .text)
            #expect(text.title == "hello")
            #expect(text.colorHex == nil)
            #expect(text.contentHash == ContentHash.text("hello"))
            #expect(text.representations.map(\.type) == [colorType, PasteboardType.plainText])

            let alone = PasteboardSnapshot(changeCount: 1, items: [[bad]])
            #expect(try builder.build(alone, source: nil, now: now) == nil)
        }
    }

    @Test func testUnsupportedContentGivesNilAndMetadataIsDropped() throws {
        let custom = PasteboardSnapshot(changeCount: 1, items: [[typed("com.example.custom", "x")]])
        #expect(try builder.build(custom, source: nil, now: now) == nil)
        #expect(try builder.build(PasteboardSnapshot(changeCount: 1, items: []), source: nil, now: now) == nil)

        let withSource = try build([[typed(PasteboardType.plainText, "x"), typed(SourceAppResolver.sourceType, "com.apple.TextEdit")]])
        #expect(withSource.representations.map(\.type) == [PasteboardType.plainText])
    }
}
