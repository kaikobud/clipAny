import AppKit
import ClipShared
import Observation
import os
import SwiftUI

/// The explanation sheet's state (ADR-0014 §4): why clipAny needs Accessibility, a
/// "Grant access…" button (the only prompt site besides turning on "Paste
/// automatically", NFR-12), and a trust check every second for up to two minutes
/// that switches to "Access granted".
@MainActor
@Observable
final class AccessibilityExplainerModel {
    static let pollInterval: Duration = .seconds(1)
    static let pollTimeout: Duration = .seconds(120)

    private(set) var isGranted = false
    private(set) var isPolling = false

    @ObservationIgnored private let accessibility: any AccessibilityPermissionProviding
    @ObservationIgnored private let clock: any Clock<Duration>
    @ObservationIgnored private(set) var pollTask: Task<Void, Never>?
    @ObservationIgnored var onClose: (() -> Void)?
    #if DEBUG
        /// DEBUG UI tests: the spy's prompt count, shown as an accessibility value.
        @ObservationIgnored var debugPromptCount: (() -> Int)?
        private(set) var debugPromptCountValue = 0
    #endif

    init(accessibility: any AccessibilityPermissionProviding, clock: any Clock<Duration>) {
        self.accessibility = accessibility
        self.clock = clock
    }

    /// The sheet is shown: re-check trust and poll for changes.
    func didShow() {
        isGranted = accessibility.isTrusted
        refreshDebugCount()
        startPolling()
    }

    /// "Grant access…": the system prompt, for this user action only (ADR-0014 (b)).
    func grantAccess() {
        accessibility.requestSystemPrompt(reason: .userClickedGrantAccess)
        refreshDebugCount()
        startPolling()
    }

    /// "Not now" / "Done".
    func close() {
        stopPolling()
        onClose?()
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
        isPolling = false
    }

    private func startPolling() {
        guard !isGranted else { return }
        pollTask?.cancel()
        isPolling = true
        let clock = clock
        pollTask = Task { [weak self] in
            var elapsed = Duration.zero
            while elapsed < Self.pollTimeout, !Task.isCancelled {
                do {
                    try await clock.sleep(for: Self.pollInterval)
                } catch {
                    return
                }
                elapsed += Self.pollInterval
                guard let self else { return }
                if accessibility.isTrusted {
                    isGranted = true
                    break
                }
            }
            self?.isPolling = false
        }
    }

    private func refreshDebugCount() {
        #if DEBUG
            debugPromptCountValue = debugPromptCount?() ?? 0
        #endif
    }
}

/// The small activating window that explains the permission after a paste action
/// failed for lack of it (ADR-0014 §4, F-22 AC2, EC-29). The item is already on the
/// clipboard.
@MainActor
final class AccessibilityExplainerWindow {
    let model: AccessibilityExplainerModel
    let window: NSWindow
    private let activate: @MainActor () -> Void
    private let logger = Log.logger(.permissions)

    init(
        accessibility: any AccessibilityPermissionProviding,
        clock: any Clock<Duration>,
        productName: String,
        activate: @escaping @MainActor () -> Void
    ) {
        model = AccessibilityExplainerModel(accessibility: accessibility, clock: clock)
        self.activate = activate
        let hosting = NSHostingController(rootView: AccessibilityExplainerView(model: model, productName: productName))
        window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled, .closable]
        window.title = String(localized: "Accessibility access", comment: "Title of the window explaining the Accessibility permission.")
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.setAccessibilityIdentifier("accessibilityExplainer")
        model.onClose = { [weak self] in self?.window.orderOut(nil) }
    }

    convenience init(_ dependencies: AppDependencies, productName: String) {
        self.init(
            accessibility: dependencies.accessibility,
            clock: dependencies.explainerClock,
            productName: productName,
            activate: dependencies.activateApp
        )
    }

    var isVisible: Bool {
        window.isVisible
    }

    func show() {
        logger.info("explaining the Accessibility permission (a paste was copied only)")
        model.didShow()
        if !window.isVisible {
            window.center()
        }
        activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    func close() {
        model.close()
    }
}

/// The explainer's content.
struct AccessibilityExplainerView: View {
    @Bindable var model: AccessibilityExplainerModel
    let productName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label {
                Text(model.isGranted ? grantedTitle : title)
                    .font(.headline)
                    .accessibilityIdentifier(model.isGranted ? "accessGrantedLabel" : "explainerTitle")
            } icon: {
                Image(systemName: model.isGranted ? "checkmark.seal.fill" : "hand.raised.fill")
                    .foregroundStyle(model.isGranted ? Color.green : Color.accentColor)
                    .accessibilityHidden(true)
            }
            Text(model.isGranted ? grantedDetail : detail)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                if model.isGranted {
                    Button(String(localized: "Done", comment: "Button that closes the Accessibility explanation."), action: model.close)
                        .keyboardShortcut(.defaultAction)
                        .accessibilityIdentifier("explainerDoneButton")
                } else {
                    Button(
                        String(localized: "Not now", comment: "Button that closes the Accessibility explanation without asking."),
                        action: model.close
                    )
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("notNowButton")
                    Button(
                        String(localized: "Grant access…", comment: "Button that shows the system Accessibility prompt (ADR-0014)."),
                        action: model.grantAccess
                    )
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("grantAccessButton")
                }
            }
            #if DEBUG
                // DEBUG UI tests read the spy's prompt count here; transparent, never in Release.
                Text(verbatim: "\(model.debugPromptCountValue)")
                    .font(.caption2)
                    .foregroundStyle(.clear)
                    .accessibilityIdentifier("debugPromptCount")
            #endif
        }
        .padding(20)
        .frame(width: 420)
    }

    private var title: String {
        String(localized: "Allow \(productName) to paste for you", comment: "Explainer title. The argument is the app name.")
    }

    private var detail: String {
        String(
            localized: """
            The item is on the clipboard: press ⌘V to paste it yourself. To paste it for you, \
            \(productName) needs Accessibility access, which lets it send ⌘V to the app you were using. \
            It doesn't read your screen or your keystrokes.
            """,
            comment: "Explainer text. The argument is the app name."
        )
    }

    private var grantedTitle: String {
        String(localized: "Access granted", comment: "Explainer title once Accessibility is granted.")
    }

    private var grantedDetail: String {
        String(localized: "Pasting works now. Choose the item again to paste it.", comment: "Explainer text once Accessibility is granted.")
    }
}
