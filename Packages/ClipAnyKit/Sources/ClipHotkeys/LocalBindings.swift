import ClipShared

/// The customisable in-popup shortcuts and the assigned pin keys, as a snapshot
/// for `LocalShortcutMatcher` (F-25 AC2, F-26, F-28, F-31).
public struct LocalBindings: Sendable, Equatable {
    public var delete: LocalShortcut?
    public var togglePin: LocalShortcut?
    public var togglePreview: LocalShortcut?
    /// The keys of the pins that have one (F-28 AC4: a pin with "None" has none).
    public var pinKeys: Set<PinKey>

    public init(delete: LocalShortcut?, togglePin: LocalShortcut?, togglePreview: LocalShortcut?, pinKeys: Set<PinKey> = []) {
        self.delete = delete
        self.togglePin = togglePin
        self.togglePreview = togglePreview
        self.pinKeys = pinKeys
    }

    /// ⌥⌫ delete, ⌥P pin, ⌃Space preview, no pin keys.
    public static let defaults = LocalBindings(
        delete: HotkeyName.deleteItem.defaultShortcut.map(LocalShortcut.init),
        togglePin: HotkeyName.pinItem.defaultShortcut.map(LocalShortcut.init),
        togglePreview: HotkeyName.togglePreview.defaultShortcut.map(LocalShortcut.init)
    )

    /// The recorded shortcuts, each falling back to its default when none is stored.
    /// (KeyboardShortcuts keeps no default for local names, see `HotkeyName.libraryDefault`,
    /// so a cleared recorder means "the default".)
    @MainActor
    public static func current(registry: any HotkeyRegistry, pinKeys: Set<PinKey>) -> LocalBindings {
        func shortcut(_ name: HotkeyName) -> LocalShortcut? {
            (registry.shortcut(for: name) ?? name.defaultShortcut).map(LocalShortcut.init)
        }
        return LocalBindings(
            delete: shortcut(.deleteItem),
            togglePin: shortcut(.pinItem),
            togglePreview: shortcut(.togglePreview),
            pinKeys: pinKeys
        )
    }
}
