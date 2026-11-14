#!/usr/bin/env bash
# Runs SwiftLint (strict) and SwiftFormat (lint mode) on the repository.
# Uses the pinned tools in .tools/bin when present (make bootstrap), else PATH.
#   scripts/lint.sh               both linters
#   scripts/lint.sh swiftlint     SwiftLint only
#   scripts/lint.sh swiftformat   SwiftFormat only
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
export PATH="$ROOT/.tools/bin:$PATH"

run_swiftlint() {
    echo "==> swiftlint $(swiftlint version) --strict"
    swiftlint lint --strict --quiet
}

run_swiftformat() {
    echo "==> swiftformat $(swiftformat --version) --lint ."
    swiftformat --lint . --quiet
}

case "${1:-all}" in
    swiftlint) run_swiftlint ;;
    swiftformat) run_swiftformat ;;
    all)
        run_swiftlint
        run_swiftformat
        ;;
    *)
        echo "usage: $0 [swiftlint|swiftformat|all]" >&2
        exit 2
        ;;
esac
echo "lint: clean"
