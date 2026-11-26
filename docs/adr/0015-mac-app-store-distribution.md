# ADR-0015: Mac App Store distribution

- **Status:** Withdrawn 2026-11-26: no Mac App Store for now (maintainer's decision). Accepted earlier the same day. The research and the decisions table are kept as history; a new ADR can reopen the question. Nothing here is in the backlog: T-106 to T-110 were removed, and T-111 continues on its own in M5.
- **Requirements weighed:** §1 out of scope ("App Store sandbox distribution"), NFR-08 (no network except Sparkle), NFR-09 (data location), NFR-12 (Hardened Runtime, Accessibility prompt only on explicit action), NFR-17 (Developer ID, notarized, Sparkle), F-22 to F-24 (auto-paste), F-08 (global hotkey), F-28 (conflict names), F-54 (launch at login), F-55 (updates), F-59 (notifications), F-60 (App Intents), F-62 (export/import, T-097), F-68 (save image, T-100), EC-03 (missing files).
- **Superseded while accepted:** parts of ADR-0003, ADR-0004 and ADR-0014. Since the withdrawal, those ADRs stand unchanged.

## How sure each finding is

Every finding below carries one of these tags. Apple's own pages were read through web search results, not opened in full; an automated page fetch was refused in this session.

- **[Guideline]**: the App Review Guidelines, quoted.
- **[DTS]**: an Apple Developer Technical Support engineer on the Apple Developer Forums. DTS is not App Review and says so.
- **[Forum]**: other developers on the Apple Developer Forums.
- **[Unconfirmed]**: not found in Apple's documentation; to be checked on a real sandboxed build.

Maccy's source was not opened. No other app's code was used.

## Context

The user wants to ship clipAny on the Mac App Store (decision of 2026-11-26). The Mac App Store differs from today's plan (ADR-0003) in five ways:

1. **Sandbox.** Apps "must be appropriately sandboxed, and follow macOS File System Documentation" (2.4.5(i)) **[Guideline]**, and "may not read or write data outside the designated container area" (2.5.2) **[Guideline]**.
2. **Updates.** "They must use the Mac App Store to distribute updates; other update mechanisms are not allowed" (2.4.5(vii)) **[Guideline]**. Sparkle can't be in the App Store build.
3. **Login.** Apps "may not auto-launch or have other code run automatically at startup or login without consent" (2.4.5(iii)) **[Guideline]**. clipAny's launch at login is off by default, so this already holds.
4. **Signing.** An Apple Distribution identity, a Mac Installer Distribution identity for the `.pkg`, and a Mac App Store provisioning profile; no notarization **[DTS]**.
5. **Localization.** "Apps must contain all language and localization support in a single app bundle" (2.4.5(ix)) **[Guideline]**. English only, so this already holds.

### Auto-paste: the main risk

- **The sandbox allows posting ⌘V.** "You can post events using CGEvent.post(…). That uses its own privilege, one that's also compatible with App Sandbox" **[DTS, 2025]**. The system shows the permission prompt when the app first posts, or the app asks itself with `CGPreflightPostEventAccess` and `CGRequestPostEventAccess` **[DTS, 2025]**. The privilege is listed under Accessibility in System Settings ("Both PostEvent and Accessibility map to Accessibility") **[DTS, 2026]**.
- **The sandbox blocks the Accessibility APIs.** "The APIs gated by the Accessibility privilege are not compatible with the App Sandbox" **[DTS, 2026]**; "It's not possible for a sandboxed app to use the Accessibility privilege" without temporary exception entitlements **[DTS, 2025]**. So `AXIsProcessTrusted` and `AXIsProcessTrustedWithOptions` (ADR-0014, `AccessibilityPermission`, `AccessibilityPrompter`) can't stay in the App Store build. ADR-0003's claim that `CGEvent.post` is blocked in the sandbox is out of date.
- **App Review has rejected this.** In March 2026 a developer reported that App Review rejected a sandboxed clipboard manager twice under 2.4.5 for `CGEvent.post`, saying Accessibility features "should not be used for non-accessibility purposes" (the developer's paraphrase) **[Forum]**. A second developer reported the same rejection in September 2026. No resolution is recorded. DTS advised taking it up with App Review **[DTS]**.
- **Conclusion:** posting ⌘V works technically, but it may not pass review. Whether clipAny's App Store build can keep auto-paste is **unknown until App Review answers**.

### Other features in the sandbox

| Feature | In the sandbox | Tag |
|---|---|---|
| Global hotkey (KeyboardShortcuts → `RegisterEventHotKey`) | Compatible with the sandbox from macOS 10.15. On macOS 15 a hotkey with only ⌥ and ⇧ fails for every app; ⇧⌘C has ⌘ | [DTS], [Forum] |
| Launch at login (`SMAppService.mainApp`) | Login items are supported in Mac App Store apps but can't be required; off by default here | [DTS] |
| App Intents (F-60), notifications (F-59) | No entitlement known to be needed | [Unconfirmed] |
| Reading the general pasteboard | The sandbox doesn't block it | [Unconfirmed] |
| Data folder (`applicationSupportDirectory`) | Inside the container: `~/Library/Containers/com.clipany.app/Data/Library/Application Support/clipAny`; preferences also move into the container | [Unconfirmed] in Apple's docs, standard sandbox behaviour |
| Save and open panels (T-097 export and import, T-100 save image, Ignore tab app picker) | `com.apple.security.files.user-selected.read-write` lets the app use files the user picks in an open or save panel, for that launch only; keeping access needs security-scoped bookmarks, which clipAny doesn't need | Apple's Entitlement Key Reference (archived), [DTS] |
| Shortcut conflict names (T-028) | Reads `com.apple.symbolichotkeys` through `UserDefaults(suiteName:)`, another app's domain, so in the sandbox it probably gets nothing, and only the built-in defaults name conflicts | [Unconfirmed] |
| "Missing" badge for copied files (EC-03, `FileAvailability`) | `lstat` on paths outside the container may be denied; the code treats any answer except "no such file" as present, so the badge would never show, and nothing breaks | [Unconfirmed] |
| Window centre placement (`CGWindowListCopyWindowInfo` bounds) | Bounds need no permission | [Unconfirmed] in the sandbox |

### Clipboard privacy, in every build

macOS 15.4 added `NSPasteboard.accessBehavior`. Its default for the general pasteboard is to ask the user when an app reads it programmatically, outside a paste the user started. Apple's documentation describes the property; whether macOS 26 and 27 show the alert by default is **unconfirmed**: some developers say it is still an opt-in preview. A clipboard manager reads the pasteboard in the background, so it is exactly the case the alert is for. This affects the Developer ID build as much as the App Store build, so it gets its own task (T-111) whichever way the user decides.

## The maintainer's decisions (2026-11-26, withdrawn the same day)

| # | Question | Decision |
|---|---|---|
| 1 | App Store only, or both builds | **Both**: the Mac App Store build and the Developer ID download |
| 2 | If App Review refuses auto-paste | **Appeal once**, with the review notes; if the appeal fails, ship the App Store build **without auto-paste** |
| 3 | Price | **Free** |
| 4 | Membership | **Individual** (the seller name on the App Store is the maintainer's legal name) |
| 5 | Bundle id | **`com.clipany.app`, shared by both builds** |
| 6 | App name | **clipAny** |
| 7 | Privacy policy and support pages | **Written now as files in the repository with a placeholder URL**; the maintainer publishes them later |
| — | Licence (T-105) | All rights reserved (closed source); no effect on the App Store |

## Decision

1. **Two builds from one code base** (decision 1).
   - **The App Store build:** sandboxed, no Sparkle, signed with Apple Distribution, packaged as a `.pkg`, uploaded to App Store Connect.
   - **The Developer ID build:** today's, unchanged (ADR-0003), with Sparkle and notarization.
   - Why both: if App Review refuses auto-paste, the App Store build ships without it, and users who want it have the Developer ID build.
   - Both builds use the bundle id `com.clipany.app` and the name clipAny (decisions 5 and 6). The App Store build is free (decision 3).
2. **The App Store build's entitlements are exactly two:**
   - `com.apple.security.app-sandbox` = true
   - `com.apple.security.files.user-selected.read-write` = true, for T-097, T-100 and the Ignore tab's app picker

   It has no network entitlement (with Sparkle gone it makes no network connection at all), no temporary exceptions, no Apple Events and no bookmarks. `verify-signature.sh` checks for exactly these two keys.
3. **Paste permission through PostEvent, in both builds.**
   - `CGPreflightPostEventAccess` replaces `AXIsProcessTrusted`. `CGRequestPostEventAccess` replaces `AXIsProcessTrustedWithOptions`, still called only from `AccessibilityPrompter` and only on explicit user action (ADR-0014's rule stays).
   - Both builds use one code path, so the two builds behave the same and only one path needs testing.
   - The explainer keeps saying "Accessibility", because that's where macOS lists the permission **[DTS]**. Reports that the preflight answer can lag behind a change made while the app runs **[Forum]** are handled by checking again when the popup opens, as today.
4. **Sparkle only in the Developer ID build.** The App Store target doesn't link `ClipUpdates` or Sparkle, its Info.plist has no `SU…` keys, and Settings hides the Updates section under a compile-time condition.
5. **Data stays where macOS puts it.** The App Store build keeps its data in its container. Nothing is migrated: nothing has been released, and a user who switches builds starts with an empty history; the README says so. NFR-09, the storage guide, Erase all data and release check R-7 name both locations.
6. **Auto-paste can be left out of the App Store build at compile time** (decision 2). A build switch removes auto-paste (F-22 to F-24 posting ⌘V) and "paste previous item" (F-10) from the App Store build, together with the paste permission's prompt and explainer; the popup then copies only. The switch is off until App Review refuses auto-paste and one appeal fails. Both settings of the switch are tested (T-107).
7. **Privacy policy and support pages are files in the repository** (decision 7), with a placeholder URL in a build setting and in the listing material. The maintainer publishes them and replaces the placeholder (T-110).
8. **Debug builds and tests stay unsandboxed.** App-hosted tests need `CLIPANY_DATA_DIR` folders in `/private/tmp`. A sandboxed Debug variant is used for a manual smoke test (release checklist).

## Consequences

- **A shared bundle id means one installed copy.** Both builds are `clipAny.app` with `com.clipany.app`, so installing one replaces the other. Each keeps its own data and preferences: the App Store build in its container, the Developer ID build in `~/Library/Application Support/clipAny` and `~/Library/Preferences`. A user who switches builds starts with an empty history; the README says so. How the Mac App Store treats an installed Developer ID copy with the same bundle id (for example, showing it as installed) is **[Unconfirmed]**; it is checked on the first TestFlight install (release checklist).

- **Requirements to change:**
  - §1 drops "App Store sandbox distribution" from out of scope.
  - NFR-08 becomes "no network in the App Store build; only Sparkle in the Developer ID build".
  - NFR-17 gains the App Store route.
  - F-55 applies to the Developer ID build only.
  - F-22 to F-24 get a note on review risk.
  - §5 gains the "Protect item" recorder (a separate decision of the same day, F-67).
- **ADRs:** ADR-0003, ADR-0004 and ADR-0014 get a note pointing here.
- **Release pipeline:** gains an App Store route (see the plan, §3).
- **Release checklist:** new rows: a sandboxed smoke test, the first upload, TestFlight, review notes. The Developer ID rows stay if the Developer ID build stays.

## Alternatives considered

- **App Store only.** Simpler pipeline, but a rejected auto-paste leaves no way to offer it.
- **Keep `AXIsProcessTrusted` in the Developer ID build.** Two permission paths to test for no user benefit.
- **Temporary exception entitlements for Accessibility.** Not acceptable for the App Store **[DTS: "without employing temporary exception entitlements"]**, and App Review questions them.
