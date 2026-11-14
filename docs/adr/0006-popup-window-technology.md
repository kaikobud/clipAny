# ADR-0006: The popup is a non-activating `NSPanel` hosting SwiftUI, created once and reused

- **Status:** Accepted, 2026-11-14
- **Requirements weighed:** F-08 (opens in <100 ms, also over full-screen apps), F-11 / F-12 / EC-14 (placement and clamping), F-13 (anchored to the status item), F-17 / EC-21 (text input, IME), F-34 (Esc returns focus to the previous app), F-22 / F-24 (paste into the previously frontmost app), F-49 (resizable, size remembered), EC-15 (Spaces, full screen), EC-16 (must not flash-close over password fields), EC-27 (above other floating windows), NFR-01, NFR-14.

## Context

The popup is the product's main surface. It has to satisfy several requirements that pull against each other:
- **Speed:** it must appear in under 100 ms with 1,000 items, from any app, including full-screen apps and other Spaces (F-08, NFR-01, EC-15).
- **Input:** it must take keyboard focus and text input, including IME composition (F-17, EC-21).
- **Focus:** it must **not** take app activation away from the frontmost app. If it does, Esc can't simply return focus (F-34), and the synthetic ⌘V for auto-paste could land in clipAny instead of the target app (F-22, F-24).
- **Placement and size:** it must be placeable at the cursor, under the status item, at the window or screen centre, or at the last position, and stay clamped to one display (F-11, F-12, F-13, EC-14). It must be freely resizable with the size remembered (F-49).
- **Stacking:** it must sit above browser autofill and other floating panels (EC-27). It must not close by itself when focus moves to its own preview or alerts (EC-16).
- **Constraints:** SwiftUI is preferred for views (fixed constraint). macOS 14's SwiftUI-only window options (`MenuBarExtra`, `Window`) don't expose level, activation or placement control.

## Decision

- **`PopupPanel: NSPanel`**, in `ClipPopupUI`:
  - Style mask: `[.nonactivatingPanel, .titled, .resizable, .fullSizeContentView]`, with the title bar hidden and transparent.
  - `isFloatingPanel = true`. `level = .popUpMenu`, which is above `.floating` and `.statusBar`, so browser autofill and other floating panels don't cover it (EC-27).
  - `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]` (EC-15).
  - `hidesOnDeactivate = false`, `becomesKeyOnlyIfNeeded = false`. `canBecomeKey` is overridden to return `true` and `canBecomeMain` to return `false`.
  - The panel is created **once** at launch, hidden. Opening it means positioning, then `orderFrontRegardless()` and `makeKey()`. No window is allocated on the hotkey path (NFR-01).
- **Why non-activating:** the frontmost app stays active while the panel holds key focus. Closing the panel (`orderOut`) hands key focus back to the previous app's key window **without an activation round-trip** (F-34), and synthetic ⌘V reaches that app directly (F-22). The controller still records `NSWorkspace.shared.frontmostApplication` at open time as `previousApp`. On close it calls `previousApp.activate()` only if clipAny became active in the meantime (for example, after the user clicked into Settings).
- **Close triggers:** Esc (F-34), the hotkey again (F-08 AC2), an action that copies or pastes, and `windowDidResignKey`. `windowDidResignKey` closes the panel only if the new key window isn't one of ours (the preview child panel, Settings, or an alert). That rule prevents the flash-close over password fields (EC-16).
- **Content:** `NSHostingView(rootView: PopupRootView(viewModel:))`. The list is a `ScrollViewReader` plus `LazyVStack`, so only visible rows build views. Thumbnails are decoded once into an `NSCache<ItemIDKey, NSImage>` on the main actor from PNG `Data`.
- **Keyboard:** the panel overrides `sendEvent(_:)` and `performKeyEquivalent(_:)`, converts `NSEvent` into a `KeyPress` value and asks `LocalShortcutMatcher` (ClipHotkeys) for a `PopupCommand`. Unmatched keys go to the search field. While the field editor has marked text (`hasMarkedText()`), ↩ and the arrow keys go to the IME, not the matcher (EC-21).
- **Search field:** an `NSViewRepresentable` wrapping `NSSearchField` and its field editor. It gives us `hasMarkedText()`, Emacs bindings (⌃W, ⌃H, ⌃U, ⌘⌫) through `doCommand(by:)`, and reliable first-responder control. A SwiftUI `TextField` exposes none of those on macOS 14.
- **Preview (F-31):** a second borderless non-activating `PreviewPanel` attached with `addChildWindow(_:ordered: .above)` beside the popup, on the side that fits on screen.
- **Placement:** the pure function `PopupPlacement.frame(...)` (see `docs/02-architecture.md` §8) clamps the frame to `NSScreen.visibleFrame` of the screen that contains the anchor (EC-14).
- **Reduce Motion:** the slide-out animation of the preview is disabled when `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion` is true (NFR-14).

## Alternatives considered

- **SwiftUI `MenuBarExtra(.window)`:** can only anchor to the status item (no Cursor or Screen-centre placement), gives no control over level or Spaces behaviour, can't be opened programmatically on macOS 14, and is activating. Rejected.
- **`NSMenu` (Maccy 1.x style):** no free resizing (F-49), no search field with IME, no preview panel. Rejected.
- **`NSPopover`:** must anchor to a view, and it activates. Rejected.
- **A regular `NSWindow` plus `NSApp.activate`:** steals activation, so focus return and auto-paste become racy. Rejected.

## Consequences

- We own the key handling (more code), and it's fully testable through `LocalShortcutMatcher`, which is a pure function.
- Non-activating panels have quirks: `NSApp.isActive` stays false, and some SwiftUI controls (`Menu`, `Picker`) behave oddly in them. The popup uses only buttons, the list and the search field.
- Screen-capture exclusion (`sharingType = .none`, EC-31) stays off in v1, as requirements say.
