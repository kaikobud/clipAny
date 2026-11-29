#if DEBUG
    import AppKit
    import ClipSettings
    import ClipShared
    import Foundation

    /// DEBUG-only launch options for UI tests (ADR-0012 §9). Release builds never read them.
    ///
    /// - `-ClipAnyUITestMode YES`: run against throwaway settings, data and pasteboard.
    /// - `-ClipAnyUITestSeed "a|b|c"`: items to put in the history first, item 1 first.
    /// - `-ClipAnyUITestOpenPopup YES`: open the popup once the history is loaded
    ///   (XCUITest can't reach the status item on macOS 26+, see `LaunchUITests`).
    /// - `-ClipAnyOpenPopupOnLaunch YES`: open the popup at launch, as a hotkey pressed
    ///   as soon as the hotkeys exist would (NFR-19, `StartupPerformanceTests`).
    /// - `-ClipAnyUITestOpenSettings YES`: open Settings at launch.
    /// - `-ClipAnyUITestHistorySize N`: start with "History size" N (clamped as
    ///   Settings clamps it), e.g. so a pre-seeded 1,000-item history isn't evicted to
    ///   the default 200 by the next copy (the T-077 memory test).
    /// - `-ClipAnyUITestAppearance light|dark|highContrastLight|highContrastDark`: the
    ///   app's appearance, whatever the system's is (accessibility audits, T-082).
    /// - `CLIPANY_PASTEBOARD_NAME` (environment): monitor and write this named
    ///   pasteboard instead of the general one, so UI tests never touch the user's clipboard.
    /// - `CLIPANY_DATA_DIR` (environment): the data directory (`AppPaths`).
    /// - `-ClipAnyFakeAccessibility untrusted|trusted`: see `DebugLaunchConfiguration`
    ///   (works with or without UI-test mode).
    struct UITestLaunchOptions: Equatable, Sendable {
        static let modeFlag = "-ClipAnyUITestMode"
        static let seedFlag = "-ClipAnyUITestSeed"
        static let openPopupFlag = "-ClipAnyUITestOpenPopup"
        static let openSettingsFlag = "-ClipAnyUITestOpenSettings"
        static let openAboutFlag = "-ClipAnyUITestOpenAbout"
        static let openPopupOnLaunchFlag = "-ClipAnyOpenPopupOnLaunch"
        static let historySizeFlag = "-ClipAnyUITestHistorySize"
        static let appearanceFlag = "-ClipAnyUITestAppearance"
        static let fakeAccessibilityFlag = "-ClipAnyFakeAccessibility"
        /// `ask` or `deny`: the UI test pasteboard reports that clipboard access state (T-111).
        static let pasteboardAccessFlag = "-ClipAnyUITestPasteboardAccess"
        static let pasteboardEnvironmentKey = "CLIPANY_PASTEBOARD_NAME"
        /// The settings suite UI tests use instead of the app's preferences domain.
        static var settingsSuiteName: String {
            AppConfig.current.bundleIdentifier + ".uitests"
        }

        let isEnabled: Bool
        let seed: [String]
        let opensPopup: Bool
        let opensPopupOnLaunch: Bool
        let opensSettings: Bool
        /// `-ClipAnyUITestOpenAbout YES`: About opens at launch, in UI-test mode only (T-105).
        let opensAbout: Bool
        /// `-ClipAnyUITestHistorySize`: `nil` when absent or not a number.
        let historySize: Int?
        let pasteboardName: String?
        /// `-ClipAnyUITestAppearance`: `nil` when absent or unknown.
        let appearance: Appearance?
        /// `-ClipAnyFakeAccessibility`: `nil` when absent or not `untrusted`/`trusted`.
        let fakeAccessibility: FakeAccessibility?
        /// `-ClipAnyUITestPasteboardAccess`: `nil` when absent or not `ask`/`deny`.
        let pasteboardAccess: PasteboardAccess?

        enum Appearance: String, Equatable, Sendable {
            case light, dark, highContrastLight, highContrastDark

            var name: NSAppearance.Name {
                switch self {
                case .light: .aqua
                case .dark: .darkAqua
                case .highContrastLight: .accessibilityHighContrastAqua
                case .highContrastDark: .accessibilityHighContrastDarkAqua
                }
            }

            /// "Increase contrast" counts as on.
            var increasesContrast: Bool {
                self == .highContrastLight || self == .highContrastDark
            }
        }

        enum FakeAccessibility: String, Equatable, Sendable {
            case untrusted, trusted
        }

        init(arguments: [String], environment: [String: String]) {
            func value(after flag: String) -> String? {
                guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
                return arguments[index + 1]
            }
            func isYes(_ flag: String) -> Bool {
                value(after: flag).map { ["yes", "true", "1"].contains($0.lowercased()) } ?? false
            }
            isEnabled = isYes(Self.modeFlag)
            seed = value(after: Self.seedFlag).map { $0.split(separator: "|").map(String.init) } ?? []
            opensPopup = isYes(Self.openPopupFlag)
            opensPopupOnLaunch = isYes(Self.openPopupOnLaunchFlag)
            opensSettings = isYes(Self.openSettingsFlag)
            opensAbout = isEnabled && isYes(Self.openAboutFlag)
            historySize = value(after: Self.historySizeFlag).flatMap { Int($0) }
            pasteboardName = environment[Self.pasteboardEnvironmentKey].flatMap { $0.isEmpty ? nil : $0 }
            appearance = value(after: Self.appearanceFlag).flatMap { Appearance(rawValue: $0) }
            fakeAccessibility = value(after: Self.fakeAccessibilityFlag).flatMap { FakeAccessibility(rawValue: $0.lowercased()) }
            pasteboardAccess = switch value(after: Self.pasteboardAccessFlag)?.lowercased() {
            case "ask": .ask
            case "deny": .deny
            default: nil
            }
        }

        /// A wiped settings suite, so UI tests start from the defaults (apart from the
        /// options above) and never change the app's own preferences. Tests pass their
        /// own in-memory `defaults` (T-112), so no suite file is created for them.
        @MainActor
        func makeSettingsDefaults(
            suiteName name: String = UITestLaunchOptions.settingsSuiteName,
            defaults given: UserDefaults? = nil
        ) -> UserDefaults {
            let defaults = given ?? UserDefaults(suiteName: name) ?? UserDefaults()
            defaults.removePersistentDomain(forName: name)
            if let historySize {
                SettingsStore(defaults: defaults).historySize = historySize
            }
            return defaults
        }

        static var current: UITestLaunchOptions {
            UITestLaunchOptions(arguments: ProcessInfo.processInfo.arguments, environment: ProcessInfo.processInfo.environment)
        }
    }
#endif
