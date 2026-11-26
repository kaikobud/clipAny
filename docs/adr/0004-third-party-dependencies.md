# ADR-0004: Third-party dependencies are KeyboardShortcuts, Sparkle and GRDB, nothing else

- **Status:** Accepted, 2026-11-14
- **Note, 2026-11-26:** [ADR-0015](0015-mac-app-store-distribution.md) was withdrawn on 2026-11-26; this ADR stands unchanged.
- **Note, 2026-11-27 (T-116):** the oldest CI toolchain is Xcode 16.3–16.4 (Swift 6.1), because the pinned GRDB 7.12.0 and KeyboardShortcuts 2.4.0 need `swift-tools-version:6.1` (ADR-0012 note). A dependency update must still pass CI on that toolchain. CI now fails if SwiftPM builds any version other than the pinned one (`scripts/check-resolved-pins.py`), instead of quietly resolving an older one.
- **Requirements weighed:** NFR-08 (no telemetry, no network except Sparkle, "code review of dependencies"), NFR-17 (Sparkle 2), fixed constraint (allowed SPM dependencies: KeyboardShortcuts, LaunchAtLogin-Modern or SMAppService, Sparkle; anything else needs an ADR).

## Context

clipAny needs three capabilities that are expensive or risky to build in-house:
- **Global hotkeys** with a recorder UI, conflict hints and layout-correct glyphs (F-08, F-25, F-26, F-31, EC-16, EC-22).
- **Signed automatic updates** (F-55, NFR-17).
- **A storage engine** that can scrub deleted content and fits Swift 6 strict concurrency (F-65, NFR-13; see ADR-0001).

Forces and constraints:
- **The fixed constraints** allow KeyboardShortcuts, LaunchAtLogin-Modern (or `SMAppService` directly) and Sparkle. Anything else needs an ADR.
- **Every dependency costs something.** It adds attack surface for an app that sees passwords and private text, it can bring transitive packages, and it can make network calls. NFR-08 forbids telemetry and any network traffic except Sparkle, and asks for a code review of dependencies.
- **Toolchain compatibility.** Each package must build under Swift 6 strict concurrency, and with the oldest CI toolchain (Xcode 16.3–16.4, Swift 6.1, on `macos-15` since 2026-11-27, T-116; `macos-14` before; ADR-0012).
- **Upkeep.** Fewer packages means fewer updates to track and fewer licences to audit.

## Decision

| Package | Version rule | Used by | Why | Network? |
|---|---|---|---|---|
| `sindresorhus/KeyboardShortcuts` | `.upToNextMajor(from: "2.0.0")` | `ClipHotkeys`, `ClipSettingsUI` | Carbon `RegisterEventHotKey` global hotkeys (work in full-screen apps and under Secure Input for modifier combos, EC-16), SwiftUI `Recorder`, layout-correct glyphs (EC-22), `UserDefaults` persistence. See ADR-0007. | No |
| `sparkle-project/Sparkle` | `.upToNextMajor(from: "2.6.0")` | `ClipUpdates` | Signed (EdDSA) updates, NFR-17 / F-55. | Yes. The only allowed network path. |
| `groue/GRDB.swift` | `.upToNextMajor(from: "7.0.0")` | `ClipHistory` | SQLite with `secure_delete`, migrations, Swift 6 Sendable API. Justified in ADR-0001. | No |

**Not used:**
- `LaunchAtLogin-Modern`: replaced by about 30 lines over `SMAppService.mainApp` (ADR-0008).
- Analytics, crash reporters, third-party fuzzy-search packages (ADR-0005), and any HTML renderer.

Rules:
1. `Package.resolved` is committed. Updates come through PRs that pass CI on the oldest supported toolchain (ADR-0012).
2. `DependencyAuditTests.testResolvedPackagesAreAllowlisted` (T-042) parses `Package.resolved` and fails on any identity outside {`keyboardshortcuts`, `sparkle`, `grdb.swift`}, including transitive dependencies.
3. `NetworkPolicyTests.testNoNetworkAPIsOutsideUpdates` (T-042) scans `Sources/` and `App/` for `URLSession`, `NWConnection`, `CFStream`, `WKWebView` and `URLRequest`, and allows them only under `Sources/ClipUpdates/`.
4. Any new dependency needs a new ADR and an allowlist update in the same PR.

## Alternatives considered

- **`soffes/HotKey` or a home-grown Carbon wrapper** instead of KeyboardShortcuts: no recorder UI or glyph handling. Rejected (ADR-0007).
- **A third-party fuzzy-matching package:** adds a dependency for about 200 lines of code. Requirements also record a crash on long fuzzy queries in the reference product (I#1605, EC-19), which we want under our own test control. Rejected (ADR-0005).
- **SwiftData** instead of GRDB: rejected in ADR-0001.

## Consequences

- Three packages to keep current. Each is MIT-licensed and actively maintained.
- Sparkle ships as a binary XCFramework. The archive/export step re-signs it under our Team ID (ADR-0003).
- KeyboardShortcuts brings its own localized strings for the recorder, and they follow the system language. Our String Catalogs cover everything else (NFR-15).
