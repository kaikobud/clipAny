import AppKit
import ApplicationServices
import ClipSettingsUI
import Testing
@testable import ClipAnyApp

/// The accessibility actions of clipAny's menus, read the way VoiceOver reads them
/// (through the accessibility API, on this process only, which needs no permission).
@MainActor
@Suite(.serialized)
struct MenuControlAccessibilityTests {
    /// Every pop-up and menu button has a press action, which opens its menu. The audits
    /// (`AccessibilityAuditUITests`) also ask, it seems, for AXShowMenu, which SwiftUI's pickers and
    /// menus don't offer; they filter that one finding for exactly these controls.
    @Test func testMenuControlsHaveAPressAction() async throws {
        let harness = EnvironmentHarness()
        await harness.start()
        harness.popup.closesOnResignKey = false
        await harness.copy("pinned")
        let id = try #require(harness.environment.viewModel.rows.first?.id)
        _ = try await harness.environment.history.pin(id)
        await harness.openPopup()

        var found = await menuControls(expecting: ["footerClearMenu"])
        for tab in [SettingsTab.general, .storage, .appearance, .pins] {
            harness.environment.settingsWindow.show(tab: tab)
            let controls = await menuControls(expecting: Self.byTab[tab, default: []])
            found.merge(controls) { _, new in new }
        }
        let expected = Self.byTab.values.reduce(into: Set(["footerClearMenu"])) { $0.formUnion($1) }
        #expect(expected.isSubset(of: Set(found.keys)), "not found: \(expected.subtracting(found.keys))")
        for (identifier, actions) in found where expected.contains(identifier) {
            #expect(actions.contains(kAXPressAction as String), "\(identifier): \(actions)")
        }
        await harness.tearDown()
    }

    private static let byTab: [SettingsTab: Set<String>] = [
        .general: ["searchModePicker"],
        .storage: ["sortOrderPicker"],
        .appearance: [
            "popupPositionPicker", "popupScreenPicker", "pinPlacementPicker", "menuBarIconStylePicker", "highlightStylePicker",
            "searchFieldVisibilityPicker",
        ],
        .pins: ["pinKeyPicker"],
    ]

    /// The shown menu controls' actions, by identifier. SwiftUI builds its accessibility
    /// tree after the first request, so this asks again until `expected` are there.
    private func menuControls(expecting expected: Set<String>) async -> [String: [String]] {
        var controls: [String: [String]] = [:]
        for _ in 0 ..< 60 {
            controls = AccessibilityTree.menuControls(ofProcess: getpid())
            if expected.isSubset(of: controls.keys) {
                break
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return controls
    }
}

/// Walks a process's accessibility tree. For the own process the calls are answered on
/// the calling thread, so on the main one.
@MainActor
private enum AccessibilityTree {
    static func menuControls(ofProcess processID: pid_t) -> [String: [String]] {
        var controls: [String: [String]] = [:]
        walk(AXUIElementCreateApplication(processID), depth: 0, into: &controls)
        return controls
    }

    private static func walk(_ element: AXUIElement, depth: Int, into controls: inout [String: [String]]) {
        let role = attribute(element, kAXRoleAttribute) as? String
        if role == kAXPopUpButtonRole || role == kAXMenuButtonRole, let identifier = attribute(element, kAXIdentifierAttribute) as? String {
            var actions: CFArray?
            AXUIElementCopyActionNames(element, &actions)
            controls[identifier] = actions as? [String] ?? []
        }
        guard depth < 20, let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] else { return }
        for child in children {
            walk(child, depth: depth + 1, into: &controls)
        }
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }
}
