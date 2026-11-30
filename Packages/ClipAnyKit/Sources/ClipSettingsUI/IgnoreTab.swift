import AppKit
import ClipShared
import SwiftUI

/// Settings › Ignore (requirements §5): apps, pasteboard types, other devices and
/// regular expressions.
struct IgnoreTab: View {
    @Bindable var model: IgnoreSettingsModel
    @State private var selectedApps: Set<String> = []
    @State private var selectedTypes: Set<String> = []
    @State private var newType = ""
    @State private var selectedRegexes: Set<String> = []
    @State private var newRegex = ""

    var body: some View {
        Form {
            appsSection
            typesSection
            remoteSection
            regexSection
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
                    Text(identifier).font(.caption).settingsNoteStyle()
                }
                .accessibilityElement(children: .combine)
            }
            .frame(minHeight: 90)
            .accessibilityLabel(String(
                localized: "Apps to ignore or record",
                comment: "VoiceOver: the list of apps in Settings › Ignore (F-38)."
            ))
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
                        .settingsNoteStyle()
                        .accessibilityHidden(true)
                    Text(type).font(.callout.monospaced())
                    Spacer()
                    Text(String(
                        localized: "Always ignored",
                        comment: "Settings: a built-in privacy marker that can't be removed (F-39 AC2)."
                    ))
                    .font(.caption)
                    .settingsNoteStyle()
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
                // A visible box with the hint inside: in the grouped form a plain
                // field is only a label beside a borderless typing area (T-118).
                let typeHint = String(localized: "Type identifier", comment: "Settings: field for a new pasteboard type.")
                TextField(typeHint, text: $newType, prompt: Text(typeHint))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 160)
                    .onSubmit(addType)
                    .accessibilityIdentifier("newTypeField")
                Button(String(localized: "Add", comment: "Settings button: adds the typed entry to its list."), action: addType)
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

    // MARK: Other devices

    private var remoteSection: some View {
        Section(String(localized: "Other devices", comment: "Settings › Ignore section title (F-61).")) {
            Toggle(
                String(localized: "Ignore copies from other devices", comment: "Settings toggle (F-61)."),
                isOn: $model.ignoreRemoteDevices
            )
            .accessibilityIdentifier("ignoreRemoteDevicesToggle")
            Text(String(
                localized: """
                Copies from your iPhone, iPad or another Mac arrive through Universal Clipboard. When this is on, \
                they aren’t saved; when it’s off, they’re saved with the source “Other device”.
                """,
                comment: "Settings › Ignore: explanation under Ignore copies from other devices (F-61, EC-20)."
            ))
            .font(.caption)
            .settingsNoteStyle()
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Regular expressions

    private var regexSection: some View {
        Section(String(localized: "Regular expressions", comment: "Settings › Ignore section title (F-40).")) {
            Text(String(
                localized: """
                Text copies that match any of these patterns aren’t saved. Use them for passwords and keys that \
                apps don’t mark as private, for example ones copied from a menu bar app.
                """,
                comment: "Settings › Ignore: help text for the regular expression list (F-40, EC-09)."
            ))
            .font(.caption)
            .settingsNoteStyle()
            .fixedSize(horizontal: false, vertical: true)
            List(model.regexes, selection: $selectedRegexes) { entry in
                HStack {
                    Text(entry.pattern).font(.callout.monospaced())
                    Spacer()
                    if !entry.isValid {
                        SettingsWarning(message: String(
                            localized: "Invalid, skipped",
                            comment: "Settings › Ignore: a stored regular expression that isn't valid and is ignored (F-40 AC2)."
                        ))
                    }
                }
                .accessibilityElement(children: .combine)
            }
            .frame(minHeight: 90)
            .accessibilityLabel(String(
                localized: "Ignored regular expressions",
                comment: "VoiceOver: the list of regular expressions (F-40)."
            ))
            .accessibilityIdentifier("ignoredRegexList")
            HStack {
                let regexHint = String(
                    localized: "Regular expression",
                    comment: "A regular expression: the Ignore tab’s field for a new pattern (F-40) and a search mode (F-15)."
                )
                TextField(regexHint, text: $newRegex, prompt: Text(regexHint))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 160)
                    .font(.callout.monospaced())
                    .onSubmit(addRegex)
                    .accessibilityIdentifier("newRegexField")
                Button(String(localized: "Add", comment: "Settings button: adds the typed entry to its list."), action: addRegex)
                    .disabled(newRegex.isEmpty || model.regexError(for: newRegex) != nil)
                    .accessibilityIdentifier("addRegexButton")
                Button(String(localized: "Remove", comment: "Settings button: removes the selected list entries.")) {
                    model.removeRegexes(selectedRegexes)
                    selectedRegexes = []
                }
                .disabled(selectedRegexes.isEmpty)
                .accessibilityIdentifier("removeRegexButton")
            }
            if let error = model.regexError(for: newRegex) {
                SettingsWarning(message: error)
                    .accessibilityIdentifier("regexError")
            }
        }
    }

    private func addRegex() {
        if model.addRegex(newRegex) {
            newRegex = ""
        }
    }
}
