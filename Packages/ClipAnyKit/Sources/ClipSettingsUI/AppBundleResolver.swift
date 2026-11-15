import AppKit
import UniformTypeIdentifiers

/// Turns a picked `.app` into the bundle identifier the ignore list stores (F-38).
public struct AppBundleResolver: Sendable {
    public init() {}

    /// The app's `CFBundleIdentifier`, or `nil` if `url` isn't an app bundle.
    public func bundleIdentifier(ofAppAt url: URL) -> String? {
        guard url.pathExtension == "app",
              let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist", isDirectory: false)),
              let identifier = info["CFBundleIdentifier"] as? String,
              !identifier.isEmpty
        else { return nil }
        return identifier
    }

    /// The installed app's name for a bundle identifier, else the identifier.
    @MainActor
    public func displayName(forBundleIdentifier identifier: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier) else { return identifier }
        return FileManager.default.displayName(atPath: url.path)
    }

    /// The app picker: apps only, starting in /Applications. The user can navigate
    /// anywhere, including ~/Applications (F-38 AC2).
    @MainActor
    public static func configure(_ panel: NSOpenPanel) {
        panel.allowedContentTypes = [.applicationBundle]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.treatsFilePackagesAsDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.prompt = String(localized: "Ignore", comment: "App picker button: adds the chosen apps to the ignore list.")
        panel.message = String(localized: "Choose the apps to add to the list.", comment: "App picker message.")
    }
}
