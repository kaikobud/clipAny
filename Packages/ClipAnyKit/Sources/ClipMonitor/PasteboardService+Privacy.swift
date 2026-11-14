import ClipShared

/// The read-layer half of NFR-11 (architecture §7): a copy carrying a privacy
/// marker is rejected from its **type list alone**. `snapshot` calls this before
/// its first `data(itemIndex:type:)` call, so the marked content is never read into
/// memory, never reaches `ClipBuilder` or the store, and only the marker's name is
/// logged.
extension PasteboardService {
    /// `.skippedPrivate` if any item carries a privacy marker; `nil` otherwise.
    func privacySkip(types: Set<String>) -> SnapshotResult? {
        guard let marker = CaptureFilter.privacyMarker(in: types) else { return nil }
        logger.info("skipped a copy marked \(marker, privacy: .public)")
        return .skippedPrivate(marker: marker)
    }
}
