#if DEBUG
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
        static let openPopupOnLaunchFlag = "-ClipAnyOpenPopupOnLaunch"
        static let fakeAccessibilityFlag = "-ClipAnyFakeAccessibility"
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
        let pasteboardName: String?
        /// `-ClipAnyFakeAccessibility`: `nil` when absent or not `untrusted`/`trusted`.
        let fakeAccessibility: FakeAccessibility?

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
            pasteboardName = environment[Self.pasteboardEnvironmentKey].flatMap { $0.isEmpty ? nil : $0 }
            fakeAccessibility = value(after: Self.fakeAccessibilityFlag).flatMap { FakeAccessibility(rawValue: $0.lowercased()) }
        }

        /// A wiped settings suite, so UI tests start from the defaults and never
        /// change the app's own preferences.
        func makeSettingsDefaults() -> UserDefaults {
            let name = Self.settingsSuiteName
            let defaults = UserDefaults(suiteName: name) ?? UserDefaults()
            defaults.removePersistentDomain(forName: name)
            return defaults
        }

        static var current: UITestLaunchOptions {
            UITestLaunchOptions(arguments: ProcessInfo.processInfo.arguments, environment: ProcessInfo.processInfo.environment)
        }
    }
#endif
