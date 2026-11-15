import ClipShared
import CoreGraphics

/// What the status item asks the app to do (architecture §3.10). `App.PopupCoordinator`
/// implements it.
@MainActor
public protocol StatusItemActions: AnyObject {
    /// A plain click: open the popup below the icon (F-13). `anchor` is the button's
    /// screen frame.
    func statusItemPrimaryClick(anchor: CGRect)
    /// ⌥-click: pause or resume recording (F-41 AC1).
    func statusItemOptionClick()
    /// ⌥⇧-click: ignore the next copy (F-41 AC2).
    func statusItemOptionShiftClick()
    /// The menu's "Clear History" and "Clear All History" (F-43): the same clear path
    /// as the popup's chords and footer.
    func clearHistory(_ scope: ClearScope) async
    func openSettings()
    func quit()
}
