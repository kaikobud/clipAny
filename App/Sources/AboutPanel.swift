import AppKit

/// The standard About panel, with the third-party licence notices as its credits (T-105).
///
/// The notices are the packages' whole licence files, copied unchanged into
/// `ThirdPartyNotices/<identity>.txt` (checked against the resolved packages by
/// `scripts/check-notices.py`).
@MainActor
enum AboutPanel {
    struct Notice: Equatable {
        /// The package's identity in `Package.resolved`.
        let identity: String
        let text: String
    }

    static let heading = String(
        localized: "Third-party software",
        comment: "About panel: heading above the licences of the open-source packages clipAny uses."
    )
    static let introduction = String(
        localized: "clipAny is released under the MIT License. It includes the following open-source software, under these licences.",
        comment: "About panel: the sentence under the third-party heading."
    )

    /// The notices in the app's resources, sorted by identity.
    static func notices(in bundle: Bundle) -> [Notice] {
        let urls = bundle.urls(forResourcesWithExtension: "txt", subdirectory: "ThirdPartyNotices") ?? []
        return urls.compactMap { url in
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            return Notice(identity: url.deletingPathExtension().lastPathComponent, text: text)
        }
        .sorted { $0.identity < $1.identity }
    }

    /// The panel's options: the credits list every notice in full, and the icon is the
    /// app's own icon image. Without it, macOS 27 in Dark Mode puts a placeholder in the
    /// panel, because the icon set has no dark variant (asset catalogs refuse one for Mac
    /// app icons); the system's icon lookup does the same at 64 pt.
    static func options(notices: [Notice], icon: NSImage) -> [NSApplication.AboutPanelOptionKey: Any] {
        [.credits: credits(notices), .applicationIcon: icon]
    }

    /// The app's icon from its asset catalog (every size of the icon set) at the size the
    /// panel uses, 64 pt. A plain image, so no appearance can swap it; the system's icon
    /// if the catalog has none.
    static func appIcon(of bundle: Bundle) -> NSImage {
        let icon = bundle.image(forResource: "AppIcon") ?? NSWorkspace.shared.icon(forFile: bundle.bundlePath)
        icon.size = NSSize(width: 64, height: 64)
        return icon
    }

    static func show() {
        NSApp.orderFrontStandardAboutPanel(options: options(notices: notices(in: .main), icon: appIcon(of: .main)))
    }

    private static func credits(_ notices: [Notice]) -> NSAttributedString {
        let text = NSMutableAttributedString()
        let body: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.labelColor,
        ]
        let title: [NSAttributedString.Key: Any] = [
            .font: NSFont.boldSystemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.labelColor,
        ]
        let licence: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: NSFont.smallSystemFontSize - 1, weight: .regular),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]
        text.append(NSAttributedString(string: heading + "\n", attributes: title))
        text.append(NSAttributedString(string: introduction + "\n", attributes: body))
        for notice in notices {
            text.append(NSAttributedString(string: "\n" + notice.identity + "\n", attributes: title))
            text.append(NSAttributedString(string: notice.text, attributes: licence))
        }
        return text
    }
}
