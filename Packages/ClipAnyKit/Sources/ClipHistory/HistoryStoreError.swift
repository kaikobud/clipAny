import ClipShared

/// Errors from the history store (architecture §6).
public enum HistoryStoreError: Error, Sendable, Equatable {
    /// The database could not be opened or migrated.
    case openFailed(String)
    /// The database was written by a newer clipAny (an unknown migration); it is not opened.
    case migrationFromFuture
    /// `PRAGMA integrity_check` did not report "ok".
    case integrityFailed
    case notFound(ItemID)
    /// A blob file could not be written or read.
    case blobIO(String)
    /// The database or a blob file could not be written: the disk (or the user's quota)
    /// is full (EC-34).
    case diskFull
    /// An edit would make the item identical to another item (F-29 AC2: a merge is refused).
    case duplicateContent(ItemID)
}

extension HistoryStoreError: DuplicateContentReporting {
    public var duplicateItem: ItemID? {
        if case let .duplicateContent(id) = self {
            return id
        }
        return nil
    }
}

extension HistoryStoreError: DiskFullReporting {
    public var isDiskFull: Bool {
        self == .diskFull
    }
}
