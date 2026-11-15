import ClipSettings
import ClipShared
import Foundation
import Testing
@testable import ClipSettingsUI

@MainActor
struct IgnoreSettingsModelTests {
    private let settings = TestSettings()

    /// F-39 AC2: the three privacy markers are listed, can't be removed, can't be added
    /// as editable entries, and stay in the capture rules.
    @Test func testBuiltInMarkersReadOnly() {
        let model = IgnoreSettingsModel(settings: settings.store)
        #expect(Set(model.builtInTypes) == CaptureRules.alwaysIgnoredTypes)
        #expect(model.builtInTypes.count == 3)

        model.removeTypes(CaptureRules.alwaysIgnoredTypes)
        #expect(model.builtInTypes.count == 3)
        #expect(!model.addType("org.nspasteboard.ConcealedType"))
        #expect(!model.editableTypes.contains("org.nspasteboard.ConcealedType"))
        #expect(settings.store.captureRules.ignoredTypes.isSuperset(of: CaptureRules.alwaysIgnoredTypes))
    }

    /// F-39 AC3: a custom type is stored and reaches the capture rules.
    @Test func testAddCustomType() {
        let model = IgnoreSettingsModel(settings: settings.store)
        #expect(model.addType("  com.example.secret \n"))
        #expect(model.editableTypes.last == "com.example.secret")
        #expect(settings.store.captureRules.ignoredTypes.contains("com.example.secret"))
        #expect(!model.addType("com.example.secret"), "duplicates are rejected")
        #expect(!model.addType("   "), "blanks are rejected")

        model.removeTypes(["com.example.secret"])
        #expect(!model.editableTypes.contains("com.example.secret"))
    }

    /// Requirements §5: the editable list starts with the documented defaults.
    @Test func testDefaultEditableTypesPresent() {
        let model = IgnoreSettingsModel(settings: settings.store)
        #expect(model.editableTypes == SettingsDefaults.ignoredTypes)
        #expect(model.editableTypes.contains("com.agilebits.onepassword"))
        #expect(model.editableTypes.contains("net.antelle.keeweb"))
    }

    /// F-40 AC2: an invalid pattern is flagged inline and can't be added; one already
    /// stored is listed as invalid (and the monitor skips it).
    @Test func testInvalidRegexFlagged() {
        let model = IgnoreSettingsModel(settings: settings.store)
        #expect(model.regexError(for: "(") != nil)
        #expect(model.regexError(for: "[a-") != nil)
        #expect(model.regexError(for: "   ") != nil)
        #expect(model.regexError(for: "") == nil, "an empty field shows no error")
        #expect(model.regexError(for: #"^sk-[A-Za-z0-9]{20,}$"#) == nil)
        #expect(!model.addRegex("("))
        #expect(!model.addRegex("   "))
        #expect(!model.addRegex(""))
        #expect(model.regexes.isEmpty)

        settings.store.ignoredRegexes = ["(", "^ok$"]
        #expect(model.regexes == [
            IgnoreSettingsModel.RegexEntry(pattern: "(", isValid: false),
            IgnoreSettingsModel.RegexEntry(pattern: "^ok$", isValid: true),
        ])
    }

    /// F-40 AC1: a valid pattern is stored as typed and reaches the capture rules.
    @Test func testAddAndRemoveRegex() {
        let model = IgnoreSettingsModel(settings: settings.store)
        #expect(model.regexes.isEmpty, "the list starts empty (requirements §5)")
        #expect(model.addRegex(#"^sk-[A-Za-z0-9]{20,}$"#))
        #expect(model.addRegex(" two words "), "spaces are part of a pattern")
        #expect(!model.addRegex(" two words "), "duplicates are rejected")
        #expect(settings.store.captureRules.ignoredRegexes == [#"^sk-[A-Za-z0-9]{20,}$"#, " two words "])
        let validity = model.regexes.map(\.isValid)
        #expect(validity == [true, true])

        model.removeRegexes([" two words "])
        #expect(model.regexes.map(\.pattern) == [#"^sk-[A-Za-z0-9]{20,}$"#])
    }

    /// F-61: "Ignore copies from other devices" (off by default) adds the Universal
    /// Clipboard type to the capture rules and removes it again; the editable type
    /// list is left alone.
    @Test func testRemoteToggleAddsAndRemovesType() {
        let model = IgnoreSettingsModel(settings: settings.store)
        let remote = CaptureRules.remoteClipboardType
        #expect(!model.ignoreRemoteDevices)
        #expect(!settings.store.captureRules.ignoredTypes.contains(remote))

        model.ignoreRemoteDevices = true
        #expect(settings.store.ignoreRemoteDevices)
        #expect(settings.store.captureRules.ignoredTypes.contains(remote))
        #expect(!model.editableTypes.contains(remote))

        model.ignoreRemoteDevices = false
        #expect(!settings.store.captureRules.ignoredTypes.contains(remote))
        #expect(model.editableTypes == SettingsDefaults.ignoredTypes)
    }

    /// F-38: picked apps are stored by bundle identifier once; the mode is a setting.
    @Test func testAddAppsAndMode() throws {
        let temp = try TemporaryApps()
        defer { temp.remove() }
        let app = try temp.makeApp(named: "Notes Helper", bundleIdentifier: "com.example.noteshelper")
        let model = IgnoreSettingsModel(settings: settings.store)

        #expect(model.addApps(at: [app, app, temp.root]) == ["com.example.noteshelper"])
        #expect(model.apps == ["com.example.noteshelper"])
        #expect(settings.store.captureRules.ignoredApps == ["com.example.noteshelper"])

        model.appFilterMode = .onlyListed
        #expect(settings.store.appFilterMode == .onlyListed)
        model.removeApps(["com.example.noteshelper"])
        #expect(model.apps.isEmpty)
    }
}
