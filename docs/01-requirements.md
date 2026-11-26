# clipAny: Requirements Specification

Stage 1 (info-gatherer), attempt 2. Research date: 2026-11-14. Reference product: Maccy 2.8.0 (latest release at the time of research).

> **Clean-room note.** Everything about Maccy below comes from public, user-facing material: the website, README, the `docs/` folder, release notes, the App Store listing and GitHub issues. No Maccy source files were opened. All descriptions are paraphrased. Where Maccy's public material gives no default value, the value is labelled **ASSUMPTION** and is a clipAny proposal, not a parity claim. Maccy has **no GitHub wiki**: the repository shows no Wiki tab, and its `docs/` folder holds a single page, about password-field shortcuts.

Source keys used throughout (full list in §8):

| Key | URL | Covers |
|---|---|---|
| SITE | https://maccy.app/ | Website |
| README | https://github.com/p0deje/Maccy | README (usage, advanced settings, FAQ) |
| PWDOC | https://github.com/p0deje/Maccy/blob/master/docs/keyboard-shortcut-password-fields.md | Shortcuts in password fields |
| AS | https://apps.apple.com/us/app/maccy/id1527619437 | App Store listing |
| R1 | https://github.com/p0deje/Maccy/releases | Releases 2.3.0 – 2.8.0 |
| R2 | https://github.com/p0deje/Maccy/releases?page=2 | Releases 2.0.0.beta.11 – 2.2.1 (incl. 2.0.0) |
| R3 | https://github.com/p0deje/Maccy/releases?page=3 | Releases 2.0.0.beta.1 – beta.10 |
| R4 | https://github.com/p0deje/Maccy/releases?page=4 | Releases 0.27.1 – 1.0.0 |
| R5 | https://github.com/p0deje/Maccy/releases?page=5 | Releases 0.23.0 – 0.27.0 |
| R6 | https://github.com/p0deje/Maccy/releases?page=6 | Releases 0.18.1 – 0.22.2 |
| R7 | https://github.com/p0deje/Maccy/releases?page=7 | Releases 0.11.0 – 0.18.0 |
| R8 | https://github.com/p0deje/Maccy/releases?page=8 | Releases 0.5.0 – 0.10.0 |
| R9 | https://github.com/p0deje/Maccy/releases?page=9 | Releases 0.3.0 – 0.4.1 |
| I#n | https://github.com/p0deje/Maccy/issues/n | GitHub issue n |

In the tables below, source cells are written as links, e.g. [R4 0.30.0](https://github.com/p0deje/Maccy/releases?page=4) means "release 0.30.0, listed on releases page 4".

---

## 1. Product overview & target users

**clipAny** is a free, keyboard-first clipboard history manager for macOS 14 Sonoma and later on Apple Silicon. It runs as a menu bar app (no Dock icon). It records everything the user copies (plain text, rich text, images, files, colours), and shows the history in a small floating popup opened by a global hotkey. The user types to filter, picks an item with the keyboard and then either copies it back to the clipboard or pastes it straight into the frontmost app. History is stored only on the Mac. There is no telemetry and no network access except for update checks.

clipAny aims for feature parity with Maccy, a popular MIT-licensed clipboard manager. Maccy positions itself as fast, keyboard-driven, private, minimal and native-looking, needs macOS 14+, and is free on GitHub/Homebrew or $9.99 on the App Store ([SITE](https://maccy.app/), [README](https://github.com/p0deje/Maccy), [AS](https://apps.apple.com/us/app/maccy/id1527619437)). clipAny also adds improvements (P2) where Maccy's issue tracker shows real gaps: secure deletion, item size caps, export/import, expiry and snippets.

**Target users**
1. **Developers and technical writers** who move many snippets, commands and URLs between terminal, editor and browser, and want fast search including regex.
2. **Knowledge workers and writers** who reuse text and want to paste without formatting.
3. **Designers** who copy images and colour values and want thumbnails and colour swatches.
4. **Privacy-conscious users** who use password managers and need secrets never to persist.
5. **Keyboard-centric power users** who rarely touch the mouse and want every action on a shortcut.

**Out of scope for v1:** iCloud or any cloud sync, iOS companion, Intel Macs, macOS earlier than 14.

**Distribution** (*changed by human decision of 2026-11-26, ADR-0015; until then App Store sandbox distribution was out of scope*): clipAny ships in two builds from one code base, both named clipAny with the bundle id `com.clipany.app`: a free **Mac App Store build** (sandboxed, updated through the App Store) and a **Developer ID download** (notarized, updated through Sparkle). See NFR-08 and NFR-17.

---

## 2. Feature inventory

Priority: **P0** = MVP parity, **P1** = full parity, **P2** = clipAny improvement. Maccy status: **Present** (documented in a public source), **Not present** (absent, with the source showing that), **Assumption** (behaviour likely but not confirmed in public material).

| ID | Feature | Description | Default shortcut | Default setting value | Source URL | Priority | Maccy status |
|---|---|---|---|---|---|---|---|
| F-01 | Menu bar app & clipboard monitoring | Background menu bar agent. It polls the pasteboard change counter and records each new copy. | — | Check interval 500 ms (Maccy lowered it from 1000 ms in 0.30.0; hidden setting) | [README](https://github.com/p0deje/Maccy), [R4 0.30.0](https://github.com/p0deje/Maccy/releases?page=4) | P0 | Present |
| F-02 | Plain-text capture | Stores plain-text copies. Empty strings are ignored. | — | Enabled | [R8 0.6.0](https://github.com/p0deje/Maccy/releases?page=8), [R2 2.0.1](https://github.com/p0deje/Maccy/releases?page=2) | P0 | Present |
| F-03 | Rich-text capture (RTF/HTML) | Stores RTF and HTML representations alongside the plain text, including pure RTF/HTML copies. Rich data loads lazily. | — | Enabled | [R5 0.25.0, 0.26.5](https://github.com/p0deje/Maccy/releases?page=5) | P0 | Present |
| F-04 | Image capture | Stores PNG, TIFF, JPG and HEIC images (e.g. screenshots) and shows a thumbnail row. | — | Enabled | [R8 0.9.0, 0.10.0](https://github.com/p0deje/Maccy/releases?page=8), [R5 0.23.0](https://github.com/p0deje/Maccy/releases?page=5), [R1 2.3.0](https://github.com/p0deje/Maccy/releases) | P0 | Present |
| F-05 | File-URL capture | Stores copied Finder files, including multi-file copies, as file URLs. They paste back as files. | — | Enabled | [R7 0.11.0](https://github.com/p0deje/Maccy/releases?page=7), [R4 0.30.0](https://github.com/p0deje/Maccy/releases?page=4), [R1 2.3.0](https://github.com/p0deje/Maccy/releases) | P0 | Present |
| F-06 | Colours | Maccy shows a colour swatch next to HEX-code text (toggleable since 2.7.0). Capturing native colour pasteboard data (e.g. from a colour picker) is **not documented** for Maccy. clipAny does both. | — | HEX swatch on | [R8 0.5.0](https://github.com/p0deje/Maccy/releases?page=8), [R1 2.4.0, 2.7.0](https://github.com/p0deje/Maccy/releases) | P1 (swatch) / P2 (native colour type) | Present (HEX) / Assumption (native colour) |
| F-07 | Saved content-type filter | Lets the user choose which kinds are stored: Text, Images, Files. | — | All three on (**ASSUMPTION**) | [R6 0.20.0](https://github.com/p0deje/Maccy/releases?page=6), [R2 2.2.0](https://github.com/p0deje/Maccy/releases?page=2) | P1 | Present |
| F-08 | Global popup hotkey | Opens the history popup from any app. Customizable. Pressing it again closes the popup. | ⇧⌘C | ⇧⌘C | [README](https://github.com/p0deje/Maccy), [R8 0.6.0](https://github.com/p0deje/Maccy/releases?page=8), [R7 0.13.0](https://github.com/p0deje/Maccy/releases?page=7) | P0 | Present |
| F-09 | History cycling | Hold the popup hotkey's modifiers, tap the letter key repeatedly to move down the list, and release the modifiers to select. | Hold ⇧⌘, tap C | On | [R1 2.4.0, 2.5.0](https://github.com/p0deje/Maccy/releases) | P1 | Present |
| F-10 | "Paste previous item" second hotkey | A separate global hotkey that pastes history item #2 directly, without opening the popup. | Unassigned (**ASSUMPTION**; proposal ⌥⇧⌘V) | Off | Not present: [I#1215](https://github.com/p0deje/Maccy/issues/1215) (maintainer pointed to Shortcuts.app instead) | P2 | Not present |
| F-11 | Popup position | Where the popup appears: mouse cursor, menu bar icon, centre of active window, screen centre, or last position. | — | Cursor | [R8 0.10.0](https://github.com/p0deje/Maccy/releases?page=8), [R5 0.24.0](https://github.com/p0deje/Maccy/releases?page=5), [R2 2.0.0](https://github.com/p0deje/Maccy/releases?page=2), [I#1019](https://github.com/p0deje/Maccy/issues/1019) | P0 | Present |
| F-12 | Display selection & on-screen clamping | For screen-centre and last-position modes, choose a display ("active screen" or a specific display). The popup always stays fully on one screen. | — | Active screen | [R5 0.26.0](https://github.com/p0deje/Maccy/releases?page=5), [I#1019](https://github.com/p0deje/Maccy/issues/1019), [R1 2.7.0](https://github.com/p0deje/Maccy/releases) | P1 | Present |
| F-13 | Open from menu bar icon | Clicking the menu bar icon opens the same popup. | Click | — | [README](https://github.com/p0deje/Maccy) | P0 | Present |
| F-14 | Type-to-search | Typing while the popup is open filters the list over the full item text, case-insensitively. | Any printable key | Exact mode | [SITE](https://maccy.app/), [README](https://github.com/p0deje/Maccy), [R8 0.6.0](https://github.com/p0deje/Maccy/releases?page=8) | P0 | Present |
| F-15 | Search modes | Exact, Fuzzy, Regular expression, Mixed (exact first, then fuzzy, then regex if there are no results). | — | Exact (Maccy shipped fuzzy off by default in 0.5.0; current default not stated, so **ASSUMPTION**) | [R5 0.26.0](https://github.com/p0deje/Maccy/releases?page=5), [R8 0.5.0](https://github.com/p0deje/Maccy/releases?page=8), [I#1365](https://github.com/p0deje/Maccy/issues/1365) | P1 | Present |
| F-16 | Highlight matches | Highlights the matched characters in results. Styles: bold, italic, underline, colour (yellow, Safari-like). | — | Bold (**ASSUMPTION**; bold was the original style) | [R6 0.21.0](https://github.com/p0deje/Maccy/releases?page=6), [R4 0.30.0](https://github.com/p0deje/Maccy/releases?page=4), [R2 2.0.0](https://github.com/p0deje/Maccy/releases?page=2) | P1 | Present |
| F-17 | Search-field behaviour | Search field shown always or only while typing. Emacs-style editing: ⌃W deletes a word, ⌃H a character, ⌃U clears, ⌘⌫ clears the query. ⌘V pastes into the field. IME input is supported. | ⌃W, ⌃H, ⌃U, ⌘⌫ | Visibility: Always | [R2 2.1.0](https://github.com/p0deje/Maccy/releases?page=2), [R7 0.17.0](https://github.com/p0deje/Maccy/releases?page=7), [R9 0.3.6](https://github.com/p0deje/Maccy/releases?page=9), [R6 0.18.2, 0.21.0](https://github.com/p0deje/Maccy/releases?page=6), [R1 2.6.0](https://github.com/p0deje/Maccy/releases) | P1 | Present |
| F-18 | OCR search in images | Recognises text inside image items (language auto-detected), includes it in search, and offers a button to copy it. | — | On (**ASSUMPTION**) | [R1 2.4.0, 2.7.0, 2.8.0](https://github.com/p0deje/Maccy/releases) | P1 | Present |
| F-19 | List navigation | ↑/↓ move the selection, wrapping at the ends. Also ⌃J/⌃K, ⌃N/⌃P, Page Up/Page Down. The first item is pre-selected on open. | ↑ ↓ ⌃J ⌃K ⌃N ⌃P PgUp PgDn | — | [R9 0.3.5, 0.3.6](https://github.com/p0deje/Maccy/releases?page=9), [R6 0.22.1](https://github.com/p0deje/Maccy/releases?page=6), [R7 0.13.0](https://github.com/p0deje/Maccy/releases?page=7), [R1 2.4.0](https://github.com/p0deje/Maccy/releases) | P0 | Present |
| F-20 | Quick select ⌘1…⌘9 | Acts on the n-th visible item: ⌘n copies, ⌥n pastes, ⌥⇧n pastes without formatting. | ⌘1–⌘9 / ⌥1–⌥9 / ⌥⇧1–⌥⇧9 | — | [README](https://github.com/p0deje/Maccy), [R9 0.3.5](https://github.com/p0deje/Maccy/releases?page=9) | P0 | Present |
| F-21 | Copy selected item | ↩ (or click) puts the item on the system clipboard and closes the popup. | ↩ / click | — | [README](https://github.com/p0deje/Maccy) | P0 | Present |
| F-22 | Paste selected item | ⌥↩ (or ⌥-click) copies the item, then pastes it into the previously frontmost app. | ⌥↩ / ⌥-click | — | [README](https://github.com/p0deje/Maccy), [R9 0.4.0](https://github.com/p0deje/Maccy/releases?page=9) | P0 | Present |
| F-23 | Paste without formatting | ⌥⇧↩ (or ⌥⇧-click) pastes only the plain-text representation. File URLs are preserved. A setting makes plain paste the default. | ⌥⇧↩ / ⌥⇧-click | "Always paste without formatting": off (**ASSUMPTION**) | [README](https://github.com/p0deje/Maccy), [R7 0.14.0](https://github.com/p0deje/Maccy/releases?page=7), [R1 2.3.0, 2.7.1](https://github.com/p0deje/Maccy/releases) | P0 | Present |
| F-24 | Paste automatically (auto-paste) | When on, ↩ pastes and ⌥↩ only copies (the roles swap). Needs Accessibility permission, which is requested on first use. | — | Off | [README FAQ](https://github.com/p0deje/Maccy), [R9 0.4.0](https://github.com/p0deje/Maccy/releases?page=9), [R7 0.15.1](https://github.com/p0deje/Maccy/releases?page=7), [R8 0.8.0](https://github.com/p0deje/Maccy/releases?page=8) | P0 | Present |
| F-25 | Delete item | Removes the selected item from history. The shortcut is customizable. | ⌥⌫ | — | [README](https://github.com/p0deje/Maccy), [R8 0.5.0](https://github.com/p0deje/Maccy/releases?page=8), [R4 0.29.0](https://github.com/p0deje/Maccy/releases?page=4) | P0 | Present |
| F-26 | Pin / unpin | Toggles a pin on the selected item. The shortcut is customizable. | ⌥P | — | [README](https://github.com/p0deje/Maccy), [R8 0.9.0](https://github.com/p0deje/Maccy/releases?page=8), [R4 0.29.0](https://github.com/p0deje/Maccy/releases?page=4) | P0 | Present |
| F-27 | Pin placement | Pinned items go above (top) or below (bottom) the unpinned list, with a separator between the groups. | — | Top | [R7 0.13.0](https://github.com/p0deje/Maccy/releases?page=7), [R1 2.3.0](https://github.com/p0deje/Maccy/releases), [I#1365](https://github.com/p0deje/Maccy/issues/1365) | P1 | Present |
| F-28 | Pin shortcut keys | Each pin gets a random, permanent key, editable or removable, triggered as ⌘+key while the popup is open. Letters A, V, W, Z are disallowed because they clash with ⌘A/⌘V/⌘W/⌘Z (sourced). Symbols `[ ] ; ' . / - = \` are allowed (sourced). The ⌘ modifier is an **ASSUMPTION**: the README only says "random but permanent keyboard shortcut", but the reserved letters match ⌘-shortcuts (paste, close window, undo; R2 2.0.0/2.0.1/2.2.0). | ⌘+pin key (e.g. ⌘K) while the popup is open (**ASSUMPTION**, see description) | Auto-assigned | [README](https://github.com/p0deje/Maccy), [R2 2.0.0, 2.0.1, 2.2.0](https://github.com/p0deje/Maccy/releases?page=2), [R5 0.26.5](https://github.com/p0deje/Maccy/releases?page=5), [R1 2.8.0](https://github.com/p0deje/Maccy/releases) | P1 | Present |
| F-29 | Pin rename / edit / reorder | Pins can have a custom title, editable content, and a drag-and-drop order. | — | — | [R6 0.21.0](https://github.com/p0deje/Maccy/releases?page=6), [R1 2.4.0, 2.8.0](https://github.com/p0deje/Maccy/releases) | P1 | Present |
| F-30 | Pins survive "Clear" | Normal clear removes unpinned items only. Pins are never evicted by the size limit. | (see F-43) | — | [R8 0.10.0](https://github.com/p0deje/Maccy/releases?page=8), [README](https://github.com/p0deje/Maccy) | P0 | Present |
| F-31 | Preview panel | Slide-out preview showing full text (scrollable), an image thumbnail with pixel dimensions and size, source app, first and last copy time, and number of copies. Toggle with ⌃Space. Optional auto-open after a delay. | ⌃Space | Auto-open on. Delay 1500 ms (**ASSUMPTION**: value seen only in a user config in I#1365) | [R1 2.7.0, 2.8.0](https://github.com/p0deje/Maccy/releases), [R7 0.14.0](https://github.com/p0deje/Maccy/releases?page=7), [R5 0.26.0](https://github.com/p0deje/Maccy/releases?page=5), [I#1365](https://github.com/p0deje/Maccy/issues/1365), [I#1021](https://github.com/p0deje/Maccy/issues/1021) | P1 | Present |
| F-32 | Source-app tracking & icon | Records the app each copy came from (honouring the `org.nspasteboard.source` hint). Can show its icon in each row. | — | Row icon: off | [R5 0.23.0, 0.27.0](https://github.com/p0deje/Maccy/releases?page=5), [R2 2.2.0](https://github.com/p0deje/Maccy/releases?page=2), [R1 2.4.0](https://github.com/p0deje/Maccy/releases) | P1 | Present |
| F-33 | Open Preferences | ⌘, opens Settings from the popup, even when the footer is hidden. | ⌘, | — | [README](https://github.com/p0deje/Maccy), [R7 0.11.0](https://github.com/p0deje/Maccy/releases?page=7) | P0 | Present |
| F-34 | Close popup | Esc closes the popup without changing the clipboard. Focus returns to the previous app. | Esc | — | **ASSUMPTION** (standard panel behaviour; not listed in README). Re-pressing the hotkey closes it: [R8 0.6.0](https://github.com/p0deje/Maccy/releases?page=8) | P0 | Assumption |
| F-35 | History size limit | Maximum number of unpinned items. The oldest (by current sort) are evicted first. | — | 200. Range 1–9,999 | [R8 0.6.0](https://github.com/p0deje/Maccy/releases?page=8), [R3 2.0.0.beta.7](https://github.com/p0deje/Maccy/releases?page=3), [R5 0.24.0](https://github.com/p0deje/Maccy/releases?page=5) | P0 | Present |
| F-36 | Sort order | Last copied, first copied, or number of copies. | — | Last copied | [R8 0.9.0](https://github.com/p0deje/Maccy/releases?page=8) | P1 | Present |
| F-37 | De-duplication & copy count | Copying identical content again moves the existing item to the top and increments its copy count. | — | On (always) | [R7 0.14.0](https://github.com/p0deje/Maccy/releases?page=7), [R1 2.4.0, 2.7.0](https://github.com/p0deje/Maccy/releases) | P0 | Present |
| F-38 | Ignore by application | Copies from listed apps (by bundle ID, including apps outside /Applications, and clipAny itself) are not stored. An inverted mode stores only the listed apps. | — | Empty list. Mode: ignore listed | [R6 0.21.0](https://github.com/p0deje/Maccy/releases?page=6), [R5 0.26.0](https://github.com/p0deje/Maccy/releases?page=5), [R1 2.8.0](https://github.com/p0deje/Maccy/releases) | P0 | Present |
| F-39 | Ignore by pasteboard type | Copies carrying a listed type are skipped. Concealed, Transient and AutoGenerated markers are always skipped and cannot be removed. Editable defaults cover common password-manager and snippet-tool markers. | — | See §5 Ignore tab | [README](https://github.com/p0deje/Maccy), [R8 0.9.0, 0.10.0](https://github.com/p0deje/Maccy/releases?page=8) | P0 | Present |
| F-40 | Ignore by regex | Text copies matching any listed regular expression are not stored. | — | Empty list | [R4 0.28.0](https://github.com/p0deje/Maccy/releases?page=4) | P1 | Present |
| F-41 | Pause recording / ignore next copy | ⌥-click on the menu bar icon toggles "ignore all copies" (the icon dims). ⌥⇧-click ignores only the next copy. | ⌥-click icon / ⌥⇧-click icon | Not paused | [README](https://github.com/p0deje/Maccy), [R7 0.14.0, 0.16.0](https://github.com/p0deje/Maccy/releases?page=7), [R5 0.23.0](https://github.com/p0deje/Maccy/releases?page=5) | P0 (pause) / P1 (next copy) | Present |
| F-42 | Forget cleared secrets | If a password manager clears the clipboard after copying a secret, the matching history item is removed too. | — | On | [SITE](https://maccy.app/), [R9 0.3.2, 0.3.6](https://github.com/p0deje/Maccy/releases?page=9) | P0 | Present |
| F-43 | Clear history | Clear unpinned items (⌥⌘⌫) or everything including pins (⇧⌥⌘⌫), also from the footer/menu. Optional confirmation dialog. | ⌥⌘⌫ / ⇧⌥⌘⌫ | Confirm before clearing: on | [README](https://github.com/p0deje/Maccy), [R7 0.13.0](https://github.com/p0deje/Maccy/releases?page=7), [R6 0.20.0, 0.20.1](https://github.com/p0deje/Maccy/releases?page=6) | P0 | Present |
| F-44 | Clear on quit | Removes unpinned history when the app quits. | — | Off (**ASSUMPTION**) | [R6 0.21.0](https://github.com/p0deje/Maccy/releases?page=6) | P1 | Present |
| F-45 | Clear system clipboard on clear | Clearing history also empties the system pasteboard. | — | Off (**ASSUMPTION**) | [R5 0.25.0](https://github.com/p0deje/Maccy/releases?page=5) | P1 | Present |
| F-46 | Show/hide menu bar icon | Hide the status item. Reopening the app (or using the hotkey) still works, and launching the app while it runs opens Settings. | — | Shown | [R9 0.3.1](https://github.com/p0deje/Maccy/releases?page=9), [R8 0.6.0](https://github.com/p0deje/Maccy/releases?page=8), [R7 0.11.0](https://github.com/p0deje/Maccy/releases?page=7) | P1 | Present |
| F-47 | Menu bar icon style | Choice of several monochrome template icons. | — | clipAny default glyph | [R5 0.26.0](https://github.com/p0deje/Maccy/releases?page=5), [R4 0.29.4](https://github.com/p0deje/Maccy/releases?page=4) | P1 | Present |
| F-48 | Recent copy in menu bar | Optionally shows the current clipboard text, truncated, next to the icon. | — | Off (**ASSUMPTION**). Max 20 chars (clipAny, see I#1563) | [R7 0.18.0](https://github.com/p0deje/Maccy/releases?page=7), [I#1563](https://github.com/p0deje/Maccy/issues/1563) | P1 | Present |
| F-49 | Popup size | The popup is freely resizable, and its size is remembered. Minimum height is 3 rows. This replaced Maccy 1.x's "number of items" and "title length" settings. | — | 450 × 500 pt (**ASSUMPTION**) | [R2 2.0.0](https://github.com/p0deje/Maccy/releases?page=2), [R1 2.7.1](https://github.com/p0deje/Maccy/releases), [R7 0.11.0](https://github.com/p0deje/Maccy/releases?page=7) | P1 | Present |
| F-50 | Visible item count / text truncation | Rows show one line truncated with an ellipsis to the popup width. The full text is in the preview. A visible-row cap is configurable in clipAny. | — | Truncate to width. Visible rows: unlimited (scroll) | [R2 2.0.0](https://github.com/p0deje/Maccy/releases?page=2), [R5 0.25.0](https://github.com/p0deje/Maccy/releases?page=5), [README](https://github.com/p0deje/Maccy) | P1 | Present (count replaced by resizing in 2.0) |
| F-51 | Image row height | Maximum height of image thumbnails in the list. Updates immediately when changed. | — | 40 pt, range 16–200 (**ASSUMPTION**) | [R7 0.16.0](https://github.com/p0deje/Maccy/releases?page=7), [I#1365](https://github.com/p0deje/Maccy/issues/1365) | P1 | Present |
| F-52 | Show special whitespace symbols | Renders newlines, tabs and leading/trailing spaces as visible symbols in rows. | — | Off (**ASSUMPTION**) | [R4 0.30.0](https://github.com/p0deje/Maccy/releases?page=4), [R6 0.21.0](https://github.com/p0deje/Maccy/releases?page=6), [I#978](https://github.com/p0deje/Maccy/issues/978) | P1 | Present |
| F-53 | Header / footer visibility | Toggles for the title/header and the footer (Clear, Settings, About, Quit). Their shortcuts work even when hidden. | — | Both shown | [README](https://github.com/p0deje/Maccy), [R8 0.8.0, 0.9.0](https://github.com/p0deje/Maccy/releases?page=8), [R2 2.0.1](https://github.com/p0deje/Maccy/releases?page=2) | P1 | Present |
| F-54 | Launch at login | Registers as a login item (SMAppService). | — | Off (**ASSUMPTION**) | [R8 0.7.0](https://github.com/p0deje/Maccy/releases?page=8), [R5 0.25.0](https://github.com/p0deje/Maccy/releases?page=5) | P0 | Present |
| F-55 | Automatic updates (Sparkle) | Periodic signed update checks with a manual "Check now" option. Maccy's notes don't name the framework, so using Sparkle is a clipAny decision. Developer ID build only (ADR-0015); the App Store updates the App Store build. | — | Auto-check on, every 24 h (**ASSUMPTION**) | [R8 0.9.0](https://github.com/p0deje/Maccy/releases?page=8), [R6 0.21.0](https://github.com/p0deje/Maccy/releases?page=6) | P1 | Present (framework: Assumption) |
| F-56 | Localization | All UI strings localizable. English first. Maccy has 30+ languages via Weblate. | — | System language | [README](https://github.com/p0deje/Maccy), [AS](https://apps.apple.com/us/app/maccy/id1527619437) | P1 | Present |
| F-57 | VoiceOver accessibility | Popup rows, search field, preview and Settings fully labelled for VoiceOver. | — | — | [R1 2.8.0](https://github.com/p0deje/Maccy/releases) | P1 | Present |
| F-58 | Create item from search text | Pressing ↩ when a search has no results adds the typed text as a new clipboard item and copies it. | ↩ (no results) | On | [R5 0.24.0](https://github.com/p0deje/Maccy/releases?page=5), [R3 2.0.0.beta.9](https://github.com/p0deje/Maccy/releases?page=3) | P1 | Present |
| F-59 | Notifications | Optional macOS notification when a copy is recorded or an item is selected. Sounds follow System Settings. | — | Off (**ASSUMPTION**) | [R4 0.29.0](https://github.com/p0deje/Maccy/releases?page=4), [R7 0.14.0](https://github.com/p0deje/Maccy/releases?page=7) | P1 | Present |
| F-60 | Shortcuts.app actions | App Intents: get item at position N, get selected item, delete item, clear history. | — | — | [R5 0.24.0, 0.26.0](https://github.com/p0deje/Maccy/releases?page=5), [R4 0.29.0, 1.0.0](https://github.com/p0deje/Maccy/releases?page=4), [I#1215](https://github.com/p0deje/Maccy/issues/1215) | P1 | Present |
| F-61 | Universal Clipboard control | Copies arriving from other Apple devices can be ignored via the remote-clipboard type marker. | — | Recorded (clipAny exposes a checkbox: "Ignore copies from other devices", off) | [README](https://github.com/p0deje/Maccy), [R5 0.27.0](https://github.com/p0deje/Maccy/releases?page=5), [R4 0.29.0](https://github.com/p0deje/Maccy/releases?page=4) | P1 | Present (via type list) |
| F-62 | JSON export / import | Export history (and pins) to a JSON file and import it back. No iCloud. | — | — | Not present: not mentioned in [README](https://github.com/p0deje/Maccy) or any release notes [R1](https://github.com/p0deje/Maccy/releases)–[R9](https://github.com/p0deje/Maccy/releases?page=9) | P2 | Not present |
| F-63 | Per-item expiry | Optional time-to-live per item, or a global "delete unpinned items older than N days". | — | Off | Not present: [README](https://github.com/p0deje/Maccy), releases R1–R9; related request [I#1637](https://github.com/p0deje/Maccy/issues/1637) | P2 | Not present |
| F-64 | Favorites / snippets group | A named group of reusable snippets, separate from history and pins, shown as a section or tab. | ⌘0 toggles group view (proposal) | Empty | Not present: open request [I#1408](https://github.com/p0deje/Maccy/issues/1408) (tab/group management) | P2 | Not present |
| F-65 | Secure deletion | Deleting, evicting or clearing items scrubs their bytes from disk (no orphaned rows, no free-page remnants). | — | On | Maccy gap: [I#1496](https://github.com/p0deje/Maccy/issues/1496), [I#1603](https://github.com/p0deje/Maccy/issues/1603) | P2 | Not present |
| F-66 | Maximum item size | Copies larger than a limit are skipped or stored truncated, with a visible notice. | — | 50 MB; behaviour: skip (**ASSUMPTION**) | Maccy gap: [I#861](https://github.com/p0deje/Maccy/issues/861) | P2 | Not present |
| F-67 | Protected (non-evictable) items | Mark items as protected from size-limit eviction and normal Clear without pinning them. | ⌥L | — | Maccy request, PR pending: [I#1637](https://github.com/p0deje/Maccy/issues/1637) | P2 | Not present |
| F-68 | Save image to file | Save an image item as PNG via the preview toolbar. | ⌘S in preview | — | Maccy request: [I#1518](https://github.com/p0deje/Maccy/issues/1518) | P2 | Not present |

---

## 3. Functional requirements

Conventions: "the popup" is the floating history panel. "Item N" is the N-th visible row (1-based). "Frontmost app" is the app that was active before the popup opened. TextEdit is the reference target app for paste tests unless stated otherwise.

**F-01 Menu bar app & clipboard monitoring.** As a user, I want clipAny to record my copies silently in the background so that I never lose something I copied.
1. Given clipAny is running with default settings, when I copy "alpha" in TextEdit, then within 1 s the popup lists "alpha" as item 1.
2. Given clipAny is running, then it has no Dock icon and exactly one menu bar status item.
3. Given the check interval is set to 200 ms, when two different strings are copied 300 ms apart, then both appear in history.

**F-02 Plain-text capture.** As a writer, I want plain text stored so that I can reuse it.
1. Given defaults, when I copy "hello world", then history item 1 shows "hello world".
2. Given defaults, when an app writes an empty string (or only whitespace) to the pasteboard, then no new item is created.

**F-03 Rich-text capture.** As a writer, I want rich text kept with its formatting so that pasting it back preserves styling.
1. Given a bold word copied from TextEdit (RTF), when I paste it via clipAny into a TextEdit rich document, then the pasted word is bold.
2. Given HTML copied from Safari, when I paste it into Pages, then links and basic styling are preserved, and the item row shows the plain-text title.

**F-04 Image capture.** As a designer, I want screenshots and images stored so that I can paste them later.
1. Given defaults, when I press ⌃⇧⌘4 and capture a region, then the popup shows an image row with a thumbnail no taller than the image-height setting.
2. Given a HEIC image copied from Photos, when I select it with ↩, then pasting into Preview's "New from Clipboard" produces the same pixel dimensions.

**F-05 File-URL capture.** As a user, I want copied files stored so that I can paste them into Finder again.
1. Given I copy 3 files in Finder, then one history item is created that references all 3 files (title shows the first name and "+2").
2. Given that item is selected and pasted into a Finder window, then all 3 files are copied there.

**F-06 Colours.** As a designer, I want colours recognised so that I can see what a value looks like.
1. Given "HEX swatch" is on, when I copy "#FF8800", then the row shows a swatch filled with RGB(255,136,0) next to the text.
2. Given "HEX swatch" is off, when I copy "#FF8800", then no swatch is shown.
3. (P2) Given I copy a colour from the system colour panel (a colour pasteboard type), then an item is created whose title is the colour's hex value and whose row shows a swatch.

**F-07 Saved content-type filter.** As a user, I want to choose which kinds are stored so that history only holds what I need.
1. Given "Images" is unchecked, when I copy a screenshot, then no new item is created.
2. Given "Files" is unchecked and "Text" is checked, when I copy plain text, then it is still recorded.

**F-08 Global popup hotkey.** As a keyboard user, I want a global hotkey so that I can open history from any app.
1. Given defaults, when I press ⇧⌘C in any app (including a full-screen app), then the popup opens within 100 ms (NFR-01).
2. Given the popup is open, when I press ⇧⌘C again, then it closes.
3. Given I record ⌃⌥V in Settings, then ⌃⌥V opens the popup and ⇧⌘C no longer does.
4. Given the recorded shortcut conflicts with a system shortcut, then Settings shows a conflict warning naming the conflict.

**F-09 History cycling.** As a power user, I want to step through history while holding the hotkey so that picking a recent item takes one gesture.
1. Given the popup is closed, when I hold ⇧⌘ and press C three times, then the popup is open with item 3 selected.
2. When I then release ⇧ and ⌘, then item 3 is copied (or pasted if auto-paste is on) and the popup closes.
3. Given a pin uses key "C", then cycling still works and does not trigger the pin.

**F-10 Paste previous item hotkey (P2).** As a power user, I want one hotkey that pastes the item before the current one so that I can swap between two values quickly.
1. Given history ["b","a"] with "b" newest and the hotkey assigned, when I press it in TextEdit, then "a" is pasted and becomes item 1.
2. Given the hotkey is unassigned (default), then pressing ⌥⇧⌘V does nothing in clipAny.

**F-11 Popup position.** As a user, I want to choose where the popup appears so that it appears where I'm looking.
1. Given position "Cursor", when I open the popup with the mouse at (500,500), then the popup's top-left is within 20 pt of (500,500), adjusted to stay on screen.
2. Given "Menu bar icon", then the popup appears directly below the status item.
3. Given "Window centre", then the popup is centred on the frontmost window's frame.
4. Given "Screen centre", then the popup is centred on the chosen screen.
5. Given "Last position", when I move the popup and reopen it, then it appears at the moved position.

**F-12 Display selection & clamping.** As a multi-monitor user, I want the popup on the right display and fully visible.
1. Given two displays and "Screen centre" + "Active screen", when the mouse is on display 2, then the popup is centred on display 2.
2. Given "Cursor" and the mouse 5 pt from display 1's right edge next to display 2, then the popup lies entirely within display 1.

**F-13 Open from menu bar icon.** As a mouse user, I want to click the icon to see history.
1. Given the icon is visible, when I click it, then the popup opens anchored to the icon.

**F-14 Type-to-search.** As a user, I want to type to filter so that I can find an item fast.
1. Given history contains "Invoice 2024" and "Receipt", when I open the popup and type "inv", then only "Invoice 2024" is listed and it is selected.
2. Given a 5,000-character item whose word "zebra" is at position 4,500, when I type "zebra", then the item is listed.
3. When I clear the query, then the full list returns with item 1 selected.

**F-15 Search modes.** As a power user, I want fuzzy and regex search so that I can find items imprecisely or by pattern.
1. Given mode "Exact" and item "hello world", then the query "hlo" returns nothing.
2. Given mode "Fuzzy", then the query "hlo" returns "hello world".
3. Given mode "Regex", then the query `^\d{3}-\d{4}$` returns "555-1234" and not "call 555-1234".
4. Given mode "Regex" and an invalid pattern "(", then no crash occurs and the list shows the "no results" state.
5. Given mode "Mixed" and items "abc" and "a-b-c", when I type "abc", then the result is only "abc" (exact stage; regex and fuzzy stages are not run).
6. Given mode "Mixed" and items "abc" and "xyz", when I type "a.c", then the exact stage finds nothing (no item contains the literal "a.c"), the fuzzy stage finds nothing (no item has the characters a, ".", c in order), and the regex stage returns only "abc".
7. Given mode "Mixed" and items "hello world" and "help", when I type "hlwd", then the exact stage finds nothing and the fuzzy stage returns only "hello world" (h…l…w…d in order). The regex stage is not run.

**F-16 Highlight matches.** As a user, I want matches highlighted so that I can see why an item matched.
1. Given style "Bold" and query "wor", then in the row "hello world" the characters "wor" are bold and the rest regular.
2. Given style "Colour", then the matched characters have a yellow background.

**F-17 Search-field behaviour.** As a keyboard user, I want familiar editing keys in the search field.
1. Given query "foo bar", when I press ⌃W, then the query is "foo ".
2. When I press ⌃U, then the query is empty.
3. Given visibility "During search", when the popup opens, then no search field is shown; when I type "a", then the field appears containing "a".
4. Given a Japanese IME, when I type and confirm a conversion, then the query contains the converted characters and the popup stays open.

**F-18 OCR search.** As a user, I want to find screenshots by the text in them.
1. Given a screenshot of the words "Quarterly Report", when I search "quarterly", then that image item is listed within 5 s of the copy.
2. Given the preview of that image, when I click "Copy text", then the clipboard contains "Quarterly Report".

**F-19 List navigation.** As a keyboard user, I want to move through the list without the mouse.
1. Given 10 items and item 1 selected, when I press ↓ twice, then item 3 is selected.
2. Given item 1 is selected, when I press ↑, then the last item is selected (wrap-around).
3. ⌃J/⌃N behave as ↓. ⌃K/⌃P behave as ↑. Page Down moves by one visible page.

**F-20 Quick select.** As a keyboard user, I want number shortcuts so that I can pick a top-9 item in one keystroke.
1. Given items ["c","b","a"], when I press ⌘2, then the clipboard contains "b" and the popup closes.
2. When I press ⌥2 instead, then "b" is pasted into the frontmost app.
3. Given 3 items, when I press ⌘7, then nothing happens and the popup stays open.
4. Rows 1–9 display their ⌘-number hint.

**F-21 Copy selected item.** As a user, I want ↩ to put the item on the clipboard.
1. Given item 2 "beta" is selected and auto-paste is off, when I press ↩, then the clipboard contains "beta", the popup closes, and "beta" moves to item 1 (sort: last copied).

**F-22 Paste selected item.** As a user, I want ⌥↩ to paste directly.
1. Given Accessibility is granted and TextEdit was frontmost, when I select "beta" and press ⌥↩, then "beta" is inserted at TextEdit's caret within 300 ms.
2. Given Accessibility is not granted, when I select "beta" and press ⌥↩ (same for ⌥n, ⌥⇧↩ and paste-previous), then "beta" is on the clipboard, no system (TCC) Accessibility prompt appears, and clipAny's own explanation sheet appears saying why the permission is needed, with a "Grant access…" button. Only when I click "Grant access…" does the system Accessibility prompt appear.

**F-23 Paste without formatting.** As a writer, I want to paste plain text so that the target's style applies.
1. Given a bold RTF item, when I press ⌥⇧↩ into a TextEdit rich document, then the pasted text is not bold.
2. Given a file item, when I press ⌥⇧↩ in Finder, then the file is still pasted (file URLs are preserved).
3. Given "Always paste without formatting" is on, when I press ⌥↩ on a bold item, then the pasted text is not bold.

**F-24 Paste automatically.** As a user, I want selecting to paste immediately.
1. Given "Paste automatically" is on and Accessibility is granted, when I press ↩ on "beta", then "beta" is pasted into the frontmost app.
2. Given the same setting, when I press ⌥↩, then "beta" is only copied, not pasted.
3. Given Accessibility is not granted, when I turn "Paste automatically" on, then clipAny shows a short explanation of why the permission is needed and the system Accessibility prompt appears.
4. Given a fresh install with "Paste automatically" off, when I launch clipAny and copy, select (↩) and delete items, then no system Accessibility prompt appears at any point. The only other trigger is the "Grant access…" button after a failed paste action (F-22 AC2, NFR-12).

*Review risk for F-22 to F-24 (and F-10), added 2026-11-26, ADR-0015:* in the Mac App Store build, pasting posts ⌘V through the PostEvent privilege, which App Review has refused for other clipboard managers under guideline 2.4.5. If App Review refuses it, the maintainer appeals once; if the appeal fails, the App Store build ships without these paste actions (it copies only, and the user presses ⌘V), while the Developer ID build keeps them. The acceptance criteria above then apply to the Developer ID build only.

**F-25 Delete item.** As a user, I want to remove an item.
1. Given item 2 is selected, when I press ⌥⌫, then item 2 is removed from the list and from disk, and the next item becomes selected.
2. Given I rebind delete to ⌘⌫ in Settings, then ⌘⌫ deletes and ⌥⌫ no longer does.

**F-26 Pin / unpin.** As a user, I want to pin items I reuse.
1. Given item 4 is selected, when I press ⌥P, then it moves into the pinned group with a pin indicator and an assigned key.
2. Given a pinned item is selected, when I press ⌥P, then it returns to the unpinned list.

**F-27 Pin placement.** As a user, I want pins at the top or bottom.
1. Given placement "Top" and 2 pins, then rows 1–2 are pins, followed by a separator, then unpinned items.
2. Given "Bottom", then the pins appear after the last unpinned item, below a separator.

**F-28 Pin shortcut keys.** As a power user, I want each pin to have its own key.
1. Given a pin with key "K", when I open the popup and press ⌘K, then that pin is copied (or pasted per F-24) and the popup closes.
2. Given I try to assign "V" (also A, W or Z), then the option is unavailable.
3. Given I assign "." to a pin, then pressing ⌘. selects it.
4. Given a pin with key "None", then no ⌘+key shortcut selects it, and pressing ⌘K does nothing for that pin.
5. Given a pin with key K, when I type "k" into the search field, then "k" goes into the query and the pin is not triggered.

**F-29 Pin rename / edit / reorder.** As a user, I want to label and edit pins.
1. Given a pin, when I rename it "Home address", then the row shows "Home address" and the pasted content is unchanged.
2. Given I edit the pin's content in the preview to "New text" and save, then pasting it yields "New text".
3. Given pins P1, P2, when I drag P2 above P1, then the order persists after relaunch.

**F-30 Pins survive Clear.** As a user, I want pins kept when I clear history.
1. Given 3 pins and 50 unpinned items, when I choose Clear (⌥⌘⌫), then 3 items remain, all pins.
2. Given history size 10 with 10 unpinned items and 3 pins, when a new copy arrives, then the oldest unpinned item is evicted and all 3 pins remain.

**F-31 Preview panel.** As a user, I want to see an item's full content and metadata.
1. Given a 200-line text item is selected, when I press ⌃Space, then a preview opens showing all 200 lines (scrollable), the source app name, first and last copy times, and the copy count.
2. Given a 1920×1080 PNG, then the preview shows the image scaled to fit and the text "1920 × 1080" plus its byte size.
3. Given auto-open is on with a 1500 ms delay, when an item stays selected for 1.6 s, then the preview opens. With auto-open off it never opens on its own.
4. Pressing ⌃Space again closes the preview.

**F-32 Source app tracking.** As a user, I want to know where a copy came from.
1. Given I copy from Safari, then the item's source app is "Safari".
2. Given "Show app icons" is on, then the row shows Safari's icon. With it off (default), no icon is shown.
3. Given a pasteboard declares an original source app via `org.nspasteboard.source`, then that app is used as the source.

**F-33 Open Preferences.** 1. Given the popup is open with the footer hidden, when I press ⌘,, then the Settings window opens and is focused.

**F-34 Close popup.** 1. Given the popup is open, when I press Esc, then it closes, the clipboard is unchanged, and the previously frontmost app is active again. 2. Given a non-empty search, the first Esc clears the query (ASSUMPTION) and a second Esc closes the popup.

**F-35 History size limit.** As a user, I want to cap history size.
1. Given size 200 (default) and 200 unpinned items, when I copy a new item, then the count stays 200 and the oldest is removed.
2. Given I lower the size from 200 to 50, then within 1 s exactly 50 unpinned items remain.
3. The field clamps input to 1…9,999: entering 0 results in a stored value of 1, and entering 10,000 results in a stored value of 9,999.

**F-36 Sort order.** As a user, I want to sort by recency or frequency.
1. Given items copied in order a, b, c and "a" re-copied, then "Last copied" shows a, c, b; "First copied" shows a, b, c; and "Number of copies" puts "a" (2 copies) first.
2. Eviction (F-35) removes the last item according to the active sort.

**F-37 De-duplication.** As a user, I want no duplicate rows.
1. Given "x" is item 5, when I copy "x" again, then there is one "x" row, it is item 1, and its copy count is 2.
2. Given Safari copies a URL as both plain text and URL types, then exactly one item is created.

**F-38 Ignore by application.** As a privacy-minded user, I want some apps never recorded.
1. Given `com.apple.Terminal` is ignored, when I copy in Terminal, then no item is created; copying in TextEdit still records.
2. Given an app in ~/Applications, then it can be added via the picker.
3. Given mode "Only record listed apps" with TextEdit listed, then copies from Safari are not recorded.

**F-39 Ignore by pasteboard type.** As a user of password managers, I want secret copies skipped.
1. Given a copy that includes `org.nspasteboard.ConcealedType`, then no item is created, regardless of settings.
2. The three built-in markers are shown read-only and cannot be removed.
3. Given I add `com.example.secret`, when a copy carries that type, then it is not recorded.

**F-40 Ignore by regex.** 1. Given the regex `^sk-[A-Za-z0-9]{20,}$`, when I copy "sk-ABCDEFGHIJKLMNOPQRSTUV", then no item is created; copying "hello" is recorded. 2. An invalid regex is flagged in Settings and ignored at runtime without crashing.

**F-41 Pause / ignore next copy.** 1. Given recording is active, when I ⌥-click the menu bar icon, then the icon dims and the next 3 copies are not recorded; ⌥-clicking again resumes. 2. Given I ⌥⇧-click the icon, then exactly the next copy is skipped and the one after it is recorded.

**F-42 Forget cleared secrets.** 1. Given a password manager copies "p@ss" (without a concealed marker) and later clears the pasteboard (sets it empty) while "p@ss" is still current, then the "p@ss" item is removed from history within 1 s.

**F-43 Clear history.** 1. Given 3 pins and 10 items, when I press ⌥⌘⌫ and confirm, then 3 pins remain. 2. When I press ⇧⌥⌘⌫ and confirm, then 0 items remain. 3. Given "Confirm before clearing" is off, then clearing happens without a dialog. 4. The popup closes after clearing.

**F-44 Clear on quit.** 1. Given "Clear history on quit" is on with 3 pins and 10 items, when I quit and relaunch, then only 3 pins remain. 2. With it off, all 13 remain.

**F-45 Clear system clipboard.** 1. Given the option is on, when I clear history, then the system pasteboard is empty (`pbpaste` prints nothing).

**F-46 Show/hide menu bar icon.** 1. Given I uncheck "Show menu bar icon", then the status item disappears and ⇧⌘C still opens the popup. 2. Given the icon is hidden, when I open clipAny from Finder again, then Settings opens.

**F-47 Icon style.** 1. Given I choose another icon style in Settings, then the status item's image changes to the chosen style within one run-loop pass of the setting change, without relaunching. 2. For every icon style offered, the status item image is a template image (`isTemplate == true`), so macOS tints it for light and dark menu bars (unit test enumerating all styles).

**F-48 Recent copy in menu bar.** 1. Given the option is on, when I copy "Lorem ipsum dolor sit amet, consectetur", then the menu bar shows the icon plus the first 20 characters followed by "…".

**F-49 Popup size.** 1. Given I resize the popup to 600×400, when I reopen it, then it is 600×400. 2. It cannot be resized smaller than 3 rows in height.

**F-50 Truncation & visible rows.** 1. Given a 300-character single-line item and a 450 pt wide popup, then its row shows one line ending in "…". 2. A multi-line item shows only its first line in the row, plus a newline symbol if F-52 is on. 3. Given "Maximum visible rows" = 5 and 20 items, when the popup opens, then exactly 5 rows are visible and items 6–20 can be reached by scrolling or by pressing ↓ (the list scrolls to keep the selection visible). 4. Given "Maximum visible rows" = 0, then the popup height follows the saved popup size (F-49), regardless of the item count.

**F-51 Image row height.** 1. Given image height 40, then image rows are ≤40 pt tall. 2. When I change it to 100, then visible image rows update without reopening.

**F-52 Special symbols.** 1. Given the option is on, then "a\tb" shows a tab symbol between a and b, and "  x " shows visible markers for the leading and trailing spaces. 2. Toggling applies to existing items, not only new ones (Maccy gap, I#978).

**F-53 Header/footer visibility.** 1. Given the footer is hidden, then the footer buttons are not shown and ⌥⌘⌫ and ⌘, still work. 2. Given "Show title (header)" is off and "Show search field" is "Always", when the popup opens, then no title is shown and the search field is still present and focused (F-17). Typing "a" filters the list.

**F-54 Launch at login.** 1. Given "Launch at login" is on, when I log out and in, then clipAny is running and appears in System Settings › General › Login Items.

**F-55 Automatic updates.** *Developer ID build only (human decision of 2026-11-26, ADR-0015).* 1. Given a newer signed version is in the appcast, when "Check for updates now" is clicked, then the update dialog offers it. 2. With auto-check off, clipAny makes zero network requests over 24 h (NFR-08). 3. In the Mac App Store build, Settings shows no update controls, and the build contains no Sparkle.

**F-56 Localization.** *Changed by human decision of 2026-11-26: clipAny ships in English only. The strings stay in String Catalogs (NFR-15), so a language can be added later.* 1. Whatever the system language (for example German or Polish), the interface is in English. No raw key is shown. 2. The String Catalogs hold English only. (Until 2026-11-26: 1. given the system language is German and a German catalog exists, all Settings labels are in German; 2. a missing translation falls back to English.)

**F-57 VoiceOver.** 1. Given VoiceOver is on, when the popup opens, then VoiceOver announces the search field. Moving down announces the item's title, its type (text/image/file), and whether it is pinned.

**F-58 Create item from search.** 1. Given no item matches "new note", when I press ↩, then a new text item "new note" is item 1 and on the clipboard.

**F-59 Notifications.** 1. Given notifications are on and permitted, when I copy "x", then a notification appears. With the setting off (default), none appears.

**F-60 Shortcuts.app actions.** 1. Given history ["c","b","a"], when the Shortcuts action "Get clipAny item" runs with position 2, then it returns "b". 2. Given 2 pins and 5 unpinned items, when "Clear clipAny history" runs, then only the 2 pins remain. 3. Given the popup is open with item 2 "b" selected, when the action "Get selected clipAny item" runs (e.g. from a hotkey-triggered shortcut), then it returns "b"; given the popup is closed, then it returns the most recent item, "c". 4. Given history ["c","b","a"], when "Delete clipAny item" runs with position 2, then history is ["c","a"] and "b" is removed from disk.

**F-61 Universal Clipboard control.** 1. Given "Ignore copies from other devices" is on, when I copy on an iPhone signed into the same Apple Account, then no item is created on the Mac.

**F-62 JSON export/import (P2).** 1. Given 10 text items and 2 pins, when I export, then a UTF-8 JSON file holds 12 records with content, types, timestamps, pin flag and pin key. 2. Given an empty history, when I import that file, then 12 items appear identical in order and pin state. 3. Importing a malformed file shows an error and changes nothing.

**F-63 Per-item expiry (P2).** 1. Given "Delete unpinned items older than 7 days" is on, when an unpinned item's last-copied time is 8 days old, then it is removed at the next hourly sweep or on launch. 2. Given an item has a 1-hour TTL, then after 61 minutes it is gone and secure-deleted (F-65).

**F-64 Snippets group (P2).** 1. Given I add "Kind regards, Kai" to Snippets, then it shows in the Snippets section, survives "Clear all", and is never evicted. 2. Pressing ⌘0 shows only snippets.

**F-65 Secure deletion (P2).** 1. Given I copy the unique string "ZZ-SECRET-123", then delete it (or it is evicted, or history is cleared), when I quit clipAny and run `grep -a "ZZ-SECRET-123"` on every file in ~/Library/Application Support/clipAny/, then there is no match.

**F-66 Maximum item size (P2).** 1. Given the limit is 50 MB and the behaviour is "skip", when I copy 60 MB of text, then no item is created, a one-time notice says the copy was too large, and the popup still opens in <100 ms.

**F-67 Protected items (P2).** 1. Given item "x" is protected and history size is 5, when 10 new copies arrive, then "x" remains in its sorted position. 2. "Clear" keeps it. "Clear all" removes it.

**F-68 Save image to file (P2).** 1. Given an image item's preview, when I press ⌘S and choose a location, then a PNG with identical pixel dimensions is written.

---

## 4. Non-functional requirements

| ID | Category | Requirement | How to measure |
|---|---|---|---|
| NFR-01 | Performance | The popup is visible less than 100 ms after the hotkey, with 1,000 mixed items (900 text, 100 images). | Signpost from hotkey event to the panel's first frame. Median of 50 runs on an M1 under XCTest/Instruments. |
| NFR-02 | Performance | Search results update in <50 ms per keystroke with 1,000 items (Exact, Fuzzy, Regex). | Signpost per keystroke over a 10-char query. p95 < 50 ms. |
| NFR-03 | Performance | Idle CPU <1% averaged over 10 min with the popup closed and polling at 500 ms. | Activity Monitor / `top -l` sampling, or Instruments Time Profiler. |
| NFR-04 | Performance | RSS <80 MB with 1,000 text items, popup closed after one open. | `footprint` / `vmmap --summary` on the process. |
| NFR-05 | Performance | Clipboard polling reads `changeCount` on a background queue (default 500 ms, user range 100–2,000 ms). Pasteboard reads and storage writes never block the main thread. | Main Thread Checker clean. Hang detector shows 0 hangs >250 ms during 100 rapid copies. |
| NFR-06 | Performance | A 10 MB text copy is recorded without a UI hang >250 ms. Search indexes at most the first 100,000 characters of each item (Maccy issue I#861 informs this). | Paste a 10 MB file via `pbcopy` and measure with Instruments Hangs. |
| NFR-07 | Performance | Fuzzy search never crashes on long queries. Patterns longer than the fuzzy engine's limit fall back to exact substring matching. | Unit test: 1,000-char query in Fuzzy and Mixed modes (Maccy gap I#1605). |
| NFR-08 | Privacy | The Mac App Store build makes no network connection at all. The Developer ID build connects only for the Sparkle appcast and update download. No telemetry, analytics or crash-upload SDKs in either build. (*Changed 2026-11-26, ADR-0015.*) | Little Snitch / `nettop` over 24 h with auto-update off shows 0 connections. The App Store build has no network entitlement and links no Sparkle. Code review of dependencies. |
| NFR-09 | Privacy | All data lives in `~/Library/Application Support/clipAny/` (database and image blobs) and the app's preferences domain. | `fs_usage` filtered on the process during 100 copies shows writes only there. |
| NFR-10 | Privacy | "Erase all data" in Settings › Advanced deletes the entire directory and preferences, then relaunches with defaults. | After erasing, the directory doesn't exist or is empty, and `defaults read <bundle-id>` shows no keys. |
| NFR-11 | Privacy | Concealed, Transient and AutoGenerated copies are never written to disk, not even temporarily. | Copy with the marker via a test helper, then grep the store for the payload: 0 matches. |
| NFR-12 | Security | Hardened Runtime enabled. clipAny never triggers the system Accessibility prompt at launch or by itself. The prompt is triggered only (a) when the user turns on "Paste automatically", with an explanation of why, or (b) when the user clicks "Grant access…" in clipAny's explanation sheet, shown after a paste action (⌥↩ / ⌥n / ⌥⇧↩ / paste-previous) fails for lack of permission. In that case the item is still copied. | `codesign -d --entitlements - ` shows the runtime flag. Fresh-install test (`tccutil reset Accessibility <bundle-id>`): launch, copy, ↩ and ⌥↩ produce no TCC prompt. ⌥↩ shows clipAny's sheet with a "Grant access…" button. The TCC prompt appears only after clicking that button or turning on "Paste automatically". |
| NFR-13 | Security | Database file permissions are 0600 and the directory 0700. Deleted content is scrubbed (F-65). | `stat` and the grep test from F-65. |
| NFR-14 | Accessibility | Every control has a VoiceOver label. The popup is fully operable with keyboard only. Respects Reduce Motion and Increase Contrast. | Accessibility Inspector audit with 0 warnings. Manual VoiceOver script for F-57. |
| NFR-15 | Localization | All user-facing strings are in String Catalogs (`.xcstrings`). English is the base language. No hard-coded strings. | Build with "Localization prefers String Catalogs". A pseudo-localisation run shows no un-localised text. |
| NFR-16 | Compatibility | macOS 14.0+ on Apple Silicon (arm64). | Tests pass on macOS 14 and the current macOS. `lipo -info` shows arm64. |
| NFR-17 | Distribution | Two builds, both `com.clipany.app`, named clipAny (*changed 2026-11-26, ADR-0015*). **Developer ID:** signed, notarized and stapled DMG/ZIP; updates via Sparkle 2 with an EdDSA-signed appcast over HTTPS. **Mac App Store:** free; sandboxed with exactly two entitlements (`app-sandbox`, `files.user-selected.read-write`); signed with Apple Distribution and uploaded as a `.pkg` signed with Mac Installer Distribution; updated through the App Store only (guideline 2.4.5(vii)). | Developer ID: `spctl -a -vv` reports "Notarized Developer ID", `stapler validate` passes, Sparkle signature check passes. App Store: `verify-signature.sh` in App Store mode (the two entitlements, the provisioning profile, no Sparkle, the installer signature); the build is accepted by App Store Connect and installs from TestFlight. |
| NFR-18 | Reliability | No history loss across sleep/wake, screen lock, fast user switching or crash. Writes are transactional. | Lock overnight, then verify the item count is unchanged (Maccy I#1397). Kill -9 during 100 rapid copies leaves the database intact. |
| NFR-19 | Reliability | On a cold start with 9,999 items and 100 images (cold file cache): the status item shows in <1 s; the popup window opens in <300 ms, showing a visible loading state (never a false "no history"); the history is listed in <1 s. The integrity check runs before any history is shown. (Human decision of 2026-11-23; it replaces "the first popup in <300 ms".) | Signposts measured on a cold launch, from the process start, on fresh clones of the history. |

---

## 5. Settings reference

Maccy 2.8 uses the tabs General, Storage, Appearance, Ignore and Advanced. Its Pins pane was removed in 2.8.0 in favour of in-preview editing ([R1](https://github.com/p0deje/Maccy/releases)). clipAny keeps a Pins tab for discoverability. Values marked (A) are ASSUMPTIONS / clipAny proposals.

### General
| Setting | Type | Default | Range / options | F-ID |
|---|---|---|---|---|
| Launch at login | Toggle | Off (A) | On/Off | F-54 |
| Check for updates automatically | Toggle | On (A) | On/Off. "Check now" button. Developer ID build only; hidden in the App Store build | F-55 |
| Open popup shortcut | Shortcut recorder | ⇧⌘C | Any valid combination, or none | F-08 |
| History cycling | Toggle | On (A) | On/Off | F-09 |
| Paste previous item shortcut (P2) | Shortcut recorder | None | Any | F-10 |
| Search mode | Popup menu | Exact (A) | Exact / Fuzzy / Regex / Mixed | F-15 |
| Paste automatically | Toggle | Off | On/Off (requests Accessibility) | F-24 |
| Always paste without formatting | Toggle | Off (A) | On/Off | F-23 |
| Delete item shortcut | Shortcut recorder | ⌥⌫ | Any | F-25 |
| Pin item shortcut | Shortcut recorder | ⌥P | Any | F-26 |
| Protect item shortcut (P2) | Shortcut recorder | ⌥L | Any, or none. In the popup only. The default ⌥L gives way to typing where it types a character (for example German or Polish layouts); a shortcut the user records always acts. Added 2026-11-26 | F-67 |
| Preview shortcut | Shortcut recorder | ⌃Space | Any | F-31 |
| Notifications on copy/select | Toggle | Off (A) | On/Off. Link to System Settings › Notifications | F-59 |

### Storage
| Setting | Type | Default | Range / options | F-ID |
|---|---|---|---|---|
| Save: Text | Checkbox | On | — | F-07 |
| Save: Images | Checkbox | On (A) | — | F-07 |
| Save: Files | Checkbox | On (A) | — | F-07 |
| History size | Number + stepper | 200 | 1–9,999 | F-35 |
| Sort by | Popup menu | Last copied | Last copied / First copied / Number of copies | F-36 |
| Maximum item size (P2) | Number (MB) + behaviour | 50 MB, Skip (A) | 1–500 MB; Skip / Truncate | F-66 |
| Delete unpinned items older than (P2) | Toggle + days | Off, 30 days | 1–365 | F-63 |
| Database size on disk | Read-only label | — | — | F-35 |
| Export… / Import… (P2) | Buttons | — | JSON | F-62 |

### Appearance
| Setting | Type | Default | Range / options | F-ID |
|---|---|---|---|---|
| Popup at | Popup menu | Cursor | Cursor / Menu bar icon / Window centre / Screen centre / Last position | F-11 |
| Screen (for Screen centre / Last position) | Popup menu | Active screen | Active screen / Display 1…n | F-12 |
| Pin position | Popup menu | Top | Top / Bottom | F-27 |
| Image height | Number + stepper | 40 pt (A) | 16–200 | F-51 |
| Maximum visible rows (clipAny) | Number | 0 = unlimited (A) | 0, 3–100 | F-50 |
| Preview auto-open | Toggle | On (A) | On/Off | F-31 |
| Preview delay | Number (ms) | 1500 (A) | 200–10,000 | F-31 |
| Highlight matches | Popup menu | Bold (A) | Bold / Italic / Underline / Colour | F-16 |
| Show special symbols | Toggle | Off (A) | On/Off | F-52 |
| Show HEX colour swatch | Toggle | On (A) | On/Off | F-06 |
| Show app icons | Toggle | Off | On/Off | F-32 |
| Show menu bar icon | Toggle | On | On/Off | F-46 |
| Menu bar icon | Picker | clipAny glyph | 4 template glyphs (clipAny's own designs) | F-47 |
| Show recent copy in menu bar | Toggle + length | Off, 20 chars (A) | 5–60 chars | F-48 |
| Show search field | Popup menu | Always | Always / During search | F-17 |
| Show title (header) | Toggle | On | On/Off | F-53 |
| Show footer | Toggle | On | On/Off | F-53 |
| Popup size | Not in Settings (set by resizing) | 450 × 500 pt (A) | Min height: 3 rows | F-49 |

### Pins
| Setting | Type | Default | Range / options | F-ID |
|---|---|---|---|---|
| Pin list (title, key, content) | Table, editable, drag-to-reorder | Empty | Key, triggered as ⌘+key (modifier: A): A–Z except A, V, W, Z (sourced: [R2 2.0.0, 2.0.1, 2.2.0](https://github.com/p0deje/Maccy/releases?page=2)); 0–9 not allowed (reserved for ⌘1–⌘9 quick select, A); symbols `[ ] ; ' . / - = \` (sourced: [R1 2.8.0](https://github.com/p0deje/Maccy/releases)); or None | F-28, F-29 |
| Snippets group (P2) | Table | Empty | — | F-64 |

### Ignore
| Setting | Type | Default | Range / options | F-ID |
|---|---|---|---|---|
| Applications | List of bundle IDs + picker | Empty | Any .app | F-38 |
| Mode | Radio | Ignore listed apps | Ignore listed / Record only listed | F-38 |
| Pasteboard types (always, read-only) | List | `org.nspasteboard.ConcealedType`, `org.nspasteboard.TransientType`, `org.nspasteboard.AutoGeneratedType` | — | F-39 |
| Pasteboard types (editable) | List | Markers for 1Password, TypeIt4Me, a Maurer transient type, "Pasteboard generator type", KeeWeb (per README) | Add/remove any UTI | F-39 |
| Ignore copies from other devices | Toggle | Off | Adds/removes `com.apple.is-remote-clipboard` | F-61 |
| Regular expressions | List | Empty | Valid ICU regex | F-40 |

### Advanced
| Setting | Type | Default | Range / options | F-ID |
|---|---|---|---|---|
| Pause recording | Toggle (mirrors ⌥-click) | Off | On/Off | F-41 |
| Clear history on quit | Toggle | Off (A) | On/Off | F-44 |
| Clear system clipboard when clearing history | Toggle | Off (A) | On/Off | F-45 |
| Confirm before clearing | Toggle | On | On/Off | F-43 |
| Clipboard check interval | Number (ms) | 500 | 100–2,000 | F-01 |
| Erase all data… | Button (with confirmation) | — | — | NFR-10 |

---

## 6. Edge cases

| ID | Case | Evidence | Expected clipAny behaviour |
|---|---|---|---|
| EC-01 | Huge text copy (≥10 MB, up to 100 MB+) | Maccy froze or crashed with ~100 MB text ([I#861](https://github.com/p0deje/Maccy/issues/861)) | Below the F-66 limit: stored. Rows and search use at most the first 100,000 characters. Preview loads lazily. Above the limit: skipped with a notice. The UI never hangs >250 ms. |
| EC-02 | Large images (e.g. 8K screenshot, 100 MB TIFF) | Memory fixes in [R2 2.0.0](https://github.com/p0deje/Maccy/releases?page=2), [R1 2.7.0](https://github.com/p0deje/Maccy/releases) | The original is stored on disk as a blob. A downscaled thumbnail is generated off the main thread and cached. RSS returns below the NFR-04 budget plus 30 MB (110 MB) after the popup closes, measured 2 s after a later copy has replaced the image on the pasteboard. (Human decisions of 2026-11-22, the method: with the image still on the pasteboard it measured 104.7–105.0 MB against 100; and 2026-11-23, the budget, raised from 20 MB: four attempts missed 100 MB, and 15 readings by this method, Debug build, measured 105.2–106.7 MB. About 30 MB of that is freed memory the allocator keeps. EC-02 was not measured on an optimised build.) |
| EC-03 | Multiple files copied at once | [R4 0.30.0](https://github.com/p0deje/Maccy/releases?page=4) | One item holding all URLs. Paste restores all. A file that was moved or deleted later shows a "missing" badge, and pasting skips it. |
| EC-04 | Rich text / HTML referencing remote images | Launch hang on an HTML clip with an unloadable `<img>` ([I#1610](https://github.com/p0deje/Maccy/issues/1610)) | Never fetch remote resources (also NFR-08). Titles come from the plain-text representation, and HTML is rendered only in the preview with network loading disabled. |
| EC-05 | `org.nspasteboard.ConcealedType` present | [README](https://github.com/p0deje/Maccy) | Never recorded, never written to disk (NFR-11). |
| EC-06 | `org.nspasteboard.TransientType` present | [README](https://github.com/p0deje/Maccy); duplicates from VS Code/Notes transient types fixed in [R1 2.7.0](https://github.com/p0deje/Maccy/releases) | Not recorded. No duplicate item when an app writes a transient copy followed by the final copy. |
| EC-07 | `org.nspasteboard.AutoGeneratedType` present | [README](https://github.com/p0deje/Maccy) | Not recorded. |
| EC-08 | Password manager clears the clipboard after N seconds | [SITE](https://maccy.app/), [R9 0.3.6](https://github.com/p0deje/Maccy/releases?page=9) | The matching item is removed (F-42). |
| EC-09 | Password copied from a menu-bar extra (e.g. Apple Passwords) without a concealed marker; source app reported as the previous app | [I#1231](https://github.com/p0deje/Maccy/issues/1231), [I#1008](https://github.com/p0deje/Maccy/issues/1008) | Cannot be detected reliably. Document the limitation. Rely on F-42 and the regex ignore (F-40). Offer the ⌥⇧-click "ignore next copy" (F-41). |
| EC-10 | Password manager whose copy buttons use an extra internal type (e.g. Bitwarden) | [I#1258](https://github.com/p0deje/Maccy/issues/1258) | The Ignore tab shows built-in and default types transparently, so users can see what is skipped and why. |
| EC-11 | Same content copied repeatedly | [R7 0.14.0](https://github.com/p0deje/Maccy/releases?page=7) | One item. Copy count increments and last-copied time updates (F-37). |
| EC-12 | Same content with different type sets (Safari URL, Google Sheets, apps writing several flavours) | [R1 2.4.0](https://github.com/p0deje/Maccy/releases) | Two copies are equal when their primary plain-text (or file URL / image hash) matches. Merge them, keeping the richest representation set. |
| EC-13 | Sleep/wake, screen lock overnight | History appeared truncated after unlock ([I#1397](https://github.com/p0deje/Maccy/issues/1397)) | Polling pauses on sleep and resumes on wake with an immediate changeCount check. The in-memory list reloads from the store if out of sync. The item count is unchanged after wake (NFR-18). |
| EC-14 | Multiple displays: popup near an edge, displays above the main one, non-main displays | [I#1421](https://github.com/p0deje/Maccy/issues/1421), [I#1432](https://github.com/p0deje/Maccy/issues/1432), [I#1136](https://github.com/p0deje/Maccy/issues/1136), [I#163](https://github.com/p0deje/Maccy/issues/163) | The popup is clamped to the visible frame of the display that holds the anchor point (F-12). It never spans displays and never goes off-screen. |
| EC-15 | Full-screen apps, other Spaces, notched MacBooks with an auto-hiding menu bar | [I#637](https://github.com/p0deje/Maccy/issues/637), [R2 2.0.0](https://github.com/p0deje/Maccy/releases?page=2) | The popup is a non-activating panel that joins all Spaces and full-screen auxiliary. The hotkey works in full-screen. "Menu bar icon" position falls back to "Cursor" when the status item isn't visible. |
| EC-16 | Secure Input active (password field focused, Terminal "Secure Keyboard Entry") | [PWDOC](https://github.com/p0deje/Maccy/blob/master/docs/keyboard-shortcut-password-fields.md), [I#864](https://github.com/p0deje/Maccy/issues/864), [I#923](https://github.com/p0deje/Maccy/issues/923), [I#1160](https://github.com/p0deje/Maccy/issues/1160) | Use a Carbon-style registered hotkey (works under Secure Input for modifier+key combinations). Warn in the shortcut recorder when the chosen combination produces a character with ⌥ only (e.g. ⌥C = "ç"). The popup must not flash-close over password fields. |
| EC-17 | Empty or whitespace-only copy | [R8 0.6.0](https://github.com/p0deje/Maccy/releases?page=8) | Ignored. |
| EC-18 | Text containing object-replacement characters (U+FFFC) | Hang on macOS 26 ([I#1520](https://github.com/p0deje/Maccy/issues/1520), [R1 2.8.0](https://github.com/p0deje/Maccy/releases)) | Strip or replace U+FFFC in row titles. Unit test with 100 consecutive U+FFFC. |
| EC-19 | Very long fuzzy query (≥90 chars) | Crash ([I#1605](https://github.com/p0deje/Maccy/issues/1605)) | NFR-07: no crash, fall back to substring search. |
| EC-20 | Universal Clipboard copies from iPhone/iPad | [README](https://github.com/p0deje/Maccy), [R4 0.29.0](https://github.com/p0deje/Maccy/releases?page=4) | Recorded by default with source "Other device", not "iCloud". F-61 toggle ignores them. |
| EC-21 | IME composition (Japanese/Chinese/Korean) in search | [R2 2.0.0](https://github.com/p0deje/Maccy/releases?page=2), [R1 2.6.0](https://github.com/p0deje/Maccy/releases) | Search runs on committed text only. ↩ during composition confirms the conversion and does not select an item. |
| EC-22 | Non-QWERTY layouts (Dvorak – QWERTY ⌘, AZERTY) | [R5 0.26.0](https://github.com/p0deje/Maccy/releases?page=5), [R1 2.4.0](https://github.com/p0deje/Maccy/releases) | Synthetic paste uses the key code that types "v" in the current layout under ⌘. Hotkeys display layout-correct glyphs. |
| EC-23 | Caps Lock on when using ⌥P / ⌥⌫ / pin keys | [R5 0.27.0](https://github.com/p0deje/Maccy/releases?page=5) | Shortcuts match regardless of Caps Lock. |
| EC-24 | Evicted or cleared content remaining in the database file | [I#1496](https://github.com/p0deje/Maccy/issues/1496), [I#1603](https://github.com/p0deje/Maccy/issues/1603) | F-65 secure deletion. Content rows are deleted with their parent item. Free pages are zeroed (secure_delete) or vacuumed. |
| EC-25 | Copies made by clipAny itself (on selection) | [R5 0.26.0, 0.27.0](https://github.com/p0deje/Maccy/releases?page=5), [R5 0.24.0](https://github.com/p0deje/Maccy/releases?page=5) | Re-selecting an item updates its timestamp and keeps its original source app, without creating a new item. |
| EC-26 | Hotkey conflicts with a system or Services shortcut | [README FAQ](https://github.com/p0deje/Maccy) | Recorder detects registration failure and shows a message pointing to System Settings › Keyboard › Keyboard Shortcuts. |
| EC-27 | Browser autofill or other floating windows overlapping the popup | [R1 2.7.0](https://github.com/p0deje/Maccy/releases) | Popup window level is above standard floating panels. |
| EC-28 | Size limit reached while pins exist; lowering the size below the pin count | [R8 0.10.0](https://github.com/p0deje/Maccy/releases?page=8), [R1 2.7.1](https://github.com/p0deje/Maccy/releases) | Pins never count toward or get evicted by the limit. Operations at full capacity do not crash (unit test: size 1, 5 pins, 20 copies). |
| EC-29 | Paste action without Accessibility permission, or permission revoked later | [README FAQ](https://github.com/p0deje/Maccy), [R8 0.8.0](https://github.com/p0deje/Maccy/releases?page=8) | The item is still copied. No system (TCC) prompt appears automatically. clipAny shows its own explanation sheet with a "Grant access…" button, and the system Accessibility prompt appears only if the user clicks it (NFR-12). If "Paste automatically" is on and the permission was revoked, the same sheet appears on the next ↩. No silent failure. |
| EC-30 | Copy arrives while the popup is open | ASSUMPTION | The list updates live and the selection stays on the same item (not the same index). |
| EC-31 | Screen sharing / recording while the popup is open | Maccy hid the popup from screen sharing in 2.4.0, then reverted it in 2.4.1 because windows vanished on DisplayPort monitors ([R1](https://github.com/p0deje/Maccy/releases)) | v1 does not exclude the popup from capture (P2 opt-in setting, off by default, after testing on external displays). |
| EC-32 | App copies data lazily (promised data) or the pasteboard changes during read | ASSUMPTION | Read all types in one pass and retry once if changeCount changes mid-read. Abandon after 2 tries without crashing. |
| EC-33 | Several images in one copy, sharing a first image with an earlier copy | Human decision of 2026-11-24 (found by reading clipAny's code) | Image copies are equal only when every image matches, in order. A + B, then A + C gives two items, and nothing is lost. A copy with one image matches as before (EC-12). |
| EC-34 | The disk is full when a copy is recorded | Human decision of 2026-11-24 (found by reading clipAny's code) | The copy is not saved and the existing history is unchanged (NFR-18). A notice says so once, and again only after a later copy has been saved. The system clipboard is untouched. |

---

## 7. Open questions & assumptions

1. **Default search mode.** Maccy's current default isn't stated publicly (0.5.0 shipped fuzzy off). *Proposed:* Exact.
2. **Default highlight style.** *Proposed:* Bold (the original Maccy style). Colour is offered as an option.
3. **Image row height, preview delay, popup size defaults.** Not publicly documented. *Proposed:* 40 pt, 1500 ms (seen in a user config, I#1365), 450×500 pt.
4. **Defaults for launch at login, clear on quit, clear system clipboard, always paste plain, notifications, show special symbols.** Not documented. *Proposed:* all Off. Launch at login is offered in onboarding.
5. **Esc behaviour with a non-empty query.** *Proposed:* the first Esc clears the query and the second closes the popup.
6. **Paste-previous hotkey (F-10) default binding.** *Proposed:* unassigned by default to avoid conflicts. Suggested binding ⌥⇧⌘V.
7. **"Custom global Paste shortcut" in Maccy 2.0.0.beta.5** is ambiguous: it may mean honouring a remapped system ⌘V rather than a user hotkey. *Proposed:* clipAny synthesises ⌘V by layout-aware key code (EC-22), with no extra setting.
8. **Searchable-text cap per item.** *Proposed:* 100,000 characters (EC-01, NFR-06). Revisit after benchmarks.
9. **Maximum item size (F-66).** *Proposed:* 50 MB, behaviour "skip".
10. **Pin keys 0–9.** They would conflict with ⌘n quick select in user expectations. *Proposed:* disallow digits; allow A–Z minus A, V, W, Z, plus `[ ] ; ' . / - = \`.
11. **Native colour pasteboard capture (F-06).** Not documented in Maccy. *Proposed:* P2, stored as a colour item with a hex title.
12. **OCR on by default (F-18).** CPU cost on large histories is unknown. *Proposed:* on, processed in a low-priority background queue, images ≤ 20 MP only.
13. **Storage engine.** Not a requirement-level choice, but F-65 needs secure delete. *Proposed:* SQLite (GRDB or Core Data with `secure_delete=ON`) instead of SwiftData. Architect to confirm.
14. **Update cadence.** *Proposed:* Sparkle check every 24 h, user can disable.
15. **Pins tab.** Maccy 2.8 removed it. *Proposed:* clipAny keeps it (F-29) in addition to in-preview editing.

---

## 8. Sources

Primary (Maccy official):
1. https://maccy.app/
2. https://github.com/p0deje/Maccy (README, including Usage, Advanced settings, Ignoring copy types, FAQ, Localization)
3. https://github.com/p0deje/Maccy/blob/master/docs/keyboard-shortcut-password-fields.md
4. https://github.com/p0deje/Maccy/tree/master/docs
5. https://apps.apple.com/us/app/maccy/id1527619437
6. https://github.com/p0deje/Maccy/releases (2.3.0–2.8.0)
7. https://github.com/p0deje/Maccy/releases?page=2 (2.0.0.beta.11–2.2.1)
8. https://github.com/p0deje/Maccy/releases?page=3 (2.0.0.beta.1–beta.10)
9. https://github.com/p0deje/Maccy/releases?page=4 (0.27.1–1.0.0)
10. https://github.com/p0deje/Maccy/releases?page=5 (0.23.0–0.27.0)
11. https://github.com/p0deje/Maccy/releases?page=6 (0.18.1–0.22.2)
12. https://github.com/p0deje/Maccy/releases?page=7 (0.11.0–0.18.0)
13. https://github.com/p0deje/Maccy/releases?page=8 (0.5.0–0.10.0)
14. https://github.com/p0deje/Maccy/releases?page=9 (0.3.0–0.4.1)

GitHub issues and issue searches:
15. https://github.com/p0deje/Maccy/issues/861
16. https://github.com/p0deje/Maccy/issues/637
17. https://github.com/p0deje/Maccy/issues/1019
18. https://github.com/p0deje/Maccy/issues/1021
19. https://github.com/p0deje/Maccy/issues/1215
20. https://github.com/p0deje/Maccy/issues/1231
21. https://github.com/p0deje/Maccy/issues/1365
22. https://github.com/p0deje/Maccy/issues/1397
23. https://github.com/p0deje/Maccy/issues/1603
24. https://github.com/p0deje/Maccy/issues/1605
25. https://github.com/p0deje/Maccy/issues/1637
26. https://github.com/p0deje/Maccy/issues/1496 (title and summary via #1603)
27. https://github.com/p0deje/Maccy/issues/1408, /1518, /1520, /1563, /1610, /1421, /1432, /1136, /163, /864, /923, /1160, /1258, /1008, /978 (titles via issue searches)
28. https://github.com/p0deje/Maccy/issues?q=is%3Aissue+password
29. https://github.com/p0deje/Maccy/issues?q=is%3Aissue+sleep
30. https://github.com/p0deje/Maccy/issues?q=is%3Aissue+%22full+screen%22
31. https://github.com/p0deje/Maccy/issues?q=is%3Aissue+display+OR+monitor
32. https://github.com/p0deje/Maccy/issues?q=is%3Aissue+%22search+mode%22
33. https://github.com/p0deje/Maccy/issues?q=is%3Aissue+%22popup+position%22+OR+%22pop+up+at%22
34. https://github.com/p0deje/Maccy/issues?q=is%3Aissue+%22paste+previous%22+OR+%22previous+item%22

Secondary (used only to corroborate the default history size of 200 and the ⇧⌘C hotkey):
35. https://haffapi.pages.dev/posts/i-used-a-free-app-to-fix-my-biggest-problem-with-macos
36. https://cvibes.com/how-to-install-and-configure-maccy/
