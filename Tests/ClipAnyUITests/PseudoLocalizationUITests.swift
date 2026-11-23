import XCTest

/// Settings in other languages (F-56, NFR-15), set with launch arguments only: the
/// system's language isn't touched.
@MainActor
final class PseudoLocalizationUITests: XCTestCase {
    private static let english = SettingsLanguage.english.tabTitles
    private static let german = SettingsLanguage.german.tabTitles

    override func setUp() async throws {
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

    /// F-56 AC1: with German as the app's language every Settings label is German: the
    /// tabs, a sample of labels by name, and no text that the English Settings show too,
    /// apart from data and the few words that are the same in both languages.
    func testGermanSettingsLabels() {
        let german = settingsTexts(tabs: Self.german, arguments: SettingsLanguage.german.arguments)
        for (tab, labels) in Self.germanSample {
            let missing = Set(labels).subtracting(german[tab, default: []])
            XCTAssertTrue(missing.isEmpty, "\(tab): missing \(missing)")
        }
        let english = settingsTexts(tabs: Self.english, arguments: SettingsLanguage.english.arguments)
        let sameInBoth: Set = ["Popup", "Position", "Text", "Updates", "Standard", "ms"]
        for (germanTab, englishTab) in zip(Self.german, Self.english) {
            let shared = german[germanTab, default: []].intersection(english[englishTab, default: []])
                .subtracting(sameInBoth)
                .filter { !Self.isData($0) }
            XCTAssertTrue(shared.isEmpty, "\(germanTab): still English: \(shared.sorted())")
        }
    }

    private static let germanSample: [(String, [String])] = [
        ("Allgemein", ["Start", "Bei der Anmeldung öffnen", "Popup öffnen", "Suchmodus", "Exakt", "Automatisch einsetzen", "Mitteilungen"]),
        ("Speicher", ["Gesicherte Inhalte", "Text sichern", "Größe des Verlaufs", "Sortieren nach", "Zuletzt kopiert"]),
        ("Erscheinungsbild", ["Popup öffnen bei", "Mauszeiger", "Menüleistensymbol", "Treffer hervorheben", "Fett", "Fußzeile anzeigen"]),
        ("Angeheftet", ["Keine angehefteten Objekte. Hefte im Popup ein Objekt mit ⌥P an."]),
        ("Ignorieren", ["Modus", "Aufgelistete Apps ignorieren", "App hinzufügen …", "Typkennung", "Reguläre Ausdrücke"]),
        ("Erweitert", ["Aufzeichnung anhalten", "Prüfintervall der Zwischenablage", "Vor dem Leeren nachfragen", "Alle Daten löschen …"]),
    ]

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

/// A language the app is launched in, with a launch argument only.
enum SettingsLanguage {
    case english, german

    /// `SettingsTab` raw values, in the tabs' order.
    static let tabIdentifiers = ["general", "storage", "appearance", "pins", "ignore", "advanced"]

    var arguments: [String] {
        ["-AppleLanguages", self == .german ? "(de)" : "(en)"]
    }

    var tabTitles: [String] {
        switch self {
        case .english: ["General", "Storage", "Appearance", "Pins", "Ignore", "Advanced"]
        case .german: ["Allgemein", "Speicher", "Erscheinungsbild", "Angeheftet", "Ignorieren", "Erweitert"]
        }
    }

    /// How a pinned row's VoiceOver label ends.
    var pinnedRowSuffix: String {
        self == .german ? ", Angeheftet" : ", Pinned"
    }
}
