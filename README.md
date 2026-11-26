# clipAny

A keyboard-first clipboard history for macOS. clipAny keeps what you copy, finds it again as you type, and pastes it where you are, without your hands leaving the keyboard. Your history stays on your Mac.

Requires macOS 14 or later on a Mac with Apple Silicon.

## Features

- **History of everything you copy:** text, rich text, HTML, images, files and colours, shown in a small popup you open with ⇧⌘C or from the menu bar.
- **Search as you type,** in exact, fuzzy, regular-expression or mixed mode, including text recognised in images.
- **Copy, paste, or paste without formatting** the item you pick. Automatic paste is optional and asks for the Accessibility permission only when you turn it on.
- **Pins** with their own keys, **protected items** that are never removed by the size limit or a normal clear, and a **snippets** group for text you reuse.
- **Preview** of the selected item, with editing for pinned text.
- **Privacy controls:** copies that apps mark as concealed or transient (such as passwords) are never saved; ignore apps, content types or regular expressions; pause recording; delete items securely; expire old items; limit the size of what is kept.
- **Export and import** as JSON, **Shortcuts** actions, optional notifications, launch at login, and automatic updates.

## Download

Download clipAny from the clipAny website: <https://clipany.example.invalid/> *(placeholder until the website exists)*. The same files are attached to each [GitHub release](../../releases), with their SHA-256 checksums.

clipAny is not notarized by Apple, so macOS asks you to confirm two things:

1. **The first time you open it,** macOS says it can't check the app. Open **System Settings › Privacy & Security**, scroll to the message about clipAny and click **Open Anyway**, then confirm.
2. **After every update,** automatic paste needs the Accessibility permission again, because macOS ties the permission to the exact app it was given to. Open **System Settings › Privacy & Security › Accessibility**, select clipAny, remove it with **−**, then add it again with **+** (or click **Grant access…** when clipAny asks). Copying and the rest of clipAny work without it.

Updates are signed with clipAny's own key, and clipAny installs only updates whose signature matches.

## Keyboard shortcuts

| Where | Keys | What it does |
|---|---|---|
| Anywhere | ⇧⌘C | Open the popup (change it in Settings › General) |
| Anywhere | hold ⇧⌘, tap C | Cycle through the history; release to choose (History cycling) |
| Popup | type | Search |
| Popup | ↑ ↓, ⌃J ⌃K, ⌃N ⌃P, Page Up, Page Down | Move the selection |
| Popup | ↩ / ⌘1…⌘9 | Copy the selected / numbered item |
| Popup | ⌥↩ / ⌥1…⌥9 | Paste it |
| Popup | ⌥⇧↩ / ⌥⇧1…⌥⇧9 | Paste it without formatting |
| Popup | ↩ with no results | Add the search text as a new item |
| Popup | ⌥⌫ | Delete the item |
| Popup | ⌥P | Pin or unpin it |
| Popup | ⌥L | Protect it, or remove the protection |
| Popup | ⌘ + a pin's key | Choose that pin, like ↩ |
| Popup | ⌘0 | Show the snippets, or the history again |
| Popup | ⌃Space | Show or hide the preview |
| Popup | ⌥⌘⌫ / ⇧⌥⌘⌫ | Clear the history (pins stay) / clear everything |
| Popup | ⌘, | Settings |
| Popup | Esc | Close |

Several popup keys (delete, pin, protect, preview) can be changed in Settings. In the search field, ⌃W, ⌃H, ⌃U and ⌘⌫ edit the text as in other macOS text fields.

## Privacy

- **Nothing leaves your Mac.** clipAny has no account, no analytics and no crash reporting. Its only network connection is the update check, once a day; turn it off in Settings › General (Check for updates automatically).
- Copies that apps mark as concealed, transient or auto-generated, as password managers do, are never written to disk.
- Deleting, clearing or expiring items overwrites their data on disk.

### Where your data is

- The history: `~/Library/Application Support/clipAny/` (a database, and image files for larger items), readable only by your user account.
- The settings: clipAny's preferences (`com.clipany.app`).

**Settings › Advanced › Erase all data…** deletes both and starts clipAny again with the defaults.

## Build from source

```bash
git clone <repository URL>
cd clipAny
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
make bootstrap   # the pinned build tools, into .tools/bin
make generate    # clipAny.xcodeproj from project.yml
make build
```

Then open `clipAny.xcodeproj` in Xcode, or run the tests with `make ci`. See [CONTRIBUTING.md](CONTRIBUTING.md) for how to work on clipAny.

## Licence

clipAny is released under the [MIT License](LICENSE). Copyright (c) 2026 Binary Code Lab.

### Third-party software

clipAny uses these open-source packages. Their full licence texts are in [App/Resources/ThirdPartyNotices](App/Resources/ThirdPartyNotices) and in the app's About window.

- [GRDB.swift](https://github.com/groue/GRDB.swift), MIT License
- [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts), MIT License
- [Sparkle](https://github.com/sparkle-project/Sparkle), MIT License, which includes code under its own BSD, MIT and zlib licences

## Security

Please report security problems privately: see [SECURITY.md](SECURITY.md).
