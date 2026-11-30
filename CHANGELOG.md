# Changelog

All notable changes to clipAny are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.0.0] - not released yet

The first release.

### Added

- Clipboard history in a keyboard-first popup (⇧⌘C), opened from the menu bar too.
- Text, rich text, HTML, images, files and colours; search in exact, fuzzy, regex and mixed modes, with text found in images.
- Pins with their own keys, protected items, a snippets group, and a preview that can edit pinned text.
- Paste, paste without formatting and automatic paste (with the Accessibility permission, asked for only when you turn it on).
- A hotkey that pastes the previous item without opening the popup (none set by default; ⌥⇧⌘V is suggested).
- Save an image from the preview to a file with ⌘S.
- Privacy: concealed and transient copies (such as passwords) are never saved; ignore apps, types and regular expressions; secure deletion; per-item expiry and an age limit; a maximum item size.
- macOS's clipboard privacy setting is respected: when it asks before apps read the clipboard, clipAny explains why once, and pauses recording while the setting is Ask.
- JSON export and import, Shortcuts actions, notifications, launch at login, and updates through Sparkle.
- An original app icon, and the third-party licence notices in About.

### Known limitations

- Requires macOS 14 or later on a Mac with Apple Silicon.
- English only.
- Not notarized by Apple: the first time you open it, confirm it in System Settings › Privacy & Security. After every update, automatic paste needs the Accessibility permission again. The README explains both steps.
