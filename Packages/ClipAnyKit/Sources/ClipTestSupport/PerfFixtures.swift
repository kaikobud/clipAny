import ClipShared
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// SplitMix64: a small, seeded, platform-independent generator. Unlike
/// `SystemRandomNumberGenerator` (and Swift's per-process `Hasher` seed) it yields
/// the same sequence for the same seed in every run and on every machine.
public struct SeededGenerator: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) {
        state = seed
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }

    /// A value in `range`, computed from `next()` only (the standard library's
    /// `Int.random(in:using:)` algorithm is not guaranteed stable across releases).
    public mutating func next(in range: ClosedRange<Int>) -> Int {
        let width = UInt64(range.upperBound - range.lowerBound) + 1
        return range.lowerBound + Int(next() % width)
    }
}

/// Deterministic performance fixtures (architecture §10). The same seed gives the
/// same bytes in every run: only `SeededGenerator` decides content, never the
/// system random source or a hash seed.
///
/// - ``standard(seed:)``: 1,000 mixed items: 900 text items (80% ≤ 200 characters,
///   15% ≤ 5 KB, 5% ≤ 100 KB) and 100 images (1920 × 1080, a ~2 MB original and a
///   400 × 225 PNG thumbnail).
/// - ``coldStart(seed:)``: 9,999 text items with the same size mix, plus 100 images.
/// - ``textOnly(count:seed:)``: text items only, with the same size mix (NFR-04).
/// - ``largeText(byteCount:seed:)``: the 10 MB text of NFR-06 / EC-01.
///
/// Items are described by ``ItemSpec`` and built one at a time with
/// ``ItemSpec/makeClip(capturedAt:)``, so loading 200 MB of images never holds them
/// all in memory. Content is synthetic: generated pseudo-words and drawn images.
public enum PerfFixtures {
    public static let defaultSeed: UInt64 = 0xC11A_A5EE_D000_0001
    /// When fixture item 0 was copied (item n one second later): November 2023, in
    /// the past, so a copy made during a test is the newest item.
    public static let historyStart = Date(timeIntervalSince1970: 1_700_000_000)

    /// The text size classes (architecture §10).
    public enum TextSize: Sendable, Equatable, CaseIterable {
        /// 20…200 characters (80% of text items).
        case short
        /// 201…5,000 characters (15%).
        case medium
        /// 5,001…100,000 characters (5%).
        case long

        public var lengthRange: ClosedRange<Int> {
            switch self {
            case .short: 20 ... 200
            case .medium: 201 ... 5000
            case .long: 5001 ... 100_000
            }
        }
    }

    /// Image originals: 1920 × 1080, 8-bit greyscale, uncompressed TIFF (≈ 2 MB).
    public static let imageSize = PixelSize(width: 1920, height: 1080)
    /// Image thumbnails: 400 × 225 PNG (the product's ≤ 400 px thumbnails).
    public static let thumbnailSize = PixelSize(width: 400, height: 225)

    /// What one fixture item holds.
    public enum ItemContent: Sendable, Equatable {
        /// ASCII text of exactly `length` characters (so also `length` bytes).
        case text(TextSize, length: Int)
        case image
    }

    /// One fixture item, built on demand.
    public struct ItemSpec: Sendable, Equatable {
        /// The position in the fixture (0-based).
        public let index: Int
        public let content: ItemContent
        /// This item's own seed, derived from the fixture's.
        public let seed: UInt64

        public var kind: ItemKind {
            if case .image = content {
                return .image
            }
            return .text
        }

        /// The item as the monitor would hand it to the store.
        public func makeClip(capturedAt: Date) -> NewClip {
            switch content {
            case let .text(_, length):
                let text = PerfFixtures.text(length: length, seed: seed)
                return NewClip(
                    kind: .text,
                    title: TitleSanitizer.title(from: text),
                    searchText: String(text.prefix(NewClip.searchTextLimit)),
                    contentHash: .text(text),
                    representations: [Representation(pasteboardItemIndex: 0, type: PasteboardType.plainText, data: Data(text.utf8))],
                    capturedAt: capturedAt
                )
            case .image:
                let original = PerfFixtures.tiff(size: PerfFixtures.imageSize, seed: seed)
                return NewClip(
                    kind: .image,
                    title: "",
                    searchText: "",
                    contentHash: .image(original),
                    representations: [Representation(pasteboardItemIndex: 0, type: PasteboardType.tiff, data: original)],
                    thumbnailPNG: PerfFixtures.png(size: PerfFixtures.thumbnailSize, seed: seed),
                    pixelSize: PerfFixtures.imageSize,
                    capturedAt: capturedAt
                )
            }
        }
    }

    /// 900 text items and 100 images, in a seeded order (NFR-01, NFR-02).
    public static func standard(seed: UInt64 = defaultSeed) -> [ItemSpec] {
        specs(textCount: 900, imageCount: 100, seed: seed)
    }

    /// 9,999 text items and 100 images (NFR-19).
    public static func coldStart(seed: UInt64 = defaultSeed) -> [ItemSpec] {
        specs(textCount: 9999, imageCount: 100, seed: seed)
    }

    /// `count` text items with the standard size mix (NFR-04).
    public static func textOnly(count: Int = 1000, seed: UInt64 = defaultSeed) -> [ItemSpec] {
        specs(textCount: count, imageCount: 0, seed: seed)
    }

    /// The number of items of each size class among `textCount` text items: 80%
    /// short, 15% medium, the rest long.
    public static func textMix(_ textCount: Int) -> [TextSize: Int] {
        let short = textCount * 80 / 100
        let medium = textCount * 15 / 100
        return [.short: short, .medium: medium, .long: textCount - short - medium]
    }

    private static func specs(textCount: Int, imageCount: Int, seed: UInt64) -> [ItemSpec] {
        let mix = textMix(textCount)
        var kinds: [ItemContent?] = []
        for size in TextSize.allCases {
            kinds += Array(repeating: .text(size, length: 0), count: mix[size] ?? 0)
        }
        kinds += Array(repeating: .image, count: imageCount)
        var generator = SeededGenerator(seed: seed)
        // Fisher–Yates with the seeded generator: a stable, seeded order.
        for index in stride(from: kinds.count - 1, to: 0, by: -1) {
            kinds.swapAt(index, generator.next(in: 0 ... index))
        }
        return kinds.enumerated().map { index, kind in
            let itemSeed = generator.next()
            let content: ItemContent = switch kind {
            case let .text(size, _)?: .text(size, length: generator.next(in: size.lengthRange))
            default: .image
            }
            return ItemSpec(index: index, content: content, seed: itemSeed)
        }
    }

    // MARK: Text

    /// 512 pronounceable pseudo-words of 2–4 syllables, the same in every run.
    public static let vocabulary: [String] = {
        let consonants = Array("bcdfghjklmnprstvwz")
        let vowels = Array("aeiou")
        var generator = SeededGenerator(seed: 0x0B0C_AB01)
        var words = Set<String>()
        var ordered: [String] = []
        while ordered.count < 512 {
            let syllables = generator.next(in: 2 ... 4)
            var word = ""
            for _ in 0 ..< syllables {
                word.append(consonants[generator.next(in: 0 ... consonants.count - 1)])
                word.append(vowels[generator.next(in: 0 ... vowels.count - 1)])
            }
            if words.insert(word).inserted {
                ordered.append(word)
            }
        }
        return ordered
    }()

    private static let vocabularyBytes: [[UInt8]] = vocabulary.map { Array($0.utf8) }

    /// ASCII text of exactly `length` characters: seeded pseudo-words separated by
    /// spaces, with a newline about every 80 characters.
    public static func text(length: Int, seed: UInt64) -> String {
        // ASCII only, so the conversion never fails.
        String(bytes: textBytes(length: length, seed: seed), encoding: .ascii) ?? ""
    }

    static func textBytes(length: Int, seed: UInt64) -> [UInt8] {
        var generator = SeededGenerator(seed: seed)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(length + 16)
        var lineLength = 0
        while bytes.count < length {
            let word = vocabularyBytes[Int(generator.next() % UInt64(vocabularyBytes.count))]
            bytes.append(contentsOf: word)
            lineLength += word.count + 1
            if lineLength >= 80 {
                bytes.append(UInt8(ascii: "\n"))
                lineLength = 0
            } else {
                bytes.append(UInt8(ascii: " "))
            }
        }
        bytes.removeLast(bytes.count - length)
        // The first character is never a separator, so titles aren't blank.
        if let first = bytes.first, first == UInt8(ascii: " ") || first == UInt8(ascii: "\n") {
            bytes[0] = UInt8(ascii: "x")
        }
        return bytes
    }

    /// A marker that occurs once in ``largeText(byteCount:seed:)``, inside the first
    /// 100,000 characters (at ``largeTextInsideMarkerOffset``).
    public static let largeTextInsideMarker = "QZXINSIDEMARKER"
    public static let largeTextInsideMarkerOffset = 50000
    /// A marker that occurs once in ``largeText(byteCount:seed:)``, after the first
    /// 100,000 characters (at ``largeTextBeyondMarkerOffset``).
    public static let largeTextBeyondMarker = "QZXBEYONDMARKER"
    public static let largeTextBeyondMarkerOffset = 200_000
    /// NFR-06: 10 MB.
    public static let largeTextByteCount = 10 * 1_048_576

    /// ASCII text of exactly `byteCount` bytes (NFR-06, EC-01): a seeded 256 KB block
    /// of pseudo-words, repeated, with the two markers written in once each. The
    /// first line is short, as the title comes from it.
    public static func largeText(byteCount: Int = largeTextByteCount, seed: UInt64 = defaultSeed) -> String {
        let block = textBytes(length: 256 * 1024, seed: seed)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(byteCount)
        bytes.append(contentsOf: Array("Large copy \(byteCount) bytes\n".utf8))
        while bytes.count < byteCount {
            bytes.append(contentsOf: block.prefix(byteCount - bytes.count))
        }
        let markers = [(largeTextInsideMarker, largeTextInsideMarkerOffset), (largeTextBeyondMarker, largeTextBeyondMarkerOffset)]
        for (marker, offset) in markers where offset + marker.utf8.count < byteCount {
            bytes.replaceSubrange(offset ..< offset + marker.utf8.count, with: Array(marker.utf8))
        }
        // ASCII only, so the conversion never fails.
        return String(bytes: bytes, encoding: .ascii) ?? ""
    }

    // MARK: Images

    /// An uncompressed 8-bit greyscale TIFF of `size` (≈ width × height bytes). The
    /// pixels are a seeded 4 KB pattern, shifted per row, so every image differs.
    public static func tiff(size: PixelSize, seed: UInt64) -> Data {
        let width = size.width
        let height = size.height
        let pixelBytes = width * height
        // Typed constants first: Swift 6.1 can't type-check the array below in
        // reasonable time with the conversions and the arithmetic inline (T-116).
        let width32 = UInt32(width)
        let height32 = UInt32(height)
        let pixelBytes32 = UInt32(pixelBytes)
        let stripOffset: UInt32 = 8 + 2 + 9 * 12 + 4 // header, entry count, 9 entries, next-IFD offset
        let entries: [TIFFEntry] = [
            TIFFEntry(tag: 256, value: width32), // ImageWidth
            TIFFEntry(tag: 257, value: height32), // ImageLength
            TIFFEntry(tag: 258, short: 8), // BitsPerSample
            TIFFEntry(tag: 259, short: 1), // Compression: none
            TIFFEntry(tag: 262, short: 1), // PhotometricInterpretation: BlackIsZero
            TIFFEntry(tag: 273, value: stripOffset), // StripOffsets: right after the IFD
            TIFFEntry(tag: 277, short: 1), // SamplesPerPixel
            TIFFEntry(tag: 278, value: height32), // RowsPerStrip: one strip
            TIFFEntry(tag: 279, value: pixelBytes32), // StripByteCounts
        ]
        var data = Data()
        data.reserveCapacity(8 + 2 + entries.count * 12 + 4 + pixelBytes)
        data.append(contentsOf: [0x49, 0x49, 0x2A, 0x00]) // "II", 42: little-endian TIFF
        data.appendLittleEndian(UInt32(8)) // the IFD's offset
        data.appendLittleEndian(UInt16(entries.count))
        for entry in entries {
            data.appendLittleEndian(entry.tag)
            data.appendLittleEndian(entry.isShort ? UInt16(3) : UInt16(4)) // SHORT or LONG
            data.appendLittleEndian(UInt32(1)) // count
            if entry.isShort {
                data.appendLittleEndian(UInt16(entry.value))
                data.appendLittleEndian(UInt16(0))
            } else {
                data.appendLittleEndian(entry.value)
            }
        }
        data.appendLittleEndian(UInt32(0)) // no next IFD

        var generator = SeededGenerator(seed: seed)
        var pattern = [UInt8](repeating: 0, count: 4096 + width)
        for index in pattern.indices {
            pattern[index] = UInt8(truncatingIfNeeded: generator.next())
        }
        let stride = 1 + generator.next(in: 1 ... 63)
        for row in 0 ..< height {
            let offset = (row * stride) % 4096
            data.append(contentsOf: pattern[offset ..< offset + width])
        }
        return data
    }

    /// A PNG of `size`, drawn in code: a seeded background, a gradient band and a few
    /// rectangles. `nil` only if Core Graphics or ImageIO fails.
    public static func png(size: PixelSize, seed: UInt64) -> Data? {
        guard let image = drawnImage(size: size, seed: seed) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    private static func drawnImage(size: PixelSize, seed: UInt64) -> CGImage? {
        guard let context = CGContext(
            data: nil,
            width: size.width,
            height: size.height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        var generator = SeededGenerator(seed: seed)
        func component() -> CGFloat {
            CGFloat(generator.next(in: 0 ... 255)) / 255
        }
        let bounds = CGRect(x: 0, y: 0, width: size.width, height: size.height)
        context.setFillColor(red: component(), green: component(), blue: component(), alpha: 1)
        context.fill(bounds)
        let colors = [
            CGColor(red: component(), green: component(), blue: component(), alpha: 1),
            CGColor(red: component(), green: component(), blue: component(), alpha: 1),
        ]
        if let gradient = CGGradient(colorsSpace: context.colorSpace, colors: colors as CFArray, locations: [0, 1]) {
            context.saveGState()
            context.clip(to: bounds.insetBy(dx: 0, dy: bounds.height / 4))
            context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: bounds.width, y: 0), options: [])
            context.restoreGState()
        }
        for _ in 0 ..< 8 {
            context.setFillColor(red: component(), green: component(), blue: component(), alpha: 1)
            let width = CGFloat(generator.next(in: 1 ... max(size.width / 4, 1)))
            let height = CGFloat(generator.next(in: 1 ... max(size.height / 4, 1)))
            let originX = CGFloat(generator.next(in: 0 ... max(size.width - Int(width), 0)))
            let originY = CGFloat(generator.next(in: 0 ... max(size.height - Int(height), 0)))
            context.fill(CGRect(x: originX, y: originY, width: width, height: height))
        }
        return context.makeImage()
    }
}

/// One TIFF directory entry with a single SHORT or LONG value.
private struct TIFFEntry {
    let tag: UInt16
    let isShort: Bool
    let value: UInt32

    init(tag: UInt16, value: UInt32) {
        self.tag = tag
        isShort = false
        self.value = value
    }

    init(tag: UInt16, short: UInt16) {
        self.tag = tag
        isShort = true
        value = UInt32(short)
    }
}

private extension Data {
    mutating func appendLittleEndian(_ value: UInt16) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }

    mutating func appendLittleEndian(_ value: UInt32) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}
