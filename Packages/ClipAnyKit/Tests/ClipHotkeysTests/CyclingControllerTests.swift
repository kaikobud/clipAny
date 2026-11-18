import Carbon.HIToolbox
import ClipSettings
import ClipShared
import ClipTestSupport
import Foundation
import Testing
@testable import ClipHotkeys

/// The popup as history cycling sees it: open or closed, a selected row out of
/// five, and what was committed. Applies each decision like the app does.
@MainActor
private final class CyclingDriver {
    let suiteName = "cycling-\(UUID().uuidString)"
    let settings: SettingsStore
    let clock = ManualClock()
    let controller: CyclingController
    /// The modifier keys held now, as the poll reads them.
    private let modifierBox: ModifierBox
    private(set) var isOpen = false
    private(set) var selectedRow = 1
    private(set) var commits: [(row: Int, action: PasteAction)] = []
    private(set) var decisions: [CyclingDecision] = []

    /// ⇧⌘C, the default popup hotkey.
    static let hotkey = LocalShortcut(keyCode: UInt16(kVK_ANSI_C), modifiers: [.shift, .command])

    init(cycling: Bool = true) {
        settings = SettingsStore(defaults: UserDefaults(suiteName: suiteName) ?? UserDefaults())
        settings.historyCycling = cycling
        let box = ModifierBox()
        controller = CyclingController(
            settings: settings,
            hotkey: { Self.hotkey },
            currentModifiers: { box.modifiers },
            clock: clock
        )
        modifierBox = box
        controller.onDecision = { [weak self] decision in self?.apply(decision) }
    }

    deinit {
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
    }

    /// Holds ⇧⌘ (if not yet) and presses C.
    func press(holding held: KeyModifiers = [.shift, .command]) {
        hold(held)
        apply(controller.hotkeyDown(popupOpen: isOpen))
    }

    /// The modifiers change and the panel reports it (`flagsChanged`).
    func hold(_ held: KeyModifiers) {
        modifierBox.modifiers = held
        if isOpen {
            let decision = controller.modifiersChanged(held)
            if decision != .none {
                apply(decision)
            }
        }
    }

    /// The modifiers change without the panel noticing (only the poll can see it).
    func holdUnnoticed(_ held: KeyModifiers) {
        modifierBox.modifiers = held
    }

    func release() {
        hold([])
    }

    func apply(_ decision: CyclingDecision) {
        decisions.append(decision)
        switch decision {
        case .none:
            break
        case .open:
            isOpen = true
            selectedRow = 1
        case .close:
            close()
        case .advance:
            selectedRow = selectedRow % 5 + 1
        case let .commit(action):
            commits.append((selectedRow, action))
            close()
        }
    }

    private func close() {
        isOpen = false
        controller.popupDidClose()
    }
}

@MainActor
private final class ModifierBox {
    var modifiers: KeyModifiers = []
}

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct CyclingControllerTests {
    /// F-09 AC1: popup closed; hold ⇧⌘ and press C three times → open with item 3 selected.
    @Test func testThreePressesSelectThird() {
        let driver = CyclingDriver()

        driver.press()
        driver.press()
        driver.press()

        #expect(driver.isOpen)
        #expect(driver.selectedRow == 3)
        #expect(driver.decisions == [.open, .advance, .advance])
        #expect(driver.controller.isHolding)
        #expect(driver.controller.pressCount == 3)
        #expect(driver.commits.isEmpty)
    }

    /// F-09 AC2: then releasing ⇧ and ⌘ copies item 3 and closes the popup. Letting
    /// go of one modifier first doesn't end the hold.
    @Test func testReleaseCommitsSelection() {
        let driver = CyclingDriver()
        driver.press()
        driver.press()
        driver.press()

        driver.hold(.command) // ⇧ first
        #expect(driver.controller.isHolding)
        #expect(driver.commits.isEmpty)
        driver.release()

        #expect(driver.commits.map(\.row) == [3])
        #expect(driver.commits.map(\.action) == [.copy])
        #expect(!driver.isOpen)
        #expect(!driver.controller.isHolding)
        // Caps Lock or Fn alone count as released.
        driver.press()
        driver.press()
        driver.hold(.capsLock)
        #expect(driver.commits.map(\.row) == [3, 2])
    }

    /// F-09 AC2: with "Paste automatically" the release pastes (resolved like ↩, F-24),
    /// as plain text with "Always paste without formatting" (F-23 AC3).
    @Test func testReleaseCommitsPasteWhenAutoPaste() {
        let driver = CyclingDriver()
        driver.settings.autoPaste = true
        driver.press()
        driver.press()
        driver.release()
        #expect(driver.commits.map(\.action) == [.paste])
        #expect(driver.commits.map(\.row) == [2])

        driver.settings.alwaysPastePlain = true
        driver.press()
        driver.press()
        driver.release()
        #expect(driver.commits.map(\.action) == [.paste, .pastePlain])
    }

    /// F-09 AC3: a pin on key "C" doesn't fire while cycling. The hotkey chord ⇧⌘C is
    /// never a pin chord, and during a hold a C key-down that reaches the panel (⌘C
    /// after ⇧ was let go) advances instead of reaching the matcher.
    @Test func testPinKeyCNotTriggeredWhileCycling() throws {
        let pinC = try #require(PinKey(rawValue: "C"))
        var bindings = LocalBindings.defaults
        bindings.pinKeys = [pinC]
        let matcher = LocalShortcutMatcher(bindings: bindings)
        let shiftCommandC = KeyPress(keyCode: UInt16(kVK_ANSI_C), charactersIgnoringModifiers: "c", modifiers: [.shift, .command])
        let commandC = KeyPress(keyCode: UInt16(kVK_ANSI_C), charactersIgnoringModifiers: "c", modifiers: .command)
        #expect(matcher.command(for: shiftCommandC, context: MatchContext()) == nil)
        #expect(matcher.command(for: commandC, context: MatchContext()) == .pin(pinC))

        let driver = CyclingDriver()
        driver.press()
        driver.press()
        #expect(driver.controller.keyDown(shiftCommandC) == .advance)
        driver.hold(.command)
        #expect(driver.controller.keyDown(commandC) == .advance, "⌘C during the hold cycles, it doesn't select pin C")
        #expect(driver.controller.pressCount == 4)
        driver.release()
        #expect(driver.commits.count == 1)

        // Outside a hold the panel's keys go on to the matcher, so ⌘C selects pin C.
        #expect(driver.controller.keyDown(commandC) == nil)
    }

    /// One press, then release: the popup stays open and nothing is committed (I-06).
    @Test func testSinglePressReleaseKeepsOpen() {
        let driver = CyclingDriver()

        driver.press()
        driver.release()

        #expect(driver.isOpen)
        #expect(driver.commits.isEmpty)
        #expect(!driver.controller.isHolding)
        #expect(driver.decisions == [.open])
    }

    /// F-08 AC2 / I-06: pressing the hotkey again after the modifiers were released
    /// closes the popup.
    @Test func testPressAfterReleaseCloses() {
        let driver = CyclingDriver()
        driver.press()
        driver.release()

        driver.press()

        #expect(!driver.isOpen)
        #expect(driver.decisions.last == .close)
        #expect(driver.commits.isEmpty)
        // Opened another way (the status item): the hotkey closes it too.
        let other = CyclingDriver()
        #expect(other.controller.hotkeyDown(popupOpen: true) == .close)
        // Modifiers already let go when the press arrives: no hold, so the next press closes.
        #expect(other.controller.hotkeyDown(popupOpen: false) == .open)
        #expect(!other.controller.isHolding)
        #expect(other.controller.hotkeyDown(popupOpen: true) == .close)
    }

    /// History cycling off: every press toggles the popup and no hold starts.
    @Test func testDisabledSettingTreatsPressAsToggle() {
        let driver = CyclingDriver(cycling: false)

        driver.press()
        #expect(driver.isOpen)
        #expect(!driver.controller.isHolding)
        #expect(!driver.controller.isPolling)

        driver.press()
        #expect(!driver.isOpen)
        driver.release()
        #expect(driver.decisions == [.open, .close])
        #expect(driver.commits.isEmpty)
    }

    /// NFR-03: the 30 ms poll runs only during a hold. It finds a release the panel
    /// missed and commits; closing the popup stops it.
    @Test func testModifierPollingOnlyDuringHold() async {
        let driver = CyclingDriver()
        #expect(!driver.controller.isPolling)
        #expect(driver.clock.sleeperCount == 0)

        driver.press()
        driver.press()
        #expect(driver.controller.isPolling)
        await driver.clock.waitForSleepers()
        driver.clock.advance(by: CyclingController.pollInterval)
        await driver.clock.waitForSleepers()
        #expect(driver.controller.isHolding, "still held: the poll changes nothing")

        // Released without a flagsChanged (e.g. before the panel became key).
        driver.holdUnnoticed([])
        driver.clock.advance(by: CyclingController.pollInterval)
        for _ in 0 ..< 100 where driver.isOpen {
            await Task.yield()
        }
        #expect(driver.commits.map(\.row) == [2])
        #expect(!driver.controller.isPolling)
        for _ in 0 ..< 20 {
            await Task.yield()
        }
        #expect(driver.clock.sleeperCount == 0)

        // Closing during a hold stops the poll, without a commit.
        driver.press()
        await driver.clock.waitForSleepers()
        driver.apply(.close)
        #expect(!driver.controller.isPolling)
        for _ in 0 ..< 20 {
            await Task.yield()
        }
        #expect(driver.clock.sleeperCount == 0)
        #expect(driver.commits.count == 1)

        // Cycling off: no poll at all.
        let off = CyclingDriver(cycling: false)
        off.press()
        #expect(!off.controller.isPolling)
        #expect(off.clock.sleeperCount == 0)
    }
}
