import ClipShared
import Foundation
import Testing

struct ClipContentTests {
    private func content(_ representations: [Representation]) -> ClipContent {
        ClipContent(id: ItemID(1), kind: .richText, representations: representations)
    }

    private func rep(_ type: String, _ text: String, item: Int = 0) -> Representation {
        Representation(pasteboardItemIndex: item, type: type, data: Data(text.utf8))
    }

    @Test func testPlainTextDerivedFromRTF() {
        let rtf = #"{\rtf1\ansi\deff0{\fonttbl{\f0\fswiss Helvetica;}}\f0\pard {\b bold} word\par}"#
        let clip = content([rep(PasteboardType.rtf, rtf)])
        #expect(clip.plainText?.trimmingCharacters(in: .newlines) == "bold word")
    }

    @Test func testPlainTextRepresentationWins() {
        let clip = content([
            rep(PasteboardType.rtf, #"{\rtf1\ansi from rtf}"#),
            rep(PasteboardType.plainText, "from plain"),
            rep(PasteboardType.html, "<b>from html</b>"),
        ])
        #expect(clip.plainText == "from plain")
    }

    @Test func testPlainTextFromHTMLWithoutNetwork() {
        // 192.0.2.0/24 is TEST-NET-1: nothing answers there. Any attempt to fetch the
        // image or stylesheet would stall far beyond the time limit below.
        let html = """
        <html><head><title>Ignored title</title>
        <link rel="stylesheet" href="https://192.0.2.1/style.css">
        <style>p { color: red }</style><script>alert("x")</script></head>
        <body><!-- comment --><p>Hello&nbsp;<b>bold</b> &amp; <a href="https://192.0.2.1/">link</a></p>
        <img src="https://192.0.2.1/huge.png"><div>Second   line &#8211; &#x263A;</div>
        <ul><li>one</li><li>two</li></ul></body></html>
        """
        let clip = content([rep(PasteboardType.html, html)])
        let start = ContinuousClock.now
        let text = clip.plainText
        #expect(ContinuousClock.now - start < .seconds(1))
        #expect(text == "Hello bold & link\nSecond line – ☺\none\ntwo")
    }

    @Test func testHTMLEntitiesAndUnknownEntitiesKept() {
        #expect(HTMLText.plainText(from: "a &lt;b&gt; &quot;c&quot; &unknown; &#99999999; & d") == #"a <b> "c" &unknown; &#99999999; & d"#)
    }

    @Test func testNoTextualRepresentationIsNil() {
        let clip = ClipContent(id: ItemID(2), kind: .image, representations: [
            Representation(pasteboardItemIndex: 0, type: PasteboardType.png, data: Data([0x89, 0x50])),
        ])
        #expect(clip.plainText == nil)
        #expect(clip.fileURLs.isEmpty)
    }

    @Test func testFileURLsParsedInOrder() {
        let urls = ["/tmp/a.txt", "/tmp/b folder/b.txt", "/tmp/c.png"].map { URL(fileURLWithPath: $0) }
        // Stored out of order, interleaved with other types.
        let clip = ClipContent(id: ItemID(3), kind: .file, representations: [
            Representation(pasteboardItemIndex: 2, type: PasteboardType.fileURL, data: urls[2].dataRepresentation),
            rep(PasteboardType.plainText, "a.txt", item: 0),
            Representation(pasteboardItemIndex: 0, type: PasteboardType.fileURL, data: urls[0].dataRepresentation),
            Representation(pasteboardItemIndex: 1, type: PasteboardType.fileURL, data: urls[1].dataRepresentation),
        ])
        #expect(clip.fileURLs == urls)
        #expect(clip.plainText == "a.txt")
    }
}
