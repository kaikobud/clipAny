import AppKit
import Testing
@testable import ClipPopupUI

/// Source-app icons, looked up once per bundle identifier (F-32 AC2).
@MainActor
struct AppIconCacheTests {
    @Test func testIconLoadedOncePerBundleID() {
        var loads: [String] = []
        let cache = AppIconCache { bundleID in
            loads.append(bundleID)
            return bundleID == "com.example.missing" ? nil : NSImage(size: NSSize(width: 16, height: 16))
        }

        let first = cache.icon(forBundleID: "com.apple.Safari")
        let second = cache.icon(forBundleID: "com.apple.Safari")
        #expect(first != nil)
        #expect(first === second, "the same image, from the cache")
        #expect(cache.icon(forBundleID: "com.apple.TextEdit") != nil)
        #expect(cache.icon(forBundleID: "com.example.missing") == nil)
        #expect(cache.icon(forBundleID: "com.example.missing") == nil, "a missing app is remembered")
        #expect(cache.icon(forBundleID: nil) == nil)
        #expect(cache.icon(forBundleID: "") == nil)

        #expect(loads == ["com.apple.Safari", "com.apple.TextEdit", "com.example.missing"])
    }

    /// The real lookup finds an installed app (Finder is always there) at the row's
    /// icon size, and nothing for an unknown identifier.
    @Test func testWorkspaceLookup() {
        let finder = AppIconCache.workspaceIcon("com.apple.finder")
        #expect(finder?.size == AppIconCache.iconSize)
        #expect(AppIconCache.workspaceIcon("com.clipany.tests.no-such-app") == nil)
    }
}
