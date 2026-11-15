import ClipShared

/// What the popup asks the app to do (architecture §3.9). `App.PopupCoordinator`
/// implements it: it resolves gestures through `ActionResolver` and the `Paster`,
/// shows confirmations, Settings and About, and owns the panel.
@MainActor
public protocol PopupActions: AnyObject {
    /// Copy or paste the item (F-21, F-22, F-23, F-24); the coordinator closes the popup.
    func select(_ id: ItemID, gesture: SelectGesture) async
    func openSettings()
    func quit()
    func showAbout()
    /// Whether to go ahead with clearing (asks only if "Confirm before clearing" is on, F-43 AC3).
    func confirmClear(_ scope: ClearScope) async -> Bool
    /// OCR "Copy text" (F-18 AC2).
    func copyText(_ text: String) async
    /// F-68.
    func saveImage(_ id: ItemID) async
    /// Closes the popup without touching the pasteboard (Esc, F-34; after clearing, F-43 AC4).
    func closePopup()
}
