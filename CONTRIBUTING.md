# Contributing to clipAny

Contributions are welcome: bug reports, fixes, tests and features. clipAny is released under the [MIT License](LICENSE); by contributing you agree that your contribution is released under it too.

## Build from source

You need a Mac with Apple Silicon, macOS 14 or later, and Xcode 16 or later.

```bash
git clone <repository URL>
cd clipAny
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
make bootstrap   # the pinned XcodeGen, SwiftLint, SwiftFormat and actionlint, into .tools/bin
make ci          # the same steps as CI: lint, format check, build, tests, coverage, checks
```

`make ci` runs UI tests, which take the keyboard focus: leave the Mac alone while it runs. With an Xcode other than the one CI uses, set `CLIPANY_ALLOW_ANY_XCODE=1`. Other targets: `make build`, `make test`, `make lint`, `make format` and `make perf` (see the `Makefile`).

Tests never touch your own clipAny data, preferences or clipboard: they use temporary folders, private pasteboards and settings kept in memory.

## How we work

- **Tests first.** A fix starts with a test that fails without it; a feature starts with tests for what it should do. Don't weaken or skip an existing test to make a change pass.
- **Conventional Commits**, for example `fix(search): keep the selection when the query changes`, with the task or issue it belongs to.
- **Zero warnings:** `swiftlint --strict` and `swiftformat --lint` report nothing (`make lint`; `make format` fixes the formatting).
- Keep a pull request to one change, and describe what it changes and how it was tested.
- New user-facing text goes into `App/Resources/Localizable.xcstrings`.

## Clean room

clipAny is an original implementation. **Never copy code, icons, images, strings or branding from Maccy or any other app**, and don't paste code whose licence you don't know. Describe behaviour in your own words and write the code yourself. If you have read another clipboard manager's source, say so in the pull request.

## Reporting a bug

Open a GitHub issue with:

- what you did, step by step;
- what you expected, and what happened instead;
- your macOS version, your Mac, and the clipAny version (About clipAny);
- whether it happens every time.

Leave out anything from your clipboard history you wouldn't want to be public. For a security problem, don't open an issue: see [SECURITY.md](SECURITY.md).
