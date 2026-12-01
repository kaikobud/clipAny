# Release checklist

What a person has to do or look at before a clipAny release, because no automated test can. The automated part is `make ci`, `make perf` and `.github/workflows/release.yml`.

**How to use it.** For each release, copy this file into the release notes draft or an issue. Give every row an owner. Do the checks on the files of the **draft** release (the signed, notarized DMG), not on a build from Xcode. Write "passed", your name and the date in *Result*, or what went wrong. The release is published only when no row is open.

S-2 to S-4 were signed off by the maintainer on 2026-11-30. The Sparkle key exists since 2026-11-30 (S-7). There is no Developer ID certificate or notarization key, and none is planned (ADR-0016): rows that need them are marked "not used".

## 1. Once, before the first release

| ID | Task | Check | Owner | Result |
|---|---|---|---|---|
| S-1 | T-007 | Create the GitHub remote (the maintainer's decision). **CI green on the first push to a GitHub remote:** the first push to `main` runs `ci.yml` green on `macos-15` with Xcode 16.3–16.4 / Swift 6.1.x, as the job log shows (`macos-14` was retired by GitHub on 2026-11-02, T-115; Swift 6.1 is the floor the pinned packages need, T-116). A throwaway pull request with a lint violation turns it red | not assigned | **Partly; open.** The first pushes to `main` did not go green: 45873870909 cancelled (`macos-14` retired), 45876498779 to 46158129812 red (Xcode 16 / Swift 6.1 build and macOS 15 test fixes, T-116). First fully green run: GitHub run 46172853846 on de4ff42, 2026-11-28: `lint`, `build-test` and `perf` green; the job logs show Xcode 16.4 (16F6), Apple Swift 6.1.2. Throwaway pull request #1 (a `print` call, 2026-11-30) turned CI red in `lint`: run 46456274353, SwiftLint `no_print`; `build-test` and `perf` skipped. Closed unmerged, branch deleted. Evidence recorded by Claude; not signed off |
| S-2 | T-002 | That run's log shows the package built with Xcode 16, and `check-resolved-pins` ok for the package and the app (the pinned versions, T-116) | not assigned | Evidence (GitHub run 46172853846 on de4ff42, 2026-11-28): `build-test` log shows `select-xcode: selected .../Xcode_16.4.0.app`, Xcode 16.4 (16F6), Swift 6.1.2; `check-resolved-pins: ok` for `Packages/ClipAnyKit/.build/workspace-state.json` and for the app's `SourcePackages/workspace-state.json` (3 packages each). Signed off: passed, kaikobud, 2026-11-30. |
| S-3 | T-004 | That run passes `LaunchUITests.testAppLaunchesWithoutDockIconAndOneStatusItem` and `testQuitMenuItemTerminatesTheApp`. They are skipped on macOS 26 and later | not assigned | Evidence (GitHub run 46172853846 on de4ff42, 2026-11-28, result bundle `TestResults.xcresult`, macOS 15.8.2): `testAppLaunchesWithoutDockIconAndOneStatusItem` passed (2.4 s), `testQuitMenuItemTerminatesTheApp` passed (4.9 s); Unit plan 163/163, 0 skipped. Signed off: passed, kaikobud, 2026-11-30. |
| S-4 | T-008 | That run uploaded `coverage.lcov` and `coverage-summary.txt` | not assigned | Evidence (GitHub run 46172853846 on de4ff42, 2026-11-28): artifact `test-results` uploaded (ID 15274534494, 380 files) with `coverage.lcov` (852,535 bytes) and `coverage-summary.txt`; `coverage-gate: ok`. Signed off: passed, kaikobud, 2026-11-30. |
| S-5 | T-089 | `release.yml` run by hand with `dry_run: true` succeeds and needs no secrets | not assigned | Evidence (2026-12-01): run 46587841585 on e3b4678 (`dry_run: true`, version 1.0.0) succeeded with no secrets; `dry-run` green, `build` and `publish` skipped. Xcode 16.4, Apple Swift 6.1.2. The self-test printed `note  without disable-library-validation the library loaded, but this machine doesn't enforce library validation (System Integrity Protection status: disabled.)`. GitHub's macOS runners have SIP off (T-120), so library validation is only proven by `make ci` on a Mac with SIP on. All self-tests passed. An earlier run, 46456166206, failed before T-120. Evidence recorded by Claude; not signed off |
| S-6 | T-089 | Environments: `release-signing` holds `SPARKLE_ED_PRIVATE_KEY` (the Developer ID and notarization secrets are not used: no Developer ID, ADR-0016), and `release` has required reviewers. Variables `CLIPANY_APPCAST_URL` and `CLIPANY_SPARKLE_PUBLIC_KEY` are set. The `gh-pages` branch exists and serves the appcast over HTTPS | not assigned | **Partly; open.** 2026-11-30, after the repository became public: environment `release-signing` (tags `v*` only) holds `SPARKLE_ED_PRIVATE_KEY` (set by the maintainer from the Keychain; no repository-level secret); environment `release` (tags `v*` only) has the required reviewer kaikobud (self-review allowed: one maintainer); variable `CLIPANY_SPARKLE_PUBLIC_KEY` set; Actions limited to GitHub-owned actions, default token read-only. Also on: ruleset on `main` (no force-push, no deletion, no bypass), private vulnerability reporting, secret scanning with push protection, Dependabot alerts. Still open: `CLIPANY_APPCAST_URL`, `gh-pages` and Pages (after S-9). Evidence recorded by Claude; not signed off |
| S-7 | T-088 | The Sparkle private key is backed up where losing this Mac or GitHub doesn't lose it. Without it, installed copies can never be updated | not assigned | Evidence (2026-11-30): the key pair was made with `generate_keys --account clipAny` (Sparkle 2.10.1); the private key is in this Mac's login Keychain under that account and, exported with `-x`, in a second place off this Mac that only the maintainer can reach, next to a note with the public key; the exported key was checked to derive the same public key; the plain export on the Mac was deleted. The key isn't in the repository. Evidence recorded by Claude; not signed off |
| S-9 | T-089 | Before the first public release: replace the placeholders with real HTTPS URLs: the website (`https://clipany.example.invalid/` in `README.md` and the docs) and the appcast (`https://updates.example.invalid/appcast.xml` in `project.yml` and the GitHub variable `CLIPANY_APPCAST_URL`). The appcast URL is final from then on (ADR-0016) | not assigned | open |

## 2. Before every tag

| ID | Task | Check | Owner | Result |
|---|---|---|---|---|
| B-1 | T-090 | `make ci` is green on the current macOS, and `ci.yml` is green on `macos-15` for the same commit | not assigned | **Open: not green.** e3b4678 (2026-12-01): `make ci` green locally on macOS 27 (T-121 gate attempt 3, 11/11). `ci.yml` run 46587820127 on `macos-15`: `lint` and `build-test` green (Xcode 16.4, Apple Swift 6.1.2, 667 package tests; the T-121 hang is gone), but `perf` red twice (attempts 1 and 2): startup over budget at ×1.5: `launchToFirstPopup` median 783 / 690 ms (budget 450), `launchToHistoryListed` cold median 2,063 / 2,041 ms (budget 1,500); search worst cases 90–135 ms (budget 75), medians 2–4 ms. Green CI perf on 11-28 (de4ff42) measured 286–306 and 876–915 ms. The same day, `make perf` on an Apple M5 passed 14/0/0 at ×1.0 (popup 261 ms, history 797 ms). Not yet known whether the runners or the changes since de4ff42 cause it. To be settled, and green, on the final commit before the tag |
| B-2 | T-074, T-075, T-076, T-077, T-078, T-079, T-080 | `make perf` at multiplier 1.0 is green on an M1 Mac, with `IDLE_CPU_SECONDS=600` for NFR-03 | not assigned | Known gap for 1.0.0, not a pass (the maintainer's decision, 2026-11-30): no M1 Mac available. Evidence instead: `make perf` at multiplier 1.0 green on an Apple M5 (macOS 27), 14/0/0 with every budget met, on e3b4678 (2026-12-01; before that, combined gate attempt 2, 2026-11-30). The `perf` job on `macos-15` is **red** for e3b4678 (see B-1). NFR-03's 10-minute idle test runs in the nightly job. Not signed off: the maintainer accepts the gap |
| B-3 | T-086 | The version is higher than every released one (parts 0 to 99) and the changes since the last release are written down | not assigned | Evidence for 1.0.0 (2026-11-30): no version has been released, and `build-release.sh` accepts 1.0.0 (build 10000); `CHANGELOG.md` has the 1.0.0 entry, dated "not released yet" until tag day, when the date goes in just before the tag. `project.yml` keeps 0.1.0 for local builds (the user's choice); the tag sets the release version. Evidence recorded by Claude; not signed off |
| B-4 | T-090, T-115 | The Unit test plan (`make test`) passes on a real Mac running macOS 14, for the same commit. GitHub no longer offers macOS 14 runners, so CI can't check the deployment floor (NFR-16) | not assigned | Known gap for 1.0.0, not a pass (the maintainer's decision, 2026-11-30): no Mac running macOS 14 available. The Unit plan passes on macOS 15 (CI, `macos-15`) and macOS 27 (local `make ci`); the deployment target stays macOS 14.0, so whether 1.0.0 runs on macOS 14 is unverified. Not signed off: the maintainer accepts the gap |

## 3. On the draft release

| ID | Task | Check | Owner | Result |
|---|---|---|---|---|
| R-1 | T-087 | `spctl -a -vv` on the app and `spctl -a -vv -t install` on the DMG say "Notarized Developer ID", and `xcrun stapler validate` passes for both (NFR-17). Open the downloaded DMG on a Mac that never had clipAny, without a network connection: macOS starts the app without a warning | — | not used: no Developer ID (ADR-0016) |
| R-2 | T-086 | `shasum -a 256 -c clipAny-X.Y.Z.sha256` passes on the downloaded files | not assigned | open |
| R-3 | T-037 | Turn on launch at login, log out and in: clipAny is running and listed in Login Items (F-54 AC1). Guided: `ManualUITests.testLaunchAtLoginRegistersOnSignedBuild` | not assigned | open |
| R-4 | T-038 | ⇧⌘C over a full-screen app opens the popup there (F-08 AC1). Guided: `testHotkeyOverFullScreenAppOpensPopup` | not assigned | open |
| R-5 | T-039 | Fresh install: launch, copy, ↩, ⌥↩ cause no Accessibility prompt. "Grant access…" does. Guided, Debug build: `testFreshInstallNoTCCPromptUntilGrantAccess` | not assigned | open |
| R-6 | T-042 | `nettop -p <pid>` over 24 hours with automatic update checks off shows 0 connections (NFR-08) | not assigned | open |
| R-7 | T-043 | `sudo fs_usage -w -f filesys clipAny` during 100 copies shows writes only below `~/Library/Application Support/clipAny` and to its preferences file (NFR-09) | not assigned | open |
| R-8 | T-047 | With Universal Clipboard ignored, a copy on an iPhone adds no item (F-61 AC1). Guided: `testUniversalClipboardCopyIgnoredWhenToggleOn` | not assigned | open |
| R-9 | T-053 | A Japanese conversion is committed into the search field and the popup stays open (F-17 AC4). Guided: `testJapaneseIMEConversionCommitsIntoQuery` | not assigned | open |
| R-10 | T-055 | Two displays, mouse on the second: the popup is centred there (F-12 AC1). Guided: `testScreenCentreOpensOnTheDisplayWithTheMouse` | not assigned | open |
| R-11 | T-071 | Every clipAny action appears in Shortcuts and runs (F-60) | not assigned | open |
| R-12 | T-072 | With a newer test appcast, "Check now" offers the update and installs it (F-55 AC1) | not assigned | open |
| R-13 | T-080 | With VoiceOver on and a large history, opening the popup right after launch speaks "Loading history…" | not assigned | open |
| R-14 | T-081 | Lock the Mac overnight: the number of items is unchanged (NFR-18) | not assigned | open |
| R-15 | T-082 | The VoiceOver script below (F-57 AC1, NFR-14), and Settings and the popup with the system's Increase Contrast on | not assigned | open |
| R-16 | T-099 | Put a colour from the system colour panel on the clipboard (an app whose Copy writes an `NSColor`; dragging a swatch uses the drag pasteboard and is no copy) and check clipAny records a colour item titled with its hex and showing a swatch, also with "Show HEX colour swatch" off; ↩ on it pastes a colour into a colour well (F-06 AC3). Not covered by the tests, which use a keyed `NSColor` archive on a fake pasteboard | not assigned | open |
| R-17 | T-100 | With TextEdit in front, open the popup, open the preview on an image item and press ⌘S: the popup closes, the save panel appears in front, Save writes a PNG of the same pixel size that Preview opens, and afterwards TextEdit has focus again; Cancel writes nothing and gives focus back too (F-68 AC1). The tests use a fake panel | not assigned | open |
| R-18 | T-111 | On a Mac where clipAny has never read the clipboard (macOS 15.4 or later): the clipboard explainer appears once at launch and nothing is recorded before "Continue"; after it, macOS's alert appears once at the next copy; in System Settings › Privacy & Security, with Ask or Always Deny the icon dims, the popup shows the notice and "Open System Settings" opens Privacy & Security; with Always Allow the next copy is recorded and the notice goes. Record whether macOS asks a new app by default. The tests fake the state | not assigned | open |
| R-19 | T-114 | On a Mac user account where clipAny was never installed, open the DMG downloaded from the draft release and start clipAny: macOS blocks it (not notarized); System Settings › Privacy & Security › Open Anyway, then confirming, starts it, exactly as the README's first step says. The tests and `verify-signature.sh --adhoc-release` check the signature, not Gatekeeper | not assigned | open |
| R-20 | T-114 | With the previous released version installed and auto-paste allowed, update to this version through Sparkle: ↩ with "Paste automatically" on shows the Accessibility sheet (the ad-hoc signature changed), and the README's second step (remove clipAny with −, add it again with +, or Grant access…) makes auto-paste work again | not assigned | open |

### VoiceOver script (R-15)

Turn on VoiceOver (⌘F5). Copy a text, an image and a file, and pin the text.

1. Press ⇧⌘C: VoiceOver announces the search field ("Search clipboard history").
2. Press ↓ three times: each row's title, its type (Text, Image, File) and "Pinned" or "Unpinned" are spoken.
3. Press ⌃Space: "Item preview" can be reached, and its metadata is read as pairs ("Source, Safari").
4. Tab to the footer: Clear, Settings, About and Quit are announced.
5. Press ⌘,: every control of every Settings tab has a spoken name.
6. ⌥-click the menu bar icon: "Recording paused" is the icon's value.

### Guided checks

The guided tests are in the Manual test plan and run only with `CLIPANY_MANUAL=1`. They say what to do and check the result where they can.

## 4. Publish

| ID | Task | Check | Owner | Result |
|---|---|---|---|---|
| P-1 | T-089 | Every row above is passed. A reviewer approves the `publish` job, which makes the release public and publishes the appcast | not assigned | open |
| P-2 | T-072 | An installed copy of the previous version is offered the update | not assigned | open |

Doing it wrong: a published version can't be taken back from Macs that installed it. If something is wrong, put the previous `appcast.xml` back on `gh-pages` and release a higher version.
