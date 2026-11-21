import AppIntents

/// The F-60 actions as App Shortcuts, so they show in Shortcuts and Spotlight
/// without setup. Every phrase names the app (`.applicationName`).
struct ClipAnyShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: GetSelectedItemIntent(),
            phrases: ["Get the selected item from \(.applicationName)"],
            shortTitle: LocalizedStringResource("Get the selected item", comment: "App Shortcut title (F-60)."),
            systemImageName: "doc.on.clipboard"
        )
        AppShortcut(
            intent: GetItemIntent(),
            phrases: ["Get an item from \(.applicationName)"],
            shortTitle: LocalizedStringResource("Get an item", comment: "App Shortcut title (F-60)."),
            systemImageName: "list.number"
        )
        AppShortcut(
            intent: DeleteItemIntent(),
            phrases: ["Delete an item from \(.applicationName)"],
            shortTitle: LocalizedStringResource("Delete an item", comment: "App Shortcut title (F-60)."),
            systemImageName: "trash"
        )
        AppShortcut(
            intent: ClearHistoryIntent(),
            phrases: ["Clear \(.applicationName) history"],
            shortTitle: LocalizedStringResource("Clear unpinned history", comment: "App Shortcut title (F-60)."),
            systemImageName: "clear"
        )
    }
}
