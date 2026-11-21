import ClipShared
import ClipTestSupport
import CoreGraphics
import Foundation
import ImageIO
import Testing

/// The deterministic performance fixtures (architecture §10).
struct PerfFixturesTests {
    /// SHA-256 over every standard-fixture item's content hash, in order (text and the
    /// hand-written TIFF originals). Fixed: a change means the fixture's bytes changed.
    static let standardDigest = "2a43de198033bd3334c9fe109a13aa768052e51961ee7267779247410ffb147a"

    /// 1,000 items: 900 text (720 ≤ 200 characters, 135 ≤ 5 KB, 45 ≤ 100 KB) and 100
    /// images (a 1920 × 1080 TIFF original of ~2 MB and a 400 × 225 PNG thumbnail).
    /// The same seed gives the same bytes; another seed gives other content.
    @Test func testStandardFixtureComposition() throws {
        let specs = PerfFixtures.standard()
        #expect(specs.count == 1000)
        #expect(specs.map(\.index) == Array(0 ..< 1000))
        #expect(specs.count { $0.kind == .text } == 900)
        #expect(specs.count { $0.kind == .image } == 100)
        let sizes = Self.textSizes(specs)
        #expect(sizes == [.short: 720, .medium: 135, .long: 45])
        #expect(PerfFixtures.standard() == specs, "the same seed gives the same fixture")
        #expect(PerfFixtures.standard(seed: 7) != specs)

        let date = Date(timeIntervalSince1970: 1_800_000_000)
        var hashes: [ContentHash] = []
        var imageBytes: [Int] = []
        for spec in specs {
            let clip = spec.makeClip(capturedAt: date)
            hashes.append(clip.contentHash)
            switch spec.content {
            case let .text(size, length):
                #expect(size.lengthRange.contains(length))
                let data = try #require(clip.representations.first?.data)
                #expect(data.count == length, "ASCII: one byte per character")
                #expect(clip.searchText.count == length)
                #expect(!clip.title.isEmpty)
                #expect(clip.kind == .text)
            case .image:
                #expect(clip.kind == .image)
                #expect(clip.pixelSize == PerfFixtures.imageSize)
                let original = try #require(clip.representations.first)
                #expect(original.type == PasteboardType.tiff)
                imageBytes.append(original.data.count)
                #expect(clip.thumbnailPNG != nil)
            }
        }
        #expect(Set(hashes).count == 1000, "no two items de-duplicate")
        #expect(imageBytes.allSatisfy { $0 == 1920 * 1080 + 122 }, "≈ 2 MB per original")

        // The originals and thumbnails decode to the stated sizes.
        let image = try #require(specs.first { $0.kind == .image })
        let clip = image.makeClip(capturedAt: date)
        let original = try #require(clip.representations.first?.data)
        #expect(Self.pixelSize(original) == PixelSize(width: 1920, height: 1080))
        let thumbnail = try #require(clip.thumbnailPNG)
        #expect(Self.pixelSize(thumbnail) == PixelSize(width: 400, height: 225))
        #expect(image.makeClip(capturedAt: date) == clip, "images are drawn the same way every time")

        // Fixed across runs and machines.
        let digest = ContentHash.sha256(hashes.reduce(into: Data()) { $0.append($1.bytes) })
        #expect(digest.bytes.map { String(format: "%02x", $0) }.joined() == Self.standardDigest)
    }

    /// NFR-19: 9,999 text items with the same size mix, plus 100 images, seeded.
    @Test func testColdStartFixture9999() {
        let specs = PerfFixtures.coldStart()
        #expect(specs.count == 10099)
        #expect(specs.count { $0.kind == .text } == 9999)
        #expect(specs.count { $0.kind == .image } == 100)
        #expect(Self.textSizes(specs) == [.short: 7999, .medium: 1499, .long: 501])
        #expect(PerfFixtures.coldStart() == specs)
        for spec in specs {
            if case let .text(size, length) = spec.content {
                #expect(size.lengthRange.contains(length))
            }
        }
        // A sample of items builds to the same, distinct content.
        let date = Date(timeIntervalSince1970: 0)
        let sample = specs.filter { $0.kind == .text }.prefix(200)
        let hashes = sample.map { $0.makeClip(capturedAt: date).contentHash }
        #expect(Set(hashes).count == sample.count)
        #expect(sample.map { $0.makeClip(capturedAt: date).contentHash } == hashes)
        #expect(PerfFixtures.textOnly(count: 1000).allSatisfy { $0.kind == .text })
        #expect(Self.textSizes(PerfFixtures.textOnly(count: 1000)) == [.short: 800, .medium: 150, .long: 50])
    }

    /// NFR-06 / EC-01: exactly 10 MB of ASCII, a short first line, and each marker
    /// once, one inside and one beyond the first 100,000 characters.
    @Test func testLargeTextIs10MBWithMarkers() throws {
        let text = PerfFixtures.largeText()
        let bytes = Data(text.utf8)
        #expect(bytes.count == 10 * 1_048_576)
        #expect(text.utf8.count == text.unicodeScalars.count, "ASCII only")
        let firstLine = try #require(text.split(separator: "\n", maxSplits: 1).first)
        #expect(firstLine.count < 80)
        for (marker, offset) in [
            (PerfFixtures.largeTextInsideMarker, PerfFixtures.largeTextInsideMarkerOffset),
            (PerfFixtures.largeTextBeyondMarker, PerfFixtures.largeTextBeyondMarkerOffset),
        ] {
            let ranges = Self.ranges(of: Data(marker.utf8), in: bytes)
            #expect(ranges == [offset])
        }
        #expect(PerfFixtures.largeTextInsideMarkerOffset < NewClip.searchTextLimit)
        #expect(PerfFixtures.largeTextBeyondMarkerOffset > NewClip.searchTextLimit)
        #expect(ContentHash.text(PerfFixtures.largeText()) == ContentHash.text(text))
    }

    /// `PERF_BUDGET_MULTIPLIER` is 1.0 unless set; a set value must be a positive
    /// number. `IDLE_CPU_SECONDS` defaults to 60. The statistics use nearest rank.
    @Test func testBudgetMultiplierAndStatistics() {
        #expect(PerfEnvironment.multiplier([:]) == 1.0)
        #expect(PerfEnvironment.multiplier(["PERF_BUDGET_MULTIPLIER": ""]) == 1.0)
        #expect(PerfEnvironment.multiplier(["PERF_BUDGET_MULTIPLIER": "1.5"]) == 1.5)
        #expect(PerfEnvironment.multiplier(["PERF_BUDGET_MULTIPLIER": "0"]) == nil)
        #expect(PerfEnvironment.multiplier(["PERF_BUDGET_MULTIPLIER": "1,5"]) == nil)
        #expect(PerfEnvironment.multiplier(["PERF_BUDGET_MULTIPLIER": "inf"]) == nil)
        #expect(PerfEnvironment.idleCPUSeconds([:]) == 60)
        #expect(PerfEnvironment.idleCPUSeconds(["IDLE_CPU_SECONDS": "600"]) == 600)
        #expect(PerfEnvironment.isEnabled(["CLIPANY_PERF": "1"]))
        #expect(!PerfEnvironment.isEnabled([:]))

        #expect(PerfStatistics.median([]) == nil)
        #expect(PerfStatistics.median([3, 1, 2]) == 2)
        #expect(PerfStatistics.median([4, 1, 3, 2]) == 2.5)
        let hundred = (1 ... 100).map(Double.init)
        #expect(PerfStatistics.percentile(95, of: hundred) == 95)
        #expect(PerfStatistics.percentile(95, of: (1 ... 200).map(Double.init)) == 190)
        #expect(PerfStatistics.percentile(100, of: hundred) == 100)
        #expect(PerfStatistics.percentile(0, of: hundred) == 1)
        #expect(PerfStatistics.percentile(95, of: []) == nil)
        #expect(PerfStatistics.milliseconds(.milliseconds(12) + .microseconds(500)) == 12.5)
    }

    private static func textSizes(_ specs: [PerfFixtures.ItemSpec]) -> [PerfFixtures.TextSize: Int] {
        specs.reduce(into: [:]) { counts, spec in
            if case let .text(size, _) = spec.content {
                counts[size, default: 0] += 1
            }
        }
    }

    private static func pixelSize(_ data: Data) -> PixelSize? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        return PixelSize(width: width, height: height)
    }

    private static func ranges(of needle: Data, in haystack: Data) -> [Int] {
        var found: [Int] = []
        var start = haystack.startIndex
        while let range = haystack.range(of: needle, in: start ..< haystack.endIndex) {
            found.append(range.lowerBound - haystack.startIndex)
            start = range.upperBound
        }
        return found
    }
}
