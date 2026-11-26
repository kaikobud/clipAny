import XCTest

/// Settings under other language settings (F-56, NFR-15), set with launch arguments only:
/// the system's language isn't touched.
@MainActor
final class PseudoLocalizationUITests: XCTestCase {
    private static let english = SettingsTabs.titles

    // nonisolated: Swift 6.1 rejects sending the test case to XCTest's nonisolated
    // setUp from the main actor (T-116).
    override nonisolated func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = false
    }

    /// NFR-15: with `-NSDoubleLocalizedStrings YES` every localised string shows twice, so
    /// a text that shows once is hard-coded. Every text and label of every Settings tab.
    func testNoUnlocalizedTextInSettings() {
        let tabs = Self.english.map { "\($0) \($0)" }
        let texts = settingsTexts(tabs: tabs, arguments: ["-NSDoubleLocalizedStrings", "YES"])
        for tab in tabs {
            let single = texts[tab, default: []].filter { !Self.isDoubled($0) && !Self.isData($0) }
            XCTAssertTrue(single.isEmpty, "\(tab): not localised: \(single.sorted())")
        }
        XCTAssertGreaterThan(texts.values.reduce(0) { $0 + $1.count }, 120, "the scan found the tabs' texts")
    }

    /// F-56 AC1: the app is English only (human decision of 2026-11-26), so with German
    /// and then Polish as the preferred languages every Settings text is the English one,
    /// the frameworks' texts (shortcut recorders, standard controls) included: exactly the
    /// texts of an English run, apart from data.
    func testOtherSystemLanguagesShowEnglishSettings() {
        let english = settingsTexts(tabs: Self.english, arguments: SettingsTabs.englishArguments)
        let other = settingsTexts(tabs: Self.english, arguments: ["-AppleLanguages", "(de, pl)"])
        for tab in Self.english {
            let expected = english[tab, default: []].filter { !Self.isData($0) }
            let shown = other[tab, default: []].filter { !Self.isData($0) }
            XCTAssertGreaterThan(expected.count, 5, "\(tab): the scan found the tab's texts")
            XCTAssertEqual(shown.subtracting(expected).sorted(), [], "\(tab): not English")
            XCTAssertEqual(expected.subtracting(shown).sorted(), [], "\(tab): missing")
        }
    }

    // MARK: Reading Settings

    /// The texts and labels of each tab, by the tab's title.
    private func settingsTexts(tabs: [String], arguments: [String]) -> [String: Set<String>] {
        let harness = UITestApp(openPopup: false, openSettings: true, extraArguments: arguments)
        harness.launch()
        defer { harness.tearDown() }
        XCTAssertTrue(harness.waitForSettings(), "Settings isn't shown")
        var texts: [String: Set<String>] = [:]
        for tab in tabs {
            XCTAssertTrue(harness.selectSettingsTab(tab), "the \(tab) tab isn't selected")
            texts[tab] = Self.texts(in: harness.settingsWindow)
        }
        return texts
    }

    private static func texts(in window: XCUIElement) -> Set<String> {
        let queries = [
            window.staticTexts, window.buttons, window.checkBoxes, window.radioButtons, window.popUpButtons, window.textFields,
            window.searchFields, window.tabs, window.steppers, window.outlines,
        ]
        var texts: Set<String> = []
        for element in queries.flatMap(\.allElementsBoundByIndex) {
            texts.insert(element.label)
            texts.insert(element.placeholderValue ?? "")
            if element.elementType == .staticText || element.elementType == .popUpButton {
                texts.insert((element.value as? String) ?? "")
            }
        }
        // A combined row reads "type, note".
        return Set(texts.flatMap { text in text.contains(".") ? [text] : text.components(separatedBy: ", ") })
            .filter { !$0.isEmpty }
    }

    /// "X X". A string with an argument is doubled before the argument is filled in, and
    /// the first one is left as "@" or "lld": "Default: @ Default: ⌥P".
    private static func isDoubled(_ text: String) -> Bool {
        if text.contains(/^(.*)(?:@|lld)(.*) \1.+\2$/) {
            return true
        }
        let half = text.count / 2
        return text.count % 2 == 1 && text.prefix(half) == text.suffix(half) && text.dropFirst(half).first == " "
    }

    /// Not text to translate: identifiers ("Pasteboard generator type" is one of the
    /// default pasteboard types), numbers and sizes, shortcuts.
    private static func isData(_ text: String) -> Bool {
        let isIdentifier = text == "Pasteboard generator type" || text.contains(/^[a-z]+(\.[A-Za-z0-9_-]+)+/)
        // Foundation formats sizes ("119 KB"); doubled, that reads "1$@ 2$@ 119 KB KB".
        let isSize = text.contains(/^(1\$@ 2\$@ )?[\d.,]+ (KB|MB|bytes|Byte)( (KB|MB|bytes|Byte))?$/)
        return isIdentifier || isSize || !text.contains(/[A-Za-z]{2}/)
    }
}

/// The Settings tabs, and the launch argument that makes English the preferred language
/// (the app has no other since 2026-11-26; the argument keeps the runs independent of the
/// system's language list).
enum SettingsTabs {
    /// `SettingsTab` raw values, in the tabs' order.
    static let identifiers = ["general", "storage", "appearance", "pins", "ignore", "advanced"]

    static let titles = ["General", "Storage", "Appearance", "Pins", "Ignore", "Advanced"]

    static let englishArguments = ["-AppleLanguages", "(en)"]
}
