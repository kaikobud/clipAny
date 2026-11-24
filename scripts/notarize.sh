#!/usr/bin/env bash
# Notarizes and staples a signed app or DMG (T-087, architecture §12.3 step 5, NFR-17).
#
#   scripts/notarize.sh <clipAny.app>      before packaging: a ZIP can't be stapled, so the app in it must be
#   scripts/notarize.sh <clipAny-X.Y.Z.dmg>
#   scripts/notarize.sh --check-env        are the credentials set and well formed?
#   scripts/notarize.sh --self-test        with stubs for Apple's tools; nothing is uploaded
#
# Submits with notarytool and waits. Anything but "Accepted" prints Apple's log and fails.
# Then staples, validates the ticket, and Gatekeeper must say "Notarized Developer ID".
#
# The credentials are an App Store Connect API key, from the environment only (the
# repository has placeholders at most). The key is written to a private temporary folder
# for notarytool and removed at the end; nothing prints it.
#   ASC_KEY_ID         10-character key ID
#   ASC_ISSUER_ID      issuer UUID
#   ASC_KEY_P8_BASE64  the .p8 file, base64
#   NOTARIZE_TIMEOUT   optional, how long to wait for Apple (30m by default)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SELF="$ROOT/scripts/notarize.sh"
TEMP=""

say() { echo "notarize: $*"; }
fail() {
    echo "notarize: ERROR: $1" >&2
    exit "${2:-1}"
}
# shellcheck disable=SC2329 # called by the trap
cleanup() { [[ -z "$TEMP" ]] || rm -rf "${TEMP:?}"; }
trap cleanup EXIT

decode_key() { printf '%s' "${ASC_KEY_P8_BASE64:-}" | base64 -D 2>/dev/null; }

check_env() {
    local missing=0
    if ! [[ "${ASC_KEY_ID:-}" =~ ^[A-Z0-9]{10}$ ]]; then
        echo "notarize: ASC_KEY_ID must be the 10-character key ID" >&2
        missing=1
    fi
    if ! [[ "${ASC_ISSUER_ID:-}" =~ ^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$ ]]; then
        echo "notarize: ASC_ISSUER_ID must be the issuer UUID" >&2
        missing=1
    fi
    if ! decode_key | grep -q -- '-----BEGIN PRIVATE KEY-----'; then
        echo "notarize: ASC_KEY_P8_BASE64 must be the base64 of the .p8 key" >&2
        missing=1
    fi
    return "$missing"
}

# json_field <key>: a top-level string from JSON on stdin, empty when it isn't there.
json_field() {
    python3 -I -c '
import json, sys
try:
    value = json.load(sys.stdin).get(sys.argv[1], "")
except (ValueError, AttributeError):
    value = ""
print(value)' "$1"
}

gatekeeper() {
    local output
    output="$(spctl -a -vv "$@" 2>&1)" || fail "Gatekeeper refused it: $output"
    [[ "$output" == *"source=Notarized Developer ID"* ]] || fail "Gatekeeper didn't say 'Notarized Developer ID': $output"
}

notarize() {
    local target="$1" upload output status id
    local -a credentials
    case "$target" in
        *.app) [[ -d "$target" ]] || fail "no app at $target" 2 ;;
        *.dmg) [[ -f "$target" ]] || fail "no disk image at $target" 2 ;;
        *) fail "only an .app or a .dmg can be notarized here" 2 ;;
    esac
    check_env || fail "set the variables above" 2

    TEMP="$(mktemp -d)"
    chmod 700 "$TEMP"
    (umask 077 && decode_key >"$TEMP/key.p8")
    credentials=(--key "$TEMP/key.p8" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID")
    upload="$target"
    if [[ "$target" == *.app ]]; then
        # notarytool takes an archive; only the stapled app is kept.
        upload="$TEMP/upload.zip"
        ditto -c -k --sequesterRsrc --keepParent "$target" "$upload"
    fi

    say "submitting $(basename "$target")"
    output="$(xcrun notarytool submit "$upload" "${credentials[@]}" --wait --timeout "${NOTARIZE_TIMEOUT:-30m}" --output-format json)" || true
    status="$(json_field status <<<"$output")"
    id="$(json_field id <<<"$output")"
    if [[ "$status" != Accepted ]]; then
        echo "notarize: the submission is '${status:-unknown}' (id ${id:-none})" >&2
        if [[ -n "$id" ]]; then
            xcrun notarytool log "$id" "${credentials[@]}" >&2 || echo "notarize: the log could not be fetched" >&2
        else
            echo "$output" >&2
        fi
        fail "not notarized"
    fi

    xcrun stapler staple "$target"
    xcrun stapler validate "$target"
    if [[ "$target" == *.app ]]; then
        gatekeeper "$target"
    else
        gatekeeper -t install "$target"
    fi
    say "ok: $(basename "$target") is notarized and stapled (id $id)"
}

failures=0
# expect <label> <exit status> <expected text> <variables…> -- <arguments…>; with stub tools.
expect() {
    local label="$1" want="$2" text="$3" output status=0
    local -a variables=()
    shift 3
    while [[ "$1" != -- ]]; do
        variables+=("$1")
        shift
    done
    shift
    : >"$TEMP/calls"
    # The stubs come first on the PATH, so no call reaches Apple.
    output="$(env -u ASC_KEY_ID -u ASC_ISSUER_ID -u ASC_KEY_P8_BASE64 PATH="$TEMP/stubs:$PATH" CALLS="$TEMP/calls" \
        ${variables[@]+"${variables[@]}"} bash "$SELF" "$@" 2>&1)" || status=$?
    if [[ $status -eq $want && "$output" == *"$text"* && "$output" != *"SECRET-KEY-BYTES"* ]]; then
        echo "ok    $label"
    else
        echo "FAIL  $label (exit $status, expected $want with \"$text\"):"
        sed 's/^/        /' <<<"$output"
        failures=$((failures + 1))
    fi
}

# called <label> <text> [not]: what the stub tools were asked to do in the last case.
called() {
    local found=no
    grep -q -- "$2" "$TEMP/calls" && found=yes
    if [[ "$found" == "$([[ "${3:-}" == not ]] && echo no || echo yes)" ]]; then
        echo "ok    $1"
    else
        echo "FAIL  $1:"
        sed 's/^/        /' "$TEMP/calls"
        failures=$((failures + 1))
    fi
}

self_test() {
    TEMP="$(mktemp -d)"
    mkdir -p "$TEMP/stubs" "$TEMP/Sample.app/Contents"
    echo image >"$TEMP/Sample.dmg"
    cat >"$TEMP/stubs/xcrun" <<'STUB'
#!/bin/bash
echo "xcrun $*" >>"$CALLS"
case "$1 $2" in
    "notarytool submit")
        [[ "$(stat -f %Lp "$5")" == 600 ]] && echo "key is 600" >>"$CALLS"
        [[ -n "${STUB_NO_JSON:-}" ]] && { echo "network unreachable"; exit 69; }
        echo "{\"id\": \"1234\", \"status\": \"${STUB_STATUS:-Accepted}\", \"message\": \"done\"}" ;;
    "notarytool log") echo "LOG: the signature does not include a secure timestamp" ;;
    "stapler staple") exit "${STUB_STAPLE:-0}" ;;
    "stapler validate") exit "${STUB_VALIDATE:-0}" ;;
    *) exit 64 ;;
esac
STUB
    cat >"$TEMP/stubs/spctl" <<'STUB'
#!/bin/bash
echo "spctl $*" >>"$CALLS"
echo "${!#}: accepted"
echo "source=${STUB_SOURCE:-Notarized Developer ID}"
exit "${STUB_SPCTL:-0}"
STUB
    chmod +x "$TEMP/stubs/xcrun" "$TEMP/stubs/spctl"

    local key issuer=ASC_ISSUER_ID=00000000-0000-0000-0000-000000000000
    key="ASC_KEY_P8_BASE64=$(printf -- '-----BEGIN PRIVATE KEY-----\nSECRET-KEY-BYTES\n-----END PRIVATE KEY-----\n' | base64)"
    local -a ok=(ASC_KEY_ID=ABCDE12345 "$issuer" "$key")

    expect "--check-env names the missing key ID" 1 "ASC_KEY_ID" -- --check-env
    expect "--check-env names the missing issuer" 1 "ASC_ISSUER_ID" -- --check-env
    expect "--check-env names the missing key" 1 "ASC_KEY_P8_BASE64" -- --check-env
    expect "--check-env refuses a malformed issuer" 1 "ASC_ISSUER_ID" ASC_KEY_ID=ABCDE12345 ASC_ISSUER_ID=x "$key" -- --check-env
    expect "--check-env refuses a key that isn't base64 of a .p8" 1 "ASC_KEY_P8_BASE64" ASC_KEY_ID=ABCDE12345 "$issuer" ASC_KEY_P8_BASE64=bm8= -- --check-env
    expect "--check-env accepts well-formed placeholders" 0 "credentials are set" "${ok[@]}" -- --check-env
    called "--check-env contacts nobody" . not

    expect "without credentials nothing is submitted" 2 "set the variables above" -- "$TEMP/Sample.dmg"
    called "  (no call was made)" . not
    expect "a missing file is refused" 2 "no disk image" "${ok[@]}" -- "$TEMP/none.dmg"
    expect "a ZIP is refused" 2 "only an .app or a .dmg" "${ok[@]}" -- "$TEMP/Sample.zip"

    expect "an accepted DMG is stapled" 0 "ok: Sample.dmg is notarized" "${ok[@]}" -- "$TEMP/Sample.dmg"
    called "  (submitted with --wait and JSON)" "submit $TEMP/Sample.dmg --key .* --wait --timeout 30m --output-format json"
    called "  (the key file is private)" "key is 600"
    called "  (validated)" "stapler validate $TEMP/Sample.dmg"
    called "  (assessed as an installer)" "spctl -a -vv -t install $TEMP/Sample.dmg"
    expect "an accepted app is stapled itself" 0 "ok: Sample.app is notarized" "${ok[@]}" -- "$TEMP/Sample.app"
    called "  (submitted as a ZIP)" "submit .*/upload.zip "
    called "  (stapled)" "stapler staple $TEMP/Sample.app"
    called "  (assessed as an app)" "spctl -a -vv $TEMP/Sample.app"

    expect "a refused submission prints Apple's log" 1 "LOG: the signature does not include" STUB_STATUS=Invalid "${ok[@]}" -- "$TEMP/Sample.dmg"
    called "  (and is not stapled)" "stapler" not
    expect "a timed-out submission fails" 1 "'In Progress'" "STUB_STATUS=In Progress" "${ok[@]}" -- "$TEMP/Sample.dmg"
    expect "an answer that isn't JSON fails" 1 "network unreachable" STUB_NO_JSON=1 "${ok[@]}" -- "$TEMP/Sample.dmg"
    called "  (and is not stapled)" "stapler" not
    expect "a failed staple fails" 1 "" STUB_STAPLE=1 "${ok[@]}" -- "$TEMP/Sample.dmg"
    expect "an invalid ticket fails" 1 "" STUB_VALIDATE=1 "${ok[@]}" -- "$TEMP/Sample.dmg"
    expect "Gatekeeper refusing fails" 1 "Gatekeeper refused it" STUB_SPCTL=3 "${ok[@]}" -- "$TEMP/Sample.dmg"
    expect "Developer ID without notarization fails" 1 "didn't say 'Notarized Developer ID'" "STUB_SOURCE=Developer ID" "${ok[@]}" -- "$TEMP/Sample.app"

    if ((failures > 0)); then
        echo "notarize self-test: $failures check(s) failed" >&2
        return 1
    fi
    echo "notarize self-test: all checks passed"
}

case "${1:-}" in
    --check-env)
        check_env || exit 1
        say "the credentials are set"
        ;;
    --self-test) self_test ;;
    "" | -*) fail "usage: $0 <app or dmg> | --check-env | --self-test" 2 ;;
    *) notarize "$1" ;;
esac
