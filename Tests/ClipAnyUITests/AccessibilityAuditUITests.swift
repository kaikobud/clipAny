import XCTest

/// Xcode's accessibility audit (`performAccessibilityAudit`, every audit type) over the
/// popup and every Settings tab, in light, dark and high-contrast appearances (NFR-14).
///
/// Nothing is ignored as a whole. Two known system findings are filtered by audit type
/// and element, and a contrast finding is checked against the element's own pixels
/// (``AuditFilter``); anything else fails.
@MainActor
final class AccessibilityAuditUITests: XCTestCase {
    // nonisolated: Swift 6.1 rejects sending the test case to XCTest's nonisolated
    // setUp from the main actor (T-116).
    override nonisolated func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = true // every finding in one run
    }

    /// The list with the preview open, "No results" and (with no items) the empty
    /// history, in both appearances and with Increase Contrast.
    func testPopupPassesAudit() throws {
        for appearance in ["light", "dark", "highContrastLight", "highContrastDark"] {
            let harness = UITestApp(
                seed: ["Invoice 2024", "Receipt", "#FF8800"],
                extraArguments: ["-previewDelayMs", "<integer>200</integer>", "-ClipAnyUITestAppearance", appearance]
            )
            harness.launch()
            defer { harness.tearDown() }
            XCTAssertTrue(harness.waitForRowCount(3), "the seeded rows are listed")
            XCTAssertTrue(
                harness.app.staticTexts.matching(identifier: "previewMetadata").firstMatch.waitForExistence(timeout: 10),
                "the preview opens"
            )
            try audit(harness, "\(appearance): list and preview")

            harness.type("zzz")
            XCTAssertTrue(harness.app.staticTexts["noResults"].waitForExistence(timeout: 5))
            try audit(harness, "\(appearance): no results")
        }
        let empty = UITestApp()
        empty.launch()
        defer { empty.tearDown() }
        XCTAssertTrue(empty.app.staticTexts["emptyHistory"].waitForExistence(timeout: UITestApp.appearanceTimeout))
        try audit(empty, "empty history")
    }

    /// Every Settings tab, scrolled through from top to bottom, in light and dark. One
    /// item is pinned, so Pins shows its list too.
    func testSettingsPassesAudit() throws {
        for appearance in ["light", "dark"] {
            try auditSettings(appearance: appearance)
        }
    }

    /// The "missing" badge and the notice of an item whose file is gone (EC-03), in every
    /// appearance: both are there, both pass, and ↩ leaves the popup open and the
    /// pasteboard as it was.
    func testMissingFileBadgeAndNoticePassAudit() throws {
        for appearance in ["light", "dark", "highContrastLight", "highContrastDark"] {
            let what = appearance
            let harness = UITestApp(
                extraArguments: ["-previewAutoOpen", "<false/>", "-ClipAnyUITestAppearance", appearance] + SettingsTabs.englishArguments
            )
            harness.launch()
            defer { harness.tearDown() }
            XCTAssertTrue(harness.app.staticTexts["emptyHistory"].waitForExistence(timeout: UITestApp.appearanceTimeout))
            let gone = URL(fileURLWithPath: "/private/tmp/clipany-uitest-gone-\(UUID().uuidString).pdf")
            harness.pasteboard.clearContents()
            harness.pasteboard.setString(gone.absoluteString, forType: .fileURL)
            let row = harness.rows.matching(NSPredicate(format: "label ENDSWITH %@", ", Missing")).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 10), "\(what): the row says the file is missing")
            try audit(harness, "\(what): missing badge")

            let changes = harness.pasteboard.changeCount
            harness.searchField.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(harness.app.staticTexts["popupNotice"].waitForExistence(timeout: 5), "\(what): the notice is shown")
            XCTAssertTrue(harness.searchField.exists, "\(what): the popup stays open")
            XCTAssertEqual(harness.pasteboard.changeCount, changes, "\(what): nothing is written")
            try audit(harness, "\(what): notice")
        }
    }

    /// The notice that a copy was not saved because the disk is full (EC-34), in every
    /// appearance. The failure is reported to the app; no disk is filled.
    func testDiskFullNoticePassesAudit() throws {
        for appearance in ["light", "dark", "highContrastLight", "highContrastDark"] {
            let harness = UITestApp(
                seed: ["kept item"],
                extraArguments: ["-previewAutoOpen", "<false/>", "-ClipAnyUITestAppearance", appearance] + SettingsTabs.englishArguments
            )
            harness.launch()
            defer { harness.tearDown() }
            XCTAssertTrue(harness.waitForRowCount(1))
            harness.requestDiskFullReport()
            let notice = harness.app.staticTexts["popupNotice"]
            XCTAssertTrue(notice.waitForExistence(timeout: 5), "\(appearance): the notice is shown")
            XCTAssertTrue(AuditFilter.text(of: notice).hasPrefix("The disk is full"), AuditFilter.text(of: notice))
            try audit(harness, "\(appearance): disk-full notice")
        }
    }

    private func auditSettings(appearance: String) throws {
        let harness = UITestApp(
            seed: ["Pinned text"],
            extraArguments: ["-ClipAnyUITestAppearance", appearance] + SettingsTabs.englishArguments
        )
        harness.launch()
        defer { harness.tearDown() }
        XCTAssertTrue(harness.waitForRowCount(1))
        harness.typeKey("p", modifierFlags: .option)
        let pinned = harness.rows.matching(NSPredicate(format: "label ENDSWITH %@", ", Pinned")).firstMatch
        XCTAssertTrue(pinned.waitForExistence(timeout: 5), "⌥P pins the item")
        harness.typeKey(",", modifierFlags: .command)
        for (identifier, title) in zip(SettingsTabs.identifiers, SettingsTabs.titles) {
            XCTAssertTrue(harness.selectSettingsTab(title), "the \(title) tab isn't selected")
            try auditScrolling(harness, tab: identifier, "\(appearance): \(title)")
        }
    }

    /// The meter the contrast filter relies on does find low contrast: grey #999999 on
    /// white is 2.8:1, black on white 21:1.
    func testContrastMeterFindsLowContrast() throws {
        let low = try XCTUnwrap(ContrastMeter.ratio(of: Self.image(ink: NSColor(srgbRed: 0.6, green: 0.6, blue: 0.6, alpha: 1))))
        XCTAssertEqual(low, 2.8, accuracy: 0.3)
        let high = try XCTUnwrap(ContrastMeter.ratio(of: Self.image(ink: .black)))
        XCTAssertEqual(high, 21, accuracy: 1)
    }

    /// A white sRGB image with text in `ink`.
    private static func image(ink: NSColor) throws -> CGImage {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 400, height: 80, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 80))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        ("Delete item" as NSString).draw(
            at: NSPoint(x: 4, y: 10), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 48), .foregroundColor: ink]
        )
        return try XCTUnwrap(context.makeImage())
    }

    private func audit(_ harness: UITestApp, _ what: String) throws {
        var filter = AuditFilter(app: harness.app, viewport: nil, lists: [])
        try run(&filter, harness, what)
    }

    /// Audits the shown tab at each scroll position. Text outside the window, or scrolled
    /// out of a list inside it, is measured against whatever is on screen there, so a
    /// contrast finding on it counts only where the text is fully visible. Every text of
    /// the tab itself must have been so once (a list's rows all look the same).
    private func auditScrolling(_ harness: UITestApp, tab: String, _ what: String) throws {
        let window = harness.settingsWindow
        let scrollView = window.scrollViews["settingsTab.\(tab)"]
        let scrolls = scrollView.exists
        let viewport = scrolls ? scrollView.frame : window.frame
        var seen: Set<String> = []
        var deferred: Set<String> = []
        for _ in 0 ..< 12 {
            let lists = window.outlines.allElementsBoundByIndex.map(\.frame)
            var filter = AuditFilter(app: harness.app, viewport: viewport, lists: lists)
            try run(&filter, harness, what)
            deferred.formUnion(filter.deferredTexts)
            let visible = Self.texts(in: window, inside: viewport)
            let isNew = !visible.isSubset(of: seen)
            seen.formUnion(visible)
            guard isNew, scrolls else { break }
            scrollView.scroll(byDeltaX: 0, deltaY: -200)
            waitUntilStill(window.staticTexts.firstMatch)
        }
        XCTAssertFalse(seen.isEmpty, "\(what): no text found")
        XCTAssertTrue(deferred.isSubset(of: seen), "\(what): never audited while visible: \(deferred.subtracting(seen))")
    }

    /// Waits until a scroll has settled: the element's frame is the same 0.5 s apart.
    private func waitUntilStill(_ element: XCUIElement) {
        var last = CGRect.null
        for _ in 0 ..< 10 where element.frame != last {
            last = element.frame
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
    }

    private static func texts(in window: XCUIElement, inside viewport: CGRect) -> Set<String> {
        Set(window.staticTexts.allElementsBoundByIndex.filter { viewport.contains($0.frame) }.map(AuditFilter.text(of:)))
    }

    private func run(_ filter: inout AuditFilter, _ harness: UITestApp, _ what: String) throws {
        var current = filter
        try XCTContext.runActivity(named: "Audit: \(what)") { _ in
            try harness.app.performAccessibilityAudit(for: .all) { issue in
                let ignored = current.ignores(issue)
                if !ignored {
                    XCTFail("\(what): \(issue.compactDescription) — \(issue.detailedDescription) — \(AuditFilter.describe(issue.element))")
                    AuditFilter.attachScreenshot(of: issue.element, named: "\(what): \(issue.compactDescription)")
                }
                return true
            }
        }
        filter = current
    }
}

/// The audit findings that only macOS or SwiftUI can fix, each by type and element.
@MainActor
private struct AuditFilter {
    let app: XCUIApplication
    /// Where Settings shows its content; `nil` for the popup.
    let viewport: CGRect?
    /// The frames of the lists inside it.
    let lists: [CGRect]
    /// Texts whose contrast couldn't be measured here because they are scrolled out.
    private(set) var deferredTexts: Set<String> = []

    mutating func ignores(_ issue: XCUIAccessibilityAuditIssue) -> Bool {
        if isTouchBar(issue.element) {
            return true
        }
        return switch issue.auditType {
        case .action:
            isMenuControl(issue.element)
        case .parentChild:
            isTextCursor(issue) || isTitleBarButton(issue.element)
        case .contrast:
            isScrolledOut(issue.element) || measuresEnoughContrast(issue.element)
        default:
            false
        }
    }

    /// A Touch Bar element: the system's, not the app's (clipAny has no Touch Bar items).
    /// The macOS 15 CI machine shows a virtual Touch Bar, which the audit flags as
    /// "Element has no description" (T-116, the human's decision of 2026-11-27).
    private func isTouchBar(_ element: XCUIElement?) -> Bool {
        guard let element, element.exists else { return false }
        return element.elementType == .touchBar
    }

    /// SwiftUI's pickers and menus are pop-up or menu buttons whose only action is
    /// AXPress, which opens the menu. Inferred, not documented: the audit also wants
    /// AXShowMenu, which SwiftUI doesn't offer. `MenuControlAccessibilityTests.testMenuControlsHaveAPressAction`
    /// checks the press action of these controls.
    private static let menuControls: Set<String> = [
        "searchModePicker", "sortOrderPicker", "popupPositionPicker", "popupScreenPicker", "pinPlacementPicker",
        "menuBarIconStylePicker", "highlightStylePicker", "searchFieldVisibilityPicker", "pinKeyPicker", "footerClearMenu",
    ]

    private func isMenuControl(_ element: XCUIElement?) -> Bool {
        guard let element, element.exists else { return false }
        return [.popUpButton, .menuButton].contains(element.elementType) && Self.menuControls.contains(element.identifier)
    }

    /// A finding whose element isn't in the app's tree, while a text field has key focus;
    /// it appears for any plain text field. Inferred, not proven: the element is AppKit's
    /// text-cursor UI (`TUINSWindow`, drawn by the system's CursorUIViewService), which is
    /// in the process but not among the app's accessibility children.
    private func isTextCursor(_ issue: XCUIAccessibilityAuditIssue) -> Bool {
        if let element = issue.element, element.exists {
            return false
        }
        return app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true"))
            .matching(NSPredicate(format: "elementType IN %@", [
                XCUIElement.ElementType.searchField.rawValue, XCUIElement.ElementType.textField.rawValue,
            ])).firstMatch.exists
    }

    /// A window's own title-bar button (close, minimize, zoom): AppKit's window frame.
    /// On macOS 15 a greyed-out one (Settings can't be resized) is a 14×16 group that the
    /// audit finds is no accessibility child of its parent (T-116, the human's decision of
    /// 2026-11-27). Only elements at most 20×20 pt inside a window's top 28 pt count.
    private func isTitleBarButton(_ element: XCUIElement?) -> Bool {
        guard let element, element.exists else { return false }
        let frame = element.frame
        guard frame.width <= 20, frame.height <= 20 else { return false }
        return app.windows.allElementsBoundByIndex.contains { window in
            let titleBar = CGRect(x: window.frame.minX, y: window.frame.minY, width: window.frame.width, height: 28)
            return titleBar.contains(frame)
        }
    }

    /// Settings content outside the window: see `auditScrolling`.
    private mutating func isScrolledOut(_ element: XCUIElement?) -> Bool {
        guard let viewport, let element, element.exists else { return false }
        let frame = element.frame
        if !viewport.contains(frame) {
            deferredTexts.insert(Self.text(of: element))
            return true
        }
        // A list row at the list's edge: beside the list horizontally, but cut vertically.
        return lists
            .contains { list in list.minX <= frame.minX && frame.maxX <= list.maxX && list.intersects(frame) && !list.contains(frame) }
    }

    /// The audit's contrast estimate seems to miss for some strings: it flags black text on
    /// white ("Delete item", 12:1) but not its neighbours in the same colours. So a
    /// finding counts unless the element's own pixels show at least 4.5:1 (WCAG AA for
    /// normal text) between its background and its ink.
    private func measuresEnoughContrast(_ element: XCUIElement?) -> Bool {
        guard let element, element.exists, let ratio = ContrastMeter.ratio(of: element) else { return false }
        XCTContext.runActivity(named: "Contrast of “\(Self.text(of: element).prefix(40))” measured: \(ratio)") { _ in }
        return ratio >= 4.5
    }

    static func text(of element: XCUIElement) -> String {
        let value = (element.value as? String) ?? ""
        return value.isEmpty ? element.label : value
    }

    /// Keeps a picture of a finding's element with the failure (T-116: what another
    /// macOS version draws can only be seen this way, e.g. in CI's result bundle).
    static func attachScreenshot(of element: XCUIElement?, named name: String) {
        guard let element, element.exists, element.frame.width > 1, element.frame.height > 1 else { return }
        let attachment = XCTAttachment(screenshot: element.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        XCTContext.runActivity(named: "Screenshot: \(name)") { activity in
            activity.add(attachment)
        }
    }

    static func describe(_ element: XCUIElement?) -> String {
        guard let element, element.exists else { return "no element in the app's tree" }
        return "type \(element.elementType.rawValue), id \(element.identifier), label \(element.label), "
            + "text \(text(of: element)), \(element.frame)"
    }
}

/// The WCAG contrast of a text element, from its pixels: its most common colour (the
/// background) against its ink, the colour farthest from the background among those
/// that cover at least 2% of the other pixels.
///
/// Not the most common other colour (T-116, the human's decision of 2026-11-27): on a
/// 1× display (CI) thin strokes rarely cover a whole pixel, so the most common other
/// colour is a half-blended edge (#868686 for #595959 ink on #EEEEEE: 3.2:1 instead of
/// 6.0:1). The 2% floor keeps a few stray pixels from counting as ink.
@MainActor
enum ContrastMeter {
    static func ratio(of element: XCUIElement) -> Double? {
        let frame = element.frame
        guard frame.width > 1, frame.height > 1, frame.maxX.isFinite, frame.maxY.isFinite,
              let image = NSBitmapImageRep(data: element.screenshot().pngRepresentation)?.cgImage
        else { return nil }
        return ratio(of: image)
    }

    static func ratio(of image: CGImage) -> Double? {
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        // Converts to sRGB, from whatever the display's colour space is.
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(
                      data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                      bytesPerRow: image.width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  )
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        guard drawn else { return nil }
        var counts: [Int: Int] = [:]
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            counts[key(pixels[offset], pixels[offset + 1], pixels[offset + 2]), default: 0] += 1
        }
        guard let background = counts.max(by: { $0.value < $1.value })?.key else { return nil }
        let others = counts.filter { $0.key != background }
        let floor = Double(others.values.reduce(0, +)) * inkShare
        let ink = others.filter { Double($0.value) >= floor && ratio($0.key, background) > 1.3 }
            .max { ratio($0.key, background) < ratio($1.key, background) }?.key
        return ink.map { ratio($0, background) }
    }

    /// The share of the non-background pixels a colour needs to count as the ink.
    static let inkShare = 0.02

    /// 5 bits a channel: small differences (dithering, material noise) count as one colour.
    private static func key(_ red: UInt8, _ green: UInt8, _ blue: UInt8) -> Int {
        [red, green, blue].reduce(0) { $0 << 5 | Int($1 >> 3) }
    }

    private static func ratio(_ first: Int, _ second: Int) -> Double {
        let one = luminance(first)
        let two = luminance(second)
        return (max(one, two) + 0.05) / (min(one, two) + 0.05)
    }

    private static func luminance(_ key: Int) -> Double {
        func linear(_ shift: Int) -> Double {
            let value = Double(key >> shift & 31) / 31
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(10) + 0.7152 * linear(5) + 0.0722 * linear(0)
    }
}
