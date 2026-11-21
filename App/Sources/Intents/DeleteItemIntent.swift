import AppIntents

/// "Delete clipAny item" (F-60 AC4): scrubs the item at a 1-based position.
struct DeleteItemIntent: AppIntent {
    static let title: LocalizedStringResource = .init(
        "Delete clipAny item",
        comment: "Shortcuts action name: deletes a history item by position (F-60)."
    )
    static let description = IntentDescription(LocalizedStringResource(
        "Deletes the history item at a position, 1 being the most recent copy, and erases it from disk.",
        comment: "Shortcuts action description (F-60)."
    ))

    @Parameter(
        title: LocalizedStringResource("Item position", comment: "Shortcuts action parameter: a 1-based position in the history (F-60)."),
        default: 1,
        inclusiveRange: (1, 9999)
    )
    var position: Int

    @MainActor
    func perform() async throws -> some IntentResult {
        try await AppEnvironment.intentsService().deleteItem(atPosition: position)
        return .result()
    }
}
