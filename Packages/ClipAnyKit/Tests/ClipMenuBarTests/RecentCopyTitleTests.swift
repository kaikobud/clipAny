import AppKit
import ClipSettings
import ClipShared
import Foundation
import Testing
@testable import ClipMenuBar

/// The recent copy next to the menu bar icon (F-48), on a private status bar.
@MainActor
@Suite(.serialized)
struct RecentCopyTitleTests {
    private static let lorem = "Lorem ipsum dolor sit amet, consectetur"

    /// Status item actions that do nothing.
    @MainActor
    final class NoActions: StatusItemActions {
        func statusItemPrimaryClick(anchor _: CGRect) {}
        func statusItemOptionClick() {}
        func statusItemOptionShiftClick() {}
        func clearHistory(_: ClearScope) async {}
        func openSettings() {}
        func quit() {}
    }

    /// A controller on a private status bar with throwaway settings.
    @MainActor
    final class Fixture {
        let suiteName = "test-\(UUID().uuidString)"
        let settings: SettingsStore
        let actions = NoActions()
        let item: StatusItemController

        init() {
            settings = SettingsStore(defaults: UserDefaults(suiteName: suiteName) ?? UserDefaults())
            item = StatusItemController(settings: settings, actions: actions, statusBar: NSStatusBar(), productName: "clipAny")
        }

        deinit {
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }

        func settle() async {
            for _ in 0 ..< 10 {
                await Task.yield()
            }
        }

        func remove() {
            item.remove()
        }
    }

    private static func summary(_ kind: ItemKind, title: String) -> ClipSummary {
        ClipSummary(id: ItemID(1), kind: kind, title: title, firstCopiedAt: Date(), lastCopiedAt: Date(), byteSize: 10)
    }

    /// F-48 AC1: with the option on, copying "Lorem ipsum dolor sit amet, consectetur"
    /// shows the icon plus the first 20 characters and "…". A short text shows whole.
    @Test func testTruncatesTo20WithEllipsis() async {
        #expect(RecentCopyTitle.display(Self.lorem, enabled: true, length: 20) == "Lorem ipsum dolor si…")
        #expect(RecentCopyTitle.display("short", enabled: true, length: 20) == "short")
        #expect(RecentCopyTitle.display(String(repeating: "x", count: 20), enabled: true, length: 20) == String(repeating: "x", count: 20))
        #expect(RecentCopyTitle.display("👍🏽👍🏽👍🏽", enabled: true, length: 2) == "👍🏽👍🏽…", "characters, not code units")

        let fixture = Fixture()
        defer { fixture.remove() }
        fixture.settings.showRecentCopy = true
        await fixture.settle()
        fixture.item.setRecentCopy(Self.lorem)

        #expect(fixture.item.shownRecentCopy == "Lorem ipsum dolor si…")
        let button = fixture.item.statusItem?.button
        #expect(button?.image != nil, "the icon stays")
        #expect(button?.imagePosition == .imageLeading)
        #expect(fixture.item.statusItem?.length == NSStatusItem.variableLength)
    }

    /// The length setting (5…60, default 20) is applied, also live.
    @Test func testLengthSettingRespected() async {
        #expect(RecentCopyTitle.display(Self.lorem, enabled: true, length: 5) == "Lorem…")
        let fixture = Fixture()
        defer { fixture.remove() }
        #expect(fixture.settings.recentCopyLength == 20)
        fixture.settings.showRecentCopy = true
        fixture.item.setRecentCopy(Self.lorem)

        fixture.settings.recentCopyLength = 11
        await fixture.settle()
        #expect(fixture.item.shownRecentCopy == "Lorem ipsum…")
        fixture.settings.recentCopyLength = 1
        await fixture.settle()
        #expect(fixture.settings.recentCopyLength == 5, "clamped")
        #expect(fixture.item.shownRecentCopy == "Lorem…")
        fixture.settings.recentCopyLength = 100
        await fixture.settle()
        #expect(fixture.settings.recentCopyLength == 60)
        #expect(fixture.item.shownRecentCopy == Self.lorem)
    }

    /// Off (the default): only the icon, whatever was copied; turning it on shows the
    /// current copy at once, and off again removes it.
    @Test func testOffShowsIconOnly() async {
        #expect(RecentCopyTitle.display(Self.lorem, enabled: false, length: 20) == nil)
        let fixture = Fixture()
        defer { fixture.remove() }
        #expect(!fixture.settings.showRecentCopy)
        fixture.item.setRecentCopy(Self.lorem)
        #expect(fixture.item.shownRecentCopy == nil)
        #expect(fixture.item.statusItem?.button?.imagePosition == .imageOnly)
        #expect(fixture.item.statusItem?.length == NSStatusItem.squareLength)

        fixture.settings.showRecentCopy = true
        await fixture.settle()
        #expect(fixture.item.shownRecentCopy == "Lorem ipsum dolor si…")
        fixture.settings.showRecentCopy = false
        await fixture.settle()
        #expect(fixture.item.shownRecentCopy == nil)
    }

    /// Images, files and colours show no text; text and rich text show their title.
    /// No text (or only whitespace) shows the icon alone.
    @Test func testNonTextItemShowsNoText() {
        #expect(RecentCopyTitle.text(for: Self.summary(.image, title: "Image")) == nil)
        #expect(RecentCopyTitle.text(for: Self.summary(.file, title: "report.pdf")) == nil)
        #expect(RecentCopyTitle.text(for: Self.summary(.color, title: "#FF0000")) == nil)
        #expect(RecentCopyTitle.text(for: Self.summary(.text, title: "plain")) == "plain")
        #expect(RecentCopyTitle.text(for: Self.summary(.richText, title: "bold")) == "bold")
        #expect(RecentCopyTitle.text(for: nil) == nil)
        #expect(RecentCopyTitle.display("  \n", enabled: true, length: 20) == nil)

        let fixture = Fixture()
        defer { fixture.remove() }
        fixture.settings.showRecentCopy = true
        fixture.item.setRecentCopy("text first")
        #expect(fixture.item.shownRecentCopy == "text first")
        fixture.item.setRecentCopy(RecentCopyTitle.text(for: Self.summary(.image, title: "Image")))
        #expect(fixture.item.shownRecentCopy == nil)
        #expect(fixture.item.statusItem?.length == NSStatusItem.squareLength)
    }
}
