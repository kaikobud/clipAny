import AppKit
import ClipShared
import ImageIO
import UniformTypeIdentifiers

/// "Save Image…" and ⌘S in an image item's preview (F-68, T-100).
extension PopupCoordinator {
    /// Saves image item `id` as a PNG with identical pixel dimensions: the popup closes,
    /// the save panel suggests `suggestedName`, the PNG is encoded off the main actor,
    /// a failure shows an alert, and afterwards the app that was in front gets focus
    /// back. Cancel writes nothing. Not an image: nothing happens. No path is kept.
    func saveImage(_ id: ItemID, suggestedName: String) async {
        let content: ClipContent
        do {
            content = try await history.content(for: id)
        } catch {
            logger.error("save image: reading item \(id.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            return
        }
        guard content.kind == .image, ImagePNGWriter.primaryImage(in: content) != nil else {
            logger.info("save image: item \(id.rawValue, privacy: .public) holds no image")
            return
        }
        popup?.close(reason: .openingOwnWindow)
        let saveUI = imageSaveUI
        defer { saveUI.finish() }
        guard let destination = await saveUI.chooseDestination(suggestedName: suggestedName) else { return }
        do {
            try await ImagePNGWriter.write(content, to: destination)
            logger.info("image item \(id.rawValue, privacy: .public) saved as PNG")
        } catch {
            logger.error("saving image item \(id.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            saveUI.showFailure(error)
        }
    }
}

/// The save panel and the failure alert of "Save Image…" (F-68); the tests use a fake.
@MainActor
protocol ImageSaveUI: AnyObject {
    /// The location the user chose; `nil` on Cancel.
    func chooseDestination(suggestedName: String) async -> URL?
    /// Says that the image couldn't be saved, and why.
    func showFailure(_ error: any Error)
    /// Called last, after Save or Cancel: gives focus back to the app that was in front.
    func finish()
}

/// `NSSavePanel` limited to PNG, in front of every app; then the app that was in front
/// before gets focus back. Keeps no path.
@MainActor
final class SystemImageSaveUI: ImageSaveUI {
    private var previousApp: NSRunningApplication?

    func chooseDestination(suggestedName: String) async -> URL? {
        let frontmost = NSWorkspace.shared.frontmostApplication
        previousApp = frontmost?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : frontmost
        NSApp.activate()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = suggestedName
        return panel.runModal() == .OK ? panel.url : nil
    }

    func showFailure(_ error: any Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(
            localized: "The image couldn't be saved.",
            comment: "Alert title: saving an image as a PNG file failed (F-68)."
        )
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }

    func finish() {
        previousApp?.activate()
        previousApp = nil
    }
}

/// Encodes an image item's first image as a PNG with the same pixels (F-68).
enum ImagePNGWriter {
    enum Failure: LocalizedError {
        case unreadableImage

        var errorDescription: String? {
            String(
                localized: "The image couldn't be read or converted to PNG.",
                comment: "Alert text: the image of an item can't be decoded or encoded as PNG (F-68)."
            )
        }
    }

    /// The first pasteboard item's image in the preferred format (PNG > TIFF > JPEG > HEIC).
    nonisolated static func primaryImage(in content: ClipContent) -> Data? {
        for index in Set(content.representations.map(\.pasteboardItemIndex)).sorted() {
            let item = content.representations.filter { $0.pasteboardItemIndex == index }
            for type in PasteboardType.imagePreference {
                if let representation = item.first(where: { $0.type == type }) {
                    return representation.data
                }
            }
        }
        return nil
    }

    /// Decodes, encodes and writes atomically, off the main actor.
    nonisolated static func write(_ content: ClipContent, to url: URL) async throws {
        guard let image = primaryImage(in: content) else { throw Failure.unreadableImage }
        try png(from: image).write(to: url, options: .atomic)
    }

    /// The first frame of `imageData` as PNG, same pixel size; its orientation is kept.
    nonisolated static func png(from imageData: Data) throws -> Data {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw Failure.unreadableImage }
        let sourceProperties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let orientation = sourceProperties?[kCGImagePropertyOrientation]
        let properties = orientation.map { [kCGImagePropertyOrientation: $0] as CFDictionary }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else {
            throw Failure.unreadableImage
        }
        CGImageDestinationAddImage(destination, image, properties)
        guard CGImageDestinationFinalize(destination) else { throw Failure.unreadableImage }
        return output as Data
    }
}
