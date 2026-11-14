# ADR-0007: Global hotkeys via KeyboardShortcuts (Carbon), in-popup shortcuts via our own matcher, no global key monitors

- **Status:** Accepted, 2026-11-14
- **Requirements weighed:** F-08 AC1–AC4, F-09 (history cycling, modifier release), F-10 (second global hotkey), F-20, F-25 AC2 / F-26 / F-31 (customisable in-popup shortcuts), F-28 (⌘+pin key), EC-16 (Secure Input), EC-22 (layouts), EC-23 (Caps Lock), EC-26 (conflicts), NFR-12 (no Accessibility or Input Monitoring prompt by itself).

## Context

clipAny has two kinds of keyboard input:

1. **Global hotkeys**, which must fire while another app is frontmost:
   - the popup toggle (⇧⌘C, customisable, F-08) and the optional paste-previous hotkey (F-10);
   - they must work in full-screen apps and while Secure Input is active (EC-16);
   - they need a recorder in Settings that shows a warning naming any conflict with a system or other-app shortcut (F-08 AC4, EC-26).
2. **In-popup shortcuts:**
   - navigation;
   - ⌘/⌥/⌥⇧ + digit;
   - the ↩ variants;
   - customisable delete, pin and preview (F-25 AC2, F-26, F-31);
   - ⌘ + pin key (F-28).

   They must ignore Caps Lock (EC-23), respect keyboard layouts (EC-22), and must not swallow typing meant for the search field (F-28 AC5, EC-21).

History cycling (F-09) also needs to detect **when the modifiers are released**.

**The hard constraint is NFR-12.** clipAny must never trigger a system permission prompt on its own. Global `NSEvent` key monitors and `CGEventTap`s need Accessibility or Input Monitoring permission, so they are ruled out. The allowed dependency list includes KeyboardShortcuts (ADR-0004).

## Decision

1. **Global hotkeys** (`togglePopup`, default ⇧⌘C; `pastePrevious`, unassigned) use **KeyboardShortcuts 2.x**. It registers with Carbon `RegisterEventHotKey`, so:
   - It needs no Accessibility or Input Monitoring permission (NFR-12).
   - It fires in full-screen apps and while Secure Input is active, for modifier+key combinations (EC-16).
   - It provides the SwiftUI `KeyboardShortcuts.Recorder` and stores shortcuts in `UserDefaults`.
   - `HotkeyService` (`@MainActor`) bridges `KeyboardShortcuts.events(for:)` / `onKeyDown` / `onKeyUp` into an `AsyncStream<HotkeyEvent>`.
2. **In-popup shortcuts** (navigation, ⌘1–9 / ⌥1–9 / ⌥⇧1–9, ↩ variants, Esc, ⌘,, delete ⌥⌫, pin ⌥P, preview ⌃Space, clear ⌥⌘⌫ / ⇧⌥⌘⌫, ⌘+pin key, P2 ⌥L and ⌘0) are **not registered globally**:
   - The customisable ones (delete, pin, preview) are `KeyboardShortcuts.Name`s with **no handler attached**. That reuses the recorder and storage without registering a Carbon hotkey.
   - `LocalShortcutMatcher` (a pure struct, `Sendable`) matches a `KeyPress { keyCode, charactersIgnoringModifiers, modifiers }` against them.
   - Matching **ignores Caps Lock** (`modifiers.subtracting(.capsLock)`, EC-23) and compares by key code, so layouts work (EC-22).
   - A pin chord matches only when the modifiers are **exactly ⌘** (so ⇧⌘C never triggers pin "C", F-09 AC3). A key without ⌘ goes to the search field (F-28 AC5).
3. **History cycling (F-09)**, owned by `CyclingController` (`@MainActor`):
   - A `togglePopup` key-down while the popup is **closed** opens it and starts a "hold session" that records the modifiers of the shortcut.
   - Another key-down **while those modifiers are still held** selects the next item.
   - Releasing the modifiers **after at least two presses** commits the selection (copy, or paste if auto-paste is on).
   - If the modifiers are released after one press, the popup simply stays open. If the user presses the hotkey again after release, the popup closes (F-08 AC2).
   - **Modifier release** is detected through the panel's `flagsChanged(with:)` (the panel is key, so this needs no global monitor). As a fallback, `NSEvent.modifierFlags` is polled every 30 ms, **only during a hold session** (no idle cost, NFR-03).
4. **No `NSEvent.addGlobalMonitorForEvents`** for key events and no `CGEventTap`. Both would need Accessibility or Input Monitoring and break NFR-12. A SwiftLint custom rule bans them (`no_global_key_monitor`).
5. **Conflict detection (F-08 AC4, EC-26), in `ShortcutConflictDetector`:**
   - (a) Compares against enabled system symbolic hotkeys from `CopySymbolicHotKeys`. Known IDs map to localized names, for example "Spotlight: Show Spotlight search", "Screenshots: Save picture of selected area as a file", "Input Sources: Select the previous input source". Unknown IDs show "a macOS system shortcut".
   - (b) Compares against the main menu of the app (other clipAny shortcuts).
   - (c) Reports when `RegisterEventHotKey` returns `eventHotKeyExistsErr` ("used by another app").
   - (d) EC-16 warning: a shortcut with ⌥ as its **only** modifier produces a character (⌥C = "ç") and may be typed into password fields.
   - The recorder shows the warning text naming the conflict, plus a "Open Keyboard Shortcuts settings" link (`x-apple.systempreferences:com.apple.Keyboard-Settings.extension`).

## Alternatives considered

- **`soffes/HotKey`:** Carbon too, but no recorder, no conflict hints and no glyph rendering. Rejected.
- **`MASShortcut`:** Objective-C and unmaintained. Rejected.
- **A global `NSEvent` monitor for the modifier release:** needs Accessibility, so NFR-12 would be violated. Rejected.
- **Registering in-popup shortcuts as global hotkeys while the popup is open:** races with other apps and leaks registrations if the app crashes. Rejected.

## Consequences

- One dependency covers hotkeys, the recorder and storage.
- Cycling depends on the panel being key, which it always is while open (ADR-0006).
- Conflict detection relies on the private-but-stable meaning of symbolic hotkey IDs. Unknown IDs degrade to a generic message.
