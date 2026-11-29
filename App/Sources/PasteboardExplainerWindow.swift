import AppKit
import ClipShared
import SwiftUI

/// The one-time window that explains, before clipAny first reads the clipboard, why a
/// clipboard manager reads it (T-111). Shown only while macOS reports "Default" and
/// `pasteboardExplainerShown` is off. It has no close button: "Continue" is the only
/// way on, and recording starts then. It doesn't activate clipAny, so the app in front
/// keeps its focus until the user clicks.
@MainActor
final class PasteboardExplainerWindow {
    let window: NSWindow
    private let onContinue: @MainActor () -> Void
    private let logger = Log.logger(.permissions)

    init(onContinue: @escaping @MainActor () -> Void) {
        self.onContinue = onContinue
        window = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        window.title = String(
            localized: "Clipboard access",
            comment: "Title of the window explaining why clipAny reads the clipboard (T-111)."
        )
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.setAccessibilityIdentifier("pasteboardExplainer")
        window.contentViewController = NSHostingController(rootView: PasteboardExplainerView { [weak self] in
            self?.continueRecording()
        })
    }

    var isShown: Bool {
        window.isVisible
    }

    func show() {
        guard !window.isVisible else { return }
        logger.info("explaining why clipAny reads the clipboard (macOS reports Default)")
        window.center()
        window.orderFrontRegardless()
    }

    /// "Continue": the window goes and recording may start.
    func continueRecording() {
        window.orderOut(nil)
        onContinue()
    }

    /// Hides the window without continuing (tests, quitting).
    func close() {
        window.orderOut(nil)
    }
}

/// The explainer's content.
struct PasteboardExplainerView: View {
    let onContinue: @MainActor () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label {
                Text(String(
                    localized: "Why clipAny reads the clipboard",
                    comment: "Heading of the window explaining clipboard access (T-111)."
                ))
                .font(.headline)
            } icon: {
                Image(systemName: "doc.on.clipboard")
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
            }
            Text(String(
                localized: """
                clipAny keeps a history of what you copy. \
                To do that it reads each copy when you make it, and keeps it only on this Mac.
                """,
                comment: "Explanation of why a clipboard manager reads the clipboard (T-111)."
            ))
            .fixedSize(horizontal: false, vertical: true)
            Text(String(
                localized: """
                macOS will ask once whether clipAny may read the clipboard. \
                To keep the history running, choose Always Allow for clipAny in System Settings › Privacy & Security.
                """,
                comment: "Explanation of macOS's clipboard access alert and the setting to choose (T-111)."
            ))
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(
                    String(localized: "Continue", comment: "Button that closes the clipboard explanation and starts recording (T-111)."),
                    action: onContinue
                )
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("pasteboardExplainerContinue")
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}
