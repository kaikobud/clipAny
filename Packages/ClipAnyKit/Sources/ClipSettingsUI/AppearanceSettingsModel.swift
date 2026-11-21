import AppKit
import ClipSettings
import ClipShared
import Observation

/// A connected display, as the "Screen" menu lists it (F-12).
public struct ConnectedDisplay: Sendable, Equatable {
    /// `CGDirectDisplayID`.
    public let id: UInt32
    public let name: String

    public init(id: UInt32, name: String) {
        self.id = id
        self.name = name
    }

    /// The displays connected now (`NSScreen`).
    @MainActor
    public static func current() -> [ConnectedDisplay] {
        NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            return ConnectedDisplay(id: number.uint32Value, name: screen.localizedName)
        }
    }
}

/// One entry of the "Screen" menu.
public struct ScreenOption: Hashable, Sendable {
    public let choice: ScreenChoice
    public let title: String
}

/// Settings › Appearance (requirements §5): "Popup at" (F-11), "Screen" (F-12),
/// "Highlight matches" (F-16), "Show search field" (F-17), "Pinned items" (F-27)
/// and the preview's auto-open (F-31); the other Appearance settings arrive in
/// later tasks.
@MainActor
@Observable
public final class AppearanceSettingsModel {
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let displays: @MainActor () -> [ConnectedDisplay]

    /// - Parameter displays: the connected displays, for the "Screen" menu.
    public init(settings: SettingsStore, displays: @escaping @MainActor () -> [ConnectedDisplay] = ConnectedDisplay.current) {
        self.settings = settings
        self.displays = displays
    }

    // MARK: Popup position (F-11, F-12)

    /// "Popup at": Cursor by default.
    public var popupPosition: PopupPositionSetting {
        get { settings.popupPosition }
        set { settings.popupPosition = newValue }
    }

    /// "Screen": the active screen (the one with the mouse) by default, or a display.
    public var popupScreen: ScreenChoice {
        get { settings.popupScreen }
        set { settings.popupScreen = newValue }
    }

    /// The display choice applies to "Screen centre" and "Last position" only (F-12).
    public var usesScreenChoice: Bool {
        popupPosition == .screenCenter || popupPosition == .lastPosition
    }

    /// "Active screen", then each connected display by name. A chosen display that
    /// is disconnected stays listed (the popup uses the active screen meanwhile).
    public var screenOptions: [ScreenOption] {
        let connected = displays()
        var options = [ScreenOption(
            choice: .active,
            title: String(localized: "Active screen", comment: "Settings › Appearance › Screen: the display with the mouse pointer (F-12).")
        )]
        options += connected.map { ScreenOption(choice: .display($0.id), title: $0.name) }
        if case let .display(id) = popupScreen, !connected.contains(where: { $0.id == id }) {
            options.append(ScreenOption(
                choice: .display(id),
                title: String(
                    localized: "Disconnected display (using the active screen)",
                    comment: "Settings › Appearance › Screen: the chosen display isn't connected (F-12)."
                )
            ))
        }
        return options
    }

    /// The "Popup at" menu's title for each position.
    public static func title(of position: PopupPositionSetting) -> String {
        switch position {
        case .cursor: String(localized: "Mouse pointer", comment: "Settings › Appearance › Popup at: where the mouse is (F-11).")
        case .menuBarIcon: String(
                localized: "Menu bar icon",
                comment: "Settings › Appearance: the status item (Popup at, F-11; the icon style picker, F-47)."
            )
        case .windowCenter: String(
                localized: "Centre of the active window",
                comment: "Settings › Appearance › Popup at: centred on the frontmost window (F-11)."
            )
        case .screenCenter: String(localized: "Centre of the screen", comment: "Settings › Appearance › Popup at (F-11).")
        case .lastPosition: String(localized: "Last position", comment: "Settings › Appearance › Popup at: where it was last (F-11).")
        }
    }

    /// "Pinned items" (F-27): at the top by default, or at the bottom.
    public var pinPlacement: PinPlacement {
        get { settings.pinPlacement }
        set { settings.pinPlacement = newValue }
    }

    /// The "Pinned items" menu's title for each placement.
    public static func title(of placement: PinPlacement) -> String {
        switch placement {
        case .top: String(localized: "At the top", comment: "Settings › Appearance › Pinned items: above the history (F-27).")
        case .bottom: String(localized: "At the bottom", comment: "Settings › Appearance › Pinned items: below the history (F-27).")
        }
    }

    // MARK: Menu bar (F-46, F-47)

    /// "Show menu bar icon": on by default (F-46).
    public var showMenuBarIcon: Bool {
        get { settings.showMenuBarIcon }
        set { settings.showMenuBarIcon = newValue }
    }

    /// "Menu bar icon": the clipAny glyph by default (F-47).
    public var menuBarIconStyle: MenuBarIconStyle {
        get { settings.menuBarIconStyle }
        set { settings.menuBarIconStyle = newValue }
    }

    /// "Show recent copy in menu bar": off by default (F-48).
    public var showRecentCopy: Bool {
        get { settings.showRecentCopy }
        set { settings.showRecentCopy = newValue }
    }

    /// Its length in characters (default 20), clamped to 5…60.
    public var recentCopyLength: Int {
        get { settings.recentCopyLength }
        set { settings.recentCopyLength = newValue }
    }

    public static let recentCopyLengthRange = SettingsDefaults.recentCopyLengthRange

    /// The "Menu bar icon" menu's title for each style.
    public static func title(of style: MenuBarIconStyle) -> String {
        switch style {
        case .clipAny: String(localized: "Standard", comment: "Settings › Appearance › Menu bar icon: the app's own default glyph (F-47).")
        case .clipboard: String(localized: "Clipboard", comment: "Settings › Appearance › Menu bar icon: a clipboard glyph (F-47).")
        case .paperclip: String(localized: "Paperclip", comment: "Settings › Appearance › Menu bar icon: a paperclip glyph (F-47).")
        case .stack: String(localized: "Stack", comment: "Settings › Appearance › Menu bar icon: a stack-of-cards glyph (F-47).")
        }
    }

    /// The style's glyph for the menu: the app's asset (a template image), or a
    /// system symbol where there is no asset catalog.
    public static func image(of style: MenuBarIconStyle) -> NSImage? {
        let image = NSImage(named: style.assetName)
            ?? NSImage(systemSymbolName: style.fallbackSymbolName, accessibilityDescription: title(of: style))
        image?.isTemplate = true
        return image
    }

    // MARK: List rows (F-32, F-50)

    /// "Maximum visible rows" (F-50): 0 = unlimited (the default, the saved popup
    /// size applies), else 3…100. Stepping down from 3 gives 0; stepping up from 0
    /// gives 3 (1 and 2 aren't allowed).
    public var maxVisibleRows: Int {
        get { settings.maxVisibleRows }
        set {
            let lowest = SettingsDefaults.maxVisibleRowsRange.lowerBound
            if newValue > 0, newValue < lowest {
                settings.maxVisibleRows = settings.maxVisibleRows == 0 ? lowest : 0
            } else {
                settings.maxVisibleRows = newValue
            }
        }
    }

    /// The stepper's range: 0 (unlimited) to 100.
    public static let maxVisibleRowsRange = 0 ... SettingsDefaults.maxVisibleRowsRange.upperBound

    /// The stepper's label.
    public var maxVisibleRowsTitle: String {
        maxVisibleRows == 0
            ? String(
                localized: "Maximum visible rows: unlimited",
                comment: "Settings: the popup shows as many rows as fit its size (F-50)."
            )
            : String(
                localized: "Maximum visible rows: \(maxVisibleRows)",
                comment: "Settings: the popup is this many rows tall. The argument is a number, 3 to 100 (F-50)."
            )
    }

    /// "Show app icons": off by default (F-32 AC2).
    public var showAppIcons: Bool {
        get { settings.showAppIcons }
        set { settings.showAppIcons = newValue }
    }

    // MARK: Row rendering (F-06, F-51, F-52)

    /// "Image height": the tallest image row in points (default 40), clamped to
    /// 16…200 (F-51). An open popup redraws at once (F-51 AC2).
    public var imageHeight: Int {
        get { settings.imageHeight }
        set { settings.imageHeight = newValue }
    }

    public static let imageHeightRange = SettingsDefaults.imageHeightRange
    public static let imageHeightStep = 4

    /// "Show special symbols": off by default (F-52). Applies to every item, old
    /// and new, when rows are drawn (F-52 AC2).
    public var showSpecialSymbols: Bool {
        get { settings.showSpecialSymbols }
        set { settings.showSpecialSymbols = newValue }
    }

    /// "Show HEX colour swatch": on by default (F-06).
    public var showHexSwatch: Bool {
        get { settings.showHexSwatch }
        set { settings.showHexSwatch = newValue }
    }

    // MARK: Preview (F-31)

    /// "Open the preview automatically": on by default.
    public var previewAutoOpen: Bool {
        get { settings.previewAutoOpen }
        set { settings.previewAutoOpen = newValue }
    }

    /// The auto-open delay in milliseconds (default 1,500), clamped to 200…10,000.
    public var previewDelayMs: Int {
        get { settings.previewDelayMs }
        set { settings.previewDelayMs = newValue }
    }

    /// The delay stepper's range and step.
    public static let previewDelayRange = SettingsDefaults.previewDelayMsRange
    public static let previewDelayStep = 100

    /// "Highlight matches": Bold by default.
    public var highlightStyle: HighlightStyle {
        get { settings.highlightStyle }
        set { settings.highlightStyle = newValue }
    }

    /// "Show search field" (F-17): Always by default, or only during search.
    public var searchFieldVisibility: SearchFieldVisibility {
        get { settings.searchFieldVisibility }
        set { settings.searchFieldVisibility = newValue }
    }

    // MARK: Header and footer (F-53)

    /// "Show title (header)": on by default. Hidden, the search field still shows
    /// and has focus (F-53 AC2).
    public var showHeader: Bool {
        get { settings.showHeader }
        set { settings.showHeader = newValue }
    }

    /// "Show footer": on by default. Hidden, its shortcuts still work (F-53 AC1).
    public var showFooter: Bool {
        get { settings.showFooter }
        set { settings.showFooter = newValue }
    }

    /// The "Show search field" menu's title for each choice.
    public static func title(of visibility: SearchFieldVisibility) -> String {
        switch visibility {
        case .always: String(localized: "Always", comment: "Settings › Appearance › Show search field: always shown (F-17).")
        case .duringSearch: String(
                localized: "During search",
                comment: "Settings › Appearance › Show search field: shown once you type (F-17)."
            )
        }
    }

    /// The menu's title for each style.
    public static func title(of style: HighlightStyle) -> String {
        switch style {
        case .bold: String(localized: "Bold", comment: "Settings › Appearance: a highlight style (F-16).")
        case .italic: String(localized: "Italic", comment: "Settings › Appearance: a highlight style (F-16).")
        case .underline: String(localized: "Underline", comment: "Settings › Appearance: a highlight style (F-16).")
        case .colour: String(
                localized: "Colour",
                comment: "Colour: the kind of a history item (VoiceOver) and a highlight style, a yellow background (F-16)."
            )
        }
    }
}
