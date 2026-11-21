import AppIntents

/// "Get clipAny item" (F-60 AC1): the text of the item at a 1-based position.
struct GetItemIntent: AppIntent {
    static let title: LocalizedStringResource = .init(
        "Get clipAny item",
        comment: "Shortcuts action name: returns the text of a history item by position (F-60)."
    )
    static let description = IntentDescription(LocalizedStringResource(
        "Returns the text of the history item at a position, 1 being the most recent copy.",
        comment: "Shortcuts action description (F-60)."
    ))

    @Parameter(
        title: LocalizedStringResource("Item position", comment: "Shortcuts action parameter: a 1-based position in the history (F-60)."),
        default: 1,
        inclusiveRange: (1, 9999)
    )
    var position: Int

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let text = try await AppEnvironment.intentsService().itemText(atPosition: position)
        return .result(value: text)
    }
}
