import AppKit
import Observation
import SwiftUI

/// The Settings tabs (ADR-0009, requirements §5).
public enum SettingsTab: String, CaseIterable, Sendable {
    case general, storage, appearance, pins, ignore, advanced

    var title: String {
        switch self {
        case .general: String(localized: "General", comment: "Settings tab.")
        case .storage: String(localized: "Storage", comment: "Settings tab.")
        case .appearance: String(localized: "Appearance", comment: "Settings tab.")
        case .pins: String(localized: "Pins", comment: "Settings tab.")
        case .ignore: String(localized: "Ignore", comment: "Settings tab.")
        case .advanced: String(localized: "Advanced", comment: "Settings tab.")
        }
    }

    var systemImage: String {
        switch self {
        case .general: "gearshape"
        case .storage: "internaldrive"
        case .appearance: "paintbrush"
        case .pins: "pin"
        case .ignore: "eye.slash"
        case .advanced: "slider.horizontal.3"
        }
    }
}

/// Which tab is shown.
@MainActor
@Observable
final class SettingsNavigation {
    var selectedTab: SettingsTab = .general
}

/// The Settings window's content: one tab per §5 group.
struct SettingsRootView: View {
    @Bindable var navigation: SettingsNavigation
    let general: GeneralSettingsModel
    let updates: UpdateSettingsModel?
    let storage: StorageSettingsModel
    let appearance: AppearanceSettingsModel
    let pins: PinsSettingsModel
    let ignore: IgnoreSettingsModel
    let advanced: AdvancedSettingsModel

    var body: some View {
        TabView(selection: $navigation.selectedTab) {
            ForEach(SettingsTab.allCases, id: \.self) { tab in
                content(for: tab)
                    .tabItem { Label(tab.title, systemImage: tab.systemImage) }
                    .tag(tab)
                    .background(TabContentLabel(label: tab.title))
                    .accessibilityIdentifier("settingsTab.\(tab.rawValue)")
            }
        }
        .frame(minWidth: 520, minHeight: 420)
    }

    @ViewBuilder
    private func content(for tab: SettingsTab) -> some View {
        switch tab {
        case .general:
            GeneralTab(model: general, updates: updates)
        case .storage:
            StorageTab(model: storage)
        case .appearance:
            AppearanceTab(model: appearance)
        case .ignore:
            IgnoreTab(model: ignore)
        case .advanced:
            AdvancedTab(model: advanced)
        case .pins:
            PinsTab(model: pins)
        }
    }
}

/// Names the AppKit view a SwiftUI `TabView` hosts its tabs' content in, a group in the
/// accessibility tree that SwiftUI can't label (NFR-14): the view that holds this one
/// directly inside the `NSTabView`. Without an `NSTabView` it does nothing.
private struct TabContentLabel: NSViewRepresentable {
    let label: String

    func makeNSView(context _: Context) -> LabellingView {
        let view = LabellingView()
        view.setAccessibilityElement(false)
        return view
    }

    func updateNSView(_ view: LabellingView, context _: Context) {
        view.label = label
        view.applyLabel()
    }

    final class LabellingView: NSView {
        var label = ""

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            applyLabel()
        }

        func applyLabel() {
            var view: NSView = self
            while let parent = view.superview {
                if parent is NSTabView {
                    view.setAccessibilityLabel(label)
                    return
                }
                view = parent
            }
        }
    }
}
