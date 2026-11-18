import AppKit
import ClipSettings
import ClipShared
import Foundation
import ImageIO
import Observation
import os
import UniformTypeIdentifiers

/// What the preview shows of an item's content (F-31). Built off the main actor.
public enum PreviewBody: Sendable, Equatable {
    /// Plain text (also HTML, as its plain text: I-05, EC-04), at most
    /// ``PreviewModel/textLimit`` bytes; `truncated` when there was more (EC-01).
    case text(String, truncated: Bool)
    /// RTF, rendered with its formatting.
    case richText(AttributedString)
    /// An image, downsampled for the panel (PNG bytes, NFR-04).
    case image(Data)
    /// Nothing to show (e.g. the content couldn't be read).
    case unavailable
}

/// The preview's metadata grid (F-31 AC1, AC2).
public struct PreviewMetadata: Sendable, Equatable {
    public let source: String?
    public let firstCopied: Date
    public let lastCopied: Date
    public let copyCount: Int
    public let pixelSize: PixelSize?
    public let byteSize: Int64

    public init(summary: ClipSummary) {
        source = summary.source?.name
        firstCopied = summary.firstCopiedAt
        lastCopied = summary.lastCopiedAt
        copyCount = summary.copyCount
        pixelSize = summary.pixelSize
        byteSize = summary.byteSize
    }

    /// "1920 × 1080" for an image, else `nil` (F-31 AC2).
    public var dimensionsText: String? {
        pixelSize.map { "\($0.width) × \($0.height)" }
    }

    /// The item's size, e.g. "2.1 MB".
    public var sizeText: String {
        ByteCountFormatter.string(fromByteCount: byteSize, countStyle: .file)
    }
}

/// The preview panel's state (F-31, I-09; architecture §8).
///
/// - ⌃Space (``toggle()``) opens and closes it for the selected item (AC4).
/// - With "Open the preview automatically" on, it opens once the same item has
///   stayed selected for the delay (default 1,500 ms, AC3). The timer runs on the
///   injected `Clock`, only while the popup is open, and restarts on every selection
///   change (I-09). With the setting off it never opens by itself.
/// - Content is loaded lazily with `HistoryReading.content(for:)` and turned into a
///   ``PreviewBody`` off the main actor: text capped at 2 MB (EC-01), RTF rendered,
///   HTML as plain text and never rendered (I-05, EC-04), images downsampled with
///   ImageIO.
@MainActor
@Observable
public final class PreviewModel {
    /// The most text shown: the first 2 MB (EC-01).
    public nonisolated static let textLimit = 2 * 1_048_576
    /// The longest side of a preview image, in pixels.
    public nonisolated static let imageMaxPixelSize = 1600

    public private(set) var isOpen = false
    /// The item shown (the popup's selection).
    public private(set) var item: ItemID?
    public private(set) var metadata: PreviewMetadata?
    /// `nil` while loading.
    public private(set) var body: PreviewBody?
    /// Called when ``isOpen`` changes (the popup shows or hides the panel).
    @ObservationIgnored public var onOpenChange: ((Bool) -> Void)?

    @ObservationIgnored private let reader: any HistoryReading
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let clock: any Clock<Duration>
    @ObservationIgnored private var summary: ClipSummary?
    @ObservationIgnored private var isPopupOpen = false
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private let logger = Log.logger(.popup)

    public init(reader: any HistoryReading, settings: SettingsStore, clock: any Clock<Duration>) {
        self.reader = reader
        self.settings = settings
        self.clock = clock
    }

    /// The auto-open timer is running.
    public var isTimerRunning: Bool {
        timer != nil
    }

    // MARK: Popup lifecycle

    /// The popup opened with `summary` selected: the auto-open timer starts.
    public func popupDidOpen(selecting summary: ClipSummary?) {
        isPopupOpen = true
        setOpen(false)
        select(summary)
    }

    /// The popup closed: the preview closes and nothing runs any more.
    public func popupDidClose() {
        isPopupOpen = false
        timer?.cancel()
        timer = nil
        setOpen(false)
        clearContent()
    }

    /// The popup's selection changed (I-09): an open preview shows the new item;
    /// otherwise the auto-open timer starts again.
    public func selectionDidChange(to summary: ClipSummary?) {
        guard isPopupOpen else { return }
        select(summary)
    }

    /// ⌃Space (F-31 AC4).
    public func toggle() {
        if isOpen {
            setOpen(false)
            clearContent()
        } else if summary != nil {
            open()
        }
    }

    private func select(_ newSummary: ClipSummary?) {
        let changed = newSummary?.id != summary?.id
        summary = newSummary
        guard newSummary != nil else {
            timer?.cancel()
            timer = nil
            setOpen(false)
            clearContent()
            return
        }
        if isOpen {
            if changed {
                loadContent()
            } else if let newSummary {
                metadata = PreviewMetadata(summary: newSummary)
            }
        } else if changed || timer == nil {
            restartTimer()
        }
    }

    // MARK: Auto-open (F-31 AC3, I-09)

    private func restartTimer() {
        timer?.cancel()
        timer = nil
        guard settings.previewAutoOpen, isPopupOpen, summary != nil else { return }
        let delay = Duration.milliseconds(settings.previewDelayMs)
        let clock = clock
        timer = Task { [weak self] in
            do {
                try await clock.sleep(for: delay)
            } catch {
                return
            }
            guard !Task.isCancelled, let self else { return }
            timer = nil
            if isPopupOpen, !isOpen, summary != nil {
                open()
            }
        }
    }

    // MARK: Content

    private func open() {
        timer?.cancel()
        timer = nil
        setOpen(true)
        loadContent()
    }

    private func setOpen(_ open: Bool) {
        guard isOpen != open else { return }
        isOpen = open
        onOpenChange?(open)
    }

    private func clearContent() {
        loading?.cancel()
        loading = nil
        item = nil
        metadata = nil
        body = nil
    }

    private func loadContent() {
        loading?.cancel()
        guard let summary else { return }
        item = summary.id
        metadata = PreviewMetadata(summary: summary)
        body = nil
        let reader = reader
        let id = summary.id
        loading = Task { [weak self] in
            let built: PreviewBody
            do {
                let content = try await reader.content(for: id)
                built = await Self.body(for: content)
            } catch is CancellationError {
                return
            } catch {
                self?.logger
                    .error("preview of item \(id.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .public)")
                built = .unavailable
            }
            guard !Task.isCancelled, let self, item == id else { return }
            body = built
        }
    }

    /// Waits for the content being loaded (tests).
    func waitForContent() async {
        await loading?.value
    }

    // MARK: Building the body (off the main actor)

    /// The body for `content`. Runs on the global executor, never on the main actor.
    nonisolated static func body(for content: ClipContent) async -> PreviewBody {
        if content.kind == .image, let image = imageBody(content) {
            return image
        }
        if content.kind == .file {
            let paths = content.fileURLs.map(\.path).joined(separator: "\n")
            return paths.isEmpty ? .unavailable : .text(paths, truncated: false)
        }
        if let rich = richTextBody(content) {
            return rich
        }
        if let plain = content.firstRepresentation(of: PasteboardType.plainText) {
            return cappedText(plain.data)
        }
        // RTFD or HTML-only content: its plain text. HTML is never rendered (I-05, EC-04).
        guard let text = content.plainText else { return .unavailable }
        return cappedText(Data(text.utf8))
    }

    /// RTF up to ``textLimit`` bytes, rendered with its formatting (AppKit
    /// attributes: fonts, colours). Larger RTF shows as capped plain text.
    nonisolated static func richTextBody(_ content: ClipContent) -> PreviewBody? {
        guard let rtf = content.firstRepresentation(of: PasteboardType.rtf), rtf.data.count <= textLimit,
              let attributed = NSAttributedString(rtf: rtf.data, documentAttributes: nil)
        else { return nil }
        let rich = (try? AttributedString(attributed, including: \.appKit)) ?? AttributedString(attributed)
        return .richText(rich)
    }

    /// The first ``textLimit`` bytes of UTF-8 `data`, cut at a character boundary.
    nonisolated static func cappedText(_ data: Data) -> PreviewBody {
        var end = min(data.count, textLimit)
        // Back up over UTF-8 continuation bytes (10xxxxxx) to a scalar boundary.
        while end < data.count, end > 0, data[data.startIndex + end] & 0xC0 == 0x80 {
            end -= 1
        }
        guard let text = String(bytes: data.prefix(end), encoding: .utf8) else { return .unavailable }
        return .text(text, truncated: end < data.count)
    }

    /// The first image representation, downsampled to ``imageMaxPixelSize`` with
    /// ImageIO and re-encoded as PNG.
    nonisolated static func imageBody(_ content: ClipContent) -> PreviewBody? {
        guard let data = PasteboardType.imagePreference.lazy.compactMap({ content.firstRepresentation(of: $0)?.data }).first,
              let source = CGImageSourceCreateWithData(data as CFData, nil)
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: imageMaxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return .image(output as Data)
    }
}
