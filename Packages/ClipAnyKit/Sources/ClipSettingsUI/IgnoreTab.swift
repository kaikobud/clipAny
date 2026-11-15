import AppKit
import ClipShared
import SwiftUI

/// Settings › Ignore, P0 controls (requirements §5).
struct IgnoreTab: View {
    @Bindable var model: IgnoreSettingsModel
    @State private var selectedApps: Set<String> = []
    @State private var selectedTypes: Set<String> = []
    @State private var newType = ""

    var body: some View {
        Form {
            appsSection
            typesSection
        }
        .formStyle(.grouped)
    }

    // MARK: Apps

    private var appsSection: some View {
        Section(String(localized: "Applications", comment: "Settings › Ignore section title (F-38).")) {
            Picker(String(localized: "Mode", comment: "Settings: how the app list is used (F-38)."), selection: $model.appFilterMode) {
                Text(String(localized: "Ignore listed apps", comment: "App filter mode (F-38).")).tag(AppFilterMode.ignoreListed)
                Text(String(localized: "Record only listed apps", comment: "App filter mode (F-38 AC3).")).tag(AppFilterMode.onlyListed)
            }
            .pickerStyle(.radioGroup)
            .accessibilityIdentifier("appFilterMode")
            List(model.apps, id: \.self, selection: $selectedApps) { identifier in
                VStack(alignment: .leading) {
                    Text(model.displayName(forBundleIdentifier: identifier))
                    Text(identifier).font(.caption).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            .frame(minHeight: 90)
            .accessibilityLabel(String(localized: "Listed apps", comment: "VoiceOver: the ignore list of apps."))
            .accessibilityIdentifier("ignoredAppsList")
            HStack {
                Button(String(localized: "Add App…", comment: "Settings button: opens the app picker (F-38)."), action: pickApps)
                    .accessibilityIdentifier("addAppButton")
                Button(String(localized: "Remove", comment: "Settings button: removes the selected list entries.")) {
                    model.removeApps(selectedApps)
                    selectedApps = []
                }
                .disabled(selectedApps.isEmpty)
                .accessibilityIdentifier("removeAppButton")
            }
        }
    }

    private func pickApps() {
        let panel = NSOpenPanel()
        AppBundleResolver.configure(panel)
        if panel.runModal() == .OK {
            model.addApps(at: panel.urls)
        }
    }

    // MARK: Types

    private var typesSection: some View {
        Section(String(localized: "Pasteboard types", comment: "Settings › Ignore section title (F-39).")) {
            ForEach(model.builtInTypes, id: \.self) { type in
                HStack {
                    Image(systemName: "lock.fill")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(type).font(.callout.monospaced())
                    Spacer()
                    Text(String(
                        localized: "Always ignored",
                        comment: "Settings: a built-in privacy marker that can't be removed (F-39 AC2)."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("builtInType")
            }
            List(model.editableTypes, id: \.self, selection: $selectedTypes) { type in
                Text(type).font(.callout.monospaced())
            }
            .frame(minHeight: 110)
            .accessibilityLabel(String(localized: "Ignored pasteboard types", comment: "VoiceOver: the editable type list."))
            .accessibilityIdentifier("ignoredTypesList")
            HStack {
                TextField(String(localized: "Type identifier", comment: "Settings: field for a new pasteboard type."), text: $newType)
                    .onSubmit(addType)
                    .accessibilityIdentifier("newTypeField")
                Button(String(localized: "Add", comment: "Settings button: adds the typed pasteboard type."), action: addType)
                    .disabled(newType.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("addTypeButton")
                Button(String(localized: "Remove", comment: "Settings button: removes the selected list entries.")) {
                    model.removeTypes(selectedTypes)
                    selectedTypes = []
                }
                .disabled(selectedTypes.isEmpty)
                .accessibilityIdentifier("removeTypeButton")
            }
        }
    }

    private func addType() {
        if model.addType(newType) {
            newType = ""
        }
    }
}
