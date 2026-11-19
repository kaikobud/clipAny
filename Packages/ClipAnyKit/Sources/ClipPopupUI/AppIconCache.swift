import AppKit

/// The icons of source apps (F-32 AC2), looked up once per bundle identifier and
/// kept for the app's lifetime (a few dozen apps at most). An app that isn't
/// installed is remembered too, so it is looked up only once.
@MainActor
public final class AppIconCache {
    /// Finds an app's icon by its bundle identifier.
    public typealias Loader = @MainActor (String) -> NSImage?

    /// The point size rows and the preview draw icons at.
    public static let iconSize = NSSize(width: 16, height: 16)

    private var icons: [String: NSImage] = [:]
    private var missing: Set<String> = []
    private let loader: Loader

    /// - Parameter loader: Launch Services and `NSWorkspace` by default.
    public init(loader: @escaping Loader = AppIconCache.workspaceIcon) {
        self.loader = loader
    }

    /// The icon of the app with `bundleID`; `nil` without an id or when no such app
    /// is installed.
    public func icon(forBundleID bundleID: String?) -> NSImage? {
        guard let bundleID, !bundleID.isEmpty else { return nil }
        if let icon = icons[bundleID] {
            return icon
        }
        guard !missing.contains(bundleID) else { return nil }
        guard let icon = loader(bundleID) else {
            missing.insert(bundleID)
            return nil
        }
        icons[bundleID] = icon
        return icon
    }

    /// `NSWorkspace.icon(forFile:)` of the app `urlForApplication(withBundleIdentifier:)` finds.
    public static func workspaceIcon(_ bundleID: String) -> NSImage? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icon.size = iconSize
        return icon
    }
}
