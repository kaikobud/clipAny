import ClipMonitor
import ClipSearch
import ClipShared
import Foundation

/// OCR of new image items (F-18; architecture §3.4, §5, requirements Q12).
///
/// - Each recorded image gets one utility-priority task. Its work (loading the
///   content, the header check, Vision) runs off the main actor; Vision itself runs
///   in `OCRService` on a utility queue, on the device (NFR-08).
/// - Images over 20 megapixels are skipped: by the size captured with the item, without
///   loading it, else from the image's header.
/// - The text goes to the store (`setOCRText`), then the item's search document is
///   replaced in the index, so it is searchable (AC1) and its preview offers "Copy
///   text" (AC2). Being a column of the item, it is scrubbed with it (NFR-13).
/// - Deleting, clearing, evicting or forgetting the item cancels its OCR.
/// - Recognised text is never logged (architecture §6).
extension CaptureCoordinator {
    /// What one OCR run ended with.
    enum OCRResult: Sendable, Equatable {
        case stored(SearchDocument?)
        case noText, skippedTooLarge, notAnImage, failed, cancelled
    }

    /// Starts OCR for image item `id` (once per item).
    func scheduleOCR(for id: ItemID, pixelSize: PixelSize?) {
        guard let recorder, ocrTasks[id] == nil else { return }
        let history = history
        let recognizer = recognizer
        ocrTasks[id] = Task(priority: .utility) { [weak self] in
            let result = await Self.recognize(id, pixelSize: pixelSize, history: history, recognizer: recognizer, recorder: recorder)
            await self?.ocrDidFinish(id, result: result)
        }
    }

    /// The running OCR of `id` (tests await it).
    func ocrTask(for id: ItemID) -> Task<Void, Never>? {
        ocrTasks[id]
    }

    func cancelOCR(for ids: [ItemID]) {
        for id in ids {
            ocrTasks.removeValue(forKey: id)?.cancel()
        }
    }

    func cancelAllOCR() {
        for task in ocrTasks.values {
            task.cancel()
        }
        ocrTasks = [:]
    }

    /// The UI deleted items or cleared the history: OCR of anything gone stops, and
    /// the menu bar no longer shows a gone item's text (F-48).
    func historyDidRemove(_ removal: HistoryGateway.Removal) async {
        switch removal {
        case let .items(ids):
            cancelOCR(for: ids)
            itemsRemoved(ids)
        case .cleared:
            guard !ocrTasks.isEmpty || recentCopyID != nil else { return }
            do {
                let remaining = try await Set(history.summaries(sort: .lastCopied).map(\.id))
                let gone = (Array(ocrTasks.keys) + [recentCopyID].compactMap(\.self)).filter { !remaining.contains($0) }
                cancelOCR(for: gone)
                itemsRemoved(gone)
            } catch {
                logger.error("checking the history after a clear failed: \(String(describing: error), privacy: .public)")
                cancelAllOCR()
            }
        }
    }

    /// Indexes the stored text, unless the item went away meanwhile (its task was
    /// cancelled and removed).
    private func ocrDidFinish(_ id: ItemID, result: OCRResult) async {
        guard let task = ocrTasks[id], !task.isCancelled else { return }
        ocrTasks[id] = nil
        if case let .stored(document?) = result {
            await index.upsert(document)
        }
    }

    /// The whole run, off the main actor.
    nonisolated static func recognize(
        _ id: ItemID,
        pixelSize: PixelSize?,
        history: any HistoryReading,
        recognizer: any TextRecognizing,
        recorder: any ClipRecording
    ) async -> OCRResult {
        let logger = Log.logger(.app)
        if let pixelSize, !OCRService.accepts(pixelSize) {
            logger.info("OCR of item \(id.rawValue, privacy: .public) skipped: over 20 megapixels")
            return .skippedTooLarge
        }
        do {
            let content = try await history.content(for: id)
            guard let image = PasteboardType.imagePreference.lazy.compactMap({ content.firstRepresentation(of: $0)?.data }).first
            else { return .notAnImage }
            guard OCRService.accepts(OCRService.pixelSize(of: image)) else {
                logger.info("OCR of item \(id.rawValue, privacy: .public) skipped: over 20 megapixels or no size")
                return .skippedTooLarge
            }
            let text = try await recognizer.recognize(imageData: image)
            try Task.checkCancellation()
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .noText }
            try await recorder.setOCRText(text, for: id)
            try Task.checkCancellation()
            let document = try await history.searchDocuments().first { $0.id == id }
            logger.info("OCR of item \(id.rawValue, privacy: .public) stored \(text.count, privacy: .public) characters")
            return .stored(document)
        } catch is CancellationError {
            logger.info("OCR of item \(id.rawValue, privacy: .public) cancelled")
            return .cancelled
        } catch {
            logger.error("OCR of item \(id.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            return .failed
        }
    }
}
