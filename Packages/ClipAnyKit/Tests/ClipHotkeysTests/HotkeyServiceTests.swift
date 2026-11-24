import AppKit
import KeyboardShortcuts
import Testing
@testable import ClipHotkeys

private let shiftCommandC = KeyboardShortcuts.Shortcut(.c, modifiers: [.command, .shift])
private let controlOptionV = KeyboardShortcuts.Shortcut(.v, modifiers: [.control, .option])
private let optionShiftCommandV = KeyboardShortcuts.Shortcut(.v, modifiers: [.command, .option, .shift])
private let optionBackspace = KeyboardShortcuts.Shortcut(.delete, modifiers: [.option])

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct HotkeyServiceTests {
    /// Drains the events already delivered (the stream is unbounded and synchronous here).
    private func delivered(_ service: HotkeyService, count: Int) async -> [HotkeyEvent] {
        var iterator = service.events.makeAsyncIterator()
        var events: [HotkeyEvent] = []
        for _ in 0 ..< count {
            if let event = await iterator.next() {
                events.append(event)
            }
        }
        return events
    }

    /// F-08: ⇧⌘C by default, and that is what opens the popup.
    @Test func testDefaultTogglePopupIsShiftCommandC() async {
        #expect(HotkeyName.togglePopup.defaultShortcut == shiftCommandC)
        #expect(HotkeyName.togglePopup.libraryDefault == shiftCommandC)
        let registry = FakeHotkeyRegistry()
        let service = HotkeyService(registry: registry)
        #expect(service.shortcut(for: .togglePopup) == shiftCommandC)

        service.start()

        #expect(registry.press(shiftCommandC))
        #expect(await delivered(service, count: 1) == [.togglePopupDown])
    }

    /// Key down and key up become `togglePopupDown` / `togglePopupUp` (F-09 needs both).
    @Test func testKeyDownEmitsToggleEvent() async {
        let registry = FakeHotkeyRegistry()
        let service = HotkeyService(registry: registry)
        service.start()

        registry.press(shiftCommandC)
        registry.press(shiftCommandC)

        #expect(await delivered(service, count: 4) == [.togglePopupDown, .togglePopupUp, .togglePopupDown, .togglePopupUp])
    }

    /// F-08 AC3: after recording ⌃⌥V, ⌃⌥V opens the popup and ⇧⌘C no longer does.
    @Test func testRebindingReplacesOldShortcut() async {
        let registry = FakeHotkeyRegistry()
        let service = HotkeyService(registry: registry)
        service.start()

        service.setShortcut(controlOptionV, for: .togglePopup)

        #expect(service.shortcut(for: .togglePopup) == controlOptionV)
        #expect(registry.press(shiftCommandC) == false)
        #expect(!registry.registered.contains(shiftCommandC))
        #expect(registry.press(controlOptionV))
        #expect(await delivered(service, count: 2) == [.togglePopupDown, .togglePopupUp])
    }

    /// F-10 AC2: paste-previous has no shortcut by default, so ⌥⇧⌘V does nothing.
    @Test func testPastePreviousUnassignedByDefault() async {
        #expect(HotkeyName.pastePrevious.defaultShortcut == nil)
        let registry = FakeHotkeyRegistry()
        let service = HotkeyService(registry: registry)
        service.start()

        #expect(service.shortcut(for: .pastePrevious) == nil)
        #expect(registry.press(optionShiftCommandV) == false)

        // Once assigned, it works (and emits key-down only).
        service.setShortcut(optionShiftCommandV, for: .pastePrevious)
        #expect(registry.press(optionShiftCommandV))
        #expect(await delivered(service, count: 1) == [.pastePrevious])
    }

    /// ADR-0007 §2: delete, pin and preview never get a handler or a Carbon
    /// registration, also after the recorder stores one (which registers it).
    @Test func testLocalNamesNotRegisteredGlobally() {
        let registry = FakeHotkeyRegistry()
        // A shortcut recorded in an earlier session registers on store.
        registry.recorderStores(optionBackspace, for: .deleteItem)
        #expect(registry.registered.contains(optionBackspace))
        let service = HotkeyService(registry: registry)

        service.start()

        #expect(registry.namesWithHandlers == [.togglePopup, .pastePrevious])
        #expect(registry.registered == [shiftCommandC])
        // The recorder stores a new one while running: it is unregistered at once.
        let optionL = KeyboardShortcuts.Shortcut(.l, modifiers: [.option])
        registry.recorderStores(optionL, for: .pinItem)
        #expect(!registry.registered.contains(optionL))
        service.setShortcut(KeyboardShortcuts.Shortcut(.space, modifiers: [.option]), for: .togglePreview)
        #expect(registry.registered == [shiftCommandC])
        // Local defaults are never handed to the library, which would register them.
        for name in HotkeyName.local {
            #expect(name.libraryDefault == nil)
            #expect(name.defaultShortcut != nil)
        }
        #expect(HotkeyName.global == [.togglePopup, .pastePrevious])
    }

    @Test func testStopRemovesHandlersAndStartIsIdempotent() async {
        let registry = FakeHotkeyRegistry()
        let service = HotkeyService(registry: registry)
        service.start()
        service.start()
        #expect(registry.press(shiftCommandC))
        #expect(await delivered(service, count: 2) == [.togglePopupDown, .togglePopupUp])

        service.stop()

        #expect(!service.isRunning)
        #expect(registry.namesWithHandlers.isEmpty)
        #expect(registry.press(shiftCommandC) == false)
        service.start()
        #expect(registry.press(shiftCommandC))
    }

    @Test func testDocumentedLocalDefaults() {
        #expect(HotkeyName.deleteItem.defaultShortcut == optionBackspace)
        #expect(HotkeyName.pinItem.defaultShortcut == KeyboardShortcuts.Shortcut(.p, modifiers: [.option]))
        #expect(HotkeyName.protectItem.defaultShortcut == KeyboardShortcuts.Shortcut(.l, modifiers: [.option]))
        #expect(HotkeyName.togglePreview.defaultShortcut == KeyboardShortcuts.Shortcut(.space, modifiers: [.control]))
    }
}
