# ADR-0016: Distribution through the clipAny website and GitHub Releases

- **Status:** Accepted, 2026-11-26 (maintainer's decisions).
- **Requirements weighed:** NFR-17 (distribution), NFR-12 (Hardened Runtime), NFR-08 (no network except Sparkle), F-55 (updates), §1 (distribution).
- **Related:** [ADR-0003](0003-sandboxing-and-distribution.md) (Developer ID, notarization, Hardened Runtime), [ADR-0004](0004-third-party-dependencies.md) (Sparkle), [ADR-0015](0015-mac-app-store-distribution.md) (Mac App Store, withdrawn 2026-11-26).

## Context

ADR-0015 was withdrawn, so clipAny ships only as a download. The maintainer wants it offered on a website called clipAny, a separate project made later. The repository will be public on GitHub under the MIT licence. The release pipeline (T-086 to T-089) already builds the DMG and ZIP, attaches them to a draft GitHub Release, and publishes the Sparkle appcast to the `gh-pages` branch after an approval.

The maintainer has decided not to use an Apple Developer ID: there is no Apple Developer Program membership and none is planned. Without one, nothing can be signed with a Developer ID certificate or notarized. An ad-hoc signed build with the Hardened Runtime can't load Sparkle, because library validation needs a Team ID (seen in T-086).

## Decision

1. **Files of record.** Each version's DMG and ZIP, with their `.sha256`, are assets of that version's GitHub Release. The clipAny website offers the same files, either by linking to the Release assets or by hosting copies with the same SHA-256.
2. **Sparkle enclosures** point at the GitHub Release assets (`CLIPANY_DOWNLOAD_URL_PREFIX` in `release.yml`, unchanged).
3. **Appcast host: GitHub Pages** (the `gh-pages` branch, as `release.yml` does). Until the website's domain exists, the URL is the repository's `github.io` address. Once the domain exists, a subdomain of it can be pointed at the same Pages site. The URL in use at the first public release is final (release checklist S-9). Changing it later needs a release that moves the feed.
4. **Placeholders until the site exists, HTTPS only:**
   - website: `https://clipany.example.invalid/` (README and docs)
   - appcast: `https://updates.example.invalid/appcast.xml` (`project.yml`, unchanged)

   **Replaced (2026-12-01, S-9, the maintainer's decision):** website `https://clipany.binarycodelab.com/`; appcast `https://kaikobud.github.io/clipAny/appcast.xml` (the repository's GitHub Pages address, final).

   Non-HTTPS feeds and downloads are already rejected (`SparkleConfigTests`, `make-appcast.sh`).
5. **The appcast URL is final before the first public release,** because every installed copy has it built in (`SUFeedURL`).
6. **The website is not part of this repository.** No website code lives here.
7. **Signing: ad hoc, not notarized; no Apple Developer ID** (maintainer's decision, 2026-11-26).
   - Releases are signed ad hoc (Apple Silicon needs at least that) and are not notarized.
   - They keep the Hardened Runtime and add exactly one entitlement, `com.apple.security.cs.disable-library-validation`, so that they can load Sparkle. The Developer ID entitlements file stays empty.
   - Users see two things:
     - macOS blocks the first launch until the user allows it in System Settings › Privacy & Security (Open Anyway).
     - After every update, the Accessibility permission has to be granted again (the README says how).
   - Updates are still checked with Sparkle's EdDSA signature.
   - T-114 builds this route.
   - No enrolment is planned and no task depends on one. The Developer ID code of T-085 to T-087 (Developer ID modes of `build-release.sh` and `verify-signature.sh`, `notarize.sh`, `ExportOptions.plist`) stays in the repository, unused, with its self-tests still in `make ci`. A new ADR would bring it back into use.

## Consequences

- NFR-17 describes the ad-hoc release and names the website and GitHub Releases.
- ADR-0003's Developer ID route is not used for releases.
- New release-checklist row S-9: replace the placeholders. Rows that need a Developer ID are marked "not used".
- README (T-105) links to the website placeholder and explains Open Anyway and granting Accessibility again after an update.
- T-114 is added (M4).

## Alternatives considered

- **Website only, no GitHub Release assets.** The pipeline already makes Releases, and users of a public repository look for them there.
- **Appcast on the website or as a GitHub Release asset.** Both need a change to `release.yml`; the website doesn't exist yet.
- **Developer ID and notarization.** No warning at first launch and the Accessibility permission survives updates, but it needs a paid Apple Developer Program membership, which the maintainer declined.
- **Ad hoc without the Hardened Runtime.** Loads Sparkle without an entitlement, but drops the runtime's other protections (NFR-12).
- **Homebrew cask.** Possible later. Not now.
