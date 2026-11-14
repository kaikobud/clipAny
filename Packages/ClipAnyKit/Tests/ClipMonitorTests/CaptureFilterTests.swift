import ClipShared
import Testing
@testable import ClipMonitor

struct CaptureFilterTests {
    private let filter = CaptureFilter()
    private let text: Set = [PasteboardType.plainText]
    private let terminal = AppIdentity(bundleID: "com.apple.Terminal", name: "Terminal")
    private let textEdit = AppIdentity(bundleID: "com.apple.TextEdit", name: "TextEdit")
    private let safari = AppIdentity(bundleID: "com.apple.Safari", name: "Safari")

    private func decide(
        _ types: Set<String>? = nil,
        source: AppIdentity?,
        rules: CaptureRules = CaptureRules(),
        runtime: RuntimeCaptureState = RuntimeCaptureState()
    ) -> CaptureDecision {
        filter.evaluate(types: types ?? text, source: source, rules: rules, runtime: runtime)
    }

    @Test func testIgnoredAppNotRecorded() {
        let rules = CaptureRules(ignoredApps: ["com.apple.Terminal"])
        #expect(decide(source: terminal, rules: rules) == .skip(.ignoredApp))
    }

    @Test func testOtherAppStillRecorded() {
        let rules = CaptureRules(ignoredApps: ["com.apple.Terminal"])
        #expect(decide(source: textEdit, rules: rules) == .record)
        // An unknown source is not on the ignore list.
        #expect(decide(source: nil, rules: rules) == .record)
        #expect(decide(source: AppIdentity(bundleID: nil, name: "Unknown"), rules: rules) == .record)
    }

    @Test func testOnlyListedAppsMode() {
        let rules = CaptureRules(ignoredApps: ["com.apple.TextEdit"], appFilterMode: .onlyListed)
        #expect(decide(source: safari, rules: rules) == .skip(.appNotListed))
        #expect(decide(source: textEdit, rules: rules) == .record)
        #expect(decide(source: nil, rules: rules) == .skip(.appNotListed))
    }

    @Test func testIgnoredCustomTypeSkipped() {
        let rules = CaptureRules(ignoredTypes: ["com.example.secret"])
        #expect(decide(text.union(["com.example.secret"]), source: textEdit, rules: rules) == .skip(.ignoredType("com.example.secret")))
        #expect(decide(text, source: textEdit, rules: rules) == .record)
        // Without the rule the same copy is recorded.
        #expect(decide(text.union(["com.example.secret"]), source: textEdit) == .record)
    }

    @Test func testEmptyAndWhitespaceTextIgnored() {
        let rules = CaptureRules()
        for blank in ["", " ", "   ", "\n", "\t \r\n ", "\u{00A0}\u{2003}"] {
            #expect(filter.evaluate(text: blank, rules: rules) == .skip(.emptyText), "\(blank.unicodeScalars.map(\.value))")
        }
        for kept in ["x", " x ", "\nhello\n", "0"] {
            #expect(filter.evaluate(text: kept, rules: rules) == .record)
        }
        // No text at all (an image or files) is not "empty text".
        #expect(filter.evaluate(text: nil, rules: rules) == .record)
    }

    @Test func testPausedSkipsAll() {
        let paused = RuntimeCaptureState(isPaused: true)
        // F-41 AC1: the next 3 copies are not recorded, from any app.
        for source in [textEdit, safari, terminal] {
            #expect(decide(source: source, runtime: paused) == .skip(.paused))
        }
        #expect(decide([PasteboardType.png], source: nil, runtime: paused) == .skip(.paused))
        // Resuming records again.
        #expect(decide(source: textEdit, runtime: RuntimeCaptureState(isPaused: false)) == .record)
    }

    @Test func testIgnoreNextSkips() {
        #expect(decide(source: textEdit, runtime: RuntimeCaptureState(ignoreNext: true)) == .skip(.ignoreNext))
    }

    @Test func testStagesRunInOrder() {
        let rules = CaptureRules(ignoredApps: ["com.apple.Terminal"], ignoredTypes: ["com.example.secret"])
        let everything = text.union(["com.example.secret", "org.nspasteboard.ConcealedType"])
        let paused = RuntimeCaptureState(isPaused: true, ignoreNext: true)

        // Markers first, then the app, then custom types, then paused, then ignore-next.
        #expect(decide(everything, source: terminal, rules: rules, runtime: paused) ==
            .skip(.privacyMarker("org.nspasteboard.ConcealedType")))
        #expect(decide(text.union(["com.example.secret"]), source: terminal, rules: rules, runtime: paused) == .skip(.ignoredApp))
        #expect(decide(text.union(["com.example.secret"]), source: textEdit, rules: rules, runtime: paused) ==
            .skip(.ignoredType("com.example.secret")))
        #expect(decide(text, source: textEdit, rules: rules, runtime: paused) == .skip(.paused))
        #expect(decide(text, source: textEdit, rules: rules, runtime: RuntimeCaptureState(ignoreNext: true)) == .skip(.ignoreNext))
    }
}
