/// What `Paster.perform` did (architecture §3.7).
public enum PasteOutcome: Sendable, Equatable {
    /// The item is on the pasteboard; nothing was posted (a copy, or an abandoned paste).
    case copied
    /// The item is on the pasteboard and ⌘V was posted to the frontmost app.
    case pasted
    /// The item is on the pasteboard, but no ⌘V was posted because clipAny isn't
    /// trusted for Accessibility. The caller shows the explanation sheet (ADR-0014 §4).
    case copiedNeedsAccessibility
    /// Nothing was written: every file of the item was moved or deleted (EC-03). The
    /// caller says so.
    case filesMissing
    /// Nothing was written: a newer action, or the popup opening again, came while the
    /// item's files were still being checked.
    case abandoned
}

/// Paster failures (architecture §6). Logged, never shown: the item is still copied.
public enum PasteError: Error, Sendable, Equatable {
    case eventCreationFailed
}
