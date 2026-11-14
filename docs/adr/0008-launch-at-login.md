# ADR-0008: Launch at login uses `SMAppService.mainApp` directly, with no LaunchAtLogin-Modern dependency

- **Status:** Accepted, 2026-11-14
- **Requirements weighed:** F-54 (registers as a login item and appears in System Settings › General › Login Items), default Off, NFR-16 (macOS 14+).

## Context

`SMAppService` (macOS 13+) is the supported API on our deployment target. LaunchAtLogin-Modern is a thin SwiftUI wrapper (a toggle plus an observable) around the same call.

## Decision

- `ClipSettings` contains:
  ```swift
  @MainActor public protocol LoginItemControlling: AnyObject {
      var status: LoginItemStatus { get }          // .enabled, .disabled, .requiresApproval, .notFound
      func setEnabled(_ enabled: Bool) throws
      func refresh()                               // re-reads SMAppService.mainApp.status
  }
  @MainActor public final class SystemLoginItemController: LoginItemControlling { /* SMAppService.mainApp */ }
  ```
- The Settings toggle is bound to `status == .enabled`. It calls `register()` / `unregister()`, and calls `refresh()` when the Settings window becomes key, because users can change login items in System Settings. If the status is `.requiresApproval`, the toggle shows "Approve in System Settings" with a button that calls `SMAppService.openSystemSettingsLoginItems()`.
- The default is Off, and **we never register automatically**. Onboarding (T-037) offers the toggle.
- `FakeLoginItemController` in `ClipTestSupport` drives the unit tests. A real register/unregister round-trip is a manual check in the release checklist, because CI runners can't verify login items.

## Alternatives considered

- **LaunchAtLogin-Modern:** allowed by the constraints, but saves only about 30 lines and adds a dependency and its strings. Rejected.
- **A helper login-item app with `SMLoginItemSetEnabled`:** deprecated, and adds a second bundle to sign. Rejected.
- **A LaunchAgent plist:** not shown under Login Items in the expected way, and it's harder to remove. Rejected.

## Consequences

- No dependency. Testable behind a protocol.
- The status is only authoritative for signed builds in `/Applications`. Debug builds run from DerivedData may report `.notFound`. The UI shows that state rather than failing silently.
