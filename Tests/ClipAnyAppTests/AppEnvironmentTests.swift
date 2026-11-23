import AppKit
import ClipHistory
import ClipHotkeys
import ClipSearch
import ClipShared
import KeyboardShortcuts
import Testing
@testable import ClipAnyApp

/// Records what the app had built when the store was asked to open.
@MainActor
private final class StartupProbe {
    weak var harness: EnvironmentHarness?
    var storeOpenCount = 0
    var statusItemExistedWhenStoreOpened = false
    var hotkeysRunningWhenStoreOpened = false

    func storeOpening() {
        storeOpenCount += 1
        statusItemExistedWhenStoreOpened = harness?.environment.statusItem != nil
        hotkeysRunningWhenStoreOpened = harness?.environment.hotkeys.isRunning ?? false
    }
}

/// The composition root (architecture §3.12, ADR-0009).
@MainActor
@Suite(.serialized)
struct AppEnvironmentTests {
    @Test func testBuildsGraphWithFakes() async throws {
        let harness = EnvironmentHarness()
        await harness.start()

        let environment = harness.environment
        #expect(environment.statusItem?.statusItem != nil)
        #expect(environment.hotkeys.isRunning)
        #expect(harness.registry.hasHandlers)
        #expect(environment.history.isAttached)
        #expect(environment.monitor != nil)
        #expect(environment.milestones == [.statusItem, .hotkeys, .storeOpened, .indexBuilt, .monitorStarted])

        // A copy flows monitor → store → view model and search index.
        await harness.copy("hello composition")
        #expect(harness.titles == ["hello composition"])
        let hits = try await environment.index.search("composition", mode: .exact)
        #expect(hits.count == 1)

        // Nothing was prompted, registered or posted on the way.
        #expect(harness.accessibility.promptRequests.isEmpty)
        #expect(harness.loginItem.setEnabledCalls.isEmpty)
        #expect(harness.poster.strokes.isEmpty)
        await harness.tearDown()
    }

    /// NFR-19: the status item (and the hotkey) come up before the store is opened.
    @Test func testStatusItemCreatedBeforeStoreOpens() async {
        let probe = StartupProbe()
        let harness = EnvironmentHarness(openStore: {
            await probe.storeOpening()
            return try HistoryStore.inMemory()
        })
        probe.harness = harness

        harness.launch()
        // The status item exists synchronously, before any store work.
        #expect(harness.environment.statusItem != nil)
        #expect(!harness.environment.history.isAttached)
        await harness.environment.waitUntilReady()

        #expect(probe.storeOpenCount == 1)
        #expect(probe.statusItemExistedWhenStoreOpened)
        #expect(probe.hotkeysRunningWhenStoreOpened)
        #expect(harness.environment.milestones.first == .statusItem)
        #expect(harness.environment.milestones.firstIndex(of: .storeOpened) ?? 0 > 1)
        await harness.tearDown()
    }

    /// The popup opens before the store is ready and fills in once it is.
    @Test func testPopupOpensBeforeStoreIsReady() async {
        let gate = StoreGate()
        let harness = EnvironmentHarness(openStore: {
            await gate.wait()
            return try HistoryStore.inMemory()
        })
        harness.launch()
        harness.environment.popup.open(from: .hotkey)
        #expect(harness.environment.popup.isOpen)
        #expect(harness.environment.viewModel.rows.isEmpty)

        await gate.open()
        await harness.environment.waitUntilReady()
        await harness.copy("after start-up")
        #expect(harness.titles == ["after start-up"])
        await harness.tearDown()
    }

    /// The app hosting these tests never uses the user's data, clipboard, hotkeys or TCC.
    @Test func testHostedTestsUseThrowawayServices() throws {
        #expect(DebugLaunchConfiguration.current()?.mode == .testHost)
        let delegate = try #require(NSApp.delegate as? AppDelegate)
        let environment = try #require(delegate.environment)
        #expect(environment.accessibility is SpyAccessibilityPermission)
        #expect(!environment.hotkeys.isRunning)
        // Not just without handlers: KeyboardShortcuts registers a default when it stores it.
        #expect(!KeyboardShortcuts.isEnabled(for: .togglePopup))
        // NFR-09, architecture §11 (T-043): the real data directory is never resolved.
        #expect(AppPaths.productionResolutionCount == 0)
    }

    /// Settings reads the shortcuts through the injected registry, like the hotkeys and
    /// the popup, and never from KeyboardShortcuts' own storage.
    @Test func testSettingsReadsShortcutsThroughTheInjectedRegistry() async {
        let harness = EnvironmentHarness()
        await harness.start()
        let general = harness.environment.settingsWindow.general
        #expect(general.defaultHint(for: .pinItem) != nil, "nothing recorded: the default is in use")

        harness.registry.setShortcut(KeyboardShortcuts.Shortcut(.k, modifiers: [.option]), for: .pinItem)

        #expect(general.defaultHint(for: .pinItem) == nil)
        await harness.tearDown()
    }

    /// F-46 AC1 through the composed app: with "Show menu bar icon" off the status
    /// item is gone and the global hotkey still opens (and closes) the popup; with
    /// "Popup at: Menu bar icon" it falls back to the cursor (EC-15).
    @Test func testHiddenMenuBarIconHotkeyStillOpensPopup() async {
        let harness = EnvironmentHarness()
        await harness.start()
        harness.environment.settings.popupPosition = .menuBarIcon
        harness.environment.settings.showMenuBarIcon = false
        await harness.waitUntil { harness.environment.statusItem?.isShown == false }
        #expect(harness.environment.statusItem?.isShown == false)
        #expect(harness.environment.statusItem?.anchorFrame == nil)
        #expect(harness.environment.hotkeys.isRunning)

        harness.registry.press(.togglePopup)
        await harness.waitUntil { harness.popup.isOpen }
        #expect(harness.popup.isOpen)
        harness.registry.press(.togglePopup)
        await harness.waitUntil { !harness.popup.isOpen }
        #expect(!harness.popup.isOpen)
        await harness.tearDown()
    }
}

/// Holds the store's opening until the test lets it continue.
private actor StoreGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        for waiter in waiters {
            waiter.resume()
        }
        waiters = []
    }
}
