import ClipSettings
import ClipShared
import CoreGraphics
import Testing

@MainActor
struct SettingsDefaultsTests {
    /// Requirements §5, row by row, for every setting `SettingsStore` stores.
    static let documented: [SettingsKey: SettingValue] = [
        // General
        .historyCycling: .bool(true), // History cycling: On (A)
        .searchMode: .string("exact"), // Search mode: Exact (A)
        .autoPaste: .bool(false), // Paste automatically: Off
        .alwaysPastePlain: .bool(false), // Always paste without formatting: Off (A)
        .notificationsEnabled: .bool(false), // Notifications on copy/select: Off (A)
        // Storage
        .saveText: .bool(true), // Save: Text: On
        .saveImages: .bool(true), // Save: Images: On (A)
        .saveFiles: .bool(true), // Save: Files: On (A)
        .historySize: .int(200), // History size: 200
        .sortOrder: .string("lastCopied"), // Sort by: Last copied
        .maxItemSizeMB: .int(50), // Maximum item size: 50 MB (A)
        .oversizeBehaviour: .string("skip"), // ... Skip (A)
        .expiryEnabled: .bool(false), // Delete unpinned items older than: Off
        .expiryDays: .int(30), // ... 30 days
        // Appearance
        .popupPosition: .string("cursor"), // Popup at: Cursor
        .popupScreen: .string("active"), // Screen: Active screen
        .pinPlacement: .string("top"), // Pin position: Top
        .imageHeight: .int(40), // Image height: 40 pt (A)
        .maxVisibleRows: .int(0), // Maximum visible rows: 0 = unlimited (A)
        .previewAutoOpen: .bool(true), // Preview auto-open: On (A)
        .previewDelayMs: .int(1500), // Preview delay: 1500 (A)
        .highlightStyle: .string("bold"), // Highlight matches: Bold (A)
        .showSpecialSymbols: .bool(false), // Show special symbols: Off (A)
        .showHexSwatch: .bool(true), // Show HEX colour swatch: On (A)
        .showAppIcons: .bool(false), // Show app icons: Off
        .showMenuBarIcon: .bool(true), // Show menu bar icon: On
        .menuBarIconStyle: .string("clipAny"), // Menu bar icon: clipAny glyph
        .showRecentCopy: .bool(false), // Show recent copy in menu bar: Off
        .recentCopyLength: .int(20), // ... 20 chars (A)
        .searchFieldVisibility: .string("always"), // Show search field: Always
        .showHeader: .bool(true), // Show title (header): On
        .showFooter: .bool(true), // Show footer: On
        .popupFrame: .geometry(nil), // Popup size: set by resizing (450 × 500 until then)
        .lastPopupOrigin: .geometry(nil), // "Last position" has no origin until the first close
        // Ignore
        .ignoredApps: .strings([]), // Applications: Empty
        .appFilterMode: .string("ignoreListed"), // Mode: Ignore listed apps
        .ignoredTypes: .strings([ // Pasteboard types (editable): the README markers
            "com.agilebits.onepassword",
            "com.typeit4me.clipping",
            "de.petermaurer.TransientPasteboardType",
            "Pasteboard generator type",
            "net.antelle.keeweb",
        ]),
        .ignoreRemoteDevices: .bool(false), // Ignore copies from other devices: Off
        .ignoredRegexes: .strings([]), // Regular expressions: Empty
        // Advanced
        .paused: .bool(false), // Pause recording: Off
        .clearOnQuit: .bool(false), // Clear history on quit: Off (A)
        .clearSystemClipboardOnClear: .bool(false), // Clear system clipboard when clearing history: Off (A)
        .confirmBeforeClearing: .bool(true), // Confirm before clearing: On
        .checkIntervalMs: .int(500), // Clipboard check interval: 500
        .pasteboardExplainerShown: .bool(false), // Clipboard privacy explainer shown: Off (hidden, T-111)
    ]

    /// §5 rows that are not `SettingsStore` keys, and who owns them instead.
    static let ownedElsewhere: [String: String] = [
        "Launch at login": "SMAppService status (LoginItemControlling, ADR-0008)",
        "Check for updates automatically": "Sparkle's SUEnableAutomaticChecks (UpdateControlling)",
        "Open popup shortcut": "KeyboardShortcuts (ADR-0007)",
        "Paste previous item shortcut": "KeyboardShortcuts (ADR-0007)",
        "Delete item shortcut": "KeyboardShortcuts (ADR-0007)",
        "Pin item shortcut": "KeyboardShortcuts (ADR-0007)",
        "Protect item shortcut": "KeyboardShortcuts (ADR-0007; F-67, added to §5 on 2026-11-26)",
        "Preview shortcut": "KeyboardShortcuts (ADR-0007)",
        "Database size on disk": "read-only, HistoryReading.databaseSizeBytes",
        "Export… / Import…": "buttons (F-62)",
        "Pin list": "the history database (pins)",
        "Snippets group": "the history database (F-64)",
        "Pasteboard types (always, read-only)": "CaptureRules.alwaysIgnoredTypes",
        "Erase all data…": "button (NFR-10)",
    ]

    @Test func testEveryKeyHasDocumentedDefault() {
        #expect(Set(Self.documented.keys) == Set(SettingsKey.allCases))
        #expect(Self.ownedElsewhere.count == 14)

        let suite = TestDefaults()
        defer { suite.remove() }
        let store = SettingsStore(defaults: suite.defaults)
        for key in SettingsKey.allCases {
            #expect(SettingsDefaults.value(for: key) == Self.documented[key], "default of \(key)")
            #expect(store.value(for: key) == Self.documented[key], "fresh store value of \(key)")
        }
        #expect(SettingsDefaults.popupSize == CGSize(width: 450, height: 500))
    }

    @Test func testKeysAreUnique() {
        let raw = SettingsKey.allCases.map(\.rawValue)
        #expect(Set(raw).count == raw.count)
    }
}
