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
    import Foundation

    /// DEBUG-only replacements for the production services (ADR-0012 §9).
    ///
    /// - **UI tests** (`-ClipAnyUITestMode YES`): a wiped settings suite, the store in
    ///   `CLIPANY_DATA_DIR` (or a temporary directory), the named pasteboard from
    ///   `CLIPANY_PASTEBOARD_NAME` (never the general one), no global hotkeys.
    /// - **Test host** (the app hosting `ClipAnyAppTests`): a wiped settings suite, an
    ///   in-memory store, a private pasteboard, no global hotkeys and a never-trusted
    ///   `SpyAccessibilityPermission`, so hosted tests never touch the user's history,
    ///   preferences, clipboard or Accessibility (TCC) state.
    struct DebugLaunchConfiguration {
        enum Mode: Equatable {
            case uiTests(UITestLaunchOptions)
            case testHost
        }

        let mode: Mode

        /// Environment keys Xcode sets in a process that hosts XCTest bundles.
        static let testHostEnvironmentKeys = ["XCTestConfigurationFilePath", "XCTestBundlePath", "XCTestSessionIdentifier"]

        static func current(
            arguments: [String] = ProcessInfo.processInfo.arguments,
            environment: [String: String] = ProcessInfo.processInfo.environment
        ) -> DebugLaunchConfiguration? {
            let options = UITestLaunchOptions(arguments: arguments, environment: environment)
            if options.isEnabled {
                return DebugLaunchConfiguration(mode: .uiTests(options))
            }
            if testHostEnvironmentKeys.contains(where: { environment[$0] != nil }) {
                return DebugLaunchConfiguration(mode: .testHost)
            }
            return nil
        }

        @MainActor
        func dependencies() -> AppDependencies {
            switch mode {
            case let .uiTests(options): uiTestDependencies(options)
            case .testHost: testHostDependencies()
            }
        }

        @MainActor
        private func uiTestDependencies(_ options: UITestLaunchOptions) -> AppDependencies {
            let config = AppConfig.current
            var dependencies = AppDependencies.production(defaults: options.makeSettingsDefaults(), config: config)
            let dataDirectory = ProcessInfo.processInfo.environment[AppPaths.dataDirectoryEnvironmentKey]
                .flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
                ?? FileManager.default.temporaryDirectory.appendingPathComponent("clipany-uitest-\(UUID().uuidString)", isDirectory: true)
            dependencies.openStore = {
                try await HistoryStore.openOnDisk(paths: AppPaths.rooted(at: dataDirectory))
            }
            let pasteboardName = options.pasteboardName ?? "\(config.bundleIdentifier).uitests.\(UUID().uuidString)"
            dependencies.pasteboard = { SystemPasteboard(NSPasteboard(name: NSPasteboard.Name(pasteboardName))) }
            dependencies.startsHotkeys = false
            dependencies.seed = options.seed
            dependencies.opensPopupWhenReady = options.opensPopup
            return dependencies
        }

        @MainActor
        private func testHostDependencies() -> AppDependencies {
            let config = AppConfig.current
            let suiteName = config.bundleIdentifier + ".testhost"
            let defaults = UserDefaults(suiteName: suiteName) ?? UserDefaults()
            defaults.removePersistentDomain(forName: suiteName)
            var dependencies = AppDependencies.production(defaults: defaults, config: config)
            dependencies.openStore = { try HistoryStore.inMemory() }
            let pasteboardName = "\(config.bundleIdentifier).testhost.\(UUID().uuidString)"
            dependencies.pasteboard = { SystemPasteboard(NSPasteboard(name: NSPasteboard.Name(pasteboardName))) }
            dependencies.accessibility = SpyAccessibilityPermission(trusted: false)
            dependencies.startsHotkeys = false
            return dependencies
        }
    }
#endif
