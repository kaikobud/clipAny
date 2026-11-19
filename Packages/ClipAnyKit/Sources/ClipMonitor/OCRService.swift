import ClipShared
import Dispatch
import Foundation
import ImageIO
import os
import Vision

/// Recognises the text in an image (F-18). ``OCRService`` is the real one; tests
/// inject fakes.
public protocol TextRecognizing: Sendable {
    /// The text recognised in `imageData` (any ImageIO format), one line per
    /// recognised line; empty when there is none. Throws `CancellationError` when the
    /// calling task is cancelled.
    func recognize(imageData: Data) async throws -> String
}

/// Why an image wasn't recognised.
public enum OCRError: Error, Sendable, Equatable {
    /// More than ``OCRService/maxPixelCount`` pixels (requirements Q12).
    case imageTooLarge
    /// Not an image ImageIO can read.
    case unreadableImage
}

/// On-device text recognition with Vision (F-18; architecture §3.4, §5).
///
/// - A `VNRecognizeTextRequest` at the `.accurate` level with automatic language
///   detection, created per call on this actor's utility-priority queue; it never
///   crosses an isolation boundary. Recognition never runs on the main thread.
/// - Vision runs on the device: no network (NFR-08).
/// - Images over 20 megapixels are refused from their header, before anything is
///   decoded (requirements Q12).
/// - Cancelling the calling task cancels the request (the item was deleted).
/// - The recognised text is never logged (architecture §6).
public actor OCRService: TextRecognizing {
    /// The largest image recognised: 20 megapixels (requirements Q12).
    public static let maxPixelCount = 20_000_000

    /// One recognition at a time, at utility priority (requirements Q12: background,
    /// low priority).
    private let queue = DispatchQueue(label: "clipAny.ocr", qos: .utility)
    private let logger = Log.logger(.monitor)

    public init() {}

    /// Whether an image of `size` is small enough to recognise (Q12).
    public nonisolated static func accepts(_ size: PixelSize?) -> Bool {
        guard let size, size.width > 0, size.height > 0 else { return false }
        return size.width * size.height <= maxPixelCount
    }

    /// The pixel size from the image's header (nothing is decoded).
    public nonisolated static func pixelSize(of data: Data) -> PixelSize? {
        Thumbnailer.pixelSize(of: data)
    }

    public func recognize(imageData: Data) async throws -> String {
        try Task.checkCancellation()
        guard let size = Self.pixelSize(of: imageData) else { throw OCRError.unreadableImage }
        guard Self.accepts(size) else { throw OCRError.imageTooLarge }
        let cancelled = OSAllocatedUnfairLock(initialState: false)
        let queue = queue
        let lines = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[String], any Error>) in
                queue.async {
                    continuation.resume(with: Result { try Self.perform(imageData, cancelled: cancelled) })
                }
            }
        } onCancel: {
            cancelled.withLock { $0 = true }
        }
        let pixels = "\(size.width) × \(size.height)"
        logger.debug("recognised \(lines.count, privacy: .public) lines in a \(pixels, privacy: .public) image")
        return lines.joined(separator: "\n")
    }

    /// Runs one request on the calling (utility) queue. Its progress handler cancels
    /// it once `cancelled` is set; a cancelled run throws `CancellationError`.
    private nonisolated static func perform(_ data: Data, cancelled: OSAllocatedUnfairLock<Bool>) throws -> [String] {
        if cancelled.withLock({ $0 }) {
            throw CancellationError()
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        request.progressHandler = { request, _, _ in
            if cancelled.withLock({ $0 }) {
                request.cancel()
            }
        }
        let handler = VNImageRequestHandler(data: data, options: [:])
        do {
            try handler.perform([request])
        } catch {
            if cancelled.withLock({ $0 }) {
                throw CancellationError()
            }
            throw error
        }
        if cancelled.withLock({ $0 }) {
            throw CancellationError()
        }
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    }
}
