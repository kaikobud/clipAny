# ADR-0009: AppKit application lifecycle (`main.swift` and `NSApplicationDelegate`) with our own Settings window

- **Status:** Accepted, 2026-11-14
- **Requirements weighed:** F-01 AC2 (no Dock icon, exactly one status item), F-33 (⌘, from the non-activating popup opens Settings, focused), F-46 AC2 (re-launching the app opens Settings), NFR-19 (status item in <1 s), fixed constraint "SwiftUI, with AppKit where needed".

## Context

A SwiftUI `App` with a `Settings` scene is awkward for an `LSUIElement` agent on macOS 14:
- Opening Settings programmatically needs the `openSettings` environment action, which is only reachable from inside a SwiftUI view hierarchy.
- The legacy `showSettingsWindow:` selector no longer works on macOS 14.
- Activation-policy juggling is needed to bring the window to the front.

We need deterministic start-up ordering: status item first, database second.

## Decision

- `App/Sources/main.swift`:
  ```swift
  MainActor.assumeIsolated {
      let app = NSApplication.shared
      let delegate = AppDelegate()          // owns AppEnvironment (composition root)
      app.delegate = delegate
      app.setActivationPolicy(.accessory)   // belt and braces with LSUIElement = YES
      app.run()
  }
  ```
- `AppDelegate.applicationDidFinishLaunching` creates the `AppEnvironment` (the composition root, the only long-lived "singleton") in this order:
  1. Logger
  2. `SettingsStore`
  3. `StatusItemController` (visible immediately, NFR-19)
  4. An async task that opens the database, loads summaries, builds the search index and starts the `ClipboardMonitor`
  5. `HotkeyService`
- **Settings UI:** `SettingsWindowController` (`@MainActor`, in `ClipSettingsUI`) owns an `NSWindow` hosting `SettingsRootView` (a SwiftUI `TabView` with the tabs General, Storage, Appearance, Pins, Ignore and Advanced). `show()` calls `NSApp.activate()` (the macOS 14 API) and then `makeKeyAndOrderFront`. ⌘, in the popup, the menu bar menu and `applicationShouldHandleReopen` (F-46 AC2) all call `show()`.
- SwiftUI is still used for **all views**, hosted with `NSHostingView` / `NSHostingController`.

## Alternatives considered

- **SwiftUI `App` with `Settings {}` and `MenuBarExtra`:** see the context above and ADR-0006. Rejected.
- **SwiftUI `App` with an `@NSApplicationDelegateAdaptor` and only a hidden `WindowGroup`:** still creates a SwiftUI scene graph we don't use, and start-up order is less explicit. Rejected.

## Consequences

- Explicit, testable start-up. `AppEnvironmentTests` builds the environment with fakes.
- We implement the window's frame autosave and tab restore ourselves. That's cheap.
