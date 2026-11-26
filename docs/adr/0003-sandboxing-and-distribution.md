# ADR-0003: Non-sandboxed, Developer ID signed, notarized, Hardened Runtime without exceptions

- **Status:** Accepted, 2026-11-14
- **Note, 2026-11-26:** [ADR-0015](0015-mac-app-store-distribution.md) was withdrawn on 2026-11-26; this ADR stands unchanged.
- **Note, 2026-11-26 ([ADR-0016](0016-distribution-website-and-github-releases.md)):** releases are ad-hoc signed, not notarized, and carry `com.apple.security.cs.disable-library-validation`; no Apple Developer ID is planned. The Developer ID route described here stays in the code, unused.
- **Requirements weighed:** F-22 / F-24 (synthetic ⌘V), NFR-12 (Hardened Runtime; Accessibility prompt only on explicit user action), NFR-17 (Developer ID, notarized, stapled DMG/ZIP, Sparkle 2), NFR-08 (no network except Sparkle), §1 out of scope ("App Store sandbox distribution").

## Context

Auto-paste posts a synthetic ⌘V `CGEvent` into the frontmost app. That needs the user to grant clipAny **Accessibility** in TCC. Inside the App Sandbox, `CGEvent.post` to other processes is blocked, and Mac App Store review has historically rejected or limited clipboard managers that synthesise keystrokes. Sparkle's sandboxed mode also needs extra XPC services. Requirements already put App Store distribution out of scope for v1.

## Decision

- **No App Sandbox.** `com.apple.security.app-sandbox` is absent.
- **Hardened Runtime on** (`ENABLE_HARDENED_RUNTIME = YES`) with **no exception entitlements**: none of `cs.allow-jit`, `cs.allow-unsigned-executable-memory`, `cs.disable-library-validation` or `cs.allow-dyld-environment-variables`.
- **Entitlements file** `App/clipAny.entitlements` is an empty dictionary. It's committed so that a later addition shows up in review. `scripts/verify-signature.sh` (T-085) fails the release if `codesign -d --entitlements -` shows any key.
- **Signing:** "Developer ID Application: `<TEAM_NAME>` (`<TEAM_ID>`)". `DEVELOPMENT_TEAM = $(CLIPANY_TEAM_ID)`, injected in CI from a secret. Local builds use ad-hoc signing (`CODE_SIGN_IDENTITY = -`) in Debug.
- **Distribution:** a notarized, stapled **DMG** for downloads and a **ZIP** for Sparkle, both produced by the release workflow (T-086 to T-089). Updates use Sparkle 2 with an EdDSA-signed appcast over HTTPS (ADR-0004).
- **TCC permissions used:**
  - Accessibility: only for auto-paste, and only requested under ADR-0014.
  - Notifications: only when the user turns on F-59.
  - **Not** Screen Recording. F-11's "Window centre" reads `kCGWindowBounds` only, which needs no permission.
  - **Not** Input Monitoring. No global key-event monitors (ADR-0007).
- **Network:** only Sparkle (appcast and download). See NFR-08, T-042.
- **Data location:** `~/Library/Application Support/clipAny/` (from `APP_PRODUCT_NAME`), plus the preferences domain `com.clipany.app`.

## Alternatives considered

- **Sandboxed with App Store distribution.** Blocks or complicates CGEvent auto-paste, makes the Accessibility flow awkward, and is out of scope per requirements. Rejected for v1. Revisit for an "App Store edition" without auto-paste.
- **Sandboxed with Developer ID distribution.** A sandbox would add defence in depth, but `CGEvent.post` to other apps still fails under the sandbox. A temporary exception for Apple Events doesn't cover HID events. Rejected.
- **Hardened Runtime with `disable-library-validation`.** Not needed: all frameworks (Sparkle) are re-signed with our Team ID at export. Rejected.

## Consequences

- Auto-paste works as users expect from Maccy's non-App-Store build.
- There's less OS-enforced containment. We compensate with: no exception entitlements, no network except Sparkle (with a test), 0700/0600 file modes, a lint ban on `URLSession` outside `ClipUpdates`, and a lint ban on `AXIsProcessTrustedWithOptions` outside one file.
- The release pipeline needs Apple Developer Program credentials: a Developer ID certificate and an App Store Connect API key for `notarytool`. The repository holds placeholders only.
