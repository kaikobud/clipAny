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

/// The Settings window's content: one tab per §5 group. Tabs whose controls arrive
/// in later tasks show a placeholder.
struct SettingsRootView: View {
    @Bindable var navigation: SettingsNavigation
    let general: GeneralSettingsModel
    let storage: StorageSettingsModel
    let appearance: AppearanceSettingsModel
    let ignore: IgnoreSettingsModel
    let advanced: AdvancedSettingsModel

    var body: some View {
        TabView(selection: $navigation.selectedTab) {
            ForEach(SettingsTab.allCases, id: \.self) { tab in
                content(for: tab)
                    .tabItem { Label(tab.title, systemImage: tab.systemImage) }
                    .tag(tab)
                    .accessibilityIdentifier("settingsTab.\(tab.rawValue)")
            }
        }
        .frame(minWidth: 520, minHeight: 420)
    }

    @ViewBuilder
    private func content(for tab: SettingsTab) -> some View {
        switch tab {
        case .general:
            GeneralTab(model: general)
        case .storage:
            StorageTab(model: storage)
        case .appearance:
            AppearanceTab(model: appearance)
        case .ignore:
            IgnoreTab(model: ignore)
        case .advanced:
            AdvancedTab(model: advanced)
        case .pins:
            PlaceholderTab()
        }
    }
}

/// A tab whose settings aren't available yet.
struct PlaceholderTab: View {
    var body: some View {
        Text(String(localized: "No settings here yet.", comment: "Settings: a tab without controls."))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
