# ADR-0013: Settings live in `UserDefaults` (the app's preferences domain), behind a typed `SettingsStore`

- **Status:** Accepted, 2026-11-14
- **Requirements weighed:** §5 Settings reference, F-35 AC3 (clamping), NFR-09 (data only in Application Support and the preferences domain), NFR-10 (Erase all data removes preferences), testability.

## Context

Requirements §5 defines about 45 settings across six tabs (General, Storage, Appearance, Pins, Ignore, Advanced). Forces and constraints:
- **Typed values with documented defaults,** and several numeric ranges that must clamp on input (F-35 AC3: 0 → 1 and 10,000 → 9,999; check interval 100–2,000 ms; image height 16–200; and others).
- **Readers on different threads.** The UI reads settings on the main actor. The clipboard monitor needs a consistent snapshot off the main actor (ADR-0011).
- **Shortcut storage.** KeyboardShortcuts (ADR-0007) already persists shortcuts in `UserDefaults`.
- **Location.** NFR-09 permits data only in `~/Library/Application Support/clipAny/` **and the app's preferences domain**.
- **Wiping.** NFR-10 requires "Erase all data" to remove all preferences so that `defaults read <bundle-id>` shows no keys.
- **Isolation in tests.** Tests must never touch the real preferences, and clamping and defaults must be unit-testable.

## Decision

- `SettingsStore` (`@MainActor @Observable final class`, in `ClipSettings`):
  - wraps an injected `UserDefaults` (`.standard` in the app; `UserDefaults(suiteName: "test-\(UUID())")` in tests);
  - exposes one typed property per §5 row;
  - clamps on write (`historySize` 1…9,999, `checkIntervalMs` 100…2,000, `imageHeight` 16…200, `previewDelayMs` 200…10,000, `maxVisibleRows` 0 or 3…100, `recentCopyLength` 5…60, `maxItemSizeMB` 1…500, `expiryDays` 1…365);
  - publishes a `Sendable` `CaptureRules` snapshot to non-main consumers through `AsyncStream<CaptureRules>`.
- **All keys are declared in one enum**, `SettingsKey`, with defaults in `SettingsDefaults`. `SettingsDefaultsTests.testEveryKeyHasDocumentedDefault` checks the defaults against the §5 table.
- **Shortcuts** are stored by KeyboardShortcuts under its own `KeyboardShortcuts_<name>` keys in the same domain.
- **Ignore lists** (apps, types, regexes) are stored as JSON-encoded arrays.
- **Popup frame** and **last position** are stored as strings from `NSStringFromRect`.
- **Erase all data (NFR-10)** calls `UserDefaults.standard.removePersistentDomain(forName: AppConfig.current.bundleIdentifier)` and then `synchronize()`, then deletes the data directory and relaunches.
- **`UserDefaults.standard` is banned** outside `ClipSettings` and the App composition root by a SwiftLint custom rule (`no_userdefaults_standard`).

## Alternatives considered

- **Settings rows in SQLite:** survive a DB wipe only if handled specially, KeyboardShortcuts can't use them, and `defaults read` would show nothing for debugging. Rejected.
- **`@AppStorage` scattered in views:** untestable clamping and no single key list. Rejected.

## Consequences

- `defaults read com.clipany.app` shows all settings, and the NFR-10 check (`defaults read <bundle-id>` shows no keys) is straightforward.
