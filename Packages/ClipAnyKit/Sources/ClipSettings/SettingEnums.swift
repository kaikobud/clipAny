import ClipShared

/// F-15 search mode setting (mirrors `ClipSearch.SearchMode`, which ClipSettings can't import).
public enum SearchModeSetting: String, Sendable, CaseIterable {
    case exact, fuzzy, regex, mixed
}

/// F-11 "Popup at".
public enum PopupPositionSetting: String, Sendable, CaseIterable {
    case cursor, menuBarIcon, windowCenter, screenCenter, lastPosition
}

/// F-12: the active screen (the one with the mouse) or a specific display.
public enum ScreenChoice: Hashable, Sendable {
    case active
    case display(UInt32)

    /// `"active"` or `"display:<CGDirectDisplayID>"`.
    public var storageString: String {
        switch self {
        case .active: "active"
        case let .display(id): "display:\(id)"
        }
    }

    public init?(storageString: String) {
        if storageString == "active" {
            self = .active
            return
        }
        let prefix = "display:"
        guard storageString.hasPrefix(prefix), let id = UInt32(storageString.dropFirst(prefix.count)) else {
            return nil
        }
        self = .display(id)
    }
}

/// F-16 match highlighting.
public enum HighlightStyle: String, Sendable, CaseIterable {
    case bold, italic, underline, colour
}

/// F-47 status item glyphs (clipAny's own template images). Declared here rather
/// than in ClipMenuBar because `SettingsStore` stores it and ClipMenuBar depends on
/// ClipSettings, not the other way round.
public enum MenuBarIconStyle: String, Sendable, CaseIterable {
    case clipAny, clipboard, paperclip, stack

    /// The asset catalog name of the style's glyph (clipAny's own designs).
    public var assetName: String {
        switch self {
        case .clipAny: "MenuBarClipAny"
        case .clipboard: "MenuBarClipboard"
        case .paperclip: "MenuBarPaperclip"
        case .stack: "MenuBarStack"
        }
    }

    /// An SF Symbol used when the asset isn't available (package tests have no asset catalog).
    public var fallbackSymbolName: String {
        switch self {
        case .clipAny: "doc.on.clipboard"
        case .clipboard: "clipboard"
        case .paperclip: "paperclip"
        case .stack: "square.stack"
        }
    }
}

/// F-17 "Show search field".
public enum SearchFieldVisibility: String, Sendable, CaseIterable {
    case always, duringSearch
}
