# clipAny: Architecture

Stage 2 (architect), attempt 1, 2026-11-14. Input: `docs/01-requirements.md` (Gate 1 PASS: F-01…F-68, NFR-01…NFR-19, EC-01…EC-32).
Companion documents: `docs/adr/0001…0014`, `docs/03-tasks.md` (backlog T-001…T-102), `docs/traceability.md`.

| ADR | Decision |
|---|---|
| [0001](adr/0001-storage-engine-grdb-sqlite.md) | Storage: GRDB 7 / SQLite with `secure_delete`, not SwiftData |
| [0002](adr/0002-project-generation-and-module-layout.md) | XcodeGen app shell plus a local SwiftPM package, one target per module |
| [0003](adr/0003-sandboxing-and-distribution.md) | Non-sandboxed, Developer ID, notarized, Hardened Runtime with no exceptions |
| [0004](adr/0004-third-party-dependencies.md) | Dependencies: KeyboardShortcuts, Sparkle, GRDB only |
| [0005](adr/0005-search-algorithm.md) | In-memory index: exact, fzf-v1 fuzzy, ICU regex, mixed cascade |
| [0006](adr/0006-popup-window-technology.md) | Non-activating `NSPanel` hosting SwiftUI |
| [0007](adr/0007-hotkey-library.md) | KeyboardShortcuts for global hotkeys, own matcher in the popup, no global key monitors |
| [0008](adr/0008-launch-at-login.md) | `SMAppService.mainApp` directly |
| [0009](adr/0009-app-lifecycle-appkit.md) | AppKit lifecycle and our own Settings window |
| [0010](adr/0010-blob-storage-and-secure-deletion.md) | Inline ≤256 KB / file blobs above, scrub on delete |
| [0011](adr/0011-pasteboard-access-and-concurrency.md) | One `PasteboardService` actor, `Clock`-driven polling |
| [0012](adr/0012-toolchain-ci-and-test-frameworks.md) | Swift 6.0 baseline, macOS 14 APIs, CI on `macos-14` (on `macos-15` since 2026-11-27, T-115; Xcode 16.3–16.4 / Swift 6.1, the pinned packages' floor, T-116) with local parity (`make ci`, actionlint, Xcode override), test framework split |
| [0013](adr/0013-settings-persistence.md) | `UserDefaults` behind a typed `SettingsStore` |
| [0014](adr/0014-accessibility-permission-policy.md) | Accessibility prompt only on two explicit user actions |
| [0015](adr/0015-mac-app-store-distribution.md) | Mac App Store distribution (withdrawn 2026-11-26) |
| [0016](adr/0016-distribution-website-and-github-releases.md) | Distribution: clipAny website and GitHub Releases; appcast on GitHub Pages; ad-hoc signed, no Developer ID |

---

## 1. Context

```mermaid
flowchart LR
    user([User<br/>keyboard / mouse])
    subgraph mac[macOS 14+ on Apple Silicon]
        clip[clipAny.app<br/>LSUIElement menu bar agent]
        pb[(NSPasteboard<br/>general)]
        apps[Other apps<br/>TextEdit, Safari, Finder,<br/>password managers]
        tcc[TCC<br/>Accessibility / Notifications]
        sm[ServiceManagement<br/>Login Items]
        sc[Shortcuts.app<br/>App Intents]
        fs[(~/Library/Application Support/clipAny/<br/>+ preferences domain)]
    end
    gh[(Appcast + updates<br/>HTTPS, EdDSA-signed)]

    user -- hotkey / clicks / typing --> clip
    apps -- copy --> pb
    clip -- poll changeCount, read --> pb
    clip -- write on select --> pb
    clip -- synthetic ⌘V CGEvent<br/>only if trusted --> apps
    clip -- AXIsProcessTrusted / prompt per ADR-0014 --> tcc
    clip -- register / unregister --> sm
    sc -- intents --> clip
    clip -- read / write 0600 --> fs
    clip -- Sparkle only (NFR-08) --> gh
```

There's no other network endpoint, no telemetry and no crash upload.

## 2. Containers and modules

```mermaid
flowchart TB
    subgraph App["clipAny (Xcode app target): composition root"]
        main[main.swift / AppDelegate]
        env[AppEnvironment]
        coord[CaptureCoordinator<br/>PopupCoordinator<br/>IntentsService]
        intents[App Intents]
    end
    subgraph Kit["Packages/ClipAnyKit (SwiftPM)"]
        shared[ClipShared<br/>models · protocols · AppConfig · Log]
        settings[ClipSettings<br/>SettingsStore · LoginItem]
        settingsUI[ClipSettingsUI<br/>Settings window & tabs]
        history[ClipHistory<br/>GRDB store · BlobStore]
        monitor[ClipMonitor<br/>PasteboardService · ClipboardMonitor<br/>CaptureFilter · ClipBuilder · OCR]
        search[ClipSearch<br/>SearchIndex · engines]
        perms[ClipPermissions<br/>Accessibility · Notifications]
        paster[ClipPaster<br/>Paster · KeyEventPoster · KeyCodeResolver]
        hotkeys[ClipHotkeys<br/>HotkeyService · LocalShortcutMatcher<br/>CyclingController · ConflictDetector]
        popup[ClipPopupUI<br/>PopupPanel · PopupController · PopupViewModel · views]
        menubar[ClipMenuBar<br/>StatusItemController]
        updates[ClipUpdates<br/>SparkleUpdateController]
    end
    grdb[(GRDB)] --- history
    ks[(KeyboardShortcuts)] --- hotkeys
    ks --- settingsUI
    sparkle[(Sparkle)] --- updates

    settings --> shared
    settingsUI --> settings
    settingsUI --> hotkeys
    history --> shared
    monitor --> shared
    search --> shared
    perms --> shared
    paster --> perms
    hotkeys --> settings
    popup --> settings
    popup --> search
    popup --> hotkeys
    menubar --> settings
    updates --> shared
    App --> Kit
```

Arrows mean "depends on". **No UI target (`ClipPopupUI`, `ClipMenuBar`, `ClipSettingsUI`) depends on `ClipHistory`.** They reach persistence only through the `HistoryReading` / `HistoryEditing` protocols in `ClipShared`, and the composition root injects those. The SwiftPM target graph enforces this at compile time. CI also runs `scripts/check-module-deps.sh` (ADR-0002).

### 2.1 Repository layout

```
ClipAny/
├── project.yml                    # XcodeGen. APP_BUNDLE_ID / APP_PRODUCT_NAME defined once here
├── Makefile                       # bootstrap · generate · lint · format · build · test · coverage · perf · ci
├── .swiftlint.yml  .swiftformat  .editorconfig  .gitignore (ignores *.xcodeproj, .build, DerivedData, .tools)
├── App/
│   ├── Sources/                   # main.swift, AppDelegate, AppEnvironment, coordinators, Intents/
│   ├── Resources/                 # Assets.xcassets (4 template menu bar glyphs, AppIcon), Localizable.xcstrings (all modules), AppShortcuts.xcstrings
│   ├── Info.plist                 # LSUIElement, SUFeedURL, SUPublicEDKey, SUEnableSystemProfiling = NO
│   └── clipAny.entitlements       # empty dict (ADR-0003)
├── Packages/ClipAnyKit/
│   ├── Package.swift
│   ├── Sources/{ClipShared,ClipSettings,ClipSettingsUI,ClipHistory,ClipMonitor,ClipSearch,
│   │            ClipPermissions,ClipPaster,ClipHotkeys,ClipPopupUI,ClipMenuBar,ClipUpdates,ClipTestSupport}/
│   └── Tests/{<Target>Tests…, ClipPerfKitTests}/
├── Tests/
│   ├── ClipAnyAppTests/           # app-hosted Swift Testing
│   ├── ClipAnyPerfTests/          # app-hosted XCTest performance
│   ├── ClipAnyUITests/            # XCUITest
│   └── TestPlans/{Unit,Performance,Manual}.xctestplan
├── scripts/                       # bootstrap.sh, tool-versions.env, select-xcode.sh, ci-local.sh, lint.sh,
│                                  # coverage-gate.sh, check-module-deps.sh, check-architectures.sh, verify-signature.sh,
│                                  # build-release.sh, notarize.sh, make-appcast.sh
├── .github/workflows/{ci.yml,release.yml}
└── docs/
```

## 3. Module breakdown

Notation: **Isolation** says where the code runs. "Sendable value" means a struct or enum whose stored properties are all `Sendable`. Every public protocol below is declared in the module named, unless it says `ClipShared`.

### 3.1 Shared (`ClipShared`)

**Responsibility:** domain value types, boundary protocols, configuration, paths, logging, pure helpers (`ActionResolver`, `TitleSanitizer`, `HexColor`). No AppKit, no UI.
**Dependencies:** Foundation, os, CryptoKit.
**Isolation:** types are `Sendable` values. Protocols declare their own isolation.

```swift
// Configuration: the ONE Swift constant for the bundle id and product name (mirrors project.yml)
public struct AppConfig: Sendable, Equatable {
    public let bundleIdentifier: String
    public let productName: String
    public static let fallback = AppConfig(bundleIdentifier: "com.clipany.app", productName: "clipAny")
    public static func fromBundle(_ bundle: Bundle) -> AppConfig   // Info.plist values, else .fallback
}
public struct AppPaths: Sendable, Equatable {
    public let dataDirectory: URL                       // ~/Library/Application Support/<productName>/
    public var databaseURL: URL { get }                 // <data>/history.sqlite
    public var blobsDirectory: URL { get }              // <data>/blobs/
    public static func production(config: AppConfig, fileManager: FileManager = .default) throws -> AppPaths
    public static func rooted(at url: URL) -> AppPaths  // tests; DEBUG-only CLIPANY_DATA_DIR
}
public enum LogCategory: String, Sendable, CaseIterable {
    case app, monitor, store, search, popup, menuBar, hotkeys, paster, permissions, settings, updates, intents, perf
}
public enum Log { public static func logger(_ c: LogCategory, config: AppConfig = .current) -> Logger }

// Domain
public struct ItemID: Hashable, Sendable, Codable, Comparable { public let rawValue: Int64 }
public enum ItemKind: String, Sendable, Codable, CaseIterable { case text, richText, image, file, color }
public struct ContentHash: Hashable, Sendable { public let bytes: Data }            // SHA-256
public struct AppIdentity: Hashable, Sendable, Codable {
    public let bundleID: String?; public let name: String; public let isRemoteDevice: Bool  // EC-20 "Other device"
}
public struct PinKey: Hashable, Sendable, Codable, RawRepresentable {             // F-28
    public static let allowed: [PinKey]   // B–Z minus V, W, Z (A also excluded) + [ ] ; ' . / - = \
    public init?(rawValue: String)        // nil for A, V, W, Z, digits, anything else
}
public struct TypedData: Sendable, Equatable { public let type: String; public let data: Data }   // one UTI + bytes
public struct Representation: Sendable, Equatable {
    public let pasteboardItemIndex: Int; public let type: String; public let data: Data
}
public struct NewClip: Sendable, Equatable {
    public var kind: ItemKind; public var title: String; public var hasMoreLines: Bool; public var searchText: String   // ≤ 100_000 chars
    public var contentHash: ContentHash; public var representations: [Representation]
    public var source: AppIdentity?; public var thumbnailPNG: Data?; public var pixelSize: PixelSize?
    public var colorHex: String?; public var fileCount: Int; public var byteSize: Int64; public var capturedAt: Date
}
public struct ClipSummary: Sendable, Equatable, Identifiable {                     // what the list shows; no bytes
    public let id: ItemID; public let kind: ItemKind; public let title: String; public let customTitle: String?
    public let isPinned: Bool; public let pinKey: PinKey?; public let pinOrder: Int?
    public let copyCount: Int; public let firstCopiedAt: Date; public let lastCopiedAt: Date
    public let source: AppIdentity?; public let thumbnailPNG: Data?; public let pixelSize: PixelSize?
    public let byteSize: Int64; public let colorHex: String?; public let fileCount: Int
    public let isProtected: Bool; public let collection: ItemCollection; public let expiresAt: Date?   // v2 (M5)
    public let hasMoreLines: Bool                                                   // v2; F-50 AC2
}
public struct ClipContent: Sendable, Equatable {
    public let id: ItemID; public let kind: ItemKind; public let representations: [Representation]
    public var plainText: String? { get }   // derived: .string, else RTF/HTML → plain
    public var fileURLs: [URL] { get }
}
public struct SearchDocument: Sendable, Equatable { public let id: ItemID; public let title: String; public let text: String; public let ocrText: String? }
public enum SortOrder: String, Sendable, Codable, CaseIterable { case lastCopied, firstCopied, copyCount }
public enum PinPlacement: String, Sendable, Codable, CaseIterable { case top, bottom }
public enum ClearScope: Sendable { case unpinned, all }       // F-43; both spare snippets (F-64), unpinned also spares protected (F-67)
public enum ItemCollection: String, Sendable, Codable { case history, snippet }   // F-64 (v2)
public struct RetentionPolicy: Sendable, Equatable { public var historyLimit: Int; public var sort: SortOrder }
public enum RecordOutcome: Sendable, Equatable { case inserted(ItemID, evicted: [ItemID]), merged(ItemID, evicted: [ItemID]) }
public struct PasteboardSnapshot: Sendable, Equatable {
    public let changeCount: Int; public let items: [[TypedData]]; public let types: Set<String>
}

// Boundary protocols (implemented elsewhere, injected by App)
public protocol ClipRecording: Sendable {                                   // ClipHistory implements; ClipMonitor uses
    func record(_ clip: NewClip, policy: RetentionPolicy) async throws -> RecordOutcome
    func touch(_ id: ItemID, at date: Date) async throws                     // EC-25: own copy updates the timestamp
    func forget(_ id: ItemID) async throws                                   // F-42
    func setOCRText(_ text: String, for id: ItemID) async throws             // F-18
}
public protocol HistoryReading: Sendable {                                  // UI-facing reads
    func summaries(sort: SortOrder) async throws -> [ClipSummary]
    func summaryChanges(sort: SortOrder) -> AsyncThrowingStream<[ClipSummary], any Error>
    func content(for id: ItemID) async throws -> ClipContent
    func searchDocuments() async throws -> [SearchDocument]
    func summary(at position: Int, sort: SortOrder) async throws -> ClipSummary?   // F-60
    func databaseSizeBytes() async throws -> Int64
}
public protocol HistoryEditing: Sendable {                                  // UI-facing mutations
    func delete(_ ids: [ItemID]) async throws                                // scrubbed (NFR-13)
    func clear(_ scope: ClearScope) async throws -> Int
    func setPinned(_ pinned: Bool, for id: ItemID, key: PinKey?) async throws
    func setPinKey(_ key: PinKey?, for id: ItemID) async throws
    func setCustomTitle(_ title: String?, for id: ItemID) async throws
    func movePin(_ id: ItemID, to index: Int) async throws
    func replaceText(_ text: String, for id: ItemID) async throws            // F-29 AC2
    func insertManualText(_ text: String, at date: Date) async throws -> ItemID   // F-58
    func applyRetention(_ policy: RetentionPolicy) async throws -> [ItemID]  // F-35 AC2
}
public protocol PasteboardWriting: Sendable {                               // ClipMonitor.PasteboardService implements
    func write(_ content: ClipContent, mode: PasteboardWriteMode) async -> Int   // returns new changeCount
    func clearContents() async -> Int                                        // F-45
}
public enum PasteboardWriteMode: Sendable { case full, plainTextKeepingFiles }  // F-23 AC2
@MainActor public protocol AccessibilityPermissionProviding: AnyObject {    // ClipPermissions implements (ADR-0014)
    var isTrusted: Bool { get }                                              // AXIsProcessTrusted(): never prompts
    func requestSystemPrompt(reason: AccessibilityPromptReason)
}
public enum AccessibilityPromptReason: Sendable, Equatable { case userEnabledAutoPaste, userClickedGrantAccess }
@MainActor public protocol UpdateControlling: AnyObject {                   // ClipUpdates implements
    var automaticallyChecksForUpdates: Bool { get set }
    var canCheckForUpdates: Bool { get }
    func checkForUpdates()
}
public enum SelectGesture: Sendable { case primary, alternate, plain }       // ↩ / ⌥↩ / ⌥⇧↩ (and clicks)
public enum PasteAction: Sendable, Equatable { case copy, paste, pastePlain }
public enum ActionResolver {                                                // F-21/F-22/F-23/F-24 role swap, pure
    public static func action(for g: SelectGesture, autoPaste: Bool, alwaysPlain: Bool) -> PasteAction
}
```

### 3.2 Settings (`ClipSettings` + `ClipSettingsUI`)

**Responsibility:** typed settings with defaults and clamping (ADR-0013), login item (ADR-0008), the Settings window (ADR-0009).
**Dependencies:** `ClipSettings` → ClipShared, ServiceManagement. `ClipSettingsUI` → ClipSettings, ClipHotkeys, KeyboardShortcuts.
**Isolation:** `@MainActor`. Non-main consumers get `Sendable` snapshots.

```swift
@MainActor @Observable public final class SettingsStore {
    public init(defaults: UserDefaults)
    // General
    public var autoPaste: Bool; public var alwaysPastePlain: Bool; public var historyCycling: Bool
    public var searchMode: SearchModeSetting; public var notificationsEnabled: Bool
    // Storage
    public var saveText: Bool; public var saveImages: Bool; public var saveFiles: Bool
    public var historySize: Int            // clamped 1…9_999 (F-35 AC3)
    public var sortOrder: SortOrder; public var maxItemSizeMB: Int; public var oversizeBehaviour: OversizeBehaviour
    public var expiryEnabled: Bool; public var expiryDays: Int
    // Appearance
    public var popupPosition: PopupPositionSetting; public var popupScreen: ScreenChoice; public var pinPlacement: PinPlacement
    public var imageHeight: Int; public var maxVisibleRows: Int; public var previewAutoOpen: Bool; public var previewDelayMs: Int
    public var highlightStyle: HighlightStyle; public var showSpecialSymbols: Bool; public var showHexSwatch: Bool
    public var showAppIcons: Bool; public var showMenuBarIcon: Bool; public var menuBarIconStyle: MenuBarIconStyle
    public var showRecentCopy: Bool; public var recentCopyLength: Int; public var searchFieldVisibility: SearchFieldVisibility
    public var showHeader: Bool; public var showFooter: Bool; public var popupFrame: CGRect?; public var lastPopupOrigin: CGPoint?
    // Ignore
    public var ignoredApps: [String]; public var appFilterMode: AppFilterMode; public var ignoredTypes: [String]
    public var ignoreRemoteDevices: Bool; public var ignoredRegexes: [String]
    // Advanced
    public var paused: Bool; public var clearOnQuit: Bool; public var clearSystemClipboardOnClear: Bool
    public var confirmBeforeClearing: Bool; public var checkIntervalMs: Int   // clamped 100…2_000
    public var captureRules: CaptureRules { get }                // Sendable snapshot
    public func captureRulesStream() -> AsyncStream<CaptureRules>
    public func resetToDefaults()
}
public struct CaptureRules: Sendable, Equatable {               // consumed by ClipMonitor off main
    public static let alwaysIgnoredTypes: Set<String> =          // NFR-11, not removable (F-39 AC2)
        ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType"]
    public var saveText, saveImages, saveFiles: Bool
    public var ignoredApps: Set<String>; public var appFilterMode: AppFilterMode
    public var ignoredTypes: Set<String>; public var ignoreRemoteDevices: Bool
    public var ignoredRegexes: [String]; public var maxItemBytes: Int64?; public var oversizeBehaviour: OversizeBehaviour
    public var checkInterval: Duration; public var retention: RetentionPolicy
}
@MainActor public protocol LoginItemControlling: AnyObject {
    var status: LoginItemStatus { get }; func setEnabled(_ enabled: Bool) throws; func refresh()
}
// ClipSettingsUI
@MainActor public final class SettingsWindowController {
    public init(settings: SettingsStore, loginItem: LoginItemControlling, updates: UpdateControlling,
                accessibility: AccessibilityPermissionProviding, conflicts: ShortcutConflictChecking,
                maintenance: SettingsMaintenanceActions)            // erase all, export/import, db size, pins editing
    public func show(tab: SettingsTab? = nil)
}
```

### 3.3 HistoryStore (`ClipHistory`)

**Responsibility:** persistence (ADR-0001, ADR-0010): schema and migrations, record and dedup, eviction, pins, delete and clear with scrubbing, change observation, search documents.
**Dependencies:** ClipShared, GRDB.
**Isolation:** `final class HistoryStore: ClipRecording, HistoryReading, HistoryEditing, Sendable` holds `let writer: any DatabaseWriter` (Sendable in GRDB 7) and `let blobs: BlobStore` (an actor). All work runs inside GRDB's serialized writer queue or concurrent readers. **Nothing runs on the main actor.**

```swift
public final class HistoryStore: ClipRecording, HistoryReading, HistoryEditing, Sendable {
    public static func openOnDisk(paths: AppPaths, clock: any Clock<Duration>) async throws -> HistoryStore
    public static func inMemory() throws -> HistoryStore             // tests
    public func checkpointTruncate() async throws                    // ADR-0001 WAL scrub
    public func integrityCheck() async throws -> Bool                // NFR-18
    public func close() async throws                                 // on quit / erase
}
actor BlobStore {
    init(directory: URL)
    func write(_ data: Data) throws -> String                         // returns blobName, file 0600
    func read(_ name: String) throws -> Data
    func scrub(_ name: String) throws                                 // zero-fill, fsync, truncate, unlink
    func sweepOrphans(referenced: Set<String>) throws -> Int
}
struct DatabaseFactory { static func migrator() -> DatabaseMigrator; static func configuration() -> Configuration }
```

**Expiry (F-63, T-094).** `ExpirySweeper` (an actor) removes expired items through the scrubbing path: on launch before the list and the search index are read, every hour, and when the next item's own time to live ends (`MIN(expiresAt)`). The global age limit is applied on launch and hourly only, never when the setting changes: typing "30" must not delete everything older than 3 days. It spares pins, protected items and snippets; an item's own time to live ends for those too. Quitting waits for a sweep that is running.

### 3.4 ClipboardMonitor (`ClipMonitor`)

**Responsibility:** the only owner of `NSPasteboard` (ADR-0011): polling, snapshotting, privacy filtering, capture rules, building `NewClip`s, own-write detection, forgetting cleared secrets, OCR enrichment.
**Dependencies:** ClipShared, AppKit (`NSPasteboard`, `NSWorkspace`), ImageIO, Vision, CryptoKit.
**Isolation:** `PasteboardService` actor, `ClipboardMonitor` actor, `OCRService` actor. `CaptureFilter` and `ClipBuilder` are pure `Sendable` structs (no isolation). `FrontmostAppTracker` is `@MainActor` and publishes through `OSAllocatedUnfairLock`.

```swift
public protocol RawPasteboard: AnyObject {                     // NOT Sendable; confined to PasteboardService
    var changeCount: Int { get }
    var types: [String]? { get }
    var itemTypeLists: [[String]] { get }
    func data(itemIndex: Int, type: String) -> Data?
    func write(_ items: [[TypedData]]) -> Int
    func clearContents() -> Int
}
public protocol PasteboardAccessing: PasteboardWriting {
    func changeCount() async -> Int
    func snapshot(limits: SnapshotLimits) async -> SnapshotResult   // .snapshot, .skippedPrivate(marker), .tooLarge(bytes), .unstable, .empty
    func isSelfWrite(changeCount: Int) async -> Bool
}
public actor PasteboardService: PasteboardAccessing { public init(factory: @escaping @Sendable () -> any RawPasteboard) }
public struct CaptureFilter: Sendable {
    public func evaluate(types: Set<String>, source: AppIdentity?, rules: CaptureRules, runtime: RuntimeCaptureState) -> CaptureDecision
    public func evaluate(text: String?, rules: CaptureRules) -> CaptureDecision    // empty / regex stage
}
public struct ClipBuilder: Sendable { public func build(_ s: PasteboardSnapshot, source: AppIdentity?, now: Date) throws -> NewClip? }
public protocol FrontmostAppProviding: Sendable { func current() -> AppIdentity? }
public actor ClipboardMonitor {
    public init(pasteboard: any PasteboardAccessing, recorder: any ClipRecording, frontmost: any FrontmostAppProviding,
                clock: any Clock<Duration>, rules: CaptureRules)
    public nonisolated var events: AsyncStream<MonitorEvent> { get }
    public func start(); public func stop(); public func pause(); public func resume()   // EC-13
    public func update(rules: CaptureRules)
    public func setPaused(_ paused: Bool); public func ignoreNextCopy()                     // F-41
    public func tick() async                                                                // one poll (tests)
}
public enum MonitorEvent: Sendable, Equatable {
    case recorded(ItemID, kind: ItemKind), merged(ItemID), touched(ItemID), forgotten(ItemID)
    case skipped(SkipReason), tooLarge(bytes: Int64), evicted([ItemID])
}
public actor OCRService { public func recognize(png: Data) async throws -> String }   // VNRecognizeTextRequest, .accurate, auto language
```

**Full disk (EC-34, T-102):** `record` throws `HistoryStoreError.diskFull` for `SQLITE_FULL`, `ENOSPC` and `EDQUOT`, from the database or a blob file, with nothing stored, changed or evicted. The monitor recognises it through `DiskFullReporting` and emits `.diskFull`; other failures are only logged. `CaptureCoordinator` reports one notice per run of failures: `PopupNotice.diskFull` (at the next opening if the popup is closed) and a notification if F-59 is on.

### 3.5 Search (`ClipSearch`)

**Responsibility:** the index and engines (ADR-0005).
**Dependencies:** ClipShared.
**Isolation:** `SearchIndex` actor. Engines are `Sendable` structs and run inside the caller's task.

```swift
public enum SearchMode: String, Sendable, CaseIterable { case exact, fuzzy, regex, mixed }
public struct SearchHit: Sendable, Equatable { public let id: ItemID; public let score: Int; public let titleHighlights: [Range<Int>] }
public protocol SearchEngine: Sendable { func search(_ query: String, in docs: [SearchDocument]) async throws -> [SearchHit] }
public struct ExactSearchEngine: SearchEngine {}
public struct FuzzySearchEngine: SearchEngine { public static let maxQueryLength = 64 }
public struct RegexSearchEngine: SearchEngine {}
public struct MixedSearchEngine: SearchEngine {}
public protocol SearchServing: Sendable {
    func replaceAll(_ docs: [SearchDocument]) async
    func upsert(_ doc: SearchDocument) async
    func remove(_ ids: Set<ItemID>) async
    func search(_ query: String, mode: SearchMode) async throws -> [SearchHit]   // throws CancellationError only
}
public actor SearchIndex: SearchServing { public init(textCap: Int = 100_000) }
```

### 3.6 Permissions (`ClipPermissions`)

**Responsibility:** Accessibility trust check and the single prompt site (ADR-0014), and notification authorization (F-59).
**Dependencies:** ClipShared, ApplicationServices, UserNotifications.
**Isolation:** `@MainActor`.

```swift
@MainActor public final class AccessibilityPermission: AccessibilityPermissionProviding {
    public init(prompter: AccessibilityPrompter = .init())
    public var isTrusted: Bool { get }                                       // AXIsProcessTrusted()
    public func requestSystemPrompt(reason: AccessibilityPromptReason)       // delegates to the prompter
    public func trustChanges(pollEvery: Duration, timeout: Duration) -> AsyncStream<Bool>
}
@MainActor public struct AccessibilityPrompter {                             // ONLY file allowed to call AXIsProcessTrustedWithOptions
    public func prompt(reason: AccessibilityPromptReason)
}
@MainActor public protocol NotificationPermissionProviding: AnyObject {
    func authorizationStatus() async -> NotificationAuthorization
    func requestAuthorization() async -> Bool          // called only when the user enables F-59
}
```

### 3.7 Paster (`ClipPaster`)

**Responsibility:** put an item on the pasteboard and, when permitted, synthesise ⌘V into the previous app (F-21, F-22, F-23, F-24, EC-22).
**Dependencies:** ClipShared, ClipPermissions, CoreGraphics, Carbon (`TISCopyCurrentKeyboardLayoutInputSource`, `UCKeyTranslate`).
**Isolation:** `@MainActor` (TIS APIs must run on main). Pasteboard writes go through the `PasteboardWriting` actor.

```swift
public enum PasteOutcome: Sendable, Equatable { case copied, pasted, copiedNeedsAccessibility, filesMissing, abandoned }
public struct KeyStroke: Sendable, Equatable { public let keyCode: UInt16; public let command: Bool }
public protocol KeyEventPosting: Sendable { func post(_ stroke: KeyStroke) throws }      // CGEvent at .cghidEventTap
@MainActor public protocol KeyCodeResolving { func keyCodeTypingV() -> UInt16 }         // layout-aware (EC-22)
@MainActor public protocol Pasting: AnyObject {
    func perform(_ action: PasteAction, content: ClipContent, beforeWriting: @MainActor () -> Void) async -> PasteOutcome
}
@MainActor public final class Paster: Pasting {
    public init(pasteboard: any PasteboardWriting, accessibility: AccessibilityPermissionProviding,
                poster: any KeyEventPosting, keyCodes: KeyCodeResolving, clock: any Clock<Duration>,
                postDelay: Duration = .milliseconds(40), files: FileAvailability = FileAvailability())
}
```

Missing files (EC-03, T-084): for a `.file` item, `FileAvailability` (ClipShared) first finds the files that are gone (`lstat` answering "no such file"; off the main thread, 1 s limit, then nothing counts as missing) and the write leaves them out. With none left, nothing is written, the outcome is `.filesMissing`, and the popup stays open with `PopupNotice.filesMissing`. `beforeWriting` closes the popup. A newer action, or the popup opening again, during the check gives `.abandoned`.

Paste sequence: `write(content, mode)` → if `.copy`, return `.copied` → if `!accessibility.isTrusted`, return `.copiedNeedsAccessibility` with **no CGEvent created** → `clock.sleep(postDelay)` so the panel can order out → `poster.post(KeyStroke(keyCode: keyCodes.keyCodeTypingV(), command: true))`. The event's flags are set to **exactly** `.maskCommand`, which overrides a physically held ⌥/⇧ (otherwise ⌥↩ would arrive as ⌥⌘V, and in Finder that means "move") → return `.pasted`.

### 3.8 Hotkeys (`ClipHotkeys`)

**Responsibility:** global hotkeys, in-popup shortcut matching, history cycling and conflict detection (ADR-0007).
**Dependencies:** ClipShared, ClipSettings, KeyboardShortcuts, Carbon (`CopySymbolicHotKeys`).
**Isolation:** `HotkeyService`, `CyclingController` and `ShortcutConflictDetector` are `@MainActor`. `LocalShortcutMatcher` is a pure `Sendable` struct.

```swift
extension KeyboardShortcuts.Name {                 // defaults per §5
    static let togglePopup, pastePrevious, deleteItem, pinItem, togglePreview, protectItem
}
public enum HotkeyEvent: Sendable, Equatable { case togglePopupDown, togglePopupUp, pastePrevious }
@MainActor public protocol HotkeyServicing: AnyObject { var events: AsyncStream<HotkeyEvent> { get }; func start(); func stop() }
public struct KeyModifiers: OptionSet, Sendable, Hashable { command, option, shift, control, capsLock, function }
public struct KeyPress: Sendable, Equatable { public let keyCode: UInt16; public let charactersIgnoringModifiers: String; public let modifiers: KeyModifiers }
public enum PopupCommand: Sendable, Equatable {
    case moveDown, moveUp, pageDown, pageUp, select(SelectGesture), quickSelect(Int, SelectGesture), pin(PinKey)
    case deleteSelected, togglePinSelected, togglePreview, clear(ClearScope), openSettings, escape
    case deleteWordBackward, deleteCharBackward, clearQuery          // ⌃W ⌃H ⌃U ⌘⌫ (F-17), routed to the field
    case toggleProtectSelected, toggleSnippetsView, saveImage        // P2
}
public struct LocalShortcutMatcher: Sendable {
    public init(bindings: LocalBindings)          // snapshot of the customisable ones + pin keys
    public func command(for press: KeyPress, context: MatchContext) -> PopupCommand?   // context: hasMarkedText, previewOpen…
}
@MainActor public final class CyclingController { public func hotkeyDown(popupOpen: Bool) -> CyclingDecision; public func modifiersChanged(_ m: KeyModifiers) -> CyclingDecision }
@MainActor public protocol ShortcutConflictChecking: AnyObject { func conflicts(for shortcut: KeyboardShortcuts.Shortcut) -> [ShortcutConflict] }
public struct ShortcutConflict: Sendable, Equatable { public let kind: Kind; public let localizedName: String }  // system, app, registrationFailed, optionOnlyCharacter
```

**Protect shortcut (F-67, T-095).** ⌥L by default, recordable like the others. ⌥L types "@" on a German keyboard and "ł" on a Polish one, so the default gives way to the search field where the press types an ASCII character or a Latin letter (`KeyPress.typesText`, as if Caps Lock were off: EC-23); a recorded shortcut never does.

### 3.9 PopupUI (`ClipPopupUI`)

**Responsibility:** the panel, placement, view model and SwiftUI views for list, rows, search field, header, footer and preview (ADR-0006).
**Dependencies:** ClipShared, ClipSettings, ClipSearch, ClipHotkeys.
**Isolation:** `@MainActor`.

```swift
@MainActor public protocol PopupActions: AnyObject {            // implemented by App.PopupCoordinator
    func select(_ id: ItemID, gesture: SelectGesture) async      // resolves via ActionResolver → Paster
    func openSettings(); func quit(); func showAbout()
    func confirmClear(_ scope: ClearScope) async -> Bool
    func copyText(_ text: String) async                         // OCR "Copy text" (F-18 AC2)
    func saveImage(_ id: ItemID) async                          // F-68
}
@MainActor @Observable public final class PopupViewModel {
    public init(reader: any HistoryReading, editor: any HistoryEditing, search: any SearchServing,
                settings: SettingsStore, actions: PopupActions, clock: any Clock<Duration>)
    public private(set) var rows: [RowModel]; public private(set) var selection: ItemID?
    public var query: String; public private(set) var isPreviewOpen: Bool; public private(set) var noResults: Bool
    public func willOpen(); public func didClose()
    public func handle(_ command: PopupCommand) async
}
public struct PlacementContext: Sendable {
    public let mouse: CGPoint; public let screens: [ScreenInfo]; public let statusItemFrame: CGRect?
    public let frontWindowFrame: CGRect?; public let lastOrigin: CGPoint?; public let screenChoice: ScreenChoice
}
public enum PopupPlacement { public static func frame(position: PopupPositionSetting, size: CGSize, context: PlacementContext) -> CGRect }
@MainActor public protocol ScreenProviding { func snapshot() -> [ScreenInfo]; func mouseLocation() -> CGPoint }
@MainActor public final class PopupController {
    public init(viewModel: PopupViewModel, settings: SettingsStore, screens: ScreenProviding, windows: FrontWindowProviding)
    public var isOpen: Bool { get }
    public func open(from: OpenSource); public func close(reason: CloseReason); public func toggle(from: OpenSource)
}
```

### 3.10 MenuBar (`ClipMenuBar`)

**Responsibility:** the status item (F-13, F-41, F-46–F-48), including the icon style, the paused dimming and the recent-copy title.
**Dependencies:** ClipShared, ClipSettings.
**Isolation:** `@MainActor`.

```swift
public enum MenuBarIconStyle: String, CaseIterable, Sendable { case clipAny, clipboard, paperclip, stack }  // template assets
@MainActor public protocol StatusItemActions: AnyObject {
    func statusItemPrimaryClick(anchor: CGRect)   // F-13
    func statusItemOptionClick()                  // F-41 pause toggle
    func statusItemOptionShiftClick()             // F-41 ignore next copy
    func openSettings(); func quit()
}
@MainActor public final class StatusItemController {
    public init(settings: SettingsStore, actions: StatusItemActions, statusBar: NSStatusBar = .system)
    public var anchorFrame: CGRect? { get }       // nil when hidden → "Menu bar icon" placement falls back to Cursor (EC-15)
    public func setPaused(_ paused: Bool)
    public func setRecentCopy(_ text: String?)    // truncated to settings.recentCopyLength + "…" (F-48)
}
```

### 3.11 Updates (`ClipUpdates`)

**Responsibility:** Sparkle 2 wrapper (F-55, NFR-17).
**Dependencies:** ClipShared, Sparkle.
**Isolation:** `@MainActor`.

```swift
@MainActor public final class SparkleUpdateController: UpdateControlling {
    public init(startingUpdater: Bool = true)     // SPUStandardUpdaterController
}
```

Info.plist keys:
- `SUFeedURL = $(CLIPANY_APPCAST_URL)` (placeholder `https://updates.example.invalid/appcast.xml`, a reserved domain; T-072)
- `SUPublicEDKey = $(CLIPANY_SPARKLE_PUBLIC_KEY)`
- `SUEnableAutomaticChecks = YES` (F-55 default on)
- `SUScheduledCheckInterval = 86400`
- `SUEnableSystemProfiling = NO` (no telemetry, NFR-08)
- `SUAutomaticallyUpdate = NO`

### 3.12 App (Xcode target `clipAny`): composition root and lifecycle

**Responsibility:** `main.swift`, `AppDelegate`, and `AppEnvironment`, which builds and owns every service. It is the only long-lived "singleton": `AppEnvironment.current` exists so App Intents can reach it.

Coordinators:
- **`CaptureCoordinator`** consumes `MonitorEvent`s. On each event it updates the `SearchIndex`, queues OCR, posts F-59 notifications and updates the F-48 title.
- **`PopupCoordinator`** implements `PopupActions` and `StatusItemActions`. It wires `Paster`, the clear flows (F-43–F-45), the explainer sheet (ADR-0014) and Settings.
- **`LifecycleCoordinator`** handles sleep/wake, clear on quit (F-44), checkpoint on quit and reopen → Settings (F-46).
- **`IntentsService`** backs the F-60 App Intents.

**Isolation:** `@MainActor`, except that the services it owns keep their own isolation.

Start-up order (NFR-19):
1. `SettingsStore`
2. `StatusItemController` (visible within the first run-loop pass)
3. `HotkeyService.start()`
4. A detached task that opens the store, runs the orphan sweep, removes expired items (F-63), loads summaries, runs `SearchIndex.replaceAll` and `monitor.start()`

**The popup before the history has loaded (NFR-19, human decision of 2026-11-23).** The popup window opens at once, before the store is open, and shows a **loading state** ("Loading history…", `PopupListState.loading`; spoken by VoiceOver; key focus stays in the search field) until the first summaries arrive. It never shows "No history yet" for a history that hasn't loaded. `integrity_check` runs before any history is shown (§6). While loading, commands that act on the history (↩, ⌥↩, ⌘n, delete, pin, clear) are taken and do nothing; nothing is queued. A query typed while loading, or before the search index is built, is kept in the loading state and searched as soon as the index is ready. If the store can't be opened, the popup closes before the §6 alert and can't be opened over it.

## 4. Data model

### 4.1 Schema v1 (`v1_initial`, M1)

```sql
CREATE TABLE item (
  id               INTEGER PRIMARY KEY AUTOINCREMENT,
  kind             TEXT    NOT NULL CHECK (kind IN ('text','richText','image','file','color')),
  title            TEXT    NOT NULL,              -- first line, U+FFFC stripped (EC-18), ≤ 1,000 chars
  searchText       TEXT    NOT NULL,              -- ≤ 100,000 chars (NFR-06)
  ocrText          TEXT,                          -- F-18
  contentHash      BLOB    NOT NULL UNIQUE,       -- SHA-256 de-dup key (F-37, EC-12)
  customTitle      TEXT,                          -- F-29
  isPinned         INTEGER NOT NULL DEFAULT 0,
  pinKey           TEXT,                          -- F-28
  pinOrder         INTEGER,                       -- F-29 AC3
  copyCount        INTEGER NOT NULL DEFAULT 1,
  firstCopiedAt    REAL    NOT NULL,              -- seconds since 1970
  lastCopiedAt     REAL    NOT NULL,
  sourceBundleID   TEXT,
  sourceName       TEXT,
  sourceIsRemote   INTEGER NOT NULL DEFAULT 0,    -- EC-20
  byteSize         INTEGER NOT NULL,
  imageWidth       INTEGER,
  imageHeight      INTEGER,
  thumbnail        BLOB,                          -- PNG ≤ 400 px
  colorHex         TEXT,                          -- F-06
  fileCount        INTEGER NOT NULL DEFAULT 0     -- F-05 "+2"
);
CREATE UNIQUE INDEX item_pinKey          ON item(pinKey)   WHERE pinKey IS NOT NULL;
CREATE INDEX        item_pin_lastCopied  ON item(isPinned, lastCopiedAt DESC);
CREATE INDEX        item_pin_firstCopied ON item(isPinned, firstCopiedAt);
CREATE INDEX        item_pin_copyCount   ON item(isPinned, copyCount DESC, lastCopiedAt DESC);
CREATE INDEX        item_pinOrder        ON item(pinOrder) WHERE isPinned = 1;

CREATE TABLE representation (
  id          INTEGER PRIMARY KEY AUTOINCREMENT,
  itemId      INTEGER NOT NULL REFERENCES item(id) ON DELETE CASCADE,
  pbIndex     INTEGER NOT NULL,                   -- NSPasteboardItem index (multi-file, EC-03)
  type        TEXT    NOT NULL,                   -- UTI
  ordinal     INTEGER NOT NULL,                   -- original order of types within the item
  inlineData  BLOB,                               -- ≤ 256 KB
  blobName    TEXT,                               -- > 256 KB → blobs/<uuid>.bin
  byteSize    INTEGER NOT NULL,
  CHECK ((inlineData IS NULL) <> (blobName IS NULL)),
  UNIQUE (itemId, pbIndex, type)
);
CREATE INDEX representation_itemId   ON representation(itemId);
CREATE INDEX representation_blobName ON representation(blobName) WHERE blobName IS NOT NULL;
```

### 4.2 Schema v2 (`v2_p2Extras`, M5, T-091)

```sql
ALTER TABLE item ADD COLUMN expiresAt   REAL;                                  -- F-63 per-item TTL
ALTER TABLE item ADD COLUMN isProtected INTEGER NOT NULL DEFAULT 0;            -- F-67
ALTER TABLE item ADD COLUMN collection  TEXT NOT NULL DEFAULT 'history'
      CHECK (collection IN ('history','snippet'));                             -- F-64
ALTER TABLE item ADD COLUMN hasMoreLines INTEGER NOT NULL DEFAULT 0;           -- F-50 AC2 (the user's decision, 2026-11-24)
CREATE INDEX item_expiresAt ON item(expiresAt) WHERE expiresAt IS NOT NULL;
CREATE INDEX item_evictable ON item(collection, isProtected, isPinned, lastCopiedAt);
```

- `hasMoreLines`: the copied text has lines the title doesn't show, before or after it. The migration sets it for existing text and rich text from `searchText` (so from the first 100,000 characters). The summary query must not read `searchText`, so a row can't find out itself.
- `item_evictable` answers the count of §4.4, which runs on every copy, without reading a row: the v2 columns come after the thumbnail and the search text. A partial index on the same terms isn't used as a covering one (checked with `EXPLAIN QUERY PLAN`, `EvictionTests.testEvictionCountReadsOnlyAnIndex`).
- Migrating 9,999 items of 4 KB (100 of them 100 KB) took about 0.25 s with opening, once.

### 4.3 De-duplication key (F-37, EC-11, EC-12)

`contentHash = SHA256(prefix ‖ canonical)`. The prefix and canonical form depend on the kind:

| Kind | Prefix | Canonical form |
|---|---|---|
| Text and rich text | `"t\0"` | NFC-normalised **plain text** (from `public.utf8-plain-text`; else derived from RTF via `NSAttributedString(rtf:)`; else HTML stripped of tags without fetching anything, EC-04). Not trimmed: "x" and "x\n" are different items. |
| Files | `"f\0"` | The ordered list of file URL paths joined with `\n` |
| Images | `"i\0"` | The SHA-256 of each image's bytes, concatenated in pasteboard-item order (EC-33, T-101). Each pasteboard item counts as one image, in its preferred format PNG > TIFF > JPEG > HEIC. With one image this is the key used before T-101 |
| Colours | `"c\0"` | Uppercase `#RRGGBB(AA)` |

A Safari URL copy (text plus URL types) therefore produces **one** item (F-37 AC2).

On a hash collision with an existing row, the store runs `UPDATE`:
- `copyCount += 1` and `lastCopiedAt = now`;
- the source is replaced only if the new one isn't nil;
- the representation set is **replaced if the new set has more types** ("keep the richest set", EC-12).

`touch` (clipAny's own re-copy, EC-25) updates `lastCopiedAt` only. The copy count and source stay as they were.

### 4.4 Eviction (F-35, F-30, F-36 AC2, EC-28)

Eviction runs inside the same transaction as `record`, and also in `applyRetention` when the size limit is lowered (F-35 AC2: within 1 s).

Candidates are the unpinned items. In v2 that also means `isProtected = 0 AND collection = 'history'`. "Clear" removes the same items; "Clear all" removes everything but snippets. The just-recorded item is never a candidate.

When the count of candidates exceeds the limit, the surplus is deleted from the **end of the active sort**:

| Sort | Evicted first |
|---|---|
| `lastCopied` | Smallest `lastCopiedAt` |
| `firstCopied` (list ascending) | Largest `firstCopiedAt` other than the new item, i.e. the literal end of the list (interpretation I-03) |
| `copyCount` | Smallest `copyCount`, then oldest `lastCopiedAt` |

Pins never count toward the limit and are never evicted, even with limit 1 and 5 pins (EC-28).

### 4.5 Display ordering

The list is the pins group and the unpinned group, in the order set by `pinPlacement` (F-27). Pins are ordered by `pinOrder`. Unpinned items are ordered by the active sort. The F-64 snippet view (v2) shows `collection = 'snippet'` only.

### 4.6 Migration strategy

GRDB `DatabaseMigrator` with append-only named migrations (`v1_initial`, `v2_p2Extras`, …). A migration is never edited after release. `MigrationTests` open committed fixture databases (`Tests/Fixtures/history-v1.sqlite`, created by a test helper and checked in at M1 close) and assert the data survives each migration. If the store finds an **unknown future** migration identifier (a downgrade), it refuses to open and shows "This history was created by a newer clipAny". There is no destructive fallback.

## 5. Concurrency model

| Component | Isolation | Owns | Crosses boundaries as |
|---|---|---|---|
| `AppDelegate`, `AppEnvironment`, coordinators | `@MainActor` | service graph | — |
| `SettingsStore` | `@MainActor` | `UserDefaults` | `CaptureRules` (Sendable) via `AsyncStream` |
| `StatusItemController`, `PopupController`, `PopupPanel`, `PopupViewModel`, all SwiftUI views | `@MainActor` | AppKit and SwiftUI objects | `ItemID`, `PopupCommand`, `String` |
| `SettingsWindowController` | `@MainActor` | `NSWindow` | — |
| `HotkeyService`, `CyclingController`, `ShortcutConflictDetector` | `@MainActor` | KeyboardShortcuts handlers | `HotkeyEvent` via `AsyncStream` |
| `LocalShortcutMatcher`, `ActionResolver`, `PopupPlacement`, `CaptureFilter`, `ClipBuilder`, the search engines | nonisolated, `Sendable` value types (pure) | nothing | values |
| `PasteboardService` | `actor` | the `NSPasteboard` adapter (non-Sendable, created inside the actor) | `PasteboardSnapshot`, `Int` |
| `ClipboardMonitor` | `actor` | polling `Task`, runtime state (paused, ignoreNext, last recorded id and changeCount) | `MonitorEvent` via `AsyncStream` |
| `OCRService` | `actor` | `VNRecognizeTextRequest` per call | `String` |
| `FrontmostAppTracker` | `@MainActor` writer, `OSAllocatedUnfairLock<AppIdentity?>` reader | latest frontmost app | `AppIdentity` |
| `HistoryStore` | `Sendable` final class over GRDB `DatabasePool` (internally serialized writer plus concurrent readers) | database connections | `ClipSummary`, `ClipContent`, `SearchDocument`, `RecordOutcome` |
| `BlobStore` | `actor` | `blobs/` directory | `Data`, `String` |
| `SearchIndex` | `actor` | `[SearchDocument]`, last query and hits | `[SearchHit]` |
| `Paster`, `KeyCodeResolver`, `AccessibilityPermission`, `AccessibilityPrompter` | `@MainActor` | TIS and AX calls | `PasteOutcome` |
| `CGEventKeyPoster` | `Sendable` struct (CGEvent created and posted inside the call) | nothing | — |
| `SparkleUpdateController`, `SystemLoginItemController`, notification centre | `@MainActor` | Sparkle and SMAppService objects | — |

**Event flows:**

```mermaid
sequenceDiagram
    participant Clock
    participant Mon as ClipboardMonitor (actor)
    participant PB as PasteboardService (actor)
    participant Store as HistoryStore (GRDB)
    participant Cap as CaptureCoordinator (@MainActor)
    participant Idx as SearchIndex (actor)
    participant VM as PopupViewModel (@MainActor)
    loop every interval (default 500 ms, tolerance 20%)
        Clock-->>Mon: sleep returns
        Mon->>PB: changeCount()
        alt changed and not a self-write
            Mon->>PB: snapshot(limits)   %% privacy markers checked from types first
            PB-->>Mon: SnapshotResult (Sendable)
            Mon->>Mon: CaptureFilter → ClipBuilder (off main)
            Mon->>Store: record(NewClip, policy) (one transaction: upsert + evict)
            Store-->>Mon: RecordOutcome
            Mon-->>Cap: MonitorEvent.recorded / merged / evicted (AsyncStream)
            Cap->>Idx: upsert / remove
        end
    end
    Store-->>VM: summaryChanges (ValueObservation → AsyncThrowingStream)
```

- **Main thread is never blocked** (NFR-05): the main actor does no pasteboard reads, database I/O, hashing, thumbnailing or OCR. The UI awaits results.
- **Cancellation:**
  - The monitor loop checks `Task.isCancelled`, and `stop()` cancels it.
  - Each search keystroke cancels the previous search task.
  - OCR tasks are cancelled when their item is deleted.
  - The view model's observation task is cancelled in `didClose()` only if memory pressure is signalled. Normally it stays live so that the popup opens instantly.
  - The `Paster`'s post delay is cancellable. If the user reopens the popup within 40 ms, the paste is abandoned.
- **Sleep/wake (EC-13):** `pause()` on `willSleep`, and `resume()` plus an immediate `tick()` on `didWake`. `PopupViewModel` reloads summaries from the store on wake, so it never trusts a stale in-memory list (NFR-18).
- **Swift 6 boundary check:**
  - Every type crossing an actor or main-actor boundary above is a `Sendable` value, an actor, or a `Sendable` final class (`HistoryStore`).
  - Non-Sendable framework objects never cross: `NSPasteboard`, `NSImage`, `NSRegularExpression`, `VNRecognizeTextRequest`, `CGEvent`, `NSRunningApplication`, `NSColor` and `KeyboardShortcuts` handlers all stay inside one isolation domain.
  - Images cross only as PNG `Data`.
  - No `@unchecked Sendable` is planned. If one turns out to be unavoidable, it needs a code comment that cites this section, and review.

## 6. Error handling and logging

- **Per-module error enums:** `HistoryStoreError` (`.openFailed`, `.migrationFromFuture`, `.integrityFailed`, `.notFound(ItemID)`, `.blobIO`), `CaptureError`, `PasteError`, `ImportError` (F-62), `LoginItemError`, `EraseError`. Each conforms to `Error, Sendable`. User-facing ones also conform to `LocalizedError`, with strings from the catalog.
- **Background capture failures** (unreadable type, thumbnail failure, OCR failure) are logged and the copy is skipped, or recorded without a thumbnail or OCR text. The user never sees an alert for them, and the app never crashes. No `fatalError`, `try!` or force-unwraps in production code (lint enforced).
- **User-initiated failures** (Erase all data, Import, Export, login item, "Check now") show an alert or an inline Settings message with a recovery suggestion.
- **Store open failure:** if `integrity_check` fails or migrating fails, an alert offers "Reset history" (scrubs the database and blobs, then recreates them) or "Quit". clipAny never silently discards history, and never silently keeps corrupt content.
- **Logging:**
  - `os.Logger(subsystem: AppConfig.current.bundleIdentifier, category: LogCategory.x.rawValue)`.
  - **Clipboard content is never logged.** Only kinds, byte counts, type identifiers and item ids. Any interpolation of user strings uses `privacy: .private`.
  - Signposts use `OSSignposter(subsystem:category: "perf")` with the intervals `popupOpen`, `searchKeystroke`, `record`, `launchToStatusItem` and `launchToFirstPopup` (NFR-01/02/19).
  - `print` is banned by lint (`no_print`).

## 7. Security and privacy design

| Topic | Design | Verified by |
|---|---|---|
| Sandboxing | Not sandboxed; Developer ID, notarized and stapled (ADR-0003). Trade-off: less OS containment in exchange for working CGEvent auto-paste. Mitigated by the rows below. | T-085, T-087 |
| Entitlements | `clipAny.entitlements` is an empty dict. Hardened Runtime is on with **no exceptions**. | `scripts/verify-signature.sh` (T-085) |
| Accessibility | Prompt only via `AccessibilityPrompter`, for two reasons (ADR-0014). `AXIsProcessTrusted()` everywhere else. No CGEvent without trust. | `AccessibilityPromptPolicyTests` (T-039), lint `ax_prompt_single_site` |
| Concealed, transient, auto-generated (NFR-11, EC-05–07) | `PasteboardService.snapshot` reads `types` first. If a marker is present it returns `.skippedPrivate` **before any data read**. Nothing reaches `ClipBuilder` or the store. Markers can't be removed from `CaptureRules.alwaysIgnoredTypes`. | `PrivacyMarkerTests` (T-018), `PrivacyOnDiskTests` (T-022) |
| Network (NFR-08, EC-04) | Only Sparkle. `SUEnableSystemProfiling = NO`. No HTML rendering with WebKit. RTF goes through `NSAttributedString(rtf:)`, which has no network. HTML is shown as text in the preview (I-05). Lint bans `URLSession`, `WKWebView` and `NSAttributedString(html:)` outside `ClipUpdates`. | `NetworkPolicyTests`, `DependencyAuditTests` (T-042) |
| Data location (NFR-09) | Everything is under `AppPaths.dataDirectory` (`~/Library/Application Support/clipAny/`) plus the `com.clipany.app` preferences domain. No temp files outside it: blob temp files are `blobs/.tmp-*`. The directory is excluded from backups. | `DataLocationTests` (T-043) |
| File modes (NFR-13) | Directory 0700. DB, `-wal`, `-shm` and blobs 0600. Re-asserted at launch. | `FilePermissionTests` (T-043) |
| Scrubbing (F-65, NFR-13, EC-24) | `secure_delete=ON`, `wal_checkpoint(TRUNCATE)` after deletes and on quit, zero-fill-then-unlink for blobs, orphan sweep. | `SecureDeletionTests` (T-015, T-092) |
| Erase all data (NFR-10) | Settings › Advanced, with confirmation. Stops the monitor, closes the store, scrubs the blobs, deletes the directory, removes the persistent domain, then relaunches through `NSWorkspace.openApplication(at: Bundle.main.bundleURL, configuration: .init() with createsNewApplicationInstance = true)` and `NSApp.terminate`. | `EraseAllDataTests` (T-041) |
| Telemetry | None. No crash-upload SDK. | T-042 |
| Logs | No content in logs (§6). | Code review checklist; lint `no_content_logging` heuristic (bans `\(…text…)` without `privacy:` in `Logger` calls) |

## 8. Popup design

Full rationale in ADR-0006.

- **Panel:**
  - `PopupPanel`: non-activating, level `.popUpMenu`, `[.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]`.
  - Created once and kept hidden. It keeps the `PopupViewModel` and its live summaries between openings, so opening only resets the query and selection and lays out visible rows.
- **Open path (NFR-01):**
  1. Hotkey callback (signpost begin)
  2. `PopupController.open`: record `previousApp` = frontmost app
  3. Compute the frame with `PopupPlacement.frame`
  4. `viewModel.willOpen()`: query = "", select the first row (F-19), fire the preview auto-open timer if enabled
  5. `setFrame`, `orderFrontRegardless()`, `makeKey()`, focus the search field
  6. Signpost end in the first `CATransaction` commit
- **Placement** (`PopupPlacement.frame`, pure):
  - **Cursor:** top-left at the mouse point (F-11 AC1).
  - **Menu bar icon:** directly below `statusItemFrame`, centred horizontally on the icon. Falls back to Cursor if the frame is nil (EC-15).
  - **Window centre:** centred on `frontWindowFrame`. `FrontWindowProvider` reads `CGWindowListCopyWindowInfo(.optionOnScreenOnly)` for the previous app's PID at layer 0, bounds only, so no Screen Recording permission is needed. Falls back to Screen centre.
  - **Screen centre:** on the screen chosen by `ScreenChoice`: `.active`, which is the screen containing the mouse (F-12 AC1), or `.display(id)`, which falls back to active if that display was disconnected.
  - **Last position:** `lastOrigin` on the chosen screen. Falls back to Screen centre.
  - **Clamping (F-12 AC2, EC-14):**
    1. Find the screen whose `frame` contains the anchor point (fallback: nearest screen).
    2. Shrink the size to at most that screen's `visibleFrame`.
    3. Shift the origin so the frame lies entirely inside `visibleFrame`.
    4. The result never spans displays. Coordinates are Cocoa global (bottom-left). Values from `CGWindowList` are converted using the primary screen height.
- **Size (F-49):** user-resizable. `windowDidEndLiveResize` saves to `settings.popupFrame`. `minSize.height = header + search + 3 × rowHeight + footer`.
  - `maxVisibleRows > 0` sets the content height to N rows and the list scrolls (F-50 AC3).
  - `0` uses the saved size (AC4).
- **Key handling:** `PopupPanel.sendEvent` sends key-down events to `LocalShortcutMatcher.command(for:context:)` with `context.hasMarkedText` from the field editor (EC-21) → `viewModel.handle(command)`. Unmatched keys go to the field editor. `flagsChanged` goes to `CyclingController` (F-09).
- **Esc (F-34, I-04):** if the query isn't empty, the first Esc clears it, and the next Esc closes. Closing doesn't touch the pasteboard.
- **Focus return:** see ADR-0006. The panel is non-activating, so the previous app stays active. On close, `previousApp.activate()` is called only if clipAny became active.
- **Auto-paste focus:** `PopupCoordinator.select`:
  1. Loads `ClipContent` from the store (off main)
  2. Closes the panel (`orderOut`, synchronous)
  3. Calls `paster.perform`, which writes to the pasteboard, checks trust, waits 40 ms and posts ⌘V
  4. On `.copiedNeedsAccessibility`, shows `AccessibilityExplainerWindow`
- **Preview (F-31):** a `PreviewPanel` child window. Text loads lazily, capped to the first 2 MB for display with a "Showing first 2 MB" note (EC-01). Images are decoded with ImageIO, downsampled to the panel size. The metadata shown is source app, first and last copy time, copy count, pixel dimensions and byte size. ⌃Space toggles it. The auto-open timer uses the injected `Clock`.
- **Live updates (EC-30):** when `summaryChanges` emits while the popup is open, the view model rebuilds `rows` and keeps `selection` on the same `ItemID` if it still exists. Otherwise it selects the row at the same index, clamped.

## 9. Search design

See ADR-0005 for the algorithm details.

- One `SearchEngine` protocol with four implementations (Exact, Fuzzy, Regex, Mixed) and a `SearchIndex` actor.
- **Complexity per keystroke:**

  | Engine | Cost |
  |---|---|
  | Exact | O(Σ nᵢ) |
  | Fuzzy | O(Σ nᵢ): two linear scans per doc, no DP matrix; query ≤ 64 scalars, else Exact |
  | Regex | ICU, roughly linear for typical patterns, bounded by the 100,000-char cap and cancellation |
  | Mixed | ≤ Exact + Fuzzy + Regex, short-circuited |

- **Highlights:** `SearchHit.titleHighlights: [Range<Int>]` in UTF-16 offsets into `SearchDocument.title`. `RowModel` converts them to `AttributedString` runs with the F-16 style:
  - bold: `.font(.body.bold())`
  - italic
  - underline: `.underlineStyle(.single)`
  - colour: `.backgroundColor(.yellow)` plus a black foreground for contrast
- **The F-52 whitespace symbols** are applied after highlighting, through a mapping that replaces one UTF-16 unit with one symbol, so the ranges stay valid. Tab becomes `⇥`, newline `↩`, and leading or trailing spaces `·`.
- **<50 ms:**
  - Off-main searching.
  - Incremental narrowing when the new query extends the previous one.
  - Cancellation of stale keystrokes.
  - A text cap of 100,000 characters.
  - Highlights only for hits.
  - The list renders lazily: only visible rows build attributed strings.
  - Measured by `SearchPerformanceTests` (T-075).

## 10. Performance budgets and how they are met

| NFR | Budget | Mechanism | Test task |
|---|---|---|---|
| NFR-01 | Popup <100 ms @1,000 items | Pre-built panel, live summaries in memory, `LazyVStack`, thumbnails cached as decoded `NSImage` | T-074 |
| NFR-02 | Search <50 ms p95 per keystroke | §9 | T-075 |
| NFR-03 | Idle CPU <1% | `Clock.sleep` with 20% tolerance, one `changeCount` IPC per tick, no UI timers while closed, cycling poll only during a hold | T-076 |
| NFR-04 | RSS <80 MB @1,000 text items | Summaries without bytes, title ≤1,000 chars, thumbnails ≤400 px PNG, `NSCache` with a cost limit (20 MB) purged on close, preview images downsampled | T-077 |
| NFR-05 | Off-main polling and reads, 0 hangs >250 ms | ADR-0011 | T-078 |
| NFR-06 | 10 MB copy without hang, 100,000-char index cap | Off-main read, hash and record. Title from the first line only. `searchText` prefix-capped. Blob for >256 KB | T-078 |
| NFR-07 | Long fuzzy query never crashes | No DP matrix, 64-scalar limit with exact fallback | T-079 |
| NFR-19 | Cold start @9,999 items + 100 images: status item <1 s, popup window <300 ms in its loading state, history listed <1 s (human decision of 2026-11-23) | Status item and popup before the database. A loading state until the first summaries arrive. `integrity_check` before any history is shown. Indexed summary query without blob columns. Index built in the background | T-080 |

Fixture: `PerfFixtures` (in `ClipTestSupport`) deterministically generates:
- 1,000 mixed items: 900 text items (80% ≤200 chars, 15% ≤5 KB, 5% ≤100 KB) and 100 images (1920×1080 PNG thumbnails, 2 MB blobs);
- the 9,999 + 100 cold-start set;
- the 10 MB text.

## 11. Testing strategy

| Layer | Framework | Where | What |
|---|---|---|---|
| Unit | Swift Testing | `Packages/ClipAnyKit/Tests/*Tests` | Pure logic: filter, builder, engines, matcher, placement, resolver, settings clamping, store against in-memory GRDB |
| Integration | Swift Testing | same, plus `ClipAnyAppTests` | Monitor → filter → builder → **on-disk** store in a temp dir. Secure-deletion grep. Privacy on disk. Composition root with fakes. Prompt-policy spy. Erase all data |
| UI | XCUITest | `ClipAnyUITests` | Launch as agent, open the popup via the status item, type-to-search, navigation, copy, pins, Settings tabs, explainer sheet, accessibility audit (`performAccessibilityAudit`, macOS 14 API), pseudo-localisation |
| Performance | XCTest | `ClipPerfKitTests` (search, store, builder) and `ClipAnyPerfTests` (popup open, idle CPU, RSS, startup) | NFR-01–07 and NFR-19. Budgets × `PERF_BUDGET_MULTIPLIER` |
| Manual | Checklist | `Manual.xctestplan` and the release checklist (T-089) | Real TCC prompt, real global hotkey in a full-screen app, Japanese IME, multi-display, login item, Universal Clipboard, CI green on the first push to a GitHub remote |

**Seams** (all in `ClipTestSupport`):

| Fake | Replaces |
|---|---|
| `FakePasteboard: RawPasteboard` | `NSPasteboard` (scriptable changeCount, types, items, a mid-read change for EC-32, read counters to prove NFR-11's "no data read") |
| `ManualClock: Clock` | `ContinuousClock` (`advance(by:)`) |
| `HistoryStore.inMemory()` | the on-disk store (real GRDB, `DatabaseQueue()`) |
| `FakeHistory` (actor) | `HistoryReading` / `HistoryEditing` in view-model tests |
| `FakeKeyEventPoster: KeyEventPosting` | `CGEvent` posting (records strokes) |
| `FakeKeyCodeResolver` | TIS layout lookup |
| `SpyAccessibilityPermission` | `AccessibilityPermissionProviding` (trusted flag, prompt-call log by reason) |
| `FakeFrontmostApp`, `FakeScreens`, `FakeFrontWindow` | `NSWorkspace` and `NSScreen` |
| `FakeLoginItemController`, `FakeUpdateController`, `FakeNotificationPermission` | ServiceManagement, Sparkle, notifications |
| `UserDefaults(suiteName:)` | `.standard` |
| `TempDataDirectory` | the real data directory (creates and removes `AppPaths.rooted(at:)`) |

**Coverage:** line coverage of **≥80%** on `ClipMonitor`, `ClipHistory`, `ClipSearch` and `ClipPaster`, enforced by `scripts/coverage-gate.sh` from M1 close (T-044). The other modules are reported but not gated.

**Test data rule:** tests never touch the real `~/Library/Application Support/clipAny` or `UserDefaults.standard`. `DataLocationTests.testTestsNeverUseProductionPaths` asserts this by checking that `AppPaths.production` is never called under `XCTestConfigurationFilePath`.

## 12. Build, CI and release

### 12.1 Local

`make bootstrap` installs pinned XcodeGen, SwiftLint, SwiftFormat and **actionlint** into `.tools/`, verified against the SHA-256 values in `scripts/tool-versions.env`. The other targets:

| Target | Runs |
|---|---|
| `make generate` | `xcodegen generate` |
| `make lint` | `swiftlint --strict` and `swiftformat --lint .` |
| `make test` | `swift test` for the package, then `xcodebuild test -scheme clipAny -testPlan Unit` |
| `make perf` | the Performance test plan |
| `make coverage` | the coverage report and gate |
| **`make ci`** | `scripts/ci-local.sh`, the **exact** CI step sequence (§12.2) |

**Running CI locally.** The repository has no GitHub remote yet; creating one is a human decision. So the verifiable pipeline check is local:
- `make ci` runs every step of `ci.yml` in the same order, through the same script.
- `actionlint .github/workflows/*.yml` validates the workflow files statically.

**Local Xcode override.** The host has Xcode 27.x, while CI requires Xcode 16.
- `scripts/select-xcode.sh` accepts `CLIPANY_ALLOW_ANY_XCODE=1` for local runs. It uses the currently selected Xcode and prints a warning that this isn't the CI toolchain.
- The override is ignored when `CI=true`.
- So a local run looks like this: `CLIPANY_ALLOW_ANY_XCODE=1 make ci`.

Xcode 16 compatibility is guaranteed by the Swift 6.0 language baseline and the macOS 14 deployment target (ADR-0012). It is confirmed by the first green run on a GitHub remote, which is a manual item in the T-089 release checklist. (Since 2026-11-27, T-116: the CI floor is Xcode 16.3–16.4 / Swift 6.1, because the pinned GRDB and KeyboardShortcuts need it; every build uses only the pinned versions, checked by `scripts/check-resolved-pins.py` in the build step.)

### 12.2 CI (`.github/workflows/ci.yml`, `runs-on: macos-15` since 2026-11-27, T-115; `macos-14` before)

**Single source of steps.** `scripts/ci-local.sh` defines the step list. Each workflow step is `scripts/ci-local.sh --step <name>`, so CI and `make ci` can't drift apart. `scripts/ci-local.sh --check-parity` fails if the steps in `ci.yml`, in order, differ from `scripts/ci-local.sh --list-steps`.

```mermaid
flowchart LR
    S1[select-xcode<br/>CI: newest Xcode_16*<br/>local: CLIPANY_ALLOW_ANY_XCODE=1] --> S2[bootstrap<br/>pinned tools + SHA-256<br/>incl. actionlint]
    S2 --> S3[generate<br/>xcodegen generate]
    S3 --> S4[lint<br/>swiftlint --strict]
    S4 --> S5[format-lint<br/>swiftformat --lint]
    S5 --> S6[build<br/>swift build · xcodebuild build<br/>warnings-as-errors when CI=true]
    S6 --> S6a[lipo<br/>check-architectures.sh]
    S6a --> S7[test-unit<br/>swift test --enable-code-coverage<br/>xcodebuild test -testPlan Unit]
    S7 --> S8[coverage<br/>coverage-gate.sh ≥80%]
    S8 --> S9[module-deps<br/>check-module-deps.sh]
    S9 --> S10[release-dry-run<br/>build-release.sh --dry-run<br/>verify-signature.sh --adhoc]
    S10 --> P[perf job<br/>-testPlan Performance<br/>PERF_BUDGET_MULTIPLIER=1.5]
```

- **Jobs:**
  - `lint` runs `select-xcode`, `bootstrap`, `lint` and `format-lint`.
  - `build-test` (needs lint) runs `select-xcode`, `bootstrap`, `generate`, `build`, `lipo`, `test-unit`, `coverage`, `module-deps` and `release-dry-run`, then uploads the artefacts.
  - `perf` (needs build-test).
  - `nightly` (cron) runs NFR-03 for the full 10 minutes and NFR-19 at 9,999 items. (Cron suspended since 2026-11-30 while the repository is private; see `ci.yml`.)
- **Triggers:** `pull_request` and `push` to `main`. `concurrency` cancels superseded runs.
- **Caches:** `.build`, `~/Library/Caches/org.swift.swiftpm` and `.tools`, keyed on `Package.resolved` and `scripts/tool-versions.env`.
- **Artefacts:** `TestResults.xcresult`, `coverage.lcov` and the `coverage-summary.txt` table per module.
- **Self-checks (local, no remote needed):**
  - `actionlint .github/workflows/ci.yml` exits 0.
  - `CLIPANY_ALLOW_ANY_XCODE=1 make ci` exits 0.
  - `scripts/ci-local.sh --self-test` seeds a lint violation in a temporary copy of the repository and asserts that the run exits non-zero.

### 12.3 Release (`.github/workflows/release.yml`, on tag `v*`, `runs-on: macos-15` since 2026-11-27, M4; ad-hoc signed since T-114)

clipAny has no Apple Developer ID (ADR-0016): a release is signed ad hoc, with the Hardened Runtime, and is not notarized. Every step uses `--adhoc-release`.

1. Check before building: `scripts/build-release.sh --adhoc-release --check-env` (only `CLIPANY_APPCAST_URL` and `CLIPANY_SPARKLE_PUBLIC_KEY`, real HTTPS URL and a 32-byte key; no Team ID or identity) and `scripts/make-appcast.sh --check-env`.
2. `scripts/build-release.sh --adhoc-release --app <version>`:
   - `CURRENT_PROJECT_VERSION` comes from the version (1.2.3 → 10203), because Sparkle compares it
   - `xcodegen generate`
   - `xcodebuild archive -scheme clipAny -configuration Release ARCHS=arm64 MARKETING_VERSION=${tag#v} CODE_SIGN_ENTITLEMENTS=App/clipAny-AdHoc.entitlements` (identity `-` from `project.yml`; the entitlements file holds exactly `com.apple.security.cs.disable-library-validation`, passed on the command line only, so `project.yml` keeps the empty `App/clipAny.entitlements`)
   - no export: the archived app is taken as it is
   - `--dry-run` with `--adhoc-release` needs nothing and keeps the placeholders; `make ci`'s `release-dry-run` step runs it on every CI run
3. `scripts/verify-signature.sh --adhoc-release`:
   - `codesign --verify --deep --strict`
   - the app's entitlements are exactly `com.apple.security.cs.disable-library-validation`
   - `codesign -d --verbose` shows the `runtime` flag on the app and on every nested executable
   - `lipo -archs` shows arm64 only
   - nothing nested has `get-task-allow` or a Hardened Runtime exception
   - a small helper (not the app), signed ad hoc with the app's entitlements and the Hardened Runtime, `dlopen`s the app's `Sparkle.framework`. Without the entitlement that load fails ("different Team IDs": an ad-hoc library has no Team ID); the self-test shows both. Loading runs no update and makes no network call
4. `scripts/build-release.sh --adhoc-release --package <version>`:
   - `ditto -c -k --keepParent clipAny.app clipAny-<v>.zip` (for Sparkle)
   - `hdiutil create -volname clipAny -srcfolder … -format UDZO clipAny-<v>.dmg` (not signed)
   - the app in the ZIP and in the DMG is verified again, then the SHA-256 sums are written
5. `scripts/make-appcast.sh`:
   - Sparkle's `generate_appcast --ed-key-file -` signs the ZIP and writes the appcast, with the key on standard input and HTTPS enclosure URLs (`CLIPANY_DOWNLOAD_URL_PREFIX`) pointing at the GitHub Release assets
   - CryptoKit checks the signature with the public key inside the app
   - `appcast.xml` goes to the `gh-pages` branch in step 7 (its URL is `CLIPANY_APPCAST_URL`; the placeholder in `project.yml` is `https://updates.example.invalid/appcast.xml`)
6. A **draft** GitHub Release with the DMG, ZIP and SHA-256 sums. Its notes say the build is not notarized and point to the README's two steps (Open Anyway on first launch; the Accessibility permission again after every update), above GitHub's generated list of changes. `docs/release-checklist.md` is done on these files.
7. The `publish` job waits for the reviewers of the `release` environment, makes the release public, then publishes the appcast.

`workflow_dispatch` with `dry_run: true` runs only the `release-dry-run` step and needs no secrets.

Secret (placeholders only in the repository): `SPARKLE_ED_PRIVATE_KEY` (environment `release-signing`). Variables: `CLIPANY_APPCAST_URL`, `CLIPANY_SPARKLE_PUBLIC_KEY`. The public key goes into `project.yml` as `CLIPANY_SPARKLE_PUBLIC_KEY: SPARKLE_PUBLIC_ED_KEY_PLACEHOLDER`.

**Kept, unused (ADR-0016):** the Developer ID path: `build-release.sh` without `--adhoc-release` (export with `scripts/ExportOptions.plist`, method `developer-id`, team `TEAM_ID_PLACEHOLDER`, a signed DMG, `--sums` after stapling), `verify-signature.sh` in release mode (Developer ID certificate, Team ID `$CLIPANY_TEAM_ID`, secure timestamp) and `--adhoc` (no entitlements), and `scripts/notarize.sh` (`notarytool`, `stapler`, `spctl`). `make ci` runs their self-tests so they keep working if a Developer ID is ever used.

## 13. Requirement interpretations

Each of these is recorded in the requirement's task as well.

| # | Requirement | Interpretation |
|---|---|---|
| I-01 | F-65 "On" default | Secure deletion is **always on**, with no toggle. It's implemented in M1 because NFR-13 (not P2) requires scrubbing. The M5 task (T-092) extends the verification to every deletion path. |
| I-02 | EC-25 / F-21 AC1 | Re-selecting an item updates `lastCopiedAt` (it moves to item 1 under "Last copied") but **does not** increment `copyCount`. Only external re-copies count (F-37). |
| I-03 | F-36 AC2 with "First copied" | Eviction removes the literal last item of the active sort, but never the item that was just recorded. Otherwise a new copy under "First copied" would evict itself. |
| I-04 | F-34 AC2 | The first Esc clears a non-empty query, and the second Esc closes. This follows the requirement's own ASSUMPTION. |
| I-05 | EC-04 HTML | The preview shows the plain-text representation for HTML-only rich content. RTF is rendered with formatting. HTML is never rendered through WebKit. Paste keeps the original HTML. |
| I-06 | F-09 vs F-08 AC2 | Pressing the hotkey again while the opening modifiers are still held cycles. Pressing it after releasing them closes the popup. A commit on release happens only after ≥2 presses. |
| I-07 | F-28 pin modifier | ⌘ + key, valid only with exactly ⌘ held. Allowed keys: B–Z except V, W, Z; A is excluded; plus `[ ] ; ' . / - = \`. Digits are not allowed. Keys are assigned at random from the unused allowed set when pinning. If all are used, the key is None. |
| I-08 | F-15 grouping | Search keeps the pin grouping. Exact and Regex keep the active sort within groups. Fuzzy orders by score within groups. |
| I-09 | F-31 auto-open default On | It applies only after the popup is opened, and the timer resets on every selection change. |
| I-10 | F-42 | "Cleared" means `changeCount` advanced and the pasteboard has zero types, and the change wasn't clipAny's own (F-45). The removed item is the one recorded at the immediately preceding external `changeCount`. |
| I-11 | F-63 + F-65 | Expiry sweeps use the same scrubbing delete path. |
| I-12 | NFR-01/02/03/19 in CI | Budgets are asserted at 1.0× locally and on the release checklist, and at 1.5× on hosted CI runners (ADR-0012). |
| I-13 | F-60 "most recent item" when the popup is closed | Item 1 of the current display order, unpinned group first regardless of pin placement. That's the newest copy under "Last copied". |
| I-14 | F-66 "Truncate" | Text is truncated to the limit at a character boundary. Images and files over the limit are skipped even in Truncate mode, because truncating them is meaningless. The notice says so. |
| I-15 | Backups | The data directory is excluded from Time Machine backups, so scrubbed content doesn't persist in backups (ADR-0001). |
