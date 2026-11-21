import AppIntents

/// "Get selected clipAny item" (F-60 AC3): the popup's selection while it is open,
/// else the most recent item (I-13).
struct GetSelectedItemIntent: AppIntent {
    static let title: LocalizedStringResource = .init(
        "Get selected clipAny item",
        comment: "Shortcuts action name: returns the text of the item selected in the popup (F-60)."
    )
    static let description = IntentDescription(LocalizedStringResource(
        "Returns the text of the item selected in the open popup, or of the most recent item when the popup is closed.",
        comment: "Shortcuts action description (F-60)."
    ))

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let text = try await AppEnvironment.intentsService().selectedItemText()
        return .result(value: text)
    }
}
