#!/usr/bin/env bash
# Selects the Xcode used to build clipAny (ADR-0012 §3).
#
#   CI=true      Picks the newest /Applications/Xcode_16*.app. Fails if there is none.
#                CLIPANY_ALLOW_ANY_XCODE is ignored.
#   local        Uses the currently selected Xcode ($DEVELOPER_DIR, else xcode-select).
#                Xcode 16 is accepted as is. Any other version needs
#                CLIPANY_ALLOW_ANY_XCODE=1, which prints a "not the CI toolchain"
#                warning; without it the script exits non-zero.
#
# Output: the selected DEVELOPER_DIR on stdout (one line); diagnostics, including
# `xcodebuild -version` and `swift --version`, on stderr. In GitHub Actions the
# selection is also appended to $GITHUB_ENV for later steps.
#
# Usage: DEVELOPER_DIR="$(scripts/select-xcode.sh)" && export DEVELOPER_DIR
#        scripts/select-xcode.sh --self-test
set -euo pipefail

REQUIRED_MAJOR=16
SEARCH_DIR="${CLIPANY_XCODE_SEARCH_DIR:-/Applications}"

log() { printf '%s\n' "$*" >&2; }
fail() {
    log "select-xcode: ERROR: $*"
    exit 1
}

select_xcode() {
    local developer_dir
    if [[ "${CI:-}" == "true" ]]; then
        if [[ -n "${CLIPANY_ALLOW_ANY_XCODE:-}" ]]; then
            log "select-xcode: CLIPANY_ALLOW_ANY_XCODE is ignored when CI=true; CI always uses Xcode $REQUIRED_MAJOR."
        fi
        local newest=""
        newest="$(find "$SEARCH_DIR" -maxdepth 1 -name "Xcode_${REQUIRED_MAJOR}*.app" -type d 2>/dev/null | sort -V | tail -n 1)"
        [[ -n "$newest" ]] || fail "CI=true but no $SEARCH_DIR/Xcode_${REQUIRED_MAJOR}*.app is installed."
        developer_dir="$newest/Contents/Developer"
    else
        developer_dir="${DEVELOPER_DIR:-$(xcode-select -p 2>/dev/null || true)}"
        [[ -n "$developer_dir" ]] || fail "no Xcode is selected. Install Xcode, or export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer."
        if [[ "$developer_dir" == *CommandLineTools* ]]; then
            fail "the Command Line Tools are selected ($developer_dir), not Xcode. Export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer or run xcode-select -s."
        fi
    fi

    local version_output version major
    version_output="$(DEVELOPER_DIR="$developer_dir" xcodebuild -version 2>&1)" ||
        fail "xcodebuild -version failed for $developer_dir: $version_output"
    version="$(awk '/^Xcode /{print $2; exit}' <<<"$version_output")"
    major="${version%%.*}"
    [[ -n "$major" ]] || fail "could not parse the Xcode version from: $version_output"

    log "select-xcode: candidate DEVELOPER_DIR=$developer_dir"
    log "$version_output"
    DEVELOPER_DIR="$developer_dir" swift --version 2>&1 | sed 's/^/    /' >&2 || true

    if [[ "$major" != "$REQUIRED_MAJOR" ]]; then
        if [[ "${CI:-}" == "true" ]]; then
            fail "CI requires Xcode $REQUIRED_MAJOR, found Xcode $version at $developer_dir."
        elif [[ "${CLIPANY_ALLOW_ANY_XCODE:-}" == "1" ]]; then
            log "select-xcode: WARNING: using Xcode $version at $developer_dir. This is NOT the CI toolchain (Xcode $REQUIRED_MAJOR on macos-14);"
            log "select-xcode: WARNING: a local pass does not prove Xcode $REQUIRED_MAJOR compatibility (ADR-0012)."
        else
            fail "Xcode $version is selected, but clipAny's CI toolchain is Xcode $REQUIRED_MAJOR. To build locally with this Xcode anyway, set CLIPANY_ALLOW_ANY_XCODE=1 (for example: CLIPANY_ALLOW_ANY_XCODE=1 make ci)."
        fi
    fi

    log "select-xcode: selected DEVELOPER_DIR=$developer_dir"

    if [[ "${CI:-}" == "true" && -n "${GITHUB_ENV:-}" ]]; then
        echo "DEVELOPER_DIR=$developer_dir" >>"$GITHUB_ENV"
    fi
    printf '%s\n' "$developer_dir"
}

self_test() {
    local script tmp stub failures=0
    script="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
    tmp="$(mktemp -d)"
    trap 'rm -rf "$tmp"' RETURN
    stub="$tmp/bin"
    mkdir -p "$stub" "$tmp/Applications/Xcode.app/Contents/Developer"
    cat >"$stub/xcodebuild" <<'STUB'
#!/usr/bin/env bash
printf 'Xcode %s\nBuild version STUB\n' "${STUB_XCODE_VERSION:?}"
STUB
    cat >"$stub/swift" <<'STUB'
#!/usr/bin/env bash
echo "Apple Swift version (stub)"
STUB
    chmod +x "$stub/xcodebuild" "$stub/swift"
    local xcode27="$tmp/Applications/Xcode.app/Contents/Developer"

    # run <name> <expected: zero|nonzero> <must-contain or ""> <env assignments…>
    run_case() {
        local name="$1" expect="$2" needle="$3"
        shift 3
        local output status=0
        output="$(env -i HOME="$HOME" PATH="$stub:/usr/bin:/bin" CLIPANY_XCODE_SEARCH_DIR="$tmp/Applications" "$@" \
            bash "$script" 2>&1)" || status=$?
        local ok=1
        [[ "$expect" == "zero" && $status -ne 0 ]] && ok=0
        [[ "$expect" == "nonzero" && $status -eq 0 ]] && ok=0
        [[ -n "$needle" && "$output" != *"$needle"* ]] && ok=0
        if ((ok)); then
            echo "ok    ($name) exit=$status"
        else
            echo "FAIL  ($name) exit=$status, expected $expect${needle:+ and output containing '$needle'}"
            sed 's/^/        /' <<<"$output"
            failures=$((failures + 1))
        fi
    }

    run_case "a: CI=true, only Xcode 27" nonzero "Xcode_16*.app is installed" \
        CI=true STUB_XCODE_VERSION=27.2 DEVELOPER_DIR="$xcode27"
    run_case "b: CI=true + override, only Xcode 27" nonzero "ignored when CI=true" \
        CI=true CLIPANY_ALLOW_ANY_XCODE=1 STUB_XCODE_VERSION=27.2 DEVELOPER_DIR="$xcode27"
    run_case "c: local, Xcode 27, no override" nonzero "set CLIPANY_ALLOW_ANY_XCODE=1" \
        STUB_XCODE_VERSION=27.2 DEVELOPER_DIR="$xcode27"
    run_case "d: local, Xcode 27, override" zero "NOT the CI toolchain" \
        CLIPANY_ALLOW_ANY_XCODE=1 STUB_XCODE_VERSION=27.2 DEVELOPER_DIR="$xcode27"
    run_case "e: local, Command Line Tools selected" nonzero "Command Line Tools" \
        CLIPANY_ALLOW_ANY_XCODE=1 STUB_XCODE_VERSION=27.2 DEVELOPER_DIR=/Library/Developer/CommandLineTools

    mkdir -p "$tmp/Applications/Xcode_16.2.app/Contents/Developer" "$tmp/Applications/Xcode_16.4.app/Contents/Developer"
    run_case "f: CI=true picks the newest Xcode_16*" zero "Xcode_16.4.app" \
        CI=true STUB_XCODE_VERSION=16.4
    run_case "g: local, Xcode 16, no override" zero "" \
        STUB_XCODE_VERSION=16.2 DEVELOPER_DIR="$tmp/Applications/Xcode_16.2.app/Contents/Developer"

    if ((failures > 0)); then
        echo "select-xcode self-test: $failures case(s) failed" >&2
        return 1
    fi
    echo "select-xcode self-test: all cases passed"
}

case "${1:-}" in
    --self-test) self_test ;;
    "") select_xcode ;;
    *)
        log "usage: $0 [--self-test]"
        exit 2
        ;;
esac
