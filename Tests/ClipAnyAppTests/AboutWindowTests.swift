import AppKit
import Foundation
import Testing
@testable import ClipAnyApp

/// T-105: the About panel shows the licence notice of every third-party package, in
/// full, as its credits.
@MainActor
struct AboutWindowTests {
    @Test func testShowsThirdPartyNotices() throws {
        let notices = AboutPanel.notices(in: .main)
        #expect(!notices.isEmpty)
        let options = AboutPanel.options(notices: notices, icon: AboutPanel.appIcon(of: .main))
        let credits = try #require(options[.credits] as? NSAttributedString).string
        #expect(credits.contains(AboutPanel.heading))
        for notice in notices {
            #expect(!notice.text.isEmpty, "\(notice.identity) has text")
            #expect(credits.contains(notice.identity), "\(notice.identity) is named")
            #expect(credits.contains(notice.text), "\(notice.identity) is shown in full")
        }
    }

    /// About is given the app's own icon image from its asset catalog, so Dark Mode can't
    /// put a placeholder there; it has every size of the icon set.
    @Test func testShowsTheAppIcon() throws {
        let options = AboutPanel.options(notices: [], icon: AboutPanel.appIcon(of: .main))
        let icon = try #require(options[.applicationIcon] as? NSImage)
        #expect(icon.size == NSSize(width: 64, height: 64), "the panel's usual icon size")
        let widths = Set(icon.representations.map(\.pixelsWide))
        #expect(widths.isSuperset(of: [16, 32, 64, 128, 256, 512, 1024]), "pixel widths: \(widths.sorted())")
    }

    /// Every package in `Package.resolved` has its notice in the app, and there is no
    /// notice for a package that isn't resolved.
    @Test func testEveryResolvedDependencyHasANotice() throws {
        let resolved = try RepositoryFiles.resolvedPackageIdentities()
        #expect(resolved == ["grdb.swift", "keyboardshortcuts", "sparkle"])
        #expect(Set(AboutPanel.notices(in: .main).map(\.identity)) == resolved)
    }
}
