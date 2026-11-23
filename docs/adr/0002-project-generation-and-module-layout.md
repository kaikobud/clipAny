# ADR-0002: XcodeGen app shell plus a local SwiftPM package with one library target per module

- **Status:** Accepted, 2026-11-14
- **Requirements weighed:** fixed constraint "XcodeGen, `project.yml` committed, `.xcodeproj` git-ignored"; "protocols at module boundaries"; "UI never touches persistence directly"; ≥80% coverage on ClipboardMonitor / HistoryStore / Search / Paster; NFR-16 (arm64, macOS 14).

## Context

The architecture has twelve logical modules (App, ClipboardMonitor, HistoryStore, Search, PopupUI, MenuBar, Hotkeys, Paster, Permissions, Settings, Updates, Shared). The dependency direction has to be enforced by the compiler, not by convention. Unit tests for the logic modules should run fast with `swift test` and need no app host. The app itself (Info.plist, entitlements, asset catalog, App Intents metadata, XCUITest, app-hosted performance tests) needs an Xcode project, and that project must be generated from `project.yml`.

## Decision

1. **`project.yml` (XcodeGen)** at the repository root. It generates `clipAny.xcodeproj`, which is git-ignored. It contains:
   - App target `clipAny` (macOS application, `LSUIElement = YES`, `ARCHS = arm64`, `MACOSX_DEPLOYMENT_TARGET = 14.0`, Hardened Runtime, Swift 6, `SWIFT_STRICT_CONCURRENCY = complete`).
   - `ClipAnyAppTests`: unit tests hosted in the app (composition root, intents, Info.plist).
   - `ClipAnyPerfTests`: XCTest `measure` and timing tests hosted in the app.
   - `ClipAnyUITests`: XCUITest.
   - Schemes `clipAny` (test plan `Unit`) and `clipAny-Perf` (test plan `Performance`).
   - The **single source of the bundle id and product name**: top-level `settings.base.APP_BUNDLE_ID: com.clipany.app` and `APP_PRODUCT_NAME: clipAny`. Targets use `$(APP_BUNDLE_ID)$(APP_BUNDLE_ID_SUFFIX)` / `$(APP_PRODUCT_NAME)`. Test bundles add `.tests`, `.perftests` and `.uitests`.
   - **Debug builds have their own id** (added 2026-11-24): `APP_BUNDLE_ID_SUFFIX` is empty in Release and `.debug` in Debug. AppKit (a hidden status item, window state) and KeyboardShortcuts write to `UserDefaults.standard`, which can't be injected, so before this the tests rewrote the released app's preferences file. Consequence: macOS treats a Debug build as a separate app for permissions and preferences; the data directory, which comes from the product name, is the same.
2. **Local package `Packages/ClipAnyKit`** (`swift-tools-version: 6.0`, `platforms: [.macOS(.v14)]`, `swiftLanguageModes: [.v6]`). It has one library target per module. Targets carry a `Clip` prefix so that module names never clash with type names (`HistoryStore` the type vs the module) or with SwiftUI (`Settings` scene):

| Logical module | SPM target | Allowed dependencies |
|---|---|---|
| Shared | `ClipShared` | Foundation, os, CryptoKit only |
| Settings (model) | `ClipSettings` | ClipShared, ServiceManagement |
| Settings (UI) | `ClipSettingsUI` | ClipShared, ClipSettings, ClipHotkeys, KeyboardShortcuts |
| HistoryStore | `ClipHistory` | ClipShared, GRDB |
| ClipboardMonitor | `ClipMonitor` | ClipShared, AppKit, ImageIO, Vision |
| Search | `ClipSearch` | ClipShared |
| Permissions | `ClipPermissions` | ClipShared, ApplicationServices, UserNotifications |
| Paster | `ClipPaster` | ClipShared, ClipPermissions, Carbon (TIS) |
| Hotkeys | `ClipHotkeys` | ClipShared, ClipSettings, KeyboardShortcuts |
| PopupUI | `ClipPopupUI` | ClipShared, ClipSettings, ClipSearch, ClipHotkeys |
| MenuBar | `ClipMenuBar` | ClipShared, ClipSettings |
| Updates | `ClipUpdates` | ClipShared, Sparkle |
| (tests only) | `ClipTestSupport` | ClipShared (fakes: `FakePasteboard`, `ManualClock`, `FakeKeyEventPoster`, …) |
| (tests only) | `StoreStressHelper` (executable) | ClipShared, ClipHistory (T-081: records copies into a temporary store so `ReliabilityTests` can kill it mid-write) |
| App (composition root) | Xcode target `clipAny` | everything above except `ClipTestSupport` |

   The package exports one product, `ClipAnyKit`, that contains every non-test target. The app links that product. `ClipTestSupport` is not in any product, so only package test targets can see it. The test-only executable `StoreStressHelper` is not in `ClipAnyKit` either. Only the package's tests run it, and only on a temporary store path; it refuses anything else.
3. **Enforcement of dependency direction:**
   - At compile time, SwiftPM refuses `import X` unless X is in the target's declared dependency closure. Because `ClipPopupUI`, `ClipMenuBar` and `ClipSettingsUI` don't depend on `ClipHistory`, they **cannot** import GRDB or the store. They reach persistence only through protocols in `ClipShared` (`HistoryBrowsing`), which the composition root injects.
   - In CI, `scripts/check-module-deps.sh` parses `swift package describe --type json` and fails if any target's dependencies differ from the table above (T-007). This catches widened dependencies in review.
4. **Test layout:** every package target has a `<Target>Tests` test target (Swift Testing). `ClipPerfKitTests` (XCTest) holds the package-level performance tests for search and store. App-level tests live in the three Xcode test targets.

## Alternatives considered

- **Folders in one app target.** Simplest, but nothing enforces boundaries and every test needs the app host, which is slower. Rejected.
- **One Xcode framework target per module, defined in `project.yml`.** Enforces boundaries, but tests need `xcodebuild` (slow) and the generated project grows large. Rejected in favour of SwiftPM.
- **Tuist.** Capable, but the constraint names XcodeGen. Rejected.
- **App Intents inside the package.** On macOS 14, App Intents metadata extraction only reliably works for intents compiled into the app target (`AppIntentsPackage` needs macOS 15). Intents therefore stay in the app target as thin adapters over `IntentsService` (T-071).

## Consequences

- `swift test --package-path Packages/ClipAnyKit` runs about 90% of the tests without building the app, and gives coverage for the four modules with the ≥80% target.
- Two build systems coexist: CI runs both `swift test` and `xcodebuild test`.
- Any new module needs a row in the table above and in `check-module-deps.sh`.
- Changing the bundle id or product name means editing `project.yml` (`APP_BUNDLE_ID`, `APP_PRODUCT_NAME`) and the single Swift fallback constant `AppConfig.fallback` in `ClipShared`. `AppConfigConsistencyTests.testFallbackMatchesProjectYML` fails if they diverge.
