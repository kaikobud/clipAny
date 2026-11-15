#if DEBUG
    import AppKit
    import ClipHistory
    import ClipMonitor
    import ClipPopupUI
    import ClipSearch
    import ClipSettings
    import ClipShared
    import os

    /// A DEBUG-only stand-in for the composition root, used by the popup UI tests until
    /// the app is composed (T-038 replaces it). It shows the real popup views over an
    /// in-memory store seeded from `UITestLaunchOptions`; ↩ writes the item to the
    /// UI tests' named pasteboard.
    @MainActor
    final class UITestHarness: PopupActions {
        private let options: UITestLaunchOptions
        private let settings: SettingsStore
        private let showSettings: @MainActor () -> Void
        private var store: HistoryStore?
        private var pasteboard: PasteboardService?
        private var controller: PopupController?
        private let logger = Log.logger(.app)

        init(options: UITestLaunchOptions, settings: SettingsStore, showSettings: @escaping @MainActor () -> Void) {
            self.options = options
            self.settings = settings
            self.showSettings = showSettings
        }

        func start(productName: String) {
            Task {
                do {
                    try await build(productName: productName)
                } catch {
                    logger.error("UI test harness failed: \(String(describing: error), privacy: .public)")
                }
            }
        }

        private func build(productName: String) async throws {
            let store = try HistoryStore.inMemory()
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            for (offset, text) in options.seed.reversed().enumerated() {
                _ = try await store.insertManualText(text, at: start.addingTimeInterval(Double(offset)))
            }
            let index = SearchIndex()
            try await index.replaceAll(store.searchDocuments())
            let name = options.pasteboardName
            pasteboard = PasteboardService {
                SystemPasteboard(name.map { NSPasteboard(name: NSPasteboard.Name($0)) } ?? .general)
            }
            let viewModel = PopupViewModel(
                reader: store, editor: store, search: index, settings: settings, actions: self, clock: ContinuousClock()
            )
            viewModel.start()
            controller = PopupController(
                viewModel: viewModel,
                settings: settings,
                screens: SystemScreenProvider(),
                windows: FrontWindowProvider(),
                tracker: PreviousAppTracker(),
                productName: productName
            )
            self.store = store
            // Let the first summaries arrive before showing the list.
            try await Task.sleep(for: .milliseconds(200))
            if options.opensPopup {
                controller?.open(from: .hotkey)
            }
        }

        // MARK: PopupActions

        func select(_ id: ItemID, gesture _: SelectGesture) async {
            guard let store, let pasteboard else { return }
            do {
                let content = try await store.content(for: id)
                controller?.close(reason: .action)
                _ = await pasteboard.write(content, mode: .full)
            } catch {
                logger.error("UI test harness select failed: \(String(describing: error), privacy: .public)")
            }
        }

        func openSettings() {
            controller?.close(reason: .other)
            showSettings()
        }

        func quit() {
            NSApp.terminate(nil)
        }

        func showAbout() {}
        func confirmClear(_: ClearScope) async -> Bool {
            true
        }

        func copyText(_: String) async {}
        func saveImage(_: ItemID) async {}
        func closePopup() {
            controller?.close(reason: .escape)
        }
    }
#endif
