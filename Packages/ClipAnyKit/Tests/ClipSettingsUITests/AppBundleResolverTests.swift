import AppKit
import Foundation
import Testing
@testable import ClipSettingsUI

/// Fake `.app` bundles under a throwaway home folder.
struct TemporaryApps {
    let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("clipany-apps-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    /// `<root>/Applications/<name>.app` with an Info.plist.
    func makeApp(named name: String, bundleIdentifier: String) throws -> URL {
        let app = root.appendingPathComponent("Applications/\(name).app", isDirectory: true)
        let contents = app.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let info: NSDictionary = ["CFBundleIdentifier": bundleIdentifier, "CFBundleName": name, "CFBundlePackageType": "APPL"]
        try info.write(to: contents.appendingPathComponent("Info.plist"))
        return app
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }
}

@MainActor
struct AppBundleResolverTests {
    /// F-38 AC2: an app in ~/Applications (here a throwaway home) resolves to its bundle id.
    @Test func testResolvesBundleIDFromHomeApplicationsApp() throws {
        let home = try TemporaryApps()
        defer { home.remove() }
        let app = try home.makeApp(named: "Home Tool", bundleIdentifier: "com.example.hometool")
        #expect(app.path.contains("/Applications/Home Tool.app"))

        let resolver = AppBundleResolver()
        #expect(resolver.bundleIdentifier(ofAppAt: app) == "com.example.hometool")
        #expect(resolver.bundleIdentifier(ofAppAt: home.root) == nil, "a folder is not an app")
        #expect(resolver.bundleIdentifier(ofAppAt: app.appendingPathComponent("Contents")) == nil)
    }

    /// The picker accepts apps only, starts in /Applications and doesn't restrict where
    /// the user navigates (so ~/Applications is reachable).
    @Test func testPickerShowsAppsStartingInApplications() {
        let panel = NSOpenPanel()
        AppBundleResolver.configure(panel)
        #expect(panel.allowedContentTypes == [.applicationBundle])
        #expect(panel.canChooseFiles)
        #expect(!panel.canChooseDirectories)
        #expect(!panel.treatsFilePackagesAsDirectories)
        #expect(panel.directoryURL?.path == "/Applications")
    }
}
