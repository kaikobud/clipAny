#!/usr/bin/env bash
# Checks that the repository tree matches docs/02-architecture.md §2.1.
# Prints every required directory with its status and exits non-zero if any is missing.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

REQUIRED_DIRS=(
    "App/Sources"
    "App/Resources"
    "Packages/ClipAnyKit"
    "Tests/ClipAnyAppTests"
    "Tests/ClipAnyPerfTests"
    "Tests/ClipAnyUITests"
    "Tests/TestPlans"
    "scripts"
    ".github/workflows"
    "docs"
    "docs/adr"
)

# ClipAnyKit module targets (ADR-0002) and their test targets.
KIT_TARGETS=(
    ClipShared ClipSettings ClipSettingsUI ClipHistory ClipMonitor ClipSearch
    ClipPermissions ClipPaster ClipHotkeys ClipPopupUI ClipMenuBar ClipUpdates
)
for target in "${KIT_TARGETS[@]}"; do
    REQUIRED_DIRS+=("Packages/ClipAnyKit/Sources/$target" "Packages/ClipAnyKit/Tests/${target}Tests")
done
REQUIRED_DIRS+=("Packages/ClipAnyKit/Sources/ClipTestSupport" "Packages/ClipAnyKit/Tests/ClipPerfKitTests")

missing=0
for dir in "${REQUIRED_DIRS[@]}"; do
    if [[ -d "$ROOT/$dir" ]]; then
        printf 'ok       %s\n' "$dir"
    else
        printf 'MISSING  %s\n' "$dir"
        missing=$((missing + 1))
    fi
done

if ((missing > 0)); then
    printf 'check-skeleton: %d required director%s missing\n' "$missing" "$([[ $missing -eq 1 ]] && echo y || echo ies)" >&2
    exit 1
fi
printf 'check-skeleton: all %d required directories present\n' "${#REQUIRED_DIRS[@]}"
