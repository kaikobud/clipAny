import AppKit
import ClipHistory
import ClipShared

/// The history couldn't be opened at launch (architecture §6).
struct StoreOpenFailure: Sendable, Equatable {
    enum Reason: Sendable, Equatable {
        /// `integrity_check` failed, or the database couldn't be opened or migrated.
        case damaged
        /// Written by a newer clipAny: never reset or changed (§4.6).
        case fromNewerVersion
    }

    let reason: Reason
    /// Whether "Reset history" is offered: a damaged database on disk, not yet reset
    /// in this launch.
    let canReset: Bool

    init(error: any Error, hasDataDirectory: Bool, alreadyReset: Bool) {
        reason = (error as? HistoryStoreError) == .migrationFromFuture ? .fromNewerVersion : .damaged
        canReset = reason == .damaged && hasDataDirectory && !alreadyReset
    }
}

/// What the user chose after a failed open.
enum StoreFailureChoice: Sendable, Equatable {
    /// Scrub the database and blobs (the Erase all data path), then start an empty history.
    case resetHistory
    case quit
}

/// The alert for a failed open: "Reset History" (when offered) or "Quit".
enum StoreFailureAlert {
    @MainActor
    static func choose(_ failure: StoreOpenFailure, productName: String) -> StoreFailureChoice {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = String(
            localized: "\(productName) couldn’t open its history.",
            comment: "Alert title. The argument is the app name."
        )
        switch failure.reason {
        case .fromNewerVersion:
            alert.informativeText = String(
                localized: "This history comes from a newer version of \(productName). Quit, then install that version.",
                comment: "Alert detail when the history database comes from a newer app version. The argument is the app name."
            )
        case .damaged where failure.canReset:
            alert.informativeText = String(
                localized: "The history database is damaged. Reset History erases it securely and starts empty; Quit changes nothing.",
                comment: "Alert detail when the history database is damaged and can be reset."
            )
        case .damaged:
            alert.informativeText = String(
                localized: "Your history wasn’t changed. Quit, then open the app again.",
                comment: "Alert detail when the history database can't be opened."
            )
        }
        if failure.canReset {
            alert.addButton(withTitle: String(
                localized: "Reset History",
                comment: "Alert button: securely erase the damaged history and start an empty one."
            ))
        }
        alert.addButton(withTitle: String(
            localized: "Quit \(productName)",
            comment: "Menu bar menu item that quits the app. The argument is the app name."
        ))
        NSApp.activate()
        let response = alert.runModal()
        return failure.canReset && response == .alertFirstButtonReturn ? .resetHistory : .quit
    }
}
