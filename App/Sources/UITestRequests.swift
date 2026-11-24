#if DEBUG
    import AppKit
    import ClipSettingsUI
    import ClipShared
    import Foundation

    /// DEBUG UI-test mode only: lets the running UI test ask the app to show the
    /// popup or Settings again (ADR-0012 §9), and the memory test (T-077) to close the
    /// popup and toggle its preview in an app process of its own.
    ///
    /// The popup opens once at launch (`-ClipAnyUITestOpenPopup`), but a person using
    /// the Mac can still take the screen while the app starts, and XCUITest can't
    /// click the status item on macOS 26+. `UITestApp` then posts one of these
    /// distributed notifications, once, with a logged reason. The notification's
    /// object is the test's own pasteboard name, so only the app launched by that test
    /// reacts; nothing else in the system can trigger it.
    @MainActor
    final class UITestRequests {
        static let openPopup = Notification.Name("com.clipany.uitests.openPopup")
        static let openSettings = Notification.Name("com.clipany.uitests.openSettings")
        /// Closes the popup as Esc would (NFR-04's "popup closed after one open").
        static let closePopup = Notification.Name("com.clipany.uitests.closePopup")
        /// Toggles the preview of the selected row (⌃Space, F-31), for EC-02.
        static let togglePreview = Notification.Name("com.clipany.uitests.togglePreview")
        /// Reports a copy that could not be saved because the disk is full (EC-34); no
        /// test fills a real disk.
        static let reportDiskFull = Notification.Name("com.clipany.uitests.reportDiskFull")
        /// Settings on `tab`.
        static func openSettings(on tab: SettingsTab) -> Notification.Name {
            Notification.Name("com.clipany.uitests.openSettings.\(tab.rawValue)")
        }

        private let center = DistributedNotificationCenter.default()
        private var observers: [any NSObjectProtocol] = []
        private let logger = Log.logger(.app)

        /// Starts listening for requests addressed to `token`. `log`: what the popup
        /// and its preview then showed, and that the popup closed, for `MemoryFootprintTests`.
        init(token: String, environment: AppEnvironment, log: LaunchSignpostLog? = LaunchSignpostLog.current()) {
            observers.append(center.addObserver(forName: Self.openPopup, object: token, queue: .main) { [weak environment] _ in
                MainActor.assumeIsolated {
                    guard let environment, !environment.popup.isOpen else { return }
                    Log.logger(.app).notice("UI test asked to open the popup again")
                    environment.popup.open(from: .hotkey)
                    environment.markPopupCommit(mark: { log?.mark($0) }, value: { log?.value($0, $1) })
                }
            })
            observers.append(center.addObserver(forName: Self.closePopup, object: token, queue: .main) { [weak environment] _ in
                MainActor.assumeIsolated {
                    guard let environment, environment.popup.isOpen else { return }
                    Log.logger(.app).notice("test asked to close the popup")
                    environment.popup.close(reason: .escape)
                    if !environment.popup.isOpen {
                        log?.mark("popupClosed")
                    }
                }
            })
            observers.append(center.addObserver(forName: Self.togglePreview, object: token, queue: .main) { [weak environment] _ in
                MainActor.assumeIsolated {
                    guard let environment, environment.popup.isOpen else { return }
                    Log.logger(.app).notice("test asked to toggle the preview")
                    environment.viewModel.preview.toggle()
                    if let log {
                        environment.markPreviewCommit(mark: { log.mark($0) }, value: { log.value($0, $1) })
                    }
                }
            })
            observers.append(center.addObserver(forName: Self.reportDiskFull, object: token, queue: .main) { [weak environment] _ in
                MainActor.assumeIsolated {
                    Log.logger(.app).notice("UI test reported a full disk")
                    Task { await environment?.capture.handle(.diskFull) }
                }
            })
            observers.append(center.addObserver(forName: Self.openSettings, object: token, queue: .main) { [weak environment] _ in
                MainActor.assumeIsolated {
                    Log.logger(.app).notice("UI test asked to show Settings again")
                    environment?.settingsWindow.show()
                }
            })
            // Settings on a given tab: regression checks use it to put Settings on
            // another tab than the one under test. The tab is in the name because macOS
            // drops the user info of distributed notifications from sandboxed senders,
            // and the XCUITest runner is sandboxed.
            for tab in SettingsTab.allCases {
                observers
                    .append(center.addObserver(forName: Self.openSettings(on: tab), object: token, queue: .main) { [weak environment] _ in
                        MainActor.assumeIsolated {
                            Log.logger(.app).notice("UI test asked to show Settings on \(tab.rawValue, privacy: .public)")
                            environment?.settingsWindow.show(tab: tab)
                        }
                    })
            }
            logger.debug("UI-test requests enabled")
        }

        func stop() {
            for observer in observers {
                center.removeObserver(observer)
            }
            observers = []
        }
    }
#endif
