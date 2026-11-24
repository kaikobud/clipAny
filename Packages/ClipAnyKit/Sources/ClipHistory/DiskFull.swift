import Foundation
import GRDB
import SQLite3

/// Recognises a full disk behind the errors of the database, the blob files and the
/// file manager (EC-34): `SQLITE_FULL`, `ENOSPC` and `EDQUOT`.
enum DiskFull {
    static func isCode(_ code: Int32) -> Bool {
        code == ENOSPC || code == EDQUOT
    }

    /// - Parameter systemErrno: the system error behind an SQLite I/O error (SQLite turns
    ///   `ENOSPC` into `SQLITE_FULL`, but reports an exceeded quota as an I/O error).
    static func isCause(of error: any Error, systemErrno: Int32 = 0) -> Bool {
        if let error = error as? HistoryStoreError {
            return error == .diskFull
        }
        if let error = error as? DatabaseError {
            return error.resultCode == .SQLITE_FULL || (error.resultCode == .SQLITE_IOERR && isCode(systemErrno))
        }
        let error = error as NSError
        if error.domain == NSPOSIXErrorDomain {
            return isCode(Int32(truncatingIfNeeded: error.code))
        }
        if error.domain == NSCocoaErrorDomain, error.code == NSFileWriteOutOfSpaceError {
            return true
        }
        return (error.userInfo[NSUnderlyingErrorKey] as? NSError).map { isCause(of: $0) } ?? false
    }
}

extension HistoryStore {
    /// `error`, or ``HistoryStoreError/diskFull`` when a full disk is behind it.
    func diskFullOr(_ error: any Error) async -> any Error {
        var systemErrno: Int32 = 0
        if let error = error as? DatabaseError, error.resultCode == .SQLITE_IOERR {
            systemErrno = await (try? writer.writeWithoutTransaction { sqlite3_system_errno($0.sqliteConnection) }) ?? 0
        }
        return DiskFull.isCause(of: error, systemErrno: systemErrno) ? HistoryStoreError.diskFull : error
    }
}
