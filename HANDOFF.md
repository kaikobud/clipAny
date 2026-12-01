# HANDOFF: clipAny

Written 2026-11-24, about 01:50; brought up to date 2026-11-26, about 16:50, at the end of the fifth session, and again in the sixth session (2026-11-26, documents only) and the seventh session (2026-11-26); for a fresh Claude Code session that knows nothing about this project. "The user" is the human; "Coordinator" is the main Claude session; "executor" is the `task-executor` sub-agent.

**Read in this order:** this file → [docs/STATUS.md](docs/STATUS.md) (gate log) → [docs/03-tasks.md](docs/03-tasks.md) (backlog) → [docs/02-architecture.md](docs/02-architecture.md) when you need it.

**Terms:** F-xx = feature, NFR-xx = non-functional requirement, EC-xx = edge case (all in `docs/01-requirements.md`); T-xxx = task; DoD = Definition of Done; "AC" = acceptance criterion. Test counts such as 118/0/2 are passed/failed/skipped.

## 1. Goal

Build **clipAny**: a production-grade, keyboard-first clipboard history manager for macOS 14+ on Apple Silicon (arm64 only). It matches the features of Maccy (a public open-source app) as an original **clean-room** implementation: no Maccy code, icons, strings, name or branding.

The work runs as a pipeline with quality gates, with the main session as Coordinator:

| Stage | What | State |
|---|---|---|
| 1 | Requirements (`docs/01-requirements.md`) | PASS (attempt 2) |
| 2 | Architecture, 16 ADRs (ADR-0015 withdrawn), backlog, traceability | PASS (attempt 2) |
| 3 | Implementation, milestones M0–M5 | M0, M1, M2 PASS; every M3 task verified except T-112 (added); every M4 task (T-085 to T-090) verified, T-105 and T-114 verified; M5: T-091 to T-100 and T-111 verified; added 2026-11-26: T-103 and T-104 verified. The Mac App Store milestone M6 was removed on 2026-11-26 (T-106 to T-110) |
| 4 | Final verification by the Coordinator, `docs/04-final-report.md` | Not started |

**The original prompt is in [Appendix A](#appendix-a-the-original-prompt-word-for-word), word for word.** It was recovered from the session transcript and nothing is missing. It contains no numbered task list: the 112 numbered tasks (T-001…T-112) come from the architect's backlog plus twelve the user added (T-101, T-102 on 2026-11-24; T-103 to T-112 on 2026-11-26). T-106 to T-110 were removed on 2026-11-26 (no App Store); their IDs are never reused. T-113 (public-readiness audit) and T-114 (ADR-0016) were added on 2026-11-26. Full task texts, with Definitions of Done, are in `docs/03-tasks.md`.

## 2. Where things stand, and the exact next step

Counts (121 IDs, 116 tasks; T-106 to T-110 removed): **116 Done and verified · 0 Done but not verified · 0 In progress · 0 Not started · 0 Blocked.** Open manual checks (†) remain in `docs/release-checklist.md`.

**Fourteenth session (2026-12-01/02): clipAny 1.0.0 released.** The maintainer signed off S-1, S-5, S-6, S-7, S-9 and B-3 and accepted B-1, B-2 and B-4 as known gaps for 1.0.0. CHANGELOG dated 2026-12-01 (7e21f9c); `lint` and `build-test` green on it (run 46651069643; `perf` red, the B-1 gap). Tag `v1.0.0` on 7e21f9c; release run 46658685205 built the draft; the maintainer approved `publish` (2026-12-01 19:12 UTC) before the R-checks. R-2 and R-19 passed afterwards (R-19 on a second Mac, macOS 27, DMG from the website); the other R-rows are recorded as not checked for 1.0.0, R-12, R-20 and P-2 as not applicable (no previous release). The website (separate private repository) now links its three Download buttons straight to the DMG, upgraded by its script when the GitHub API answers; updating those links is the new checklist row P-3 for every release. Gatekeeper's "Open Anyway" in Privacy & Security stays necessary without a Developer ID and notarization (ADR-0016).

**Exact next step (fourteenth session):** for 1.0.1, the R-rows recorded as not checked, R-12/R-20/P-2, and P-3. Optional decision for the maintainer: an Apple Developer ID with notarization (removes the trip to Privacy & Security; would change ADR-0016). B-4: a manual check on macOS 14 is still open.

**Thirteenth session (2026-12-01):** T-120 and T-121 were pushed at the end of the twelfth session. S-5: release dry run 46587841585 on e3b4678 passed (Xcode 16.4, Swift 6.1.2; the self-test gave the SIP `note`). B-1: CI run 46587820127 on e3b4678: `lint` and `build-test` green (the T-121 hang is gone, 667 package tests), but `perf` red twice (re-run of the job with the user's OK): startup about 2.3× slower than the green CI perf of 11-28 (`launchToFirstPopup` median 783/690 ms against 450; `launchToHistoryListed` cold 2,063/2,041 ms against 1,500) and search worst cases over 75 ms. With the user's OK, `make perf` locally on e3b4678 passed 14/0/0 at ×1.0 (261 ms, 797 ms). A CI comparison on de4ff42 (throwaway PR #4 into a throwaway base branch, with a temporary `perf` label) ran `build-test` only: first without the label in the event, then a flaky app test (`ClearHistoryTests.testClearAllRemovesPins` on the old code); the user stopped it there; PR #4 closed, branches and label deleted. Whether the runners or the code since de4ff42 cause the CI slowdown is unknown; **B-1 stays open** and must be green on the final commit before the tag. Checklist written with the user's "go": S-1 evidence, S-2/S-3/S-4 signed off by the user, S-5 evidence, B-1 open, B-2 and B-4 known gaps. Then the user pushed 31f1a40 (README: the website `https://clipany.binarycodelab.com/`) from another session and changed `SECURITY.md`'s contact; with the user's "go", **S-9 done** (T-089, gate attempt 1 PASS): the appcast URL is `https://kaikobud.github.io/clipAny/appcast.xml` (final) in `project.yml` and `CLIPANY_APPCAST_URL`; `gh-pages` created with an empty appcast, Pages serves it over HTTPS (S-6's remainder). Only one session may work in this repository at a time. **B-1 is a known gap for 1.0.0** (the user's decision): CI `perf` red on `macos-15` in three readings (455–783 ms startup), local `make perf` 14/0/0; `lint` and `build-test` must still be green on the final commit. **Exact next step:** the user's website download link is `https://github.com/kaikobud/clipAny/releases/download/v1.0.0/clipAny-1.0.0.dmg` (404 until publish); then the user's sign-offs (S-1, S-5, S-6, S-7, S-9, B-1, B-3, the B-2/B-4 gaps), the CHANGELOG date and the tag.

**Twelfth session (2026-11-30/12-01):** S-1 done: throwaway PR #1 with a `print` call turned CI red in `lint` (run 46456274353, SwiftLint `no_print`); closed, branch deleted. S-5's release dry run 46456166206 FAILED on `verify-signature.sh`'s self-test: GitHub's macOS runners have SIP disabled (diagnostic PR #2), so library validation isn't enforced there; with the user's choice, **T-120** (verified, gate attempt 2): the check still always runs, a load without the entitlement fails with SIP on and on developer Macs, and gives a `note` only with SIP off and `CI=true`. B-1 run 46453540113 (9c8799d) FAILED: the package tests hung on `macos-15` and the job was killed at 60 min; diagnostic PR #3 (runs 46512290776, 46520856530) sampled the idle process and pointed to `ManualClock.waitForSleepers` giving up silently after 100,000 yields during a 6–12 s main-thread stall (from the T-118/T-119 off-screen render tests on the runner): **T-121** with the user's "go" (verified, gate attempt 3: a real-time limit instead of the yield cap). On the way the Stage 4 watch item was **explained**: the transient 84 × 77 "dialog" is macOS's Caps Lock indicator (a temporary UI test recorded its `Capslock` button); Caps Lock off is now a pre-run check (§8); audits unchanged. Not pushed yet: T-120 and T-121 wait for the user's OK; then B-1 again on the new commit, S-5 again, and close PR #3. The user chose to record B-2 and B-4 as known gaps for 1.0.0 (wording shown, not yet written) and signed off S-2, S-3, S-4 (not yet written). S-9 on hold at the user's request (placeholders kept).

**Eleventh session (2026-11-30): Stage 4 attempt 1, FAIL (one P1 gap).** With the user's "go" and choices (D1 live Debug smoke test, D2 reuse combined gate 2's `make perf`, D3 clone from the local repository, D4 commit without a T-ID), Stage 4 ran on `51130b7`; report in [docs/04-final-report.md](docs/04-final-report.md), gate row in `docs/STATUS.md`. Clean clone `make ci` 11/11 (with the user's OK); the archive is thin arm64, ad hoc with only `disable-library-validation`; traceability 584/584 named tests accounted for (560 passed in the clone, 20 from `make perf`, 3 guided manual, 1 skipped on macOS 26+ and passed on CI), and the Status column now records this audit. The live smoke test passed steps 1–18 and found **D-1 (P1): the popup footer's "Quit clipAny" deadlocks the app** (`NSApp.terminate` from inside the footer's main-actor `Task`; `.terminateLater` waits for a main-actor task that can't run; afterwards ⇧⌘C and every footer button are dead). Erase all data's and the failed-open quit use the same pattern (not run). The menu bar menu's Quit works. Also **D-2 (P2)**: the Ignore tab's text fields have no visible box. With the user's "go": T-117 (D-1) and T-118 (D-2) added (§Stage 4 fixes in `docs/03-tasks.md`). Debug preferences `com.clipany.app.debug` restored from `~/ClipAny-debug-prefs-backup-20261130/` with the user's OK; the smoke data folder removed with the user's OK. **T-117 done and verified** (gate attempt 1 PASS): tests first (two UI tests, the hook test and the close-reason test failed as they must; Erase all data's hang confirmed), then `AppTermination` (quit started from `RunLoop.main.perform`) as the production `terminate` hook and a `.statusItem` close reason; live check in a Debug build passed. **T-118 done and verified** (gate attempt 1 PASS): the Ignore tab's two entry fields have a rounded box with the hint inside (renders approved); side finding **D-3 (P2)**: the numeric fields in Storage and Advanced are borderless too; the user chose a new task after T-118. **T-119 done and verified** (D-3, added with the user's "go"; gate attempt 1 PASS): the number fields in Storage and Advanced have a rounded box (renders approved). **Stage 4 attempt 2 PASS** on `22c3a5d` (no P0/P1 gap): the clean-clone `make ci` passed on its second run (the first failed 4 accessibility audits on a transient unlabelled 84×77 "dialog" near the search field's caret, the T-112 element; it passed again with no change, see `docs/STATUS.md`), traceability 595/595 accounted for, smoke re-run of the fixed steps passed; report updated. Not pushed (`51130b7` and this commit wait for the Actions minutes and the user's OK).

**Tenth session (2026-11-30):** fb80675 had been pushed with the user's OK at the end of the ninth session (the "not pushed" below was out of date; `origin/main` was at fb80675). Its CI run 46302273332 failed on one flaky package test, `ReliabilityTests.testKill9DuringRapidCopiesLeavesIntactDatabase` (T-081): the kill came from the test's stdout handler, which the loaded CI machine ran more than 23 copies late, so the helper finished all its copies. The app's Unit plan passed on CI (176/0), so T-099, T-100, T-111 and T-114 build and pass on Xcode 16 / Swift 6.1. With the user's choices: `StoreStressHelper` now `SIGKILL`s itself (`--kill-after-commit N --kill-delay-us D`, from a second thread) and the test runs 400 copies; reproduced first with a temporary handler delay; gate (make ci + one UI run, no perf) PASS, see `docs/STATUS.md`. f37740d was pushed with the user's OK, but its CI run 46307372816 started no job: GitHub Free's included Actions minutes for private repositories (about 200 macOS minutes a month) were used up (197 in November, about $12, covered by the allowance). With the user's "go", the nightly schedule is suspended while the repository is private (T-076; committed, not pushed). The user asked about building an own CI; options given (local `make ci` plus a macOS 15 VM with Xcode 16.4 for the Swift 6.1 floor, recommended; a self-hosted runner, advised against for a public repository; free hosted runners once public); no decision yet. Then release preparation in the user's order: Stage 4 (item 1), B-3 (version and CHANGELOG), S-9 (real URLs, when given), the user's own GitHub and Sparkle steps (guided), S-5 and S-1's PR (with the user's OK), then tag, R-checks, public, publish.

**Ninth session (2026-11-29):** 59f9bae (T-098) had been pushed at the end of the eighth session (the "not pushed" below was out of date); its CI run 46190836307 is green, including the first Swift 6.1 build of T-098. T-099 amended with the user's "go" (colour outranks rich text and text; a colour item always shows its swatch; plain paste writes the hex; the preview shows the hex; the decoder in ClipShared), tests first (5 of 7 failed; 2 guards passed), code, package tests 656, lint clean. **The user deferred the gate: T-099, T-100, T-111 and T-114 are each finished with package tests, lint, targeted tests and `check-dod`, committed as "Done but not verified", and one combined gate (`make ci`, UI suite twice, `make perf` if performance could change) runs after T-114. Every push is held until that gate passes.** T-100 amended with the user's "go" (⌘S saves only while the preview shows an image, a pin on S keeps ⌘S elsewhere; the popup closes and focus returns afterwards; the file name is the item's title, else "Image") and, with the user's OK, extended by the plumbing files the first list missed (`PopupActions.saveImage(_:suggestedName:)`, the preview's `onSaveImage` hook, `PopupCommand.saveImage` and ⌘S in the matcher after the pins); tests first, code, package tests 659, app unit tests 147, lint clean. New open manual checks R-16 (T-099) and R-17 (T-100). T-111 amended with the user's "go" (in Ask, recording pauses with a notice; a one-time explainer window before the first read in macOS's Default state; the Mac check reads only the state) and, with the user's OK, the pasteboard adapter reports the access state; tests first, code, package tests 664, app unit tests 149, lint clean; open manual check R-18; the user's own look at System Settings › Privacy & Security is still to be recorded in T-111's notes. A race in T-100's app test was fixed in its own commit (a5a8366). T-114 amended with the user's "go" (plus, with the user's OK, one test-resource entry in `project.yml`): `--adhoc-release` in `build-release.sh` and `verify-signature.sh` (including a helper that loads the app's Sparkle under the release signature), `make ci`'s `release-dry-run` uses it, `release.yml` builds the ad-hoc release with only `SPARKLE_ED_PRIVATE_KEY`; self-tests, app unit tests 150, a full local dry run; open manual checks R-19, R-20.

**Eighth session (2026-11-29):** T-098 amended with the user's "go" (two product decisions: a pin is never the previous item, so with fewer than two unpinned items the hotkey does nothing; the hotkey always pastes, plain when "Always paste without formatting" is on, whatever "Paste automatically" says), tests first (4 of 6 failed as they must; the two "does nothing" guards passed before the code, as expected), then `PopupCoordinator+PastePrevious.swift`, the "Paste previous item" recorder in Settings › General › Popup with the hint "Suggested: ⌥⇧⌘V", two catalog strings. Gate attempt 1 PASS (see `docs/STATUS.md`). Not pushed.

**Seventh session (2026-11-26):** the user's new decisions: no Mac App Store for now; clipAny ships only as the Developer ID download (notarized, Sparkle updates), offered on a website called clipAny (a separate project, made later; placeholder URLs here); licence MIT; the GitHub project will be public. Eight tasks in order (section 5). **Task 1 done** (documents only, no gate): ADR-0015 withdrawn (research and decisions kept as history; ADR-0003, 0004 and 0014 stand unchanged), `docs/app-store-plan.md` shelved, T-106 to T-110 removed (IDs kept, never reused), T-111 kept and moved to M5, requirements §1, F-22 to F-24, F-55, NFR-08, NFR-17 and §5 restored to before ab7a103 (the Protect row and F-67's ⌥L kept), traceability updated. **Task 2 done** (documents only, no gate): ADR-0016 accepted: the DMG and ZIP on the clipAny website and as GitHub Release assets; appcast on GitHub Pages (`gh-pages`); placeholders `https://clipany.example.invalid/` and `https://updates.example.invalid/appcast.xml` until the site exists (release checklist S-9); **no Apple Developer ID** (the user declined the membership and asked to remove every task related to it: plans only, the finished Developer ID code stays unused): releases are ad-hoc signed, not notarized, Hardened Runtime plus only `disable-library-validation` (new T-114, M4). NFR-17 rewritten; ADR-0003 note; checklist rows that need a Developer ID (R-1, the Developer ID secrets in S-6) marked "not used". **Task 3 (T-112):** amended (also `cycling-<UUID>`; the guard scans the test sources), test first twice (the guard failed as it must; run 1 exposed a guard bug, fixed), fix committed, gate 3 attempt 1 PASS (see `docs/STATUS.md`). Both test-first runs also failed three popup accessibility audits on an unlabelled 84×77 dialog-type element; the user had changed something on the Mac after 17:00 and set it back, and the gate's UI suites passed. The leftover list is `<scratchpad>/t112-leftovers.txt` (18,323: 17,280 empty and 13 with clipAny keys only `test-`, 1,030 empty `cycling-`). **All 18,323 removed with the user's OK** (each path re-checked; 0 kept); T-112 done and verified. **Task 4 (T-105):** amended for MIT ("Copyright (c) 2026 Binary Code Lab", the name as the user gave it), done: LICENSE, README, CONTRIBUTING, SECURITY, CHANGELOG, an original icon drawn by `scripts/make-app-icon.swift`, the resolved packages' licence files as notices in About (`scripts/check-notices.py` in `make ci`); About is given the icon image explicitly because Dark Mode showed a placeholder; gate attempt 1 FAIL (icon tests looked in `AppIcon.icns`), attempt 2 PASS; screenshots approved. **Task 5 (T-113):** scanned, decided by the user, history rewritten with the user's OK (commit identity; paths and city in every `HANDOFF.md` version); every commit hash changed, see [docs/commit-hash-map.md](docs/commit-hash-map.md); backup bundle `~/ClipAny-git-backup-20261126.bundle`; this repository's git identity is set to the user's chosen name and email (repository only). **Task 6:** with the user's OK, `main` fast-forwarded to `wip/handoff` (72 commits, no merge or rewrite); from now on commits go to `main`.

**Sixth session (2026-11-26), documents only, no gate:** the user's answers of the fifth session written into the documents: ADR-0015 accepted with the seven App Store decisions (notes in ADR-0003, 0004, 0014); requirements §1, F-22 to F-24 (review-risk note), F-55, F-67, NFR-08, NFR-17 and §5 (the "Protect item" recorder; only the default ⌥L gives way to typing, a recorded shortcut always acts); T-105 amended for "all rights reserved"; new T-112 (M3, test suites' preferences files) and M6 T-106 to T-111 in `docs/03-tasks.md` and `docs/traceability.md`; `docs/app-store-plan.md` §4 answered and §5 adjusted. Then the account steps of `docs/app-store-plan.md` §5 with the user, one at a time.

**Fifth session (2026-11-26), stopped as agreed after five tasks:** T-103 (English only, gate attempt 2), T-104 (`make perf` leaves no preferences files, attempt 2; the 135 leftovers removed with the user's OK), T-096 (snippets, attempt 1), T-097 (JSON export and import, attempt 1) and T-093 (maximum item size, attempt 3) are verified; see `docs/STATUS.md` for every attempt. Also written, as documents only: proposed ADR-0015 and `docs/app-store-plan.md` (Mac App Store), not accepted.

**Exact next step (eleventh session):** Stage 4 passed (attempt 2, 4911e5b). B-3 prepared with the user's "go" (T-086): version 1.0.0, the CHANGELOG entry (dated "not released yet"; the date goes in, in one small commit, just before the tag), checklist evidence recorded, not signed off; `project.yml` keeps 0.1.0 (the user's choice). Item 4, step 1 done: the Sparkle key pair exists (`generate_keys --account clipAny`, login Keychain); at the user's request, Claude stored the exported private key and a note with the public key in a second place off this Mac that only the user can reach (the user knows where; the key never entered the chat; checked to derive the same public key) and deleted the plain export; S-7 evidence recorded, not signed off. The public key is not committed (placeholders only): it goes into the GitHub variable `CLIPANY_SPARKLE_PUBLIC_KEY`. Item 4, GitHub settings (user's choices "A and B", then, after the user made the repository public on 2026-11-30, "Settings first", "Block force-push + delete", "Alerts on"): variable `CLIPANY_SPARKLE_PUBLIC_KEY`; Actions limited to GitHub-owned actions; environments `release-signing` (tags `v*`; secret `SPARKLE_ED_PRIVATE_KEY`, set by the user from the Keychain with `generate_keys -x` into a temporary folder and `gh secret set` from it) and `release` (tags `v*`; required reviewer kaikobud, self-review allowed); ruleset "main: no force-push or deletion" (direct pushes still work; required checks would need a pull-request workflow); private vulnerability reporting; secret scanning with push protection; Dependabot alerts (no update PRs). Before the first push after going public, two unpushed commits were rebuilt (user's OK) so the repository doesn't say where the key backup is. Still open: `CLIPANY_APPCAST_URL`, `gh-pages` and Pages (after S-9). Nightly schedule resumed with the user's "go" (T-076; committed, pushed only after CI run 46451779946 on 88e7b9d, the B-1 run, finishes, since `cancel-in-progress` would cancel it). Next: **S-9** when the user gives the real URLs (keep the `example.invalid` placeholders until then). Then S-9 (when the user gives the real URLs), the user's GitHub and Sparkle steps (guided), S-5 and S-1's PR, the tag. B-1 (CI on Xcode 16 / Swift 6.1 for the final commit) is still owed before any tag. Watch item: the transient 84×77 audit element (report §8) (re-run the smoke steps the fixes touch, update the report). Release preparation items 2–6 (B-3 version and CHANGELOG, S-9, the user's GitHub and Sparkle steps, S-5 and S-1's PR, tag) follow after Stage 4 passes. Pushing `51130b7` and the later commits, and re-running CI for f37740d, wait for the Actions minutes (probably 2026-12-01) and the user's OK. The own-CI question is still the user's to raise.

**Previous next step (tenth session):** `origin/main` is at f37740d (the T-081 fix, verified locally; its CI run 46307372816 started no job because the free Actions minutes were used up). The nightly-suspension commit (T-076) is on top, **not pushed**; every push starts a CI run that uses macOS minutes. **Next:** after the monthly minutes reset, and with the user's OK, push and re-run CI for the Xcode 16 / Swift 6.1 check (or follow the user's decision on an own CI). The user's rule is CI green before Stage 4; ask whether to start Stage 4 locally meanwhile. Then: Stage 4 (release preparation item 1: clean clone, full audit, smoke test, `docs/04-final-report.md`), with the plan shown to the user first and its three decisions (smoke-test approach, reuse of the gate's perf numbers, clone source) asked. (History: the combined gate for T-099, T-100, T-111 and T-114 passed on attempt 2 on 2026-11-30, after the user restarted the Mac; fb80675 was pushed with the user's OK.) The backlog is empty; what remains is the user's: the deferred repository settings, the release checklist's manual checks and sign-offs, S-9 (real URLs) and the first release. Local timing runs need the Mac awake and on power (a closed lid put it to sleep during one on 2026-11-28). Deferred, the user's to set when asked: the repository settings (branch protection on `main`, private vulnerability reporting, Actions permissions); signing off release-checklist S-1 to S-4; S-1's throwaway lint-violation PR. The user's GitHub CLI token was printed into the session output on 2026-11-29 (a curl argument seen in a process listing); the user revoked it and logged in again the same day. Pass a token to curl on stdin only (`gh auth token | sed 's/^/Authorization: Bearer /' | curl -H @- …`), never as an argument. Notes:
- **T-100 (done, not verified):** ⌘S reaches the popup as `.saveImage`, or as `.pin(S)` when a pin uses S; `PopupViewModel+SaveImage` decides. The app side is `PopupCoordinator+SaveImage.swift` with the injectable `imageSaveUI` (a stored property in `PopupCoordinator`, so `AppEnvironment` stays at 400 lines).
- SwiftLint's 400-line limit: `AppEnvironment.swift` and `EnvironmentHarness.swift` have exactly 400 lines, `PopupViewModel.swift` 399 (its class body is at the 250-line limit), `PreviewModel.swift` 386. New code goes into extensions in their own files; wiring in `AppEnvironment` has to reuse existing lines (as T-093 did with one `copyNotice` hook).
- A new menu in the popup, preview or Settings: an AppKit pull-down (`ExpiryMenu`), or a toggle, so the audit needs no new filter entry. Don't hide a unit label from VoiceOver inside a `LabeledContent` row (T-093: parent/child mismatch); and avoid ", " in a Settings label (the pseudo-localization test splits on it).
- Screenshots: popup, preview and Settings tabs are rendered offscreen by a temporary package test (`Tests/ClipPopupUITests/ZZTmpRenderTests.swift` or `Tests/ClipSettingsUITests/…`), removed afterwards, using `UserDefaults(suiteName: "zztmp-…")` that is never written or removed, so no preferences file appears. Never render the whole General tab (its recorders would register ⇧⌘C).
- New strings go into `App/Resources/Localizable.xcstrings` (English only, `extractionState: manual`); `LocalizationCatalogTests` compares catalog and sources both ways.

Rules from the user: **commit to `main`** (since 2026-11-26, task 6: `main` was fast-forwarded to `wip/handoff`, which stays as a pointer to that state); never push without the user's explicit OK at that moment (task 7). Ask for the OK before **every** `make ci`, `make perf` or UI run (one OK may cover a listed set). After each run compare the real preferences with the backup: `cmp ~/Library/Preferences/com.clipany.app.plist ~/ClipAny-prefs-backup-20261124/com.clipany.app.file-copy.plist` (never change or restore them without asking). Log the HID idle time in every UI run. Don't weaken or skip tests; don't assume a failure was the desktop in use. Never mark a manual check as passed; **23** tasks have open ones (†; T-099, T-100, T-111 and T-114 were added in the ninth session (R-16 to R-20); T-087 and T-089 were added in the third session; T-083's German review went with German, T-103); all are in `docs/release-checklist.md`, and all stay listed. A task is done only after its gate; otherwise "Done but not verified". Update this file and commit after each task. If blocked, record why and go on. Work without sub-agents unless the user asks.

## 3. Task table

"Done and verified" means the Coordinator re-ran the gates at the time and logged PASS in `docs/STATUS.md`. The whole suite was **not** re-run for this handoff; see section 7 for what was. **†** marks tasks that also have manual checks still open (listed in section 5). `Kit/` = `Packages/ClipAnyKit/`, `Kit/S/` = its `Sources/`, `Kit/T/` = its `Tests/`. The files column shows the first one or two from the backlog; "—" under commit means none yet.

### M0: Scaffold and CI (no prerequisites outside M0)

| Task | Name | Status | Commit | Main files | Depends on |
|---|---|---|---|---|---|
| T-001 | Repository skeleton and ignore rules | Done and verified | 7d83c25 | `.gitignore`, `.editorconfig` | none |
| T-002 † | Local SwiftPM package `ClipAnyKit` with all module targets | Done and verified | 6ca06d3 | `Kit/Package.swift`, `Kit/Package.resolved` | T-001 |
| T-003 | XcodeGen `project.yml` (app, test targets, schemes, test plans) | Done and verified | 8b0f02b | `project.yml`, `App/Info.plist` | T-002 |
| T-004 † | An app that launches as a menu bar agent | Done and verified | cbfe918 | `App/Sources/main.swift`, `App/Sources/AppDelegate.swift` | T-003 |
| T-005 | SwiftLint and SwiftFormat configs with project custom rules | Done and verified | 76abb2b | `.swiftlint.yml`, `.swiftformat` | T-001 |
| T-006 | Pinned tool bootstrap (including actionlint), Xcode selection with a local override, Makefile | Done and verified | 76bac44 | `scripts/bootstrap.sh`, `scripts/tool-versions.env` | T-003, T-005 |
| T-007 † | CI workflow on `macos-14` with one shared step script, local `make ci`, and the module-dependency check | Done and verified | 2f6ca92 | `.github/workflows/ci.yml`, `scripts/ci-local.sh` | T-004, T-006 |
| T-008 † | Coverage report and gate script (report-only in M0) | Done and verified | 4a0e6ea | `scripts/coverage-gate.sh`, `.github/workflows/ci.yml` | T-007 |

### M1: P0 core

| Task | Name | Status | Commit | Main files | Depends on |
|---|---|---|---|---|---|
| T-009 | Shared foundations: AppConfig, AppPaths, Log, test clock and temp directory | Done and verified | da88e8a | `Kit/S/ClipShared/{AppConfig,AppPaths,Log}.swift`, `Kit/S/ClipTestSupport/{ManualClock,TempDataDirectory}.swift` | T-002 |
| T-010 | Shared domain model and boundary protocols | Done and verified | 3377e55 | `Kit/S/ClipShared/{Models,Protocols,PinKey,TitleSanitizer,HexColor,ClipContent+Derived}.swift`, `Kit/T/ClipSharedTests/{PinKeyTests,ClipContentTests,TitleSanitizerTests,HexColorTests}.swift` | T-009 |
| T-011 | `SettingsStore` with every §5 key, defaults, clamping and a `CaptureRules` stream | Done and verified | da1e308 | `Kit/S/ClipSettings/{SettingsStore,SettingsKey,SettingsDefaults,CaptureRules,SettingEnums}.swift`, `Kit/T/ClipSettingsTests/{SettingsDefaultsTests,SettingsClampingTests,SettingsStoreTests}.swift` | T-010 |
| T-012 | HistoryStore database setup: GRDB pool, WAL, `secure_delete`, file modes, migrator v1 | Done and verified | c399d85 | `Kit/S/ClipHistory/{DatabaseFactory,Migrations,ItemRecord,RepresentationRecord,HistoryStore}.swift`, `Kit/T/ClipHistoryTests/{DatabaseSetupTests,FilePermissionTests}.swift` | T-010 |
| T-013 | Record, de-duplicate and evict, in one transaction | Done and verified | 48375b9 | `Kit/S/ClipHistory/{HistoryStore+Record,Eviction}.swift`, `Kit/T/ClipHistoryTests/HistoryStoreRecordTests.swift` | T-012 |
| T-014 | BlobStore, lazy content loading and thumbnail storage | Done and verified | ab06cc5 | `Kit/S/ClipHistory/{BlobStore,HistoryStore+Content}.swift`, `Kit/T/ClipHistoryTests/{BlobStoreTests,HistoryStoreContentTests}.swift` | T-013 |
| T-015 | Delete, clear and scrub (secure deletion core) | Done and verified | 7300ee7 | `Kit/S/ClipHistory/{HistoryStore+Delete,CheckpointScheduler}.swift`, `Kit/T/ClipHistoryTests/{HistoryStoreDeleteTests,SecureDeletionTests}.swift` | T-014 |
| T-016 | Summary observation stream, search documents, and pin/unpin | Done and verified | fc01ea3 | `Kit/S/ClipHistory/{HistoryStore+Observation,HistoryStore+Pins,HistoryStore+Search}.swift`, `Kit/T/ClipHistoryTests/{HistoryStoreObservationTests,HistoryStorePinTests}.swift` | T-013 |
| T-017 | `PasteboardService` actor, `SystemPasteboard` adapter and `FakePasteboard` | Done and verified | beac2d5 | `Kit/S/ClipMonitor/{RawPasteboard,SystemPasteboard,PasteboardService,SnapshotResult}.swift`, `Kit/S/ClipTestSupport/FakePasteboard.swift` | T-010 |
| T-018 | Privacy marker filter: concealed, transient and auto-generated, skipped before any data read | Done and verified | 1a69bfc | `Kit/S/ClipMonitor/PasteboardService+Privacy.swift`, `Kit/S/ClipMonitor/CaptureFilter.swift` | T-017 |
| T-019 | Capture rules P0: ignore by app, ignore by type, empty text, pause; source-app tracking | Done and verified | 0f08a0e | `Kit/S/ClipMonitor/{CaptureFilter,FrontmostAppTracker,RuntimeCaptureState}.swift`, `Kit/T/ClipMonitorTests/{CaptureFilterTests,SourceAppTests}.swift` | T-018, T-011 |
| T-020 | `ClipBuilder`: text, RTF, HTML, image, file and colour-hex → `NewClip` | Done and verified | 7714c91 | `Kit/S/ClipMonitor/{ClipBuilder,ContentHasher,Thumbnailer,KindClassifier}.swift`, `Kit/T/ClipMonitorTests/ClipBuilderTests.swift` | T-010 |
| T-021 | `ClipboardMonitor` polling loop and the capture pipeline into the store | Done and verified | 7c71b59 | `Kit/S/ClipMonitor/{ClipboardMonitor,MonitorEvent}.swift`, `Kit/T/ClipMonitorTests/{ClipboardMonitorTests,CaptureIntegrationTests}.swift` | T-017, T-019, T-020, T-013 |
| T-022 | Privacy end-to-end: marked copies never touch disk | Done and verified | 37f0af6 | `Kit/T/ClipMonitorTests/PrivacyOnDiskTests.swift` | T-021, T-015 |
| T-023 | Forget cleared secrets | Done and verified | f410402 | `Kit/S/ClipMonitor/ClipboardMonitor+Forget.swift`, `Kit/T/ClipMonitorTests/ForgetClearedSecretTests.swift` | T-021 |
| T-024 | Search core: `SearchEngine`, `SearchIndex` actor and the Exact engine with highlights | Done and verified | 085722e | `Kit/S/ClipSearch/{SearchEngine,SearchHit,SearchIndex,ExactSearchEngine,HighlightRanges}.swift`, `Kit/T/ClipSearchTests/{ExactSearchEngineTests,SearchIndexTests}.swift` | T-010 |
| T-025 | Permissions: a non-prompting trust check and the single prompt site | Done and verified | 28aa35d | `Kit/S/ClipPermissions/{AccessibilityPermission,AccessibilityPrompter,NotificationPermission}.swift`, `Kit/S/ClipTestSupport/SpyAccessibilityPermission.swift` | T-010 |
| T-026 | Paster: copy, paste and plain paste, with a layout-aware ⌘V | Done and verified | 727e49d | `Kit/S/ClipPaster/{Paster,KeyEventPoster,KeyCodeResolver,PasteOutcome}.swift`, `Kit/S/ClipTestSupport/{FakeKeyEventPoster,FakeKeyCodeResolver}.swift` | T-017, T-025 |
| T-027 | Hotkeys: global popup hotkey service | Done and verified | 9dfeae9 | `Kit/S/ClipHotkeys/{ShortcutNames,HotkeyService,HotkeyEvent}.swift`, `Kit/T/ClipHotkeysTests/HotkeyServiceTests.swift` | T-011 |
| T-028 | Shortcut conflict detection | Done and verified | edb6355, 93a2c39 | `Kit/S/ClipHotkeys/{ShortcutConflictDetector,SymbolicHotkeyNames}.swift`, `Kit/T/ClipHotkeysTests/ShortcutConflictDetectorTests.swift` | T-027 |
| T-029 | `LocalShortcutMatcher` (popup keys) and `ActionResolver` (role swap) | Done and verified | 2d6318d | `Kit/S/ClipHotkeys/{LocalShortcutMatcher,KeyPress,PopupCommand,LocalBindings}.swift`, `Kit/S/ClipShared/ActionResolver.swift` | T-027 |
| T-030 | `PopupPanel`: non-activating `NSPanel` | Done and verified | c68f964, 2099c6d, d38b06d | `Kit/S/ClipPopupUI/{PopupPanel,PreviousAppTracker}.swift`, `Tests/ClipAnyAppTests/PopupPanelTests.swift` | T-010 |
| T-031 | Popup placement calculator with clamping | Done and verified | a2354ad | `Kit/S/ClipPopupUI/{PopupPlacement,ScreenProvider,FrontWindowProvider}.swift`, `Kit/T/ClipPopupUITests/PopupPlacementTests.swift` | T-030 |
| T-032 | `PopupViewModel`: list, query, selection and commands | Done and verified | 11ad4f4 | `Kit/S/ClipPopupUI/{PopupViewModel,RowModel,PopupActions}.swift`, `Kit/S/ClipTestSupport/FakeHistory.swift` | T-024, T-029 |
| T-033 | Popup SwiftUI views: list, rows, search field, header and footer | Done and verified | 9345649 | `Kit/S/ClipPopupUI/Views/{PopupRootView,HistoryListView,HistoryRowView,SearchFieldView,HeaderView,FooterView}.swift`, `Kit/T/ClipPopupUITests/{RowModelTests,PopupLayoutTests}.swift` | T-032, T-030 |
| T-034 | MenuBar status item: click opens the popup, ⌥-click pauses | Done and verified | 44a8cf8 | `Kit/S/ClipMenuBar/{StatusItemController,MenuBarIconStyle,StatusItemActions}.swift`, `App/Resources/Assets.xcassets/MenuBar*` | T-011 |
| T-035 | Settings window shell and the General tab (P0 controls) | Done and verified | b3df441 | `Kit/S/ClipSettingsUI/{SettingsWindowController,SettingsRootView,GeneralTab,GeneralSettingsModel,ShortcutRecorderRow}.swift`, `Kit/T/ClipSettingsUITests/GeneralSettingsModelTests.swift` | T-011, T-027, T-028 |
| T-036 | Settings: Storage, Ignore and Advanced tabs (P0 controls) | Done and verified | 14de445 | `Kit/S/ClipSettingsUI/{StorageTab,IgnoreTab,AdvancedTab,StorageSettingsModel,IgnoreSettingsModel,AdvancedSettingsModel,AppBundleResolver}.swift`, `Kit/T/ClipSettingsUITests/{StorageSettingsModelTests,IgnoreSettingsModelTests,AdvancedSettingsModelTests,AppBundleResolverTests}.swift` | T-035 |
| T-037 † | Launch at login (`SMAppService`) | Done and verified | e7ba609 | `Kit/S/ClipSettings/{LoginItemController,LoginItemStatus}.swift`, `Kit/S/ClipTestSupport/FakeLoginItemController.swift` | T-035 |
| T-038 † | App composition: hotkey and status item → popup, actions → Paster and store, ⌘, → Settings | Done and verified | a35c169, 151d0f0, 94871b0 | `App/Sources/{AppEnvironment,AppDelegate,CaptureCoordinator,PopupCoordinator,LifecycleCoordinator}.swift`, `Kit/S/ClipPopupUI/PopupController.swift` | T-021, T-026, T-031, T-033, T-034, T-035, T-015, T-016 |
| T-039 † | Accessibility prompt rule: explainer sheet, "Grant access…", auto-paste enable flow, revocation | Done and verified | 7c61559 | `App/Sources/AccessibilityExplainerWindow.swift`, `Kit/S/ClipSettingsUI/GeneralSettingsModel.swift` | T-038 |
| T-040 | Clear history flows (unpinned and all; confirmation) | Done and verified | 6abe9d2 | `App/Sources/PopupCoordinator+Clear.swift`, `Kit/S/ClipPopupUI/Views/FooterView.swift` | T-038 |
| T-041 | Erase all data | Done and verified | 9a8573b | `App/Sources/EraseAllDataService.swift`, `Kit/S/ClipSettingsUI/AdvancedTab.swift` | T-036, T-038 |
| T-042 † | Network and dependency policy (no network except Sparkle) | Done and verified | 6607c12, 9c3cfe4 | `Kit/T/ClipSharedTests/{NetworkPolicyTests,DependencyAuditTests}.swift`, `App/Info.plist` | T-009 |
| T-043 † | Data location and file permissions | Done and verified | e48a36f | `Kit/T/ClipHistoryTests/{DataLocationTests,FilePermissionTests}.swift`, `Kit/S/ClipHistory/HistoryStore.swift` | T-021, T-014 |
| T-044 | M1 close: coverage gate on, v1 fixture database committed | Done and verified | 90f56ea | `.github/workflows/ci.yml` | T-008, T-015, T-016, T-022, T-023, T-024, T-026 |

### M2: P1 parity

| Task | Name | Status | Commit | Main files | Depends on |
|---|---|---|---|---|---|
| T-045 | Saved content-type filter (Text, Images, Files) | Done and verified | be2a048 | `Kit/S/ClipMonitor/CaptureFilter.swift`, `Kit/S/ClipSettingsUI/StorageTab.swift` | T-021, T-036 |
| T-046 | Ignore by regular expression | Done and verified | a93c6de | `Kit/S/ClipMonitor/RegexIgnoreStage.swift`, `Kit/S/ClipSettingsUI/IgnoreTab.swift` | T-021, T-036 |
| T-047 † | Ignore next copy (⌥⇧-click) and Universal Clipboard control | Done and verified | e550da6 | `Kit/S/ClipMonitor/{ClipboardMonitor,CaptureFilter}.swift`, `Kit/S/ClipMenuBar/StatusItemController.swift` | T-034, T-036, T-021 |
| T-048 | Fuzzy search engine (fzf v1 style) | Done and verified | 1104a1b, 83f9ab7 | `Kit/S/ClipSearch/FuzzySearchEngine.swift`, `Kit/T/ClipSearchTests/FuzzySearchEngineTests.swift` | T-024 |
| T-049 | Regex and Mixed search engines | Done and verified | 2b7cafd, 83f9ab7 | `Kit/S/ClipSearch/{RegexSearchEngine,MixedSearchEngine}.swift`, `Kit/T/ClipSearchTests/{RegexSearchEngineTests,MixedSearchEngineTests}.swift` | T-048 |
| T-050 | Search-mode setting and wiring into the view model | Done and verified | 4a9d1f6, 41ea308 | `Kit/S/ClipPopupUI/PopupViewModel+Search.swift`, `Kit/S/ClipSettingsUI/GeneralTab.swift` | T-049, T-038 |
| T-051 | Sort order (Last copied, First copied, Number of copies) | Done and verified | 52eece2 | `Kit/S/ClipHistory/HistoryStore+Observation.swift`, `Kit/S/ClipSettingsUI/StorageTab.swift` | T-038 |
| T-052 | Highlight styles | Done and verified | b3e00e9, 6449f4d, aa16f41 | `Kit/S/ClipPopupUI/HighlightRenderer.swift`, `Kit/S/ClipSettingsUI/AppearanceTab.swift` | T-050 |
| T-053 † | Search-field behaviour: visibility, Emacs keys, ⌘V, IME | Done and verified | 8a3a916 | `Kit/S/ClipPopupUI/Views/SearchFieldView.swift`, `Kit/S/ClipPopupUI/SearchFieldCoordinator.swift` | T-038 |
| T-054 | History cycling | Done and verified | 7ebedd7 | `Kit/S/ClipHotkeys/CyclingController.swift`, `App/Sources/PopupCoordinator+Cycling.swift` | T-038 |
| T-055 † | Display selection and last position | Done and verified | ee99cfd | `Kit/S/ClipPopupUI/{PopupPlacement,PopupController}.swift`, `Kit/S/ClipSettingsUI/AppearanceTab.swift` | T-038 |
| T-056 | Pin placement (Top or Bottom) | Done and verified | d7f0b42 | `Kit/S/ClipPopupUI/PopupViewModel.swift`, `Kit/S/ClipSettingsUI/AppearanceTab.swift` | T-038 |
| T-057 | Pin shortcut keys | Done and verified | ee40f0c | `Kit/S/ClipHistory/PinKeyAssigner.swift`, `Kit/S/ClipHotkeys/LocalShortcutMatcher.swift` | T-056 |
| T-058 | Pins tab: rename, key editing and drag-to-reorder | Done and verified | 9f6e1b1 | `Kit/S/ClipSettingsUI/{PinsTab,PinsSettingsModel}.swift`, `Kit/S/ClipHistory/HistoryStore+Pins.swift` | T-057 |
| T-059 | Preview panel | Done and verified | f932cd4 | `Kit/S/ClipPopupUI/{PreviewPanel,PreviewModel}.swift`, `Kit/S/ClipPopupUI/Views/PreviewView.swift` | T-038 |
| T-060 | Edit pin content in the preview | Done and verified | 0902b0a | `Kit/S/ClipPopupUI/Views/PreviewView.swift`, `Kit/S/ClipHistory/HistoryStore+Edit.swift` | T-059, T-058 |
| T-061 | OCR text search in images | Done and verified | bbacc21 | `Kit/S/ClipMonitor/OCRService.swift`, `App/Sources/CaptureCoordinator+OCR.swift` | T-059, T-021, T-024 |
| T-062 | Source-app icon in rows and in preview metadata | Done and verified | 8ecd472 | `Kit/S/ClipPopupUI/AppIconCache.swift`, `Kit/S/ClipPopupUI/Views/HistoryRowView.swift` | T-038 |
| T-063 | Clear on quit and clear the system clipboard on clear | Done and verified | bb0823d | `App/Sources/LifecycleCoordinator.swift` | T-040 |
| T-064 | Show or hide the menu bar icon, and icon styles | Done and verified | 0ea08e6 | `Kit/S/ClipMenuBar/{StatusItemController,MenuBarIconStyle}.swift`, `App/Sources/AppDelegate.swift` | T-038 |
| T-065 | Recent copy shown in the menu bar | Done and verified | fb0d114 | `Kit/S/ClipMenuBar/RecentCopyTitle.swift`, `App/Sources/CaptureCoordinator.swift` | T-064 |
| T-066 | Popup size, maximum visible rows and truncation | Done and verified | 3dc4991 | `Kit/S/ClipPopupUI/{PopupController,PopupSizing}.swift`, `Kit/S/ClipPopupUI/Views/HistoryRowView.swift` | T-038 |
| T-067 | Row rendering options: image height, special symbols, HEX swatch | Done and verified | 8336407 | `Kit/S/ClipPopupUI/{SpecialSymbols,RowModel}.swift`, `Kit/S/ClipPopupUI/Views/{HistoryRowView,ColorSwatchView}.swift` | T-038 |
| T-068 | Header and footer visibility | Done and verified | 3efe8b9 | `Kit/S/ClipPopupUI/Views/PopupRootView.swift`, `Kit/S/ClipSettingsUI/AppearanceTab.swift` | T-053 |
| T-069 | Create an item from search text | Done and verified | c4fe492 | `Kit/S/ClipPopupUI/PopupViewModel.swift`, `Kit/S/ClipHistory/HistoryStore+Edit.swift` | T-038 |
| T-070 | Notifications on copy and select | Done and verified | 14fc3a4 | `Kit/S/ClipPermissions/NotificationPermission.swift`, `App/Sources/NotificationService.swift` | T-038 |
| T-071 † | Shortcuts.app actions (App Intents) | Done and verified | 8c50e2f | `App/Sources/Intents/{GetItemIntent,GetSelectedItemIntent,DeleteItemIntent,ClearHistoryIntent,ClipAnyShortcuts}.swift`, `App/Sources/IntentsService.swift` | T-038 |
| T-072 † | Automatic updates (Sparkle) | Done and verified | cdfe879 | `Kit/S/ClipUpdates/SparkleUpdateController.swift`, `App/Info.plist` | T-035 |

### M3: Polish, performance, accessibility and localization

| Task | Name | Status | Commit | Main files | Depends on |
|---|---|---|---|---|---|
| T-073 | Performance fixtures and signposts | Done and verified | 7cbae94 | `Kit/S/ClipTestSupport/PerfFixtures.swift`, `Kit/S/ClipShared/Signposts.swift` | T-038, T-014 |
| T-074 | Performance test NFR-01: popup opens in <100 ms with 1,000 items | Done and verified | f5b5233 | `Tests/ClipAnyPerfTests/PopupOpenPerformanceTests.swift` | T-073 |
| T-075 | Performance test NFR-02: search p95 <50 ms per keystroke | Done and verified | b31e063 | `Kit/Tests/ClipPerfKitTests/SearchPerformanceTests.swift` | T-073, T-050 |
| T-076 | Performance test NFR-03: idle CPU <1% | Done and verified | 2f3074a | `Tests/ClipAnyPerfTests/IdleCPUTests.swift`, `.github/workflows/ci.yml` | T-073 |
| T-077 | Performance test NFR-04: RSS <80 MB with 1,000 text items | Done and verified | 51559f6 | `Tests/ClipAnyPerfTests/MemoryFootprintTests.swift`, `Kit/S/ClipPopupUI/ThumbnailCache.swift` | T-073 |
| T-078 | Performance tests NFR-05 and NFR-06: no main-thread hangs, 10 MB copy | Done and verified | 0c6fbd0 | `Tests/ClipAnyPerfTests/{MainThreadResponsivenessTests,LargeCopyTests}.swift`, `Kit/S/ClipTestSupport/MainThreadHeartbeat.swift` | T-073 |
| T-079 | Robustness test NFR-07: long fuzzy queries | Done and verified | a08fad2 | `Kit/Tests/ClipPerfKitTests/FuzzyRobustnessTests.swift` | T-048, T-073 |
| T-080 † | Performance test NFR-19: cold start with 9,999 items and 100 images | Done and verified | 5757a9e, 758bb70, a1eb92d | `Tests/ClipAnyPerfTests/StartupPerformanceTests.swift`, `Tests/ClipAnyUITests/LaunchPerformanceUITests.swift` | T-073 |
| T-081 † | Reliability NFR-18: crash, kill -9 and sleep/wake | Done and verified | 13d64ab | `Kit/Package.swift` | T-021, T-015 |
| T-082 † | Accessibility: VoiceOver labels, keyboard-only use, Reduce Motion, Increase Contrast, audits | Done and verified | 20d3deb, b7b78b6 | `Tests/ClipAnyUITests/AccessibilityAuditUITests.swift`, `Kit/S/ClipPopupUI/Views/` | T-059, T-066, T-067, T-068, T-072, T-058 |
| T-083 | Localization: String Catalogs, German, fallback, pseudo-localisation (German removed by T-103) | Done and verified | b346ecd, 8ed8f4a | `App/Resources/Localizable.xcstrings`, `.swiftlint.yml`, `Kit/T/ClipSharedTests/LocalizationCatalogTests.swift`, `Tests/ClipAnyUITests/PseudoLocalizationUITests.swift` | T-082 |
| T-084 | Edge-case polish: missing files, live updates | Done and verified | f4a7ae0, a40355a | `Kit/S/ClipShared/FileAvailability.swift`, `Kit/S/ClipPaster/Paster.swift`, `Kit/S/ClipPopupUI/{MissingFilesModel,PopupNotice}.swift` | T-059, T-032 |
| T-101 | Multi-image copies de-duplicate on every image | Done and verified | 1811517 | `Kit/S/ClipShared/ContentHash.swift`, `Kit/S/ClipMonitor/{ContentHasher,ClipBuilder}.swift` | T-013, T-020 |
| T-102 | Tell the user when a copy is not saved because the disk is full | Done and verified | d3e4f56 | `Kit/S/ClipHistory/{HistoryStoreError,BlobStore,HistoryStore+Record}.swift`, `Kit/S/ClipMonitor/{MonitorEvent,ClipboardMonitor}.swift` | T-021, T-070, T-084 |
| T-103 | English only (user decision 2026-11-26) | Done and verified | 74d0dd6, 244329e | `App/Resources/{Localizable,AppShortcuts}.xcstrings`, `Kit/T/ClipSharedTests/LocalizationCatalogTests.swift` | T-083 |
| T-104 | `make perf` leaves no preferences files | Done and verified | 9e5bce8, 1d40ea3, e1a140f | `Tests/ClipAnyPerfTests/{PerfHarness,InMemoryDefaults,PerfHarnessCleanupTests}.swift`, `scripts/perf.sh` | T-073 |
| T-112 | The app and package test suites leave no preferences files | Not started | — | `Kit/S/ClipTestSupport/InMemoryDefaults.swift`, `scripts/ci-local.sh` | T-104 |

### M4: Release pipeline

| Task | Name | Status | Commit | Main files | Depends on |
|---|---|---|---|---|---|
| T-085 | Signing configuration and Hardened Runtime verification | Done and verified | f84a0ab | `scripts/verify-signature.sh`, `project.yml` | T-007, T-004 |
| T-086 | Release build: archive, export, ZIP and DMG | Done and verified | 510eb65 | `scripts/build-release.sh`, `scripts/ExportOptions.plist` | T-085 |
| T-087 † | Notarization and stapling | Done and verified | be79011 | `scripts/notarize.sh` | T-086 |
| T-088 | Sparkle appcast and EdDSA signing pipeline | Done and verified | efeaa30 | `scripts/make-appcast.sh`, `Tests/ClipAnyAppTests/AppcastSignatureTests.swift` | T-087, T-072 |
| T-089 † | Release workflow and release checklist | Done and verified | a945fa6 | `.github/workflows/release.yml`, `docs/release-checklist.md` | T-088 |
| T-090 | Compatibility checks for macOS 14 and arm64 | Done and verified | 3b73b18 | `scripts/check-architectures.sh`, `.github/workflows/ci.yml` | T-007 |
| T-105 | README, CONTRIBUTING, SECURITY, CHANGELOG, LICENSE (MIT, © 2026 Binary Code Lab), app icon, third-party notices | Done and verified | 1ce3617 | `README.md`, `LICENSE`, `App/Resources/Assets.xcassets/AppIcon.appiconset/` | T-089 |
| T-113 | Public-readiness audit of the repository and its history | Done and verified | (see commit-hash-map) | (scratchpad scan; docs) | T-105 |
| T-114 † | Ad-hoc signed release (no Developer ID, ADR-0016) | Done and verified | the `feat(release): … (T-114)` commit | `scripts/build-release.sh`, `scripts/verify-signature.sh`, `App/clipAny-AdHoc.entitlements`, `.github/workflows/release.yml` | T-089 |
| T-115 | CI and release workflows on `macos-15` (macOS 14 runners retired) | Done and verified | afaa996, 83aa445 (green with T-116: run 46172853846) | `.github/workflows/{ci,release}.yml`, `scripts/select-xcode.sh` | T-090 |
| T-116 | Build with the oldest CI toolchain (Xcode 16.3–16.4, Swift 6.1) | Done and verified | 3329654 … de4ff42 (9 rounds) | `scripts/select-xcode.sh`, `scripts/check-resolved-pins.py`, `scripts/ci-local.sh`, Swift sources | T-115 |

### M5: P2 extras

| Task | Name | Status | Commit | Main files | Depends on |
|---|---|---|---|---|---|
| T-091 | Schema migration v2 (expiry, protected, collection, more lines) | Done and verified | 704c840 | `Kit/S/ClipHistory/Migrations.swift` | T-044, T-016 |
| T-092 | Secure deletion end to end on every deletion path | Done and verified | 9cd4e59 | `Tests/ClipAnyAppTests/SecureDeletionEndToEndTests.swift`, `Kit/T/ClipHistoryTests/SecureDeletionTests.swift` | T-091, T-040 |
| T-093 | Maximum item size (skip or truncate, with a notice) | Done and verified | cb22402, 32e23b3, 10afad2 | `Kit/S/ClipMonitor/{PasteboardService,CaptureFilter}.swift`, `App/Sources/CaptureCoordinator.swift` | T-021, T-036 |
| T-094 | Per-item expiry and the global "older than N days" rule | Done and verified | 5f40be4 | `Kit/S/ClipHistory/ExpirySweeper.swift`, `App/Sources/LifecycleCoordinator.swift` | T-092 |
| T-095 | Protected (non-evictable) items | Done and verified | 130a91c | `Kit/S/ClipHistory/HistoryStore+Protect.swift`, `Kit/S/ClipHotkeys/{ShortcutNames,LocalShortcutMatcher}.swift` | T-091, T-032 |
| T-096 | Snippets group | Done and verified | 264facc | `Kit/S/ClipHistory/HistoryStore+Snippets.swift`, `Kit/S/ClipPopupUI/{PopupViewModel,Views/SnippetsSection}.swift` | T-091, T-033 |
| T-097 | JSON export and import | Done and verified | 37b4bee | `Kit/S/ClipHistory/{HistoryExporter,HistoryImporter,ExportSchema}.swift`, `Kit/S/ClipSettingsUI/StorageTab.swift` | T-091 |
| T-098 | "Paste previous item" hotkey | Done and verified | the `feat(hotkeys): … (T-098)` commit | `App/Sources/PopupCoordinator+PastePrevious.swift`, `Kit/S/ClipSettingsUI/{GeneralTab,GeneralSettingsModel}.swift` | T-039, T-027 |
| T-099 † | Native colour pasteboard capture | Done and verified | the `feat(monitor): … (T-099)` commit | `Kit/S/ClipShared/ClipContent+Color.swift`, `Kit/S/ClipMonitor/ClipBuilder+Color.swift`, `Kit/S/ClipMonitor/KindClassifier.swift` | T-067, T-020 |
| T-100 † | Save an image to a file from the preview | Done and verified | the `feat(popup): … (T-100)` commit | `App/Sources/PopupCoordinator+SaveImage.swift`, `Kit/S/ClipPopupUI/{PopupViewModel,PreviewModel}+SaveImage.swift`, `Kit/S/ClipHotkeys/LocalShortcutMatcher.swift` | T-059 |
| T-111 † | Clipboard privacy (`NSPasteboard.accessBehavior`); moved from M6 on 2026-11-26 | Done and verified | the `feat(monitor): … (T-111)` commit | `Kit/S/ClipShared/PasteboardAccess.swift`, `Kit/S/ClipMonitor/{ClipboardMonitor,SystemPasteboard}.swift`, `App/Sources/{CaptureCoordinator,PasteboardExplainerWindow}.swift` | T-021 |

### Stage 4 fixes (added 2026-11-30)

| Task | Name | Status | Commit | Main files | Depends on |
|---|---|---|---|---|---|
| T-117 | Every in-app quit finishes (D-1, P1) | Done and verified | the `fix(app): … (T-117)` commit | `App/Sources/AppTermination.swift`, `App/Sources/AppDependencies.swift`, `Kit/S/ClipPopupUI/PopupController.swift`, `Tests/ClipAnyUITests/QuitUITests.swift` | T-041, T-063, T-068 |
| T-119 | Visible number fields in Settings › Storage and Advanced (D-3, P2) | Done and verified | the `fix(settings): … (T-119)` commit | `Kit/S/ClipSettingsUI/{StorageTab,AdvancedTab}.swift`, `Kit/T/ClipSettingsUITests/{SettingsNumberFieldLayoutTests,FormFieldInspection}.swift` | T-118 |
| T-118 | Visible text fields in Settings › Ignore (D-2, P2) | Done and verified | the `fix(settings): … (T-118)` commit | `Kit/S/ClipSettingsUI/IgnoreTab.swift`, `Kit/T/ClipSettingsUITests/IgnoreTabLayoutTests.swift` | T-046 |
| T-120 | The library-validation self-test on machines with SIP disabled (release check S-5) | Done and verified | the `fix(release): … (T-120)` commit | `scripts/verify-signature.sh` | T-114 |
| T-121 | `ManualClock.waitForSleepers` waits for the sleepers, not a number of yields (release check B-1) | Done and verified | the `fix(test): … (T-121)` commit | `Kit/S/ClipTestSupport/ManualClock.swift`, `Kit/T/ClipSharedTests/ManualClockTests.swift` | T-119 |

### Removed 2026-11-26 (no App Store)

| Task | Name | Status |
|---|---|---|
| T-106 | Mac App Store build flavour | Removed 2026-11-26 (no App Store) |
| T-107 | Paste permission through PostEvent, and a switch that leaves auto-paste out | Removed 2026-11-26 (no App Store) |
| T-108 | Sandbox behaviour | Removed 2026-11-26 (no App Store) |
| T-109 | App Store release route | Removed 2026-11-26 (no App Store) |
| T-110 | App Store listing material | Removed 2026-11-26 (no App Store) |

## 4. M3 batch 3 (finished; history)

No task is in progress. Everything in this section has passed its gate; the two open watch items are the only live part. Text from the first handoff: batch 3 is T-082, T-083, T-084 plus five watch items. One executor did the work. It is stopped and can't be resumed from a new session.

### T-082: accessibility (gate PASSED 2026-11-24 on b7b78b6, see docs/STATUS.md; the list below is history)

Executor-reported: `make ci` exit 0, 9/9 steps, Unit plan 118 passed / 0 failed / 2 skipped. I checked that the log says exit 0 and 9/9; I did not re-run it. `check-dod` passes for it.

Still to do before it counts as verified:

1. `make perf`. **Not run on any tree in this batch.** T-082 changes popup code, so NFR-01, NFR-02, NFR-19 and EC-02 are unproven.
2. The UI suite twice, the diff scan, and light/dark window-only screenshots (gate steps in section 6).
3. Review the three audit filters (`AuditFilter` in `Tests/ClipAnyUITests/AccessibilityAuditUITests.swift`):
   - *action* on ten named pop-up/menu buttons. That the audit wants AXShowMenu is **inferred**.
   - *parent/child* for an element outside the app's tree while a text field has focus. That it is AppKit's text-cursor window is **inferred**.
   - *contrast*: a finding is dropped when the element's own pixels measure ≥ 4.5:1, on any element, or while the text is scrolled out of view.
   - Done 2026-11-24: the code comments and the T-082 note now say what is inferred. The user accepted the contrast and parent/child filters.
4. Not covered by the audits: the loading state, the explainer window and the alerts. Not run: VoiceOver, the real Increase Contrast setting, macOS 14, Xcode 16.

Beyond the outline it also added: ⌘W closes Settings; Tab reaches the footer (not the Clear menu); footer Clear is a button plus a menu; darker Settings notes; DEBUG option `-ClipAnyUITestAppearance`.

### T-083: localization (gate PASSED 2026-11-24 on 8ed8f4a, see docs/STATUS.md; the list below is history)

Finished (no half-done edits):

| File | Change |
|---|---|
| `App/Resources/Localizable.xcstrings` | German for all 267 keys. **Not reviewed by a native speaker** |
| `App/Resources/AppShortcuts.xcstrings` | New: 4 phrases, English and German |
| `.swiftlint.yml`, `scripts/test-lint-rules.sh`, `scripts/lint-fixtures/…` | Rule `no_hardcoded_ui_strings` and its fixtures |
| `Packages/ClipAnyKit/Tests/ClipSharedTests/LocalizationCatalogTests.swift` | New: 3 tests |
| `Tests/ClipAnyUITests/PseudoLocalizationUITests.swift` | New: 2 tests and `SettingsLanguage` |
| `Tests/ClipAnyUITests/AccessibilityAuditUITests.swift` | `testGermanPassesAudit` (popup; Settings in light only) |
| `Packages/ClipAnyKit/Sources/ClipPopupUI/Views/FooterView.swift` | The 300 pt screenshot showed wrapped labels; fixed with a test (2026-11-24). Looked at again: labels are cut, not wrapped |
| `docs/02-architecture.md`, `docs/03-tasks.md`, `docs/traceability.md` | Notes and test names |

Last results:

- **2026-11-24 02:21, idle Mac, tree = b346ecd plus the watch item 1 fix: `make ci` exit 0, 9/9, 0 warnings, Unit plan 123/0/2, coverage gate ok (ClipHistory 95.60, ClipMonitor 95.17, ClipPaster 94.29, ClipSearch 99.57).** The results below are older.
- Executor-reported: the two pseudo-localization tests and the German audit passed in separate runs.
- **Last complete `make ci` FAILED at step test-unit: 120 passed / 1 failed / 2 skipped** (counts executor-reported; I checked the log for the failing step). Failure: `SettingsUITests.testGeneralTabShowsShortcutRecorders`, "General: missing autoCheckUpdatesToggle". The log shows clipAny losing focus repeatedly while the desktop was in use (a permission prompt for another app appeared around then). Probably environmental, **not proven**.
- The repeat run was killed by the stop, so it has no result.

Left to do:

1. Green `make ci` (the next step in section 2).
2. The executor had ticked T-083 early. I unticked it and set F-56 and NFR-15 in `docs/traceability.md` to "In progress". After the green run, tick the task line, "Tests:" and the gates line in `docs/03-tasks.md`, and set those two rows to "Done (German not reviewed by a native speaker)" and "Done".
3. The T-083 note in `docs/03-tasks.md` describes the test results as settled; check it against the real run.
4. Decide on the deviation: one app-wide catalog instead of one per module, `Package.swift` unchanged. Architecture §2.1 already says one catalog. My recommendation: accept.
5. Commit, then run the gate for T-082 and T-083 together with T-084.

### T-084: missing files, live updates (gate PASSED 2026-11-24, attempt 3)

See docs/STATUS.md and the T-084 note in `docs/03-tasks.md`. `PopupNotice` on the view model is there for T-102 and T-093. In attempt 2 a separate UI suite failed two tests at 11:26–11:27; it passed on the next run; **the cause is not proven**. If `testSettingsPassesAudit` or `testFullFlowWithoutMouse` fails again, treat it as a real problem. Log the HID idle time in every UI run.

### Watch items of batch 3 (2 fixed, 1 explained, 2 open and not blocking)

1. **Fixed 2026-11-24: tests rewrote the real `com.clipany.app` preferences file.** Cause (confirmed with a throwaway app): hiding a status item makes AppKit save `NSStatusItem VisibleCC Item-0` in `UserDefaults.standard`, and removing the item deletes it, so the file was rewritten with the same contents. `AppDelegateTests.testReopenOpensSettings` and `AppEnvironmentTests.testHiddenMenuBarIconHotkeyStillOpensPopup` do that. The shortcut value itself was most likely never rewritten. Fix: Debug builds have their own bundle id (`APP_BUNDLE_ID_SUFFIX`, `com.clipany.app.debug`; Release is unchanged; ADR-0002), Settings reads shortcuts through the injected registry, and test modes leave ⇧⌘C unregistered. After a full `make ci` the real file was byte-identical (same inode and date). Backup: `~/ClipAny-prefs-backup-20261124/`.
2. **Fixed and gated 2026-11-24: popup stuck on "Loading history…"** when the summary observation fails. It now says "The history can’t be read. Trying again…" and retries after 1 s, then twice as long each time up to a minute, and at once when the popup opens; a later failure keeps the list and reconnects. Three tests in `PopupLoadingStateTests` (they fail without the change). The message isn't in the accessibility audits (like the loading state) and its German isn't reviewed.
3. **Explained 2026-11-24, no change: "Invalid view geometry: width is negative".** Six lines per launch, when the Settings window is created. Built offscreen, a bare SwiftUI `TabView` with one text tab prints the same warning; the popup and the preview print none. Framework behaviour, harmless.
4. **Open: a torn-down AppEnvironment keeps about 33 MB.** Not started. The product never tears its environment down, so only tests are affected.
5. **Open: `PreviewPanelTests.testPreviewNeverTakesKeyFocus` is flaky.** Not reproduced: it passed in every `make ci` on 2026-11-24 (five runs). Nothing tried.

## 5. Remaining work in order

**Current (seventh session, 2026-11-26):** the user's order: task 1 (withdraw the App Store plan, done) → task 2 (ADR-0016, distribution through the clipAny website, done) → T-112 (amended first, see section 2) → T-105 (MIT) → T-113 (public-readiness audit, to be proposed) → `main` fast-forwarded to `wip/handoff` → GitHub publication → T-115 → T-116 (Swift 6.0 build fixes, 2026-11-27) → T-098 (done 2026-11-29) → T-099 → T-100 → T-111 → T-114.

**Before (2026-11-26, end of the fifth session):** T-103, T-104, T-096, T-097 and T-093 done; next T-098 → T-099 → T-100 (the user's order of 2026-11-26; it fits every dependency). T-105 after the licence choice; the App Store tasks (proposed T-106 to T-111) after the user's decisions. Before (2026-11-24, fourth session): (T-085 to T-092, T-094 and T-095 done) T-096 → T-097 → T-093 → T-098 → T-099 → T-100. Items 1 to 3 below are done; item 3 had no run of its own, the T-102 gate covered the whole tree. The manual checks are rows of `docs/release-checklist.md`.

1. **T-083** → **T-084** → watch items → batch 3 gate (with T-082).
2. **T-101** (needs T-013, T-020) → **T-102** (needs T-021, T-070, T-084). New executor batch, own gate.
3. **M3 milestone gate** (T-073–T-084, T-101, T-102).
4. **M4:** T-085 → T-086 → T-087 → T-088 → T-089 in a chain; T-090 needs only T-007. Everything must work with placeholders. Real signing and notarization need the user's credentials.
5. **M5:** T-091 first; then T-092 (T-091, T-040) → T-094; T-095, T-096, T-097 (need T-091). T-093, T-098, T-099 and T-100 have no M5 dependency.
6. **Stage 4:** clean clone, full audit, smoke test, `docs/04-final-report.md` (Appendix A, Stage 4).

Notes for later tasks:

- **(Now T-105, added 2026-11-26.) No task covered README, LICENSE, CHANGELOG, CONTRIBUTING or the app icon,** which Stage 4 item 7 requires. None of them exists (checked: only four menu bar glyphs are in `Assets.xcassets`). Add a task, probably in M4. The licence is the user's decision.
- **T-085 (both answered):** the Release build had `get-task-allow`; fixed, and `verify-signature.sh` checks for it. An ad-hoc Hardened Runtime build can't load Sparkle, so the T-086 dry-run artefacts can be packaged and checked but not started.
- **T-086 (fixed):** `docs/02-architecture.md` named `OWNER.github.io`; it now names the `project.yml` placeholder.
- **T-101 (done; code as it was before):** code reading is done. `ClipBuilder.imageClip` hashes only `ContentHasher.primaryImage(in:)` as `SHA256("i\0" + SHA256(bytes))`; `HistoryStore.upsert` merges on `contentHash` and replaces representations only when the new clip has more. Single-image hashes must stay identical. No migration unless something has been released. Bug tests must fail before the fix.
- **T-102 (done; code as it was before):** `ClipboardMonitor.capture` catches record errors and only calls `logFailure`; `MonitorEvent` has no disk-full case; `HistoryStoreError` has `blobIO(String)`; a `recordFaultHook` exists. Tests inject errors, never fill a disk.
- TODOs in code, each linked to a task: none left (T-093's, T-098's and T-100's are gone).
- **T-089 manual checklist (open †):** T-002 Xcode 16 build; T-004 status-item UI tests on macOS 14; T-007 first CI run on GitHub; T-008 coverage upload; T-037 signed login item; T-038 hotkey over a full-screen app; T-039 real Accessibility permission flow; T-042 network watch for 24 h; T-043 fs_usage; T-047 Universal Clipboard; T-053 Japanese IME; T-055 two displays; T-071 Shortcuts.app; T-072 Check now with a test appcast; T-080 VoiceOver loading announcement; T-081 overnight lock; T-082 VoiceOver script; T-087 real signature, notarization and stapling; T-089 dry run on GitHub; perf runs on an M1. All are rows of `docs/release-checklist.md`, checked by `scripts/check-release-checklist.py`.

## 6. Decisions and rules

### Process (from the prompt and the user)

- The main session is the **Coordinator**. It sends tasks to `task-executor` (`.claude/agents/task-executor.md`), one milestone at a time, in batches. One executor at a time, because they share the working tree.
- **Gate = re-run everything yourself; never trust the report.** Up to 3 attempts with numbered defects, then stop and ask the user. Log each attempt in `docs/STATUS.md` (Coordinator-owned; executors must not touch it).
- After each gate, post one line: `Stage N — attempt k — PASS/FAIL — next step`.
- Ask the user only when blocked: a gate failed 3 times, signing credentials are needed, or a product decision isn't covered.
- Conventional Commits, one per task, with the T-ID, on `main` (the user's rule since 2026-11-26, task 6; between 2026-11-24 and then it was `wip/handoff`). Commits end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- The user's messages are often short ("status please", "continue", "try again"); the replies have been brief status lines. The user works in the VS Code extension: use markdown links for files.

### Gate checklist the Coordinator has been using

`git status`/`log` → `check-dod.py` → `make ci` → `make perf` if performance could change → one separate UI suite run (`make ci`'s Unit plan runs the UI suite too and counts as the first; the user's rule since 2026-11-30, before that the UI suite ran twice separately) → diff scan (`print(`, `try!`, `as! `, `fatalError`, `@unchecked`, `nonisolated(unsafe)`, `swiftlint:disable`, untracked TODOs, network APIs, general pasteboard in tests, `AXIsProcessTrusted*`, `XCTSkip`, `killall`/`pkill`) → for UI work, window-only screenshots in light and dark → clean up → real data folder still absent → STATUS row and commit.

Baseline to compare with (T-077 gate, 51559f6): CI 9/9, 0 warnings, Unit plan 110/0/2; coverage ClipHistory 95.60, ClipMonitor 95.17, ClipPaster 94.29, ClipSearch 99.57 (gate 80); perf 12/0/0 with EC-02 105.89 MB (110), NFR-04 55.92 MB (80), popup window 246 ms median / 248 worst (300), history listed 734/737 (1,000), status item 176/176 (1,000), popup open 14.8 ms, p95 18.9 (100), search p95 exact 3.8 / fuzzy 0.7 / regex 21.4 / mixed 3.9 ms (50), idle CPU 0.426% (1), main-thread gap 18.5/12.7 ms (250); UI suite 10/0/2 twice (T-082 and T-083 raise the counts).

### User decisions

| Date | Decision |
|---|---|
| 2026-11-14 | "no github for now": no remote, no pushes. Local `make ci` is the CI gate |
| 2026-11-18 | M2 batch 1: one more targeted fix (it then passed) |
| 2026-11-21/22 | T-077 / EC-02: measure after a later copy has replaced the 8K image |
| 2026-11-23 | NFR-19: popup window < 300 ms with a loading state, history listed < 1 s cold |
| 2026-11-23 | T-077: one more targeted fix (missed), then EC-02 raised to 110 MB (80 + 30). NFR-04 stays at 80 MB |
| 2026-11-24 | "yes add the fixes to the backlog": T-101 and T-102 |
| 2026-11-24 | "no disk limit for now": accepted gap; no task |
| 2026-11-24 | T-091 also adds a "more lines" flag (F-50 AC2) |
| 2026-11-26 | English only (T-103); `make perf` cleans up (T-104); keep ⌃Space; T-102 gate stands for M3; T-094 rules accepted; watch items 4 and 5 left |
| 2026-11-26 (sixth session) | "go" to the proposed wording: T-112 (test suites' preferences files; leftovers removed by a script that re-checks each listed literal path), ADR-0015 accepted, T-106 to T-111 into M6, requirements changes, T-105 amended. Order: T-112 first, then T-098 → T-099 → T-100 → T-105 → T-111 → T-106 → T-107 → T-109 → T-108 → T-110 |
| 2026-11-26 (end) | Licence: all rights reserved. ⌥L keeps giving way; the Protect recorder stays (add to §5). Fix the test suites' preferences files, then remove the leftovers. App Store: both builds, appeal once then drop auto-paste, free, individual, com.clipany.app shared, name clipAny, policy pages as files. Snippets share content with the history: keep |
| 2026-11-26 (seventh session) | No Mac App Store for now: ADR-0015 withdrawn, T-106 to T-110 removed, T-111 kept in M5. Developer ID download only (notarized, Sparkle), offered on a website called clipAny (a separate project, made later; placeholder URLs here). Licence MIT (replaces all rights reserved); the GitHub project will be public. "No GitHub for now" ends at task 7: creating the remote, making it public and every push need the user's OK at that moment |
| 2026-11-26 (seventh session, task 2) | Appcast on GitHub Pages. Ship unsigned (ad hoc) for now. "Remove any task related to Apple Developer ID": plans only, keep the finished code unused (no enrolment plan; T-114 ad-hoc only; checklist rows that need a Developer ID marked "not used") |
| 2026-11-26 (seventh session, task 4) | "go" to T-105 for MIT: LICENSE "Copyright (c) 2026 Binary Code Lab"; CONTRIBUTING (contributions welcome, clean room), SECURITY.md (private reporting, contact placeholder), README with the website placeholder and the not-notarized steps, CHANGELOG, original icon from a Swift script, notices from the resolved packages in About |
| 2026-11-26 (seventh session, tasks 5 and 6) | T-113: rewrite the commit identity (name kaikobud, the user's own email, chosen over a no-reply address) and redact paths and the city in every `HANDOFF.md` version; keep the rest. `main` fast-forwarded to `wip/handoff`; commit to `main` from now on |
| 2026-11-27 (seventh session, task 7: CI) | GitHub retired `macos-14`: CI on `macos-15` (T-115). The code had only been built with Xcode 27; fix it for the oldest CI toolchain (T-116). The pinned GRDB 7.12.0 and KeyboardShortcuts 2.4.0 need Swift 6.1: the CI floor becomes Xcode 16.3–16.4 (Swift 6.1), the pins stay, and builds use only the pinned versions (`check-resolved-pins.py`). The accessibility audit ignores Touch Bar elements (the CI machine's virtual Touch Bar; clipAny has none). macOS 15 contrast findings: evidence (screenshots) first, decided afterwards |
| 2026-11-29 (eighth session) | T-098 order kept (T-098 → T-099 → T-100 → T-111 → T-114); "go" to the amended T-098. Paste previous: a pin is never the previous item (fewer than two unpinned items → nothing); the hotkey always pastes (plain with "Always paste without formatting"; "Paste automatically" plays no part) |
| 2026-11-29 (ninth session) | "go" to the amended T-099: a colour type outranks rich text and text (file > image > colour > rich text > text); a colour item always shows its swatch ("Show HEX colour swatch" covers hex text only); plain paste of a colour writes its hex; the preview shows the hex; the decoder lives in ClipShared. **Gate deferred:** T-099, T-100, T-111 and T-114 get one combined gate after T-114 (each committed as "Done but not verified" until then); **hold every push** until that gate passes |
| 2026-11-29 (ninth session) | "go" to the amended T-100: ⌘S saves only while the preview shows an image, a pin on S keeps ⌘S elsewhere; the popup closes for the save panel and focus returns to the app that was in front afterwards; the suggested name is the custom title or title (cleaned, ≤ 100 characters), else "Image", plus ".png". OK to add the plumbing files (`PopupActions`, the preview hook, the two test fakes, `PopupCommand` and the matcher) |
| 2026-11-29 (ninth session) | "go" to the amended T-111: in macOS's Ask (and Always Deny) clipAny reads nothing, dims the icon and shows a lasting popup notice with "Open System Settings"; recording resumes by itself at the next copy once allowed; a one-time explainer window before the first read in Default (hidden key `pasteboardExplainerShown`); the Mac check reads only the state, the user looks in System Settings. OK for the pasteboard adapter to report the state (instead of a reader wired through `AppEnvironment`) |
| 2026-11-30 (ninth session) | Gate attempt 1 failed on the Mac's state (slow accessibility answers): the user restarted the Mac, then attempt 2. **Gate rule:** `make ci`'s Unit plan already runs the whole UI suite, so it counts as the first UI run; one separate UI run makes the two (was: two separate UI runs after `make ci`) |
| 2026-11-30 (tenth session) | CI run 46302273332 (fb80675) red on the flaky T-081 kill test: fix it by "Self-kill + 400 copies" (the helper `SIGKILL`s itself after commit N; 400 copies) after 400 copies alone proved only a margin; verify with the full gate without `make perf`. Free Actions minutes used up (197 macOS minutes in November): "go" to suspend the nightly cron while the repository is private (T-076; the job stays, the trigger is commented out). Release preparation order: Stage 4 → B-3 → S-9 → the user's GitHub and Sparkle steps (guided) → S-5 and S-1's PR (OK at that moment) → tag, R-checks, public, publish (OK each time) |
| 2026-11-30 (eleventh session) | Start Stage 4 locally without waiting for CI (a Swift 6.1 CI pass on the final commit is still owed before any tag, B-1). D1 live Debug smoke test, D2 reuse combined gate 2's `make perf`, D3 clone from the local repository, D4 Stage 4 commit without a T-ID. If macOS asks the Debug app for clipboard access: Allow (it didn't ask). "go" to the report draft and to T-117 (D-1) and T-118 (D-2). Debug preferences restored from the backup and the smoke data deleted, both with the user's OK. B-3: version 1.0.0; CHANGELOG entry approved ("go"), dated on tag day; `project.yml` stays at 0.1.0 ("Leave it"). Sparkle key: account `clipAny`; the off-Mac backup made by Claude at the user's request ("you can do all of it, i don't mind"), after being told it is only as safe as the account that holds it. GitHub settings now: "A and B" (public-key variable; GitHub-owned actions only). The user made the repository public; reword the key-backup wording before pushing; then "Settings first": ruleset "Block force-push + delete", Dependabot "Alerts on" |

The user also asked for [docs/storage-guide.md](docs/storage-guide.md) (written). Keep it in step: T-101 changes gap 3, T-102 gap 2, T-093 gap 4, T-084 the "missing" badge.

### Do NOT

(C) marks rules the Coordinator set for safety; the others come from the user or the prompt. Keep all of them.

- No pushes and no GitHub remote before task 7 of the seventh session. After that: creating the remote, making it public and every push only with the user's explicit OK at that moment.
- Never commit secrets, Team IDs, keys, certificates or signing identities; placeholders only.
- Never ask the user to paste a private key, password or certificate.
- No network calls except Sparkle update checks; no analytics.
- (C) Never touch the real `~/Library/Application Support/clipAny`, the real `com.clipany.app` defaults, or the real (general) pasteboard. Use `CLIPANY_DATA_DIR` and private named pasteboards, in perf tests too.
- Never store content marked concealed, transient or auto-generated.
- Accessibility permission is requested only when auto-paste is turned on (or Grant access is clicked); the prompt call lives only in `AccessibilityPrompter.swift`.
- (C) Screenshots: only our own windows, by window ID (`screencapture -x -o -l <id>`); never the full screen. XCUITest attachments stay off.
- (C) Never `killall`/`pkill`; kill only PIDs you started. Don't change system settings (language, accessibility, TCC, VoiceOver).
- (C) Tests never call the real `UNUserNotificationCenter`, never start Sparkle, never use the network.
- (C) Don't launch the Debug app from the repo root (it writes `default.profraw`).
- (C) Don't weaken tests or add blanket audit ignores. Leave the `wip/T-077-*` branches alone.
- (C) `rm`: literal absolute paths or `"${VAR:?}"`.
- Clean-room: never open Maccy's source.

### Architecture in brief

Swift 6 strict concurrency with code limited to Swift 6.0 features (CI target is Xcode 16.3–16.4 / Swift 6.1 since T-116, ADR-0012); SwiftUI plus AppKit; XcodeGen (`project.yml`; the `.xcodeproj` is generated and git-ignored). App shell in `App/`, 14 package targets in `Packages/ClipAnyKit` with enforced dependencies (`scripts/check-module-deps.sh`; UI targets never reach `ClipHistory` or GRDB). Storage is GRDB/SQLite with `secure_delete`, plus blob files above 256 KB. Non-sandboxed, Hardened Runtime; released ad-hoc signed and not notarized, with only `disable-library-validation` (no Apple Developer ID; the Developer ID code stays unused); offered on the clipAny website and as GitHub Release assets, Sparkle appcast on GitHub Pages (ADR-0016). The Mac App Store plan (ADR-0015) was withdrawn on 2026-11-26. Dependencies are exactly GRDB 7.12.0, KeyboardShortcuts 2.4.0 and Sparkle 2.10.1. Reasons are in `docs/adr/0001`–`0014` and `0016`; 0015 is kept as history.

## 7. Known bugs, failing tests, failed approaches

**Current (2026-11-26, end of the fifth session):** last full gate on 10afad2 (T-093, attempt 3): CI 11/11, 0 warnings, package tests 646, Unit plan 152/0/2, coverage ClipHistory 95.73 / ClipMonitor 95.18 / ClipPaster 95.38 / ClipSearch 99.57; perf 15/0/0 (EC-02 **107.25 MB** of 110, NFR-04 57.09, popup open 15.6 ms, popup window 254/256 ms, history listed cold 791/799 ms, after a 60 MB copy: handled in 435 ms, popup 14.6 ms median); UI suite on its own 20/0/2 at T-093 attempt 2 (32e23b3). **Unexplained:** in T-093 attempt 2 the 60 MB copy's event took over 30 s once in the full perf run (448 ms alone, 435 ms in attempt 3); not reproduced; `copy_handled_ms` in the perf report shows it every run. EC-02 since T-102: 106.17 → 107.39 at most (T-096), 107.25 now. `make perf` now fails if it leaves a `com.clipany.app.perftests.*.plist` file; the perf harness keeps its settings in memory (T-104), and the 135 leftovers are gone. **Found 2026-11-26:** `~/Library/Preferences` also holds `test-<UUID>.plist` files from the app and package test suites, same cause as the perf leftovers (`removePersistentDomain` empties the domain but leaves the file). Counted read-only in the sixth session: **16,961**, dated 14 to 26 November (1,755 from the fifth session's own gates); 16,952 are empty `{}`, **9** hold only clipAny settings keys; all match the exact name. 17 test files create such suites (12 package, 5 app). T-112 fixes the tests, then removes the files with the user's OK. The HID idle time drops below 5 s in about half the samples of every `make ci` and UI run (never in `make perf`): the UI tests' own input, not a person. Before: last full gate on 130a91c (T-095): CI 11/11, 0 warnings, package tests 624, Unit plan 148/0/2, UI suite 21/0/2, perf 12/0/0 (**EC-02 107.09 MB of 110**, NFR-04 56.39 of 80, popup window 256/261 ms of 300, popup open 13.5 ms, history listed cold 791/802 ms of 1,000). **Watch EC-02:** 106.17 at T-102, then 106.42, 106.45, 106.63 and 107.09 MB, so 2.9 MB are left; nothing in M5 was measured on its own. History listed cold was 736/744 before T-091: about 20 ms is the startup integrity check of the new index, the rest probably four more columns per row. The 272/286 ms of the first popup at the T-094 gate did not come back. **Unexplained:** in the T-084 gate a UI suite failed `testSettingsPassesAudit` and `testFullFlowWithoutMouse` at 11:26–11:27 and the two status-item launch tests passed instead of skipping; it did not come back in two later runs. The user hasn't said what happened on the Mac then.

**Checked at this handoff (T-083 tree):** SwiftLint and SwiftFormat clean; `test-lint-rules.sh` ok (8 rules); package build ok; `swift test` **562 passed, 0 failed**; `xcodebuild build-for-testing` 0 warnings; `check-module-deps` ok. **Not run:** app tests, UI tests, `make ci`, `make perf`, coverage (UI tests take over the desktop and the full run takes over 10 minutes).

Known problems:

- `SettingsUITests.testGeneralTabShowsShortcutRecorders` failed once (2026-11-24 01:24 run, section 4) and passed in the idle run at 02:21. The cause of the failure is not proven.
- Two open watch items, 4 and 5 (section 4). ~~`make perf` runs have also left `com.clipany.app.perftests.*.plist` files~~ Fixed by T-104 (2026-11-26); the 135 leftovers were removed with the user's OK.
- Storage gaps: copies over 50 MB are skipped silently (T-093); no total disk limit (accepted). T-101 and T-102 are fixed.
- 2 `LaunchUITests` status-item tests skip on macOS 26+ by design. UI suite baseline: 21/0/2 (since T-094).
- ⌃Space (default preview shortcut, F-31) never reached the app in the UI tests on this host. Early audit runs synthesized ⌃Space, which may have switched the user's keyboard layout. Tests now use ⌥Y.
- Not verified: Xcode 16 build (including use of `mach_task_self_`), macOS 14, EC-02 on an optimized build; T-079's pre-filters were compared only on macOS 27.
- Small: the `ThumbnailCache` comment claims "least recently used" eviction, which NSCache doesn't promise; a row cut with "…" also cuts the newline symbol (F-50 AC2); search index rebuild costs about 9 ms per 1,000 items per recorded copy.

Approaches that failed:

- **EC-02 ≤ 100 MB:** 4 attempts, 105.2–106.7 MB. About 30 MB is freed memory the allocator keeps; removing our 11 MB pasteboard copy didn't help, because another 11 MB block took its place. Parked on the `wip/T-077-*` branches.
- **UI tests in the M2 batch 1 harness:** the "Settings resets to General" theory was wrong; the harness never verified the selected tab (fixed in aa16f41).
- SwiftUI `colorSchemeContrast` didn't follow the window's appearance, so `DisplayContrast` reads NSWorkspace. `-AppleKeyboardUIMode` as an argument doesn't enable keyboard navigation.
- In-process AXUIElement calls off the main thread crashed the test host. `XCUIElement.screenshot()` on some popup elements crashes the UI runner.
- German fallback: a string with no German shows its key, so every key must equal its English text (tested).

Gotchas: `check-dod.py` sees git-tracked files only and needs two IDs. In xcresult summaries read the top-level counts. zsh aborts on unquoted `--include=*.swift`. `-historySize 9999` as a plain string is ignored; use typed plist values such as `-showFooter '<false/>'`. `make ci` leaves `TestResults.xcresult` in the repo root (ignored by git); delete it afterwards. UI tests take focus, so leave the Mac idle. An optimized ad-hoc build needs `ENABLE_HARDENED_RUNTIME=NO` in a scratch DerivedData folder.

## 8. How to run, build and test

Host: macOS 27.2.1 arm64, Xcode 27.2 (27B52), Swift 6.4.2. `xcode-select` points at the Command Line Tools, so always export `DEVELOPER_DIR`. No servers or ports are used. No passwords, keys or tokens are needed before real signing.

```bash
cd ~/Documents/ClipAny
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer

make bootstrap                              # pinned tools into .tools/bin (once)
make generate                               # xcodegen
CLIPANY_ALLOW_ANY_XCODE=1 make ci           # the CI gate: 11 steps, needs an idle desktop
CLIPANY_ALLOW_ANY_XCODE=1 make perf         # performance plan; report in DerivedData/clipAny/perf-report.txt
swift test --package-path Packages/ClipAnyKit   # fast, no desktop use
CLIPANY_ALLOW_ANY_XCODE=1 make lint
python3 -I scripts/check-dod.py T-082 T-083  # a range of two IDs

# UI suite only (give -resultBundlePath a path outside the repo)
xcodebuild -scheme clipAny -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath "$HOME/Library/Developer/Xcode/DerivedData/clipAny" \
  -testPlan Unit -only-testing:ClipAnyUITests -resultBundlePath /path/to/new.xcresult test
```

**Before a local `make ci`, `make perf` or UI run:** AC power, lid open, load average below 5, run under `caffeinate -dims`, HID idle logged every 5 s, **Caps Lock off** (macOS draws its Caps Lock indicator, an unlabelled 84 × 77 "dialog" with a `Capslock` button, inside the app under a focused field's caret, and the accessibility audits flag it; explained 2026-12-01, `docs/04-final-report.md` §8), and the preferences `cmp` afterwards.

Steps of `make ci` (11 since T-090): select-xcode, bootstrap, generate, lint, format-lint, build, lipo, test-unit, coverage, module-deps, release-dry-run (`release-signature` at the T-085 gate).

Environment variables (names only): `DEVELOPER_DIR` (required here), `CLIPANY_ALLOW_ANY_XCODE` (required here, `=1`), `CLIPANY_DERIVED_DATA`, `CLIPANY_DATA_DIR`, `CLIPANY_PASTEBOARD_NAME`, `CLIPANY_LAUNCH_SIGNPOST_LOG`, `CLIPANY_PERF`, `CLIPANY_MANUAL`, `CLIPANY_WARNINGS_AS_ERRORS`, `CLIPANY_XCODE_SEARCH_DIR`, `COVERAGE_ENFORCE`, `PERF_BUDGET_MULTIPLIER`, `PERF_ONLY`, `PERF_REPORT_FILE`; for releases `CLIPANY_TEAM_ID` (none set). Build settings in `project.yml` (placeholders): `CLIPANY_APPCAST_URL`, `CLIPANY_SPARKLE_PUBLIC_KEY`.

To see the app safely, launch the Debug build from a directory outside the repo with `CLIPANY_DATA_DIR` and `CLIPANY_PASTEBOARD_NAME` set and `-ClipAnyUITestMode YES`. Other DEBUG arguments: `-ClipAnyFakeAccessibility untrusted|trusted`, `-ClipAnyUITestSeed "a|b|c"`, `-ClipAnyUITestOpenPopup YES`, `-ClipAnyOpenPopupOnLaunch YES`, `-ClipAnyUITestOpenSettings YES`, `-ClipAnyUITestHistorySize N`, `-ClipAnyUITestAppearance light|dark`, `-NSRequiresAquaSystemAppearance YES`, `-AppleLanguages (de)`.

## 9. Git state

**Current (2026-11-30, eleventh session):** branch `main`, `origin/main` at f37740d; `51130b7` (T-076 nightly suspension) and the Stage 4 report commit on top, not pushed. Stage 4 scratch (may vanish): `<scratchpad>/stage4-clone` and `stage4-dd` (clean clone and its build), `stage4/` (`make ci` log, HID samples), `audit/` (traceability script and results), `smoke/` (smoke script, app logs, the hang's `sample1.txt`, the Ignore-tab screenshot). Debug preferences backup: `~/ClipAny-debug-prefs-backup-20261130/`.

**Before (2026-11-30, tenth session):** branch `main`, `origin/main` at f37740d (the T-081 fix, pushed with the user's OK; its CI run 46307372816 started no job: free Actions minutes used up). Before it, fb80675's run 46302273332 was red on the flaky T-081 test only. The nightly-suspension commit (T-076) is on top, not pushed. Scratch helpers `run-step.sh` and `gate.sh` recreated in this session's scratchpad (gate logs in `gate081/`, the reproduction logs in `t081/`; may vanish).

**Before (2026-11-29, ninth session):** branch `main`, remote `origin` (github.com/kaikobud/clipAny, private), `origin/main` at 59f9bae (T-098, pushed at the end of the eighth session, CI green). T-099, T-100 (plus a test fix), T-111 and T-114 committed and verified locally on top (plus the gate log commits), not pushed (the user holds every push until the combined gate after T-114). Scratch helper `run-step.sh <label> <command…>` recreated in this session's scratchpad (caffeinate, HID idle every 5 s, preferences `cmp`; logs under `gate099/`), plus the T-099 test logs and row screenshots (`shots099/`; may vanish).

**Before (2026-11-29, eighth session):** branch `main`; T-098 committed on top of 2f5494e and pushed at the end of that session with the user's OK. Scratch helper `run-step.sh` (recreated: runs a command under `caffeinate -dims`, samples HID idle every 5 s, compares the preferences) and the T-098 logs, result bundles and row screenshots are in this session's scratchpad (may vanish).

**Current (2026-11-26, seventh session):** branch `wip/handoff`, no remote, nothing pushed; `main` still at 20d3deb. Before (end of the fifth session): branch `wip/handoff`, clean tree, not pushed; `main` still at 20d3deb. Fifth session's scratch data (still there, may vanish): `<scratchpad>`: `gate.sh` and `check.sh` (copied from the fourth session, unchanged), `addstrings.py` (adds English catalog entries from a JSON list), gate logs `gate103*`, `gate104*`, `gate096`, `gate097`, `gate093*`, the screenshots `shots096`, `shots097`, `shots093`, the App Store drafts in `appstore/`. Before: (2026-11-24) fourth session's scratch data (gate logs in `gate09*/`; `gate.sh <folder> ci|perf|ui` runs one step with the HID log and the preferences check, `check.sh <folder>` reads a finished gate; `shot.sh` and `shotset.sh` capture popup and Settings windows, `rendertab.sh` renders a Settings tab offscreen; `done.py` edits the documents): `<scratchpad>`. Branch `wip/handoff`, clean tree, not pushed; `main` is still at 20d3deb. The text below describes the first handoff. Debug builds (and all tests) are `com.clipany.app.debug`; Release is `com.clipany.app` (ADR-0002). Scratch data of the third session (`gate.sh` runs a step with HID log and preferences check, `check.sh` reads the result; gate logs in `gate*/`): `<scratchpad>`. Of the second session: `<scratchpad>` (gate logs, result bundles, screenshots; not needed, may vanish). The leftover `com.clipany.app.perftests.*.plist` files from `make perf` were removed on 2026-11-26 (T-104). Fifth session's scratch data (gate logs `gate103*/`, `gate104*/`, the App Store drafts, `perftests-leftovers.txt`): `<scratchpad>`.

- Folder: `~/Documents/ClipAny`. One worktree. Branch before the handoff commit: `main`, last commit `20d3deb` (T-082).
- No remote, so no PRs and nothing pushed. No stashes.
- Uncommitted before the handoff commit: the T-083 files in section 4, the `docs/STATUS.md` stop row, `docs/handoff/T-084-drafts/` and this file. The "WIP: handoff" commit contains exactly these. The user chose to put it on a new branch, **`wip/handoff`**, created from `main`; `main` stays at `20d3deb`. **If that commit is missing, the files are still uncommitted in the working tree.**
- Parked branches, leave alone: `wip/T-077-blocked` (91efbda), `wip/T-077-ec02-later-copy` (c4ebcb0), `wip/T-077-attempt2` (f072b0b), `wip/T-077-attempt3` (0e6ccbd).
- **Getting back to `main`:** T-083 is inside the WIP commit. Once its `make ci` is green, bring the work to `main` as one proper T-083 commit (for example `git switch main && git merge --squash wip/handoff`, fix the ticks, commit as `feat(l10n): … (T-083)`). The squash also brings `docs/STATUS.md`, the T-084 drafts and this file, which belong in separate `docs` commits. Confirm this with the user, since they asked to be consulted before commits on `main` at the handoff.
- Generated and git-ignored: `clipAny.xcodeproj`, `.build`, `.tools`, `coverage*`.

**Stopped for the handoff:** the batch 3 executor and its own `make ci` run (the harness said the executor still had background work, so it was stopped explicitly too). No scheduled jobs exist. A process check afterwards found no xcodebuild, test host or clipAny process. Nothing could not be stopped. The executor also reported a hung `grep` it had started that ended without its confirming how.

**Scratch data, not in the repo:** `<scratchpad>` (`batch3/` alone is 4.3 GB: logs `ci1.log`, `ci2.log`, result bundles, screenshots in `shots/`, and `.diag` folders that name apps that were running). Nothing there is needed to continue; it can be deleted and may vanish. Don't use `batch3/uit.sh` (it removes files through variables).

**Session transcript** with all earlier messages: `<transcript>`.

**Disclosures:** the executor read the macOS TCC log (read-only) to diagnose the CI failure, which goes beyond clipAny, and created and removed `/tmp/null` by a shell slip.

## 10. Questions waiting for the user

1. ~~Commits to `main`~~ **Answered 2026-11-24: no; stay on `wip/handoff`, do not push.**
2. ~~T-083: one app-wide string catalog~~ **Answered 2026-11-24 ("go" to the recommendation): accepted.**
3. ~~T-082: the contrast and parent/child filters~~ **Answered 2026-11-24 ("go" to the recommendation): keep both, wording corrected.** Also accepted: Debug builds get the bundle id `com.clipany.app.debug`.
4. ~~F-31: keep ⌃Space as the default preview shortcut?~~ **Answered 2026-11-26: yes, keep it.**
5. ~~Who reviews the German text?~~ **Answered 2026-11-26: remove every language except English.** Done: T-103 (verified 2026-11-26).
6. ~~Which licence~~ **Answered 2026-11-26 (end of the fifth session): all rights reserved** (closed source). T-105 can start: LICENSE says all rights reserved; CONTRIBUTING is a short note that contributions aren't accepted; the dependencies' notices go into About. **Changed 2026-11-26 (seventh session): MIT; the project will be public** (item 18).
7. ~~Add a task for README, LICENSE, CHANGELOG, CONTRIBUTING and the app icon?~~ **Answered 2026-11-26: yes** (the licence itself still open, see 6).
8. ~~Leftover `com.clipany.app.perftests.*.plist` files~~ **Answered 2026-11-26: yes to both**: remove the leftovers (127 at the end of the fourth session) and make `make perf` stop leaving them. Never touch `com.clipany.app.plist`.
9. ~~Watch items 4 and 5~~ **Answered 2026-11-26: leave them.**
10. ~~May the T-102 gate stand for the M3 milestone gate?~~ **Answered 2026-11-26: yes.**
11. ~~T-094: the age rule spares protected items and snippets; a per-item expiry applies to any item.~~ **Answered 2026-11-26: yes.**
12. ~~T-095's ⌥L and the "Protect item" recorder~~ **Answered 2026-11-26: keep both as they are.** The default ⌥L keeps giving way where it types text; the recorder in Settings › General stays and is to be **added to requirements §5** (a docs change, no code).
13. **Signing credentials and distribution. 2026-11-26: the user wants to ship on the Mac App Store and asked for help with signing.** This changes the plan made so far (Developer ID, notarization, Sparkle, no sandbox; ADR-0003, T-085 to T-089). Before any code: a researched plan (App Sandbox and its entitlements, what it means for the data folder, auto-paste with Accessibility, global hotkeys, launch at login, the save and open panels of T-097 and T-100; no Sparkle in an App Store build; App Store Connect, certificates and profiles, review guidelines, privacy details, app icon) as a proposed ADR and tasks, plus a step-by-step guide for the user to create the credentials themselves. Credentials stay with the user: placeholders only in the repository. **Fifth session:** researched (public Apple pages through search; tagged by confidence) and written as proposed `docs/adr/0015-mac-app-store-distribution.md` and `docs/app-store-plan.md` (file-by-file changes, proposed T-106 to T-111, review risks, the user's account steps 1 to 11). Key findings: posting ⌘V works in the sandbox (DTS), the `AXIsProcessTrusted` APIs don't; clipboard managers were rejected under 2.4.5 for `CGEvent.post` in 2026 (unresolved); clipboard privacy (`NSPasteboard.accessBehavior`) affects every build (T-111). Waiting for the decisions in 16. **Replaced 2026-11-26 by item 18.**
14. **Added 2026-11-26 after the user's "go": T-103 (done), T-104, T-105.** The App Store tasks are proposed in `docs/app-store-plan.md` (T-106 to T-111), not yet in the backlog. Original wording of the request: English only (remove German from the catalogs, the German tests and checklist row S-8, and update T-083, F-56/NFR-15 and the requirements; keep String Catalogs, NFR-15); `make perf` cleans up its preferences files (and the leftovers go); README, CONTRIBUTING, CHANGELOG, app icon and LICENSE; and the App Store tasks of 13.
15. ~~The `test-<UUID>.plist` leftovers~~ **Answered 2026-11-26: fix the tests, then remove the files.** New task (wording to propose): the app and package test suites keep their settings in memory as T-104 did, `make ci` fails if it leaves such a file; then, after showing the exact list and count, remove only files named exactly `test-` + UUID + `.plist` that are empty or hold only clipAny keys, one by one by literal path. 16,961 files at the end of the fifth session.
16. ~~App Store decisions~~ **Answered 2026-11-26:** (1) **both** builds: Mac App Store and the Developer ID download; (2) if review refuses auto-paste: **appeal once, then ship the App Store build without it**; (3) **free**; (4) membership as an **individual**; (5) bundle id **com.clipany.app, shared** by both builds; (6) app name **clipAny**; (7) privacy policy and support pages: **written now as files in the repository with a placeholder URL**, published by the user later. ADR-0015 can be marked accepted with these, and T-106 to T-111 proposed for the backlog (wording to show the user first). **Replaced 2026-11-26 by item 18.**
17. ~~Snippets share content with the history~~ **Answered 2026-11-26: yes, keep it** (one copy of each content; a used snippet counts its uses).
18. ~~Distribution and licence~~ **Decided 2026-11-26 (seventh session):** no Mac App Store for now: ADR-0015 withdrawn, T-106 to T-110 removed, the research kept as history; T-111 kept and moved to M5. clipAny ships only as the Developer ID download (notarized, Sparkle updates), offered on a website called clipAny (a separate project, made later; this repository keeps placeholder URLs). Licence MIT (replaces all rights reserved); the GitHub project will be public. "No GitHub for now" ends at task 7; creating the remote, making it public and every push need the user's explicit OK at that moment. **Answered in task 2:** the appcast on GitHub Pages; no Apple Developer ID (ship ad-hoc signed; plans for it removed, its finished code kept unused; ADR-0016, T-114).

## Appendix A: The original prompt, word for word

Sent by the user on 2026-11-14 as a paste. Only the surrounding paste tags were removed.

~~~~~text
# Claude Code Prompt — Build "clipAny" (a production-grade macOS clipboard manager)

> Paste everything below the line into Claude Code, started in an **empty folder** that will become the clipAny repository.

---

## 0. Mission

Build **clipAny**, a production-grade, keyboard-first clipboard history manager for **macOS on Apple Silicon (arm64)**. It should match the features of Maccy (https://maccy.app/, open source at https://github.com/p0deje/Maccy) and improve on them where it makes sense.

clipAny is an **original clean-room implementation**:
- Study Maccy's **public website, README, docs and release notes** to learn its features and behaviour.
- **Do not copy** Maccy's source code, icons, artwork, name, strings or branding. Write all code and assets from scratch.
- Product name is `clipAny`, bundle id `com.clipany.app` (keep it in one config constant so it is easy to change).

You (the main Claude Code session) are the **Coordinator Agent**. You run a multi-agent pipeline with sub-agents and quality gates, as described below. Do not skip a gate.

---

## 1. Global rules (all agents)

1. **Best practices always.** Clean architecture, SOLID, small focused types, dependency injection, protocols at module boundaries, no force-unwraps in production code, no singletons except thin app-level composition roots, structured logging (`os.Logger`), no `print`.
2. **Tech stack (do not change without writing down why in an ADR):**
   - Swift 6 language mode with strict concurrency checking; `@MainActor` for UI; actors for shared mutable state.
   - SwiftUI for UI, with AppKit where SwiftUI cannot do the job (`NSStatusItem`, `NSPanel`, `NSPasteboard`, `CGEvent`).
   - Minimum macOS 14 (Sonoma). Build target `arm64` only (`ARCHS = arm64`).
   - Persistence: SwiftData (or GRDB, if the architect justifies it in an ADR).
   - Swift Package Manager for dependencies. Allowed: `sindresorhus/KeyboardShortcuts`, `sindresorhus/LaunchAtLogin-Modern` (or `SMAppService` directly), `sparkle-project/Sparkle`. Any other dependency needs an ADR.
   - Project generation: **XcodeGen** (`project.yml` committed; do not hand-edit `.xcodeproj`) or a pure SPM layout plus an app target.
   - Tooling: SwiftLint and SwiftFormat with committed configs; zero warnings.
   - Tests: Swift Testing / XCTest for unit and integration tests, XCUITest for main flows.
3. **Security and privacy first:**
   - Respect `org.nspasteboard.ConcealedType`, `org.nspasteboard.TransientType` and `org.nspasteboard.AutoGeneratedType`, and never store password-manager copies.
   - No network calls except Sparkle update checks. No analytics or telemetry.
   - Store data in `~/Library/Application Support/clipAny/`. Make it possible to wipe all data.
   - Use the Hardened Runtime. Ask for Accessibility permission only when auto-paste is turned on, and explain why.
4. **Performance budgets:**
   - Popup opens in under 100 ms with 1,000 items.
   - Search updates in under 50 ms per keystroke with 1,000 items.
   - Idle CPU below 1%; resident memory below 80 MB with 1,000 text items.
   - Pasteboard polling uses `changeCount` with a configurable interval (default 500 ms) and must not block the main thread.
5. **Git hygiene:** `git init`, Conventional Commits, one commit per completed task, `.gitignore` for Xcode/SPM. Never commit secrets or signing identities.
6. **Hand-offs are files:** each agent writes its output into `docs/` (paths below), so the Coordinator reviews files instead of chat text.
7. **Accessibility and localization:** VoiceOver labels on all controls; every user-facing string goes through String Catalogs (`Localizable.xcstrings`), English first.

---

## 2. Agents to create

Create these sub-agents as files in `.claude/agents/` (YAML frontmatter with `name`, `description`, `tools`; the body is the system prompt). Use the **Agent tool** with the matching `subagent_type` to call them.

| Agent | File | Tools | Responsibility |
|---|---|---|---|
| **Coordinator** | (main session — you) | all | Sends tasks to the other agents, reviews their output against the gate checklists, runs the retry loop, keeps `docs/STATUS.md`, runs final verification |
| **info-gatherer** | `.claude/agents/info-gatherer.md` | WebFetch, WebSearch, Read, Write | Researches Maccy's features, shortcuts, settings and edge cases from public sources and writes the requirements spec |
| **architect** | `.claude/agents/architect.md` | Read, Write, Glob, Grep | Turns the requirements into architecture, ADRs and a module/task breakdown |
| **task-executor** | `.claude/agents/task-executor.md` | Read, Write, Edit, Bash, Glob, Grep | Implements tasks, writes tests, builds, runs lint and tests, commits |

### 2.1 Coordinator review loop (applies to every hand-off)

```
attempt = 1
loop:
    response = call_agent(agent, request + previous_feedback)
    review   = check response against that stage's GATE CHECKLIST
    if review passes:
        log PASS in docs/STATUS.md
        forward response to the next agent
        break
    else if attempt < 3:
        feedback = numbered list of concrete defects:
                   what is missing or wrong, where, and the expected fix
        attempt += 1
        send the feedback back to the SAME agent and repeat
    else:
        log FAIL with the unresolved defects in docs/STATUS.md
        STOP and ask the human, listing the defects; do not move on silently
```

Rules for the loop:
- Feedback must be specific and actionable, for example "F-12 'Paste without formatting' has no acceptance criteria", not "improve quality".
- On a retry, the agent fixes only the defects that were listed and keeps the work that already passed.
- Record each attempt in `docs/STATUS.md`: stage, attempt number, PASS/FAIL, defects found, timestamp.

---

## 3. Pipeline

### Stage 1 — Coordinator → info-gatherer

**Request:** Research Maccy thoroughly (website, GitHub README, wiki and docs, releases/changelog, App Store listing, open issues for edge cases). Write `docs/01-requirements.md` containing:

1. Product overview and target users.
2. **Feature inventory**: a table with ID (`F-01`…), feature, description, default keyboard shortcut, default setting value, source URL, and priority (P0 = MVP parity, P1 = full parity, P2 = clipAny improvement).
3. Functional requirements written as user stories, each with Given/When/Then acceptance criteria.
4. Non-functional requirements: performance, privacy, security, accessibility, localization, distribution.
5. Every Preferences/Settings option, grouped by tab, with its default value.
6. Edge cases: huge copies, images, files, rich text, concealed/transient types, multiple identical copies, sleep/wake, multiple displays, full-screen apps, Secure Input mode.
7. Open questions and assumptions.

At a minimum the inventory must cover these (check each against the sources and add anything else you find):
- A menu bar app that records clipboard history: plain text, rich text (RTF/HTML), images, file URLs and colours.
- A global hotkey to open the popup (default ⇧⌘C), customizable, plus an optional second hotkey for "paste previous item".
- A popup near the cursor / menu bar icon / screen centre / last position (a setting).
- Type-to-search with **exact, fuzzy, regex and mixed** modes and highlighted matches.
- Keyboard navigation: ↑/↓, ⌘1…⌘9 quick select, ↩ copy, ⌥↩ paste, ⌥⇧↩ paste without formatting, ⌥⌫ delete item, ⌥P pin/unpin, ⌘, preferences, Esc close.
- Pinned items: shown at the top or bottom, with their own shortcut letters, kept when history is cleared; ability to rename/edit a pin.
- Preview of an item (full text, image thumbnail, source app, copy time, number of copies).
- Auto-paste into the frontmost app (needs Accessibility permission).
- History size limit, sort order (last copied / first copied / most copied), de-duplication.
- Ignore rules: by app (bundle id), by pasteboard type, by regex; option to ignore everything temporarily (for example ⌥-click on the menu bar icon); skip concealed/transient types.
- Clear history (all / unpinned), clear on quit, clear system clipboard.
- Appearance: show/hide the menu bar icon, icon style, popup width/height, number of visible items, text truncation, image height, show source app icon, show "special" symbols for whitespace.
- Launch at login, update checks (Sparkle), localization.
- clipAny improvements (P2) the researcher suggests, e.g. iCloud-free export/import of history as JSON, per-item expiry, a snippet-like "favorites" group. Keep these in P2 so they never block parity.

**GATE 1 checklist (Coordinator):**
- [ ] Every feature in the list above appears, or is explicitly marked "not present in Maccy" with a source.
- [ ] Every feature has an ID, priority, source URL and testable acceptance criteria.
- [ ] Default shortcuts and settings values are listed.
- [ ] Privacy and edge-case sections are complete.
- [ ] Nothing is invented without being labelled as an assumption or P2.
- [ ] No copied text from Maccy's code or long verbatim passages from its docs (summaries only).

### Stage 2 — Coordinator → architect (input: approved `docs/01-requirements.md`)

**Request:** Design clipAny and write:

- `docs/02-architecture.md`:
  - Context and container diagrams (Mermaid).
  - Module/layer breakdown, for example:
    `App` (composition root, lifecycle) · `ClipboardMonitor` (pasteboard polling, type extraction, filters) · `HistoryStore` (persistence, de-dup, limits, sorting) · `Search` (exact/fuzzy/regex/mixed engines behind one protocol) · `PopupUI` (NSPanel + SwiftUI list, keyboard handling) · `MenuBar` (NSStatusItem) · `Hotkeys` · `Paster` (copy, auto-paste via CGEvent, plain-text paste) · `Permissions` (Accessibility onboarding) · `Settings` (typed settings model + Settings window tabs) · `Updates` (Sparkle) · `Shared/Utilities`.
  - Data model (entities, fields, indexes, migrations strategy).
  - Concurrency model (which actor owns what), error-handling strategy, logging categories.
  - Security/privacy design, sandboxing decision (auto-paste needs Accessibility, so recommend direct distribution with Developer ID + notarization, non-sandboxed; document the trade-off), and the entitlements list.
  - Testing strategy (unit / integration / UI / performance) with coverage targets: **≥ 80% on core modules** (`ClipboardMonitor`, `HistoryStore`, `Search`, `Paster` logic).
  - Build, CI (GitHub Actions on `macos-14` arm64: lint → build → test), signing, notarization, DMG packaging, and Sparkle appcast release pipeline.
- `docs/adr/NNNN-title.md` for every significant decision (storage, project generation, sandboxing, dependencies, search algorithm).
- `docs/03-tasks.md`: an ordered backlog of **module tasks** grouped into milestones (M0 scaffold & CI → M1 P0 core → M2 P1 parity → M3 polish/perf/a11y/l10n → M4 release pipeline → M5 P2 extras). Each task has:
  - ID (`T-001`…), title, module, the feature IDs it covers (`F-xx`), dependencies, files to create/change, a short implementation outline, **Definition of Done** (acceptance criteria + tests that must exist + lint clean + build green), and size (S/M/L; split anything larger than L).
- `docs/traceability.md`: a matrix of **every F-ID → T-IDs → test names** (tests are filled in later by the executor).

**GATE 2 checklist (Coordinator):**
- [ ] Every F-ID in requirements maps to at least one T-ID (no orphan features), and every T-ID maps to an F-ID or an infrastructure need (no orphan tasks).
- [ ] The dependency graph has no cycles, and M0 can start with no prerequisites.
- [ ] Modules communicate through protocols; UI does not touch persistence directly.
- [ ] The concurrency model is compatible with Swift 6 strict concurrency.
- [ ] Privacy rules (concealed types, no telemetry) have explicit tasks and tests.
- [ ] Performance budgets have explicit performance tests.
- [ ] Every task has a Definition of Done that can be checked.

### Stage 3 — Coordinator → task-executor (input: approved architecture + tasks)

Send tasks **one milestone at a time**, in dependency order. For each task the executor must:

1. Read the task, its F-IDs and acceptance criteria.
2. Write the tests first where practical (TDD), then the implementation.
3. Run and pass, with zero warnings:
   ```bash
   xcodegen generate
   swiftlint --strict
   swiftformat --lint .
   xcodebuild -scheme clipAny -destination 'platform=macOS,arch=arm64' build test
   ```
4. Update `docs/traceability.md` with the test names, and tick the task in `docs/03-tasks.md`.
5. Commit with a Conventional Commit message that references the T-ID.
6. Return a short report: task ID, files changed, tests added, command outputs (pass/fail counts), anything deferred, and why.

**GATE 3 checklist (Coordinator, per task and again per milestone):**
- [ ] Build, lint and tests actually pass; re-run the commands yourself instead of trusting the report.
- [ ] Every acceptance criterion of the linked F-IDs is met and covered by a test.
- [ ] No TODO/FIXME left without a linked task, no force-unwraps, no `print`, no disabled lint rules without justification.
- [ ] Code follows the architecture (module boundaries, actors, DI).
- [ ] Commit exists and the traceability matrix is updated.
- [ ] For UI tasks: launch the app and check the behaviour manually (screenshot the popup and settings window), including light and dark mode.

Failing tasks go back to the executor with a defect list (max 3 attempts, then escalate to the human).

### Stage 4 — Final verification (Coordinator)

When all milestones pass, do a complete **parity audit** and write `docs/04-final-report.md`:

1. **Traceability audit:** every F-ID → implemented → tested → PASS. List any gaps.
2. **Parity table:** Maccy feature vs clipAny status (Done / Partial / Not done / Improved), with notes.
3. **Clean build from scratch:** fresh clone → `xcodegen generate` → build → full test suite → archive a Release build for arm64. Confirm with `lipo -info` that the binary is arm64.
4. **Manual smoke test script** (run it and record the results): first launch and onboarding, copy text/image/file/RTF, open popup by hotkey, search in all 4 modes, ⌘1–9, pin/unpin, delete, paste, paste without formatting, auto-paste permission flow, ignore app/regex/concealed type (test with a password manager-style concealed copy), clear history, clear on quit, launch at login, settings persistence after relaunch, multiple displays, sleep/wake.
5. **Performance results** compared with the budgets in §1.4 (from the performance tests and Instruments if needed).
6. **Security review:** entitlements, hardened runtime, no network except Sparkle, data location, data wipe.
7. **Release readiness:** README (features, install, shortcuts, build from source, privacy statement), LICENSE, CHANGELOG, CONTRIBUTING, app icon (original), signing/notarization/DMG/Sparkle steps documented (use placeholders for the Team ID and keys; never invent or commit real ones).
8. A list of known limitations and recommended next steps.

Only declare the project done when the final report has **no unresolved P0/P1 gaps**. Otherwise, loop the gaps back through Stage 3 (still max 3 attempts per defect) or escalate to the human.

---

## 4. Expected repository layout (the architect may refine it)

```
clipAny/
├── .claude/agents/{info-gatherer,architect,task-executor}.md
├── .github/workflows/ci.yml
├── project.yml                # XcodeGen
├── .swiftlint.yml  .swiftformat
├── Sources/
│   ├── App/  ClipboardMonitor/  HistoryStore/  Search/  Paster/
│   ├── PopupUI/  MenuBar/  Hotkeys/  Permissions/  Settings/  Updates/  Shared/
│   └── Resources/ (Assets.xcassets, Localizable.xcstrings, Info.plist, clipAny.entitlements)
├── Tests/  (UnitTests/, IntegrationTests/, UITests/, PerformanceTests/)
├── scripts/ (bootstrap.sh, release.sh, notarize.sh)
└── docs/
    ├── 01-requirements.md  02-architecture.md  03-tasks.md
    ├── traceability.md  STATUS.md  04-final-report.md
    └── adr/
```

---

## 5. How to start

1. Create `docs/STATUS.md` and the three agent files in `.claude/agents/`.
2. Show me (the human) the agent definitions and a one-paragraph plan, then begin Stage 1 straight away. Do not wait for approval unless something is blocked.
3. After every gate, post a one-line status: `Stage N — attempt k — PASS/FAIL — next step`.
4. Ask me only when you are blocked: a gate failed 3 times, signing credentials are needed, or a product decision isn't covered by this prompt.
~~~~~
