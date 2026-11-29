#if DEBUG
    import AppKit
    import ClipHistory
    import ClipHotkeys
    import ClipMonitor
    import ClipPaster
    import ClipPermissions
    import ClipPopupUI
    import ClipSettings
    import ClipShared
    import ClipUpdates
    import Foundation

    /// DEBUG-only replacements for the production services (ADR-0012 §9).
    ///
    /// - **UI tests** (`-ClipAnyUITestMode YES`): a wiped settings suite, the store in
    ///   `CLIPANY_DATA_DIR` (or a temporary directory), the named pasteboard from
    ///   `CLIPANY_PASTEBOARD_NAME` (never the general one), no global hotkeys, no
    ///   notifications, an updater that never starts or checks.
    /// - **Test host** (the app hosting `ClipAnyAppTests`): a wiped settings suite, an
    ///   in-memory store, a private pasteboard, no global hotkeys, no notifications,
    ///   an updater that never starts or checks and a never-trusted
    ///   `SpyAccessibilityPermission`, so hosted tests never touch the user's history,
    ///   preferences, clipboard, notifications, network or Accessibility (TCC) state.
    /// - **Fake Accessibility** (`-ClipAnyFakeAccessibility untrusted|trusted`, alone or
    ///   with UI-test mode): `SpyAccessibilityPermission` with that trust instead of
    ///   AX, and a key poster that never posts, so neither a prompt nor a CGEvent can
    ///   reach the system (ADR-0014 §6). Prompt requests are only counted.
    struct DebugLaunchConfiguration {
        enum Mode: Equatable {
            case uiTests(UITestLaunchOptions)
            case testHost
            /// Production services except Accessibility and key posting.
            case fakeAccessibilityOnly
        }

        let mode: Mode
        let fakeAccessibility: UITestLaunchOptions.FakeAccessibility?
        let environment: [String: String]

        /// Environment keys Xcode sets in a process that hosts XCTest bundles.
        static let testHostEnvironmentKeys = ["XCTestConfigurationFilePath", "XCTestBundlePath", "XCTestSessionIdentifier"]

        static func current(
            arguments: [String] = ProcessInfo.processInfo.arguments,
            environment: [String: String] = ProcessInfo.processInfo.environment
        ) -> DebugLaunchConfiguration? {
            let options = UITestLaunchOptions(arguments: arguments, environment: environment)
            let fake = options.fakeAccessibility
            if options.isEnabled {
                return DebugLaunchConfiguration(mode: .uiTests(options), fakeAccessibility: fake, environment: environment)
            }
            if testHostEnvironmentKeys.contains(where: { environment[$0] != nil }) {
                return DebugLaunchConfiguration(mode: .testHost, fakeAccessibility: fake ?? .untrusted, environment: environment)
            }
            if fake != nil {
                return DebugLaunchConfiguration(mode: .fakeAccessibilityOnly, fakeAccessibility: fake, environment: environment)
            }
            return nil
        }

        @MainActor
        func dependencies() -> AppDependencies {
            var dependencies = switch mode {
            case let .uiTests(options): uiTestDependencies(options)
            case .testHost: testHostDependencies()
            case .fakeAccessibilityOnly:
                AppDependencies.production(defaults: .standard, defaultsDomain: AppConfig.current.bundleIdentifier, config: .current)
            }
            if let fakeAccessibility {
                let spy = SpyAccessibilityPermission(trusted: fakeAccessibility == .trusted)
                dependencies.accessibility = spy
                dependencies.keyPoster = NonPostingKeyPoster()
                dependencies.debugPromptCount = { spy.promptRequests.count }
            }
            return dependencies
        }

        @MainActor
        private func uiTestDependencies(_ options: UITestLaunchOptions) -> AppDependencies {
            let config = AppConfig.current
            var dependencies = AppDependencies.production(
                defaults: options.makeSettingsDefaults(),
                defaultsDomain: UITestLaunchOptions.settingsSuiteName,
                config: config
            )
            let dataDirectory = environment[AppPaths.dataDirectoryEnvironmentKey]
                .flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
                ?? FileManager.default.temporaryDirectory.appendingPathComponent("clipany-uitest-\(UUID().uuidString)", isDirectory: true)
            let paths = AppPaths.rooted(at: dataDirectory)
            dependencies.dataPaths = { paths }
            dependencies.openStore = { try await HistoryStore.openOnDisk(paths: paths) }
            // A relaunch would start the app outside UI-test mode, on the user's data.
            dependencies.relaunch = Self.skipRelaunch
            let pasteboardName = options.pasteboardName ?? "\(config.bundleIdentifier).uitests.\(UUID().uuidString)"
            let access = options.pasteboardAccess
            dependencies.pasteboard = { SystemPasteboard(NSPasteboard(name: NSPasteboard.Name(pasteboardName)), fixedAccess: access) }
            dependencies.pasteboardText = { NSPasteboard(name: NSPasteboard.Name(pasteboardName)).string(forType: .string) }
            Self.keepHotkeysUnregistered(&dependencies)
            dependencies.notifications = NoNotifications()
            dependencies.makeUpdater = { InertUpdateController() }
            dependencies.seed = options.seed
            dependencies.opensPopupWhenReady = options.opensPopup
            dependencies.opensPopupOnLaunch = options.opensPopupOnLaunch
            if options.appearance?.increasesContrast == true {
                dependencies.increaseContrast = { true }
            }
            if let log = LaunchSignpostLog.current(environment: environment) {
                dependencies.launchMark = { log.mark($0) }
                dependencies.launchValue = { log.value($0, $1) }
            }
            // A person using the Mac while UI tests run (a click or an app switch)
            // must not close the popup under a test. The product behaviour is
            // covered by PopupPanelTests and PopupCoordinatorTests.
            dependencies.closesPopupOnFocusLoss = false
            return dependencies
        }

        @MainActor
        private func testHostDependencies() -> AppDependencies {
            let config = AppConfig.current
            let suiteName = config.bundleIdentifier + ".testhost"
            let defaults = UserDefaults(suiteName: suiteName) ?? UserDefaults()
            defaults.removePersistentDomain(forName: suiteName)
            var dependencies = AppDependencies.production(defaults: defaults, defaultsDomain: suiteName, config: config)
            dependencies.openStore = { try HistoryStore.inMemory() }
            dependencies.dataPaths = nil
            dependencies.relaunch = Self.skipRelaunch
            let pasteboardName = "\(config.bundleIdentifier).testhost.\(UUID().uuidString)"
            dependencies.pasteboard = { SystemPasteboard(NSPasteboard(name: NSPasteboard.Name(pasteboardName))) }
            dependencies.pasteboardText = { NSPasteboard(name: NSPasteboard.Name(pasteboardName)).string(forType: .string) }
            Self.keepHotkeysUnregistered(&dependencies)
            dependencies.notifications = NoNotifications()
            dependencies.makeUpdater = { InertUpdateController() }
            return dependencies
        }
    }

    @MainActor
    extension DebugLaunchConfiguration {
        /// No handlers, and no Carbon registration either: KeyboardShortcuts registers a
        /// name's default (⇧⌘C) when it first stores it, which would take the key from
        /// every app while the tests run.
        private static func keepHotkeysUnregistered(_ dependencies: inout AppDependencies) {
            dependencies.startsHotkeys = false
            dependencies.hotkeyRegistry.unregister(HotkeyName.allCases)
        }

        /// Test modes never start another instance: it would run outside the test
        /// mode, on the user's real data, preferences and clipboard.
        static func skipRelaunch() async {
            Log.logger(.app).notice("test mode: relaunch after Erase all data skipped")
        }
    }

    /// Never posts: with a fake "trusted" state, a real CGEvent could reach the
    /// system without real trust (ADR-0014 §3). It only logs.
    struct NonPostingKeyPoster: KeyEventPosting {
        func post(_ stroke: KeyStroke) throws {
            Log.logger(.paster).debug("fake Accessibility: not posting key code \(stroke.keyCode, privacy: .public)")
        }
    }
#endif
