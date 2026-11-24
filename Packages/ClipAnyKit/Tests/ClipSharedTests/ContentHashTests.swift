import ClipShared
import Foundation
import Testing

struct ContentHashTests {
    @Test func testTextHashIsNFCNormalisedAndNotTrimmed() {
        let composed = "caf\u{E9}"
        let decomposed = "cafe\u{301}"
        #expect(ContentHash.text(composed) == ContentHash.text(decomposed))
        #expect(ContentHash.text("x") != ContentHash.text("x\n"))
        #expect(ContentHash.text("x").bytes.count == 32)
    }

    @Test func testKindPrefixesSeparateEqualCanonicalForms() {
        #expect(ContentHash.text("#FF8800") != ContentHash.color("#FF8800"))
        #expect(ContentHash.color("#ff8800") == ContentHash.color("#FF8800"))
        let url = URL(fileURLWithPath: "/tmp/a")
        #expect(ContentHash.files([url]) != ContentHash.text("/tmp/a"))
        #expect(ContentHash.files([url, URL(fileURLWithPath: "/tmp/b")]) != ContentHash.files([URL(fileURLWithPath: "/tmp/b"), url]))
        #expect(ContentHash.image(Data([1, 2, 3])) == ContentHash.image(Data([1, 2, 3])))
        #expect(ContentHash.image(Data([1, 2, 3])) != ContentHash.image(Data([1, 2, 4])))
    }

    @Test func testNewClipByteSizeDefaultsToRepresentationBytes() {
        let clip = NewClip(
            kind: .text, title: "a", searchText: "a", contentHash: .text("a"),
            representations: [
                Representation(pasteboardItemIndex: 0, type: PasteboardType.plainText, data: Data("abc".utf8)),
                Representation(pasteboardItemIndex: 0, type: PasteboardType.html, data: Data("<b>abc</b>".utf8)),
            ],
            capturedAt: Date(timeIntervalSince1970: 0)
        )
        #expect(clip.byteSize == 13)
        #expect(RecordOutcome.merged(ItemID(4), evicted: [ItemID(1)]).id == ItemID(4))
        #expect(RecordOutcome.inserted(ItemID(5), evicted: [ItemID(2)]).evicted == [ItemID(2)])
        #expect(ItemID(1) < ItemID(2))
    }

    /// T-101: a copy with one image keeps the key it always had (a fixed digest), so
    /// images stored earlier still match.
    @Test func testSingleImageHashUnchanged() {
        let hash = ContentHash.image(Data("clipAny image".utf8))
        #expect(hash.bytes.map { String(format: "%02x", $0) }
            .joined() == "8f3239dc9696ca382e3394059cd42efa3f3d5354f1ef5b52bfb4b0f9b963431f")
    }
}
