# Mac App Store: plan, tasks and the maintainer's steps

> **Shelved 2026-11-26.** The maintainer decided against the Mac App Store for now, and ADR-0015 was withdrawn. This plan is kept for reference only. Nothing in it is in the backlog: T-106 to T-110 were removed, and T-111 continues on its own in M5. Don't follow its steps unless a new ADR reopens the App Store.

Proposed 2026-11-26; **accepted the same day** with the maintainer's decisions (§4, ADR-0015). The research and the reasons are in [ADR-0015](adr/0015-mac-app-store-distribution.md), with each finding tagged by how sure it is. Nothing here is built yet. The tasks are in [docs/03-tasks.md](03-tasks.md), milestone M6; the full texts there replace the summary in §2.

## 1. What changes, file by file

| File | Change |
|---|---|
| `project.yml` | A second app target, or a configuration, for the App Store build: its own entitlements file, no `ClipUpdates`/Sparkle dependency, Swift condition `CLIPANY_APP_STORE`, `ITSAppUsesNonExemptEncryption = NO`, no `SU…` keys. Release signing for it: `Apple Distribution`, manual, profile name from a build setting (placeholder) |
| `App/clipAny-AppStore.entitlements` | New. `com.apple.security.app-sandbox` and `com.apple.security.files.user-selected.read-write`, nothing else |
| `App/clipAny.entitlements` | Unchanged (Developer ID build, empty) |
| `scripts/build-release.sh` | `--app-store`: `clean archive` of the App Store target, then `-exportArchive` with an `app-store-connect` export options file. The result is a `.pkg` signed with Mac Installer Distribution. `--dry-run` for it builds unsigned and checks the bundle. No ZIP, DMG or appcast for this route |
| `scripts/ExportOptions-AppStore.plist` | New: method `app-store-connect`, manual signing, the profile name and the installer identity as placeholders |
| `scripts/verify-signature.sh` | An App Store mode: exactly the two entitlements, no `get-task-allow`, an embedded provisioning profile whose team matches, no Sparkle inside the bundle, the `.pkg` signed with an installer identity. The Developer ID mode is unchanged |
| `scripts/notarize.sh` | Not used for the App Store route (App Review replaces notarization). Unchanged for the Developer ID build |
| `scripts/make-appcast.sh` | Developer ID build only. The App Store route never calls it |
| `.github/workflows/release.yml` | A `channel` input (`developer-id`, `app-store`, or both). For `app-store`: build and verify the `.pkg`, upload with an App Store Connect API key (`xcrun altool --upload-package` or Transporter; to confirm). Secrets by name only: `APPLE_DISTRIBUTION_P12`, `MAC_INSTALLER_P12`, `P12_PASSWORD`, `APPSTORE_PROFILE`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_PRIVATE_KEY` |
| `docs/release-checklist.md` | New rows: sandboxed smoke test, first upload by hand from Xcode, TestFlight install, review notes, privacy answers, screenshots. Rows that are only for the Developer ID build say so |
| `scripts/check-module-deps.sh` | The App Store target never links Sparkle or `ClipUpdates` |
| `Kit/S/ClipPermissions/` | PostEvent preflight and request instead of the AX functions (both builds) |
| `docs/01-requirements.md`, `docs/02-architecture.md`, ADR-0003/0004/0014, `docs/storage-guide.md` | As listed under Consequences in ADR-0015 |

## 2. Proposed tasks

Added to docs/03-tasks.md on 2026-11-26 as milestone M6: Mac App Store. T-107 also adds a build switch that leaves auto-paste out of the App Store build (decision 2), and T-110 writes the privacy policy and support pages as files (decision 7). **None of them blocks T-098 to T-100.** T-097 and T-100 need only one rule, true in both builds: use the save and open panels, and keep no paths or bookmarks.

| Task | What | Depends on | Gate |
|---|---|---|---|
| T-106 | App Store build flavour: target, entitlements, no Sparkle, Updates section hidden, `ITSAppUsesNonExemptEncryption`. Tests: the entitlements of both builds, the App Store build links no Sparkle, no network API in it | T-085, T-072 | `make ci`, UI suite |
| T-107 | Paste permission through PostEvent (`CGPreflightPostEventAccess`, `CGRequestPostEventAccess`) in both builds, still one prompt site (ADR-0014 updated). Tests with injected functions, as today. Manual: real grant on a sandboxed build | T-039, T-106 | `make ci`, UI suite, explainer screenshots |
| T-108 | Sandbox behaviour: data in the container (AppPaths, Erase all data, NFR-09, storage guide, R-7), conflict names without `com.apple.symbolichotkeys`, the missing-file badge, the panels of T-097, T-100 and the Ignore tab, launch at login, App Intents, notifications. A sandboxed Debug variant and a written smoke test | T-106, T-097, T-100 | `make ci`, UI suite, manual smoke test (checklist) |
| T-109 | App Store release route: `build-release.sh --app-store`, `verify-signature.sh` App Store mode, `release.yml` channel, export options, checklist rows. Placeholders only | T-106, T-089 | `make ci` (dry run in `release-dry-run`) |
| T-110 | App Store listing material: privacy policy text, privacy answers ("Data Not Collected"), `PrivacyInfo.xcprivacy`, description, keywords, review notes explaining auto-paste and the permission, screenshots from seeded data, window only | T-105, T-106 | review of the text; screenshots light and dark |
| T-111 | Clipboard privacy (`NSPasteboard.accessBehavior`, macOS 15.4+), both builds: read the state, explain it once, handle "deny" (pause recording with a notice) without crashing or looping. Tests with an injected state | T-021 | `make ci`, UI suite |

**Order:** T-111 can run any time after the next five tasks. It matters for both builds, so I'd do it before M6. Then T-106 → T-107 → T-109 → T-108 → T-110. T-108 waits for T-097 and T-100.

## 3. App Store material and review risks

- **Privacy label.** Apple counts data as collected only when it leaves the device and is kept longer than needed to serve a request; data processed only on the device isn't collected. clipAny sends nothing anywhere, so the answer would be "Data Not Collected".
- **Privacy policy.** A privacy policy URL is needed in App Store Connect (5.1.1(i), from a summary of the guidelines page; wording not confirmed). It needs a public web page: where is the maintainer's decision.
- **Privacy manifest.** Secondary sources say macOS apps don't have to declare required-reason APIs. **Unconfirmed.** Proposal: ship a `PrivacyInfo.xcprivacy` anyway (UserDefaults CA92.1, and the file-timestamp, disk-space or boot-time reasons the code actually uses, found by a scan in T-110).
- **Icon and screenshots.** The icon comes from T-105. Screenshots come from seeded fake data, never the maintainer's clipboard. The exact screenshot sizes App Store Connect accepts are to be confirmed there.
- **Review risks:**
  1. **Auto-paste under 2.4.5 (high).** Clipboard managers using `CGEvent.post` were rejected in 2026, unresolved (ADR-0015). Mitigation: auto-paste stays off by default, the review notes explain the permission and how to try it, and a fallback build without auto-paste is ready if needed.
  2. **4.1 copycats (medium).** The listing, name, icon and screenshots must be clipAny's own and must not mention any other app.
  3. **2.4.5(iii) login (low).** Off by default, turned on only by the user.
  4. **5.1 privacy (low).** Content never leaves the Mac; the review notes say so.
  5. **2.5.1 public APIs (low).** `CopySymbolicHotKeys` (Carbon) is public but old; to be confirmed in T-108.

## 4. The maintainer's decisions (answered 2026-11-26)

**Answers:** 1. both builds; 2. appeal once, then ship the App Store build without auto-paste; 3. free; 4. individual; 5. `com.clipany.app`, shared by both builds; 6. clipAny; 7. files in the repository with a placeholder URL, published later by the maintainer; 8. all rights reserved. The questions as they were asked:

1. **App Store only, or App Store plus a Developer ID build?** Recommended: both (ADR-0015, decision 1).
2. **If App Review refuses auto-paste:** ship the App Store build without it (copy only, the user presses ⌘V), or appeal first? Recommended: appeal once with the review notes, then ship without it.
3. **Free or paid.** Paid needs the Paid Apps Agreement, tax and banking in App Store Connect.
4. **Membership as an individual or an organization.** The seller name shown on the App Store is your legal name or the organization's; an organization needs a D-U-N-S number.
5. **The bundle id** `com.clipany.app` (registered in your account; must be unique on the App Store), **and whether both builds share it.** Sharing is allowed; the two builds keep separate data folders anyway.
6. **The app name** "clipAny": it must be free in App Store Connect when you create the record.
7. **Where the privacy policy and support pages live.** "No GitHub for now" rules out GitHub Pages.
8. **The licence (T-105):** it affects what CONTRIBUTING says, not whether the app can be on the App Store, unless GPL is chosen.

## 5. What the maintainer does, step by step

None of these steps needs anything pasted into this conversation. Private keys, `.p12` files, passwords and API keys stay on your Mac or in GitHub secrets, never in the repository and never in chat. The repository keeps placeholders only (`CLIPANY_TEAM_ID`, profile name, identity names).

1. **Apple Account.** Turn on two-factor authentication for the Apple Account you'll use.
2. **Join the Apple Developer Program** (paid yearly) at developer.apple.com/programs/enroll, as an **individual** (decision 4). The seller name on the App Store will be your legal name.
3. **Accept the agreements.** In the developer account, accept the Program License Agreement. clipAny is free (decision 3), so the Paid Apps Agreement, tax and banking aren't needed.
4. **Note your Team ID** (developer.apple.com/account › Membership details). It isn't secret, but it stays out of the repository. Later it goes into a local environment variable `CLIPANY_TEAM_ID` and a GitHub secret.
5. **Register the App ID.** Certificates, Identifiers & Profiles › Identifiers › +: App IDs, App, explicit bundle id (decision 5). No extra capabilities are needed: App Sandbox isn't a portal capability.
6. **Create the certificates** in Xcode › Settings › Accounts › your team › Manage Certificates › +:
   - **Apple Distribution** (signs the App Store app)
   - **Mac Installer Distribution** (signs the `.pkg`)
   - **Developer ID Application** (signs the Developer ID build, which you're keeping: decision 1)

   The private keys stay in your login keychain. Back them up with Keychain Access › Export as a password-protected `.p12`, kept offline (not in the repository, not in cloud folders the repository syncs with).
7. **Create the provisioning profile.** Profiles › +: Distribution › Mac App Store Connect, your App ID, your Apple Distribution certificate. Download it and keep it outside the repository. Tell me only the **profile's name** (not the file) if you want it in a local, git-ignored settings file.
8. **Create the app record** in App Store Connect › Apps › + › New App: platform macOS, name **clipAny** (decision 6; if it's taken, tell me), primary language English (U.S.), the bundle id `com.clipany.app` from the list, a SKU of your choice. Price: free.
9. **Later: publish the privacy policy and support pages.** T-110 writes them as files in `docs/app-store/` (decision 7). When you've put them on a web page of your choice, enter their URLs in the app record and tell me the URLs (they're public) so the placeholders can be replaced.
10. **Later, for automated uploads:** App Store Connect › Users and Access › Integrations › App Store Connect API › Team Keys. Create a key with the App Manager role and download the `.p8` (it downloads only once). It goes into GitHub secrets only, when a remote exists.
11. **First upload, by hand:** when T-106 to T-109 are done, archive in Xcode and use Organizer › Distribute App › App Store Connect, then install from TestFlight to try the sandboxed build. I'll write the exact steps into the release checklist.

Tell me "done" after each step, or ask; I don't need any of the values.
