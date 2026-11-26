import ClipShared
import Foundation
import GRDB

extension HistoryStore: HistoryReading {
    /// The current summaries, then a fresh array after every committed change that
    /// alters them (a `ValueObservation`, ADR-0001). Cancelling the consumer stops it.
    public func summaryChanges(sort: ClipShared.SortOrder) -> AsyncThrowingStream<[ClipSummary], any Error> {
        let observation = ValueObservation
            .tracking { database in try SummaryQuery.fetchAll(database, sort: sort) }
            .removeDuplicates()
        let writer = writer
        return AsyncThrowingStream { continuation in
            let cancellable = observation.start(
                in: writer,
                scheduling: .task,
                onError: { continuation.finish(throwing: $0) },
                onChange: { continuation.yield($0) }
            )
            continuation.onTermination = { _ in cancellable.cancel() }
        }
    }

    /// F-60 / I-13: the 1-based position in the unpinned-first order (unpinned items
    /// in `sort` order, then pins), regardless of pin placement. Snippets don't count (F-64).
    public func summary(at position: Int, sort: ClipShared.SortOrder) async throws -> ClipSummary? {
        guard position >= 1 else { return nil }
        return try await writer.read { database in
            let unpinned = try SummaryQuery.fetchUnpinned(database, sort: sort, limit: 1, offset: position - 1)
            if let summary = unpinned.first {
                return summary
            }
            let count = "SELECT COUNT(*) FROM item WHERE isPinned = 0 AND \(SummaryQuery.history)"
            let unpinnedCount = try Int.fetchOne(database, sql: count) ?? 0
            return try SummaryQuery.fetchPinned(database, limit: 1, offset: position - 1 - unpinnedCount).first
        }
    }

    /// The bytes on disk: the database with its `-wal` / `-shm`, plus the blobs (F-35).
    /// In memory: the database pages plus the blobs.
    public func databaseSizeBytes() async throws -> Int64 {
        let blobBytes = try await blobs.totalSize()
        guard let paths else {
            let pages = try await writer.read { database in
                let count = try Int64.fetchOne(database, sql: "PRAGMA page_count") ?? 0
                let size = try Int64.fetchOne(database, sql: "PRAGMA page_size") ?? 0
                return count * size
            }
            return pages + blobBytes
        }
        let files = ["", "-wal", "-shm"].map { paths.databaseURL.path + $0 }
        let databaseBytes = files.reduce(Int64(0)) { total, path in
            let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.int64Value ?? 0
            return total + size
        }
        return databaseBytes + blobBytes
    }
}
