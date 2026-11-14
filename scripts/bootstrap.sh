#!/usr/bin/env bash
# Installs the pinned dev tools (XcodeGen, SwiftLint, SwiftFormat, actionlint) into
# .tools/bin, from their release artefacts, after verifying each archive's SHA-256
# against scripts/tool-versions.env (ADR-0012 §4).
#
#   scripts/bootstrap.sh                download (if needed), verify, install
#   scripts/bootstrap.sh --verify-only  re-verify the cached archives; no network,
#                                       non-zero on any missing or mismatching archive
#   scripts/bootstrap.sh --self-test    proves that a tampered checksum fails
#
# TOOL_VERSIONS_FILE overrides the pin file (used by --self-test).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TOOLS="$ROOT/.tools"
DOWNLOADS="$TOOLS/downloads"
VERSIONS_FILE="${TOOL_VERSIONS_FILE:-$ROOT/scripts/tool-versions.env}"
TOOL_NAMES=(XCODEGEN SWIFTLINT SWIFTFORMAT ACTIONLINT)

log() { printf 'bootstrap: %s\n' "$*" >&2; }

load_versions() {
    [[ -f "$VERSIONS_FILE" ]] || {
        log "ERROR: pin file not found: $VERSIONS_FILE"
        exit 1
    }
    # shellcheck source=tool-versions.env
    source "$VERSIONS_FILE"
}

# field <TOOL> <FIELD>: e.g. field SWIFTLINT URL
field() {
    local name="${1}_${2}"
    printf '%s' "${!name:?$name is not set in $VERSIONS_FILE}"
}

archive_path() {
    local tool="$1" url
    url="$(field "$tool" URL)"
    printf '%s/%s-%s-%s' "$DOWNLOADS" "$(tr '[:upper:]' '[:lower:]' <<<"$tool")" "$(field "$tool" VERSION)" "${url##*/}"
}

sha256_of() { shasum -a 256 "$1" | awk '{print $1}'; }

# verify <TOOL>: 0 if the cached archive exists and matches the pinned SHA-256.
verify() {
    local tool="$1" archive expected actual
    archive="$(archive_path "$tool")"
    expected="$(field "$tool" SHA256)"
    if [[ ! -f "$archive" ]]; then
        log "MISSING $tool archive $archive"
        return 1
    fi
    actual="$(sha256_of "$archive")"
    if [[ "$actual" != "$expected" ]]; then
        log "CHECKSUM MISMATCH for $tool $(field "$tool" VERSION): expected $expected, got $actual ($archive)"
        return 1
    fi
    log "ok $tool $(field "$tool" VERSION) sha256=$actual"
}

download() {
    local tool="$1" archive url tmp
    archive="$(archive_path "$tool")"
    url="$(field "$tool" URL)"
    mkdir -p "$DOWNLOADS"
    if [[ -f "$archive" ]] && verify "$tool" 2>/dev/null; then
        return 0
    fi
    log "downloading $tool $(field "$tool" VERSION) from $url"
    tmp="$archive.part"
    curl --fail --silent --show-error --location --retry 3 --output "$tmp" "$url"
    mv "$tmp" "$archive"
}

install_tool() {
    local tool="$1" version archive dest stamp lower
    lower="$(tr '[:upper:]' '[:lower:]' <<<"$tool")"
    version="$(field "$tool" VERSION)"
    archive="$(archive_path "$tool")"
    dest="$TOOLS/$lower-$version"
    stamp="$dest/.sha256"
    mkdir -p "$TOOLS/bin"

    if [[ -f "$stamp" && "$(cat "$stamp")" == "$(field "$tool" SHA256)" ]]; then
        log "$tool $version already installed"
    else
        rm -rf "$dest"
        mkdir -p "$dest"
        case "$archive" in
            *.zip) unzip -q -o "$archive" -d "$dest" ;;
            *.tar.gz) tar -xzf "$archive" -C "$dest" ;;
            *)
                log "ERROR: unknown archive type: $archive"
                exit 1
                ;;
        esac
        field "$tool" SHA256 >"$stamp"
    fi

    local binary
    binary="$dest/$(field "$tool" BIN)"
    [[ -x "$binary" ]] || {
        log "ERROR: $binary is missing or not executable"
        exit 1
    }
    # A wrapper rather than a symlink: XcodeGen finds its share/ folder relative to
    # its real location.
    printf '#!/usr/bin/env bash\nexec "%s" "$@"\n' "$binary" >"$TOOLS/bin/$lower"
    chmod +x "$TOOLS/bin/$lower"
}

bootstrap() {
    load_versions
    local tool
    for tool in "${TOOL_NAMES[@]}"; do
        download "$tool"
        verify "$tool" || {
            log "ERROR: refusing to install $tool: checksum verification failed"
            exit 1
        }
        install_tool "$tool"
    done
    log "installed into $TOOLS/bin:"
    "$TOOLS/bin/xcodegen" --version >&2
    printf 'SwiftLint %s\n' "$("$TOOLS/bin/swiftlint" version)" >&2
    printf 'SwiftFormat %s\n' "$("$TOOLS/bin/swiftformat" --version)" >&2
    printf 'actionlint %s\n' "$("$TOOLS/bin/actionlint" -version | head -n 1)" >&2
}

verify_only() {
    load_versions
    local tool failures=0
    for tool in "${TOOL_NAMES[@]}"; do
        verify "$tool" || failures=$((failures + 1))
    done
    if ((failures > 0)); then
        log "verify-only: $failures archive(s) failed verification"
        return 1
    fi
    log "verify-only: all ${#TOOL_NAMES[@]} archives match $VERSIONS_FILE"
}

self_test() {
    local tmp script="$ROOT/scripts/bootstrap.sh"
    tmp="$(mktemp -d)"
    trap 'rm -rf "$tmp"' RETURN

    if ! TOOL_VERSIONS_FILE="$VERSIONS_FILE" bash "$script" --verify-only; then
        log "self-test: FAIL: the untampered pins do not verify (run scripts/bootstrap.sh first)"
        return 1
    fi
    # Flip the first hex digit of the XcodeGen checksum.
    sed -E 's/^(XCODEGEN_SHA256=)([0-9a-f])/\1X\2/; s/^(XCODEGEN_SHA256=)X0/\11/; s/^(XCODEGEN_SHA256=)X[1-9a-f]/\10/' \
        "$VERSIONS_FILE" >"$tmp/tool-versions.env"
    if cmp -s "$VERSIONS_FILE" "$tmp/tool-versions.env"; then
        log "self-test: FAIL: could not tamper the checksum"
        return 1
    fi
    if TOOL_VERSIONS_FILE="$tmp/tool-versions.env" bash "$script" --verify-only; then
        log "self-test: FAIL: a tampered checksum verified"
        return 1
    fi
    log "self-test: ok (untampered pins verify; a tampered checksum exits non-zero)"
}

case "${1:-}" in
    "") bootstrap ;;
    --verify-only) verify_only ;;
    --self-test) self_test ;;
    *)
        log "usage: $0 [--verify-only|--self-test]"
        exit 2
        ;;
esac
