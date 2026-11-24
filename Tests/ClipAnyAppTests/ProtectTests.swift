import AppKit
import Carbon.HIToolbox
import ClipShared
import Foundation
import Testing
@testable import ClipAnyApp

/// Protecting items (F-67) through the real composition root.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct ProtectTests {
    /// AC1, AC2: ⌥L in the popup protects the selected item (and again unprotects it); with
    /// history size 5 it survives 10 copies in its place and "Clear", not "Clear all".
    @Test func testOptionLProtectsTheSelectedItem() async {
        let harness = EnvironmentHarness()
        await harness.start()
        harness.environment.settings.confirmBeforeClearing = false
        harness.environment.settings.historySize = 5
        await harness.copy("x")
        await harness.openPopup()
        let viewModel = harness.environment.viewModel
        func isProtected() -> Bool {
            viewModel.rows.contains { $0.title == "x" && $0.showsProtectIndicator }
        }

        #expect(harness.pressKey(UInt16(kVK_ANSI_L), "l", modifiers: .option, types: "¬"))
        await harness.waitUntil { isProtected() }
        #expect(isProtected())
        #expect(harness.pressKey(UInt16(kVK_ANSI_L), "l", modifiers: .option, types: "¬"))
        await harness.waitUntil { !isProtected() }
        #expect(!isProtected())
        #expect(harness.pressKey(UInt16(kVK_ANSI_L), "l", modifiers: .option, types: "¬"))
        await harness.waitUntil { isProtected() }

        for index in 1 ... 10 {
            await harness.copy("copy \(index)")
        }
        await harness.waitUntil { harness.titles.count == 6 }
        #expect(harness.titles == ["copy 10", "copy 9", "copy 8", "copy 7", "copy 6", "x"])
        await harness.environment.popupCoordinator.clearHistory(.unpinned)
        await harness.waitUntil { harness.titles == ["x"] }
        #expect(harness.titles == ["x"])
        await harness.environment.popupCoordinator.clearHistory(.all)
        await harness.waitUntil { harness.titles.isEmpty }
        #expect(harness.titles.isEmpty)
        await harness.tearDown()
    }

    /// On a German keyboard ⌥L types "@": the press is left to the search field.
    @Test func testOptionLThatTypesTextIsLeftToTheSearchField() async {
        let harness = EnvironmentHarness()
        await harness.start()
        await harness.copy("x")
        await harness.openPopup()
        #expect(!harness.pressKey(UInt16(kVK_ANSI_L), "l", modifiers: .option, types: "@"))
        try? await Task.sleep(for: .milliseconds(100))
        #expect(harness.environment.viewModel.rows.first?.showsProtectIndicator == false)
        await harness.tearDown()
    }
}
