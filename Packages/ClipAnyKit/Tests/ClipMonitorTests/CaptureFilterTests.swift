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

    // MARK: Universal Clipboard (F-61)

    @Test func testRemoteClipboardIgnoredWhenToggleOn() {
        let remoteCopy = text.union([CaptureRules.remoteClipboardType])
        let other = SourceAppResolver.otherDevice
        // F-61 AC1: with "Ignore copies from other devices" on, nothing is recorded.
        let toggleOn = CaptureRules(ignoreRemoteDevices: true)
        #expect(toggleOn.ignoredTypes.contains(CaptureRules.remoteClipboardType))
        #expect(decide(remoteCopy, source: other, rules: toggleOn) == .skip(.ignoredType(CaptureRules.remoteClipboardType)))
        // Local copies are still recorded.
        #expect(decide(text, source: textEdit, rules: toggleOn) == .record)
        // EC-20: off (the default), the remote copy is recorded.
        let toggleOff = CaptureRules()
        #expect(!toggleOff.ignoreRemoteDevices)
        #expect(!toggleOff.ignoredTypes.contains(CaptureRules.remoteClipboardType))
        #expect(decide(remoteCopy, source: other, rules: toggleOff) == .record)
    }

    // MARK: Ignore by regular expression (F-40)

    private static let apiKeyPattern = #"^sk-[A-Za-z0-9]{20,}$"#

    @Test func testRegexIgnoresMatchingText() {
        let rules = CaptureRules(ignoredRegexes: [Self.apiKeyPattern])
        // F-40 AC1: the key is not stored.
        #expect(filter.evaluate(text: "sk-ABCDEFGHIJKLMNOPQRSTUV", rules: rules) == .skip(.ignoredRegex))
        // Any listed pattern is enough; a pattern may match anywhere in the text.
        let several = CaptureRules(ignoredRegexes: ["^never$", "password: \\S+"])
        #expect(filter.evaluate(text: "user: kai\npassword: hunter2", rules: several) == .skip(.ignoredRegex))
    }

    @Test func testNonMatchingTextRecorded() {
        let rules = CaptureRules(ignoredRegexes: [Self.apiKeyPattern])
        // F-40 AC1: "hello" is recorded.
        #expect(filter.evaluate(text: "hello", rules: rules) == .record)
        // Too short, and not anchored at the start: both recorded.
        #expect(filter.evaluate(text: "sk-ABC", rules: rules) == .record)
        #expect(filter.evaluate(text: "my key sk-ABCDEFGHIJKLMNOPQRSTUV", rules: rules) == .record)
        // Patterns match as written (case-sensitive) unless they say otherwise.
        #expect(filter.evaluate(text: "SK-ABCDEFGHIJKLMNOPQRSTUV", rules: rules) == .record)
        // No text (an image) never reaches the patterns.
        #expect(filter.evaluate(text: nil, rules: CaptureRules(ignoredRegexes: [".*"])) == .record)
    }

    @Test func testInvalidRegexIgnoredAtRuntime() {
        let patterns = ["(", "", "[a-", Self.apiKeyPattern]
        let stage = RegexIgnoreStage(patterns: patterns)
        // F-40 AC2: the invalid entries are dropped (by position), the valid one still applies.
        #expect(stage.invalidPositions == [0, 1, 2])
        #expect(stage.count == 1)
        #expect(filter.evaluate(text: "sk-ABCDEFGHIJKLMNOPQRSTUV", ignoring: stage) == .skip(.ignoredRegex))
        #expect(filter.evaluate(text: "(", ignoring: stage) == .record)
        // Only invalid patterns: everything is recorded, nothing crashes.
        let rules = CaptureRules(ignoredRegexes: ["(", "*"])
        #expect(filter.evaluate(text: "hello", rules: rules) == .record)
    }

    /// A catastrophic pattern runs out of time and counts as not matching; the next
    /// pattern still runs.
    @Test(.timeLimit(.minutes(1)))
    func testCatastrophicRegexBoundedByTimeLimit() {
        let stage = RegexIgnoreStage(patterns: ["(a+)+$", "^a+b$"], timeLimit: .milliseconds(30))
        let text = String(repeating: "a", count: 64) + "b"
        let start = ContinuousClock.now

        #expect(filter.evaluate(text: text, ignoring: stage) == .skip(.ignoredRegex))
        #expect(filter.evaluate(text: text + "c", ignoring: stage) == .record)
        #expect(ContinuousClock.now - start < .seconds(5))
        #expect(RegexIgnoreStage.defaultTimeLimit <= .milliseconds(100))
    }

    @Test func testRegexSeesOnlyFirst100kCharacters() {
        let stage = RegexIgnoreStage(patterns: ["SECRET"])
        let early = String(repeating: "x", count: 99990) + "SECRET"
        let late = String(repeating: "x", count: 100_000) + "SECRET"
        #expect(filter.evaluate(text: early, ignoring: stage) == .skip(.ignoredRegex))
        #expect(filter.evaluate(text: late, ignoring: stage) == .record)
        #expect(RegexIgnoreStage.capped("short") == "short")
    }

    // MARK: Content-type filter (F-07)

    @Test func testImagesUncheckedSkipsScreenshot() {
        let rules = CaptureRules(saveImages: false)
        // A screenshot copied to the clipboard is PNG (or TIFF) data only (F-07 AC1).
        #expect(decide([PasteboardType.png], source: nil, rules: rules) == .skip(.contentType(.image)))
        #expect(decide([PasteboardType.tiff, "com.apple.screencapture.metadata"], source: nil, rules: rules) ==
            .skip(.contentType(.image)))
        // Text and files are still recorded.
        #expect(decide(text, source: textEdit, rules: rules) == .record)
        #expect(decide([PasteboardType.fileURL], source: nil, rules: rules) == .record)
        // With Images checked the screenshot is recorded.
        #expect(decide([PasteboardType.png], source: nil) == .record)
    }

    @Test func testFilesUncheckedTextStillRecorded() {
        let rules = CaptureRules(saveText: true, saveFiles: false)
        // F-07 AC2: plain text is still recorded.
        #expect(decide(text, source: textEdit, rules: rules) == .record)
        #expect(decide([PasteboardType.rtf, PasteboardType.plainText], source: textEdit, rules: rules) == .record)
        // Files are not, even when the copy also carries an icon image and the names as text.
        let fileCopy: Set = [PasteboardType.fileURL, PasteboardType.tiff, PasteboardType.plainText]
        #expect(decide(fileCopy, source: nil, rules: rules) == .skip(.contentType(.file)))
        // Unchecking Text skips plain and rich text alike.
        let noText = CaptureRules(saveText: false)
        #expect(decide(text, source: textEdit, rules: noText) == .skip(.contentType(.text)))
        #expect(decide([PasteboardType.html], source: textEdit, rules: noText) == .skip(.contentType(.richText)))
        #expect(decide([PasteboardType.url], source: textEdit, rules: noText) == .skip(.contentType(.text)))
    }

    @Test func testAllUncheckedRecordsNothing() {
        let rules = CaptureRules(saveText: false, saveImages: false, saveFiles: false)
        let copies: [Set<String>] = [
            text,
            [PasteboardType.rtf],
            [PasteboardType.png],
            [PasteboardType.jpeg, PasteboardType.plainText],
            [PasteboardType.fileURL],
        ]
        for types in copies {
            guard case .skip(.contentType) = decide(types, source: textEdit, rules: rules) else {
                Issue.record("\(types.sorted()) was not skipped by the content-type filter")
                continue
            }
        }
        // Content clipAny doesn't store at all is left to the builder (`.unsupported`).
        #expect(decide(["com.example.custom"], source: textEdit, rules: rules) == .record)
    }

    @Test func testContentTypeStageRunsBeforePause() {
        let rules = CaptureRules(saveImages: false, ignoredTypes: ["com.example.secret"])
        let paused = RuntimeCaptureState(isPaused: true, ignoreNext: true)
        // Custom types come first, then the content type, then paused / ignore next.
        #expect(decide([PasteboardType.png, "com.example.secret"], source: nil, rules: rules, runtime: paused) ==
            .skip(.ignoredType("com.example.secret")))
        #expect(decide([PasteboardType.png], source: nil, rules: rules, runtime: paused) == .skip(.contentType(.image)))
        #expect(decide(text, source: nil, rules: rules, runtime: paused) == .skip(.paused))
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
