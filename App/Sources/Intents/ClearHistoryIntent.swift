import AppIntents

/// "Clear clipAny history" (F-60 AC2): removes the unpinned items; pins stay.
struct ClearHistoryIntent: AppIntent {
    static let title: LocalizedStringResource = .init(
        "Clear clipAny history",
        comment: "Shortcuts action name: clears the unpinned history (F-60)."
    )
    static let description = IntentDescription(LocalizedStringResource(
        "Removes every item that isn’t pinned, and erases them from disk. Pinned items stay.",
        comment: "Shortcuts action description (F-60)."
    ))

    @MainActor
    func perform() async throws -> some IntentResult {
        try await AppEnvironment.intentsService().clearHistory()
        return .result()
    }
}
