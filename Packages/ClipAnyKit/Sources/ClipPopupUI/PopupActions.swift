import ClipShared

/// What the popup asks the app to do (architecture §3.9). `App.PopupCoordinator`
/// implements it: it resolves gestures through `ActionResolver` and the `Paster`,
/// runs the clear flows with their confirmation, shows Settings and About, and owns
/// the panel.
@MainActor
public protocol PopupActions: AnyObject {
    /// Copy or paste the item (F-21, F-22, F-23, F-24); the coordinator closes the popup.
    func select(_ id: ItemID, gesture: SelectGesture) async
    func openSettings()
    func quit()
    func showAbout()
    /// Clears the history (F-43, F-30): asks first only if "Confirm before clearing" is
    /// on (AC3), then clears, resynchronises search and closes the popup (AC4). The
    /// popup's chords, its footer and the status menu all come here.
    func clearHistory(_ scope: ClearScope) async
    /// OCR "Copy text" (F-18 AC2): puts `text`, recognised in image item `id`, on
    /// the pasteboard as clipAny's own write of that item; the popup closes.
    func copyText(_ text: String, from id: ItemID) async
    /// F-68: saves image item `id` as a PNG through the save panel, which suggests
    /// `suggestedName`. Not an image: nothing happens.
    func saveImage(_ id: ItemID, suggestedName: String) async
    /// Closes the popup without touching the pasteboard (Esc, F-34; after clearing, F-43 AC4).
    func closePopup()
}
