import ClipShared

// MARK: Save image (F-68)

extension PopupViewModel {
    /// ⌘S as a pin's key: in an image preview it saves the image; otherwise the pin on
    /// S is pasted as before (F-28).
    func saveImageOrSelectPin(_ key: PinKey) async {
        if key.rawValue == "S", await saveShownImage() {
            return
        }
        await selectPin(key)
    }

    /// Asks the app to save the image the preview shows; `false` when it shows none.
    @discardableResult
    func saveShownImage() async -> Bool {
        guard preview.canSaveImage, let id = preview.item, let name = preview.suggestedImageFileName else { return false }
        await actions?.saveImage(id, suggestedName: name)
        return true
    }
}
