#!/usr/bin/env bash
# Signs a release ZIP and writes its Sparkle appcast (T-088, architecture §12.3 step 6,
# NFR-17, F-55).
#
#   scripts/make-appcast.sh <version>    dist/clipAny-<version>.zip → dist/appcast.xml
#   scripts/make-appcast.sh --check-env  are the key and the download URL set?
#   scripts/make-appcast.sh --self-test  with a throwaway key and a sample app
#
# The private key is read from the environment, passed to Sparkle's tool on standard
# input and never written to a file or the Keychain. The result is checked without
# Sparkle: the signature must verify with the public key inside the app in the ZIP, so
# a key that doesn't belong to the app is refused. Nothing is uploaded; the release
# workflow publishes the file.
#   SPARKLE_ED_PRIVATE_KEY       base64 EdDSA seed (32 bytes)
#   CLIPANY_DOWNLOAD_URL_PREFIX  https URL the ZIP will be below, ending in "/"
#   CLIPANY_DIST_DIR             optional, dist/ by default
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SELF="$ROOT/scripts/make-appcast.sh"
DERIVED_DATA="${CLIPANY_DERIVED_DATA:-$HOME/Library/Developer/Xcode/DerivedData/clipAny}"
DIST="${CLIPANY_DIST_DIR:-$ROOT/dist}"
PRODUCT=clipAny
TEMP=""

say() { echo "make-appcast: $*"; }
fail() {
    echo "make-appcast: ERROR: $1" >&2
    exit "${2:-1}"
}
# shellcheck disable=SC2329 # called by the trap
cleanup() { [[ -z "$TEMP" ]] || rm -rf "${TEMP:?}"; }
trap cleanup EXIT

check_env() {
    local missing=0
    if ! printf '%s' "${SPARKLE_ED_PRIVATE_KEY:-}" |
        python3 -I -c 'import base64, sys; sys.exit(len(base64.b64decode(sys.stdin.read(), validate=True)) != 32)' 2>/dev/null; then
        echo "make-appcast: SPARKLE_ED_PRIVATE_KEY must be a base64 EdDSA seed (32 bytes)" >&2
        missing=1
    fi
    if ! [[ "${CLIPANY_DOWNLOAD_URL_PREFIX:-}" =~ ^https://[^/[:space:]]+/([^[:space:]]*/)?$ ]] ||
        [[ "${CLIPANY_DOWNLOAD_URL_PREFIX:-}" =~ ^https://[^/]*\.invalid/ || "${CLIPANY_DOWNLOAD_URL_PREFIX:-}" == *OWNER* ]]; then
        echo "make-appcast: CLIPANY_DOWNLOAD_URL_PREFIX must be the real https URL of the download folder, ending in /" >&2
        missing=1
    fi
    return "$missing"
}

use_xcode() {
    DEVELOPER_DIR="$("$ROOT/scripts/select-xcode.sh" 2>/dev/null)" || {
        "$ROOT/scripts/select-xcode.sh" >/dev/null
        return 1
    }
    export DEVELOPER_DIR
}

build_helper() { xcrun swiftc -O -o "$TEMP/ed25519" "$ROOT/scripts/ed25519.swift"; }

# Sparkle's generate_appcast from the resolved package.
sparkle_tool() {
    local folder
    for folder in "$DERIVED_DATA/SourcePackages/artifacts" "$ROOT/Packages/ClipAnyKit/.build/artifacts"; do
        if [[ -x "$folder/sparkle/Sparkle/bin/$1" ]]; then
            echo "$folder/sparkle/Sparkle/bin/$1"
            return
        fi
    done
    fail "Sparkle's $1 was not found; build the app first" 2
}

# check_appcast <appcast> <zip> <version> <build> <url> prints the signature.
check_appcast() {
    python3 -I - "$@" <<'PY'
import os
import sys
import xml.etree.ElementTree as ET

appcast, archive, version, build, url = sys.argv[1:]
S = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"
problems = []
items = ET.parse(appcast).getroot().findall("channel/item")
if len(items) != 1:
    sys.exit(f"make-appcast: {len(items)} items instead of 1")
item = items[0]
enclosures = item.findall(".//enclosure")
if len(enclosures) != 1:
    sys.exit(f"make-appcast: {len(enclosures)} enclosures instead of 1")
enclosure = enclosures[0]


def expect(what, value, wanted):
    if value != wanted:
        problems.append(f"make-appcast: {what} is {value!r}, not {wanted!r}")


expect("sparkle:version", item.findtext(S + "version"), build)
expect("sparkle:shortVersionString", item.findtext(S + "shortVersionString"), version)
expect("the enclosure URL", enclosure.get("url"), url)
expect("the enclosure length", enclosure.get("length"), str(os.path.getsize(archive)))
if not (enclosure.get("url") or "").startswith("https://"):
    problems.append("make-appcast: the enclosure URL is not https")
if not enclosure.get(S + "edSignature"):
    problems.append("make-appcast: no sparkle:edSignature")
if problems:
    sys.exit("\n".join(problems))
print(enclosure.get(S + "edSignature"))
PY
}

make_appcast() {
    local version="$1" zip="$DIST/$PRODUCT-$1.zip" archives info public signature build tool
    [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "'$version' is not a version X.Y.Z" 2
    check_env || fail "set the variables above" 2
    [[ -f "$zip" ]] || fail "no $zip; run build-release.sh first" 2
    use_xcode
    tool="$(sparkle_tool generate_appcast)"
    TEMP="$(mktemp -d)"
    build_helper

    mkdir "$TEMP/app" "$TEMP/home"
    ditto -x -k "$zip" "$TEMP/app"
    info="$TEMP/app/$PRODUCT.app/Contents/Info.plist"
    build="$(plutil -extract CFBundleVersion raw "$info")"
    public="$(plutil -extract SUPublicEDKey raw "$info" 2>/dev/null || true)"
    [[ "$(printf '%s' "$SPARKLE_ED_PRIVATE_KEY" | "$TEMP/ed25519" public)" == "$public" ]] ||
        fail "SPARKLE_ED_PRIVATE_KEY doesn't belong to the SUPublicEDKey of the app in $zip"

    # A folder of its own: one version, no deltas, and nothing else in dist/ is touched.
    # CFFIXED_USER_HOME keeps the tool's cache out of the user's Library.
    archives="$TEMP/archives"
    mkdir "$archives"
    cp "$zip" "$archives/"
    printf '%s' "$SPARKLE_ED_PRIVATE_KEY" | CFFIXED_USER_HOME="$TEMP/home" "$tool" --ed-key-file - \
        --download-url-prefix "$CLIPANY_DOWNLOAD_URL_PREFIX" --maximum-versions 1 --maximum-deltas 0 "$archives" >"$TEMP/log" 2>&1 ||
        fail "generate_appcast failed: $(cat "$TEMP/log")"
    [[ -f "$archives/appcast.xml" ]] || fail "generate_appcast wrote no appcast: $(cat "$TEMP/log")"

    signature="$(check_appcast "$archives/appcast.xml" "$zip" "$version" "$build" "$CLIPANY_DOWNLOAD_URL_PREFIX$PRODUCT-$version.zip")" ||
        fail "the appcast is not correct"
    "$TEMP/ed25519" verify "$public" "$signature" "$zip" || fail "the signature doesn't verify with the app's public key"
    cp "$archives/appcast.xml" "$DIST/appcast.xml"
    say "ok: wrote $DIST/appcast.xml for $version ($build), signature verified"
}

failures=0
report() { # label, passed?
    if [[ "$2" == yes ]]; then
        echo "ok    $1"
    else
        echo "FAIL  $1"
        failures=$((failures + 1))
    fi
}
# expect <label> <exit status> <expected text> <variables…> -- <arguments…>
expect() {
    local label="$1" want="$2" text="$3" output status=0 variable passed=no
    local -a variables=()
    shift 3
    while [[ "$1" != -- ]]; do
        variables+=("$1")
        shift
    done
    shift
    output="$(env -u SPARKLE_ED_PRIVATE_KEY -u CLIPANY_DOWNLOAD_URL_PREFIX CLIPANY_DIST_DIR="$TEMP/dist" \
        ${variables[@]+"${variables[@]}"} bash "$SELF" "$@" 2>&1)" || status=$?
    [[ $status -eq $want && "$output" == *"$text"* ]] && passed=yes
    for variable in ${variables[@]+"${variables[@]}"}; do
        # A key must never be printed.
        [[ "$variable" == SPARKLE_ED_PRIVATE_KEY=????????* && "$output" == *"${variable#*=}"* ]] && passed=no
    done
    report "$label" "$passed"
    [[ "$passed" == yes ]] || sed 's/^/        /' <<<"(exit $status, expected $want with \"$text\") $output"
}

# sample_zip <version> <build> <public key>: a tiny signed app as build-release.sh would pack it.
sample_zip() {
    local app="$TEMP/sample-$1/$PRODUCT.app"
    mkdir -p "$app/Contents/MacOS"
    plutil -create xml1 "$app/Contents/Info.plist"
    plutil -insert CFBundleExecutable -string "$PRODUCT" "$app/Contents/Info.plist"
    plutil -insert CFBundleIdentifier -string com.example.make-appcast "$app/Contents/Info.plist"
    plutil -insert CFBundleName -string "$PRODUCT" "$app/Contents/Info.plist"
    plutil -insert CFBundlePackageType -string APPL "$app/Contents/Info.plist"
    plutil -insert CFBundleShortVersionString -string "$1" "$app/Contents/Info.plist"
    plutil -insert CFBundleVersion -string "$2" "$app/Contents/Info.plist"
    plutil -insert LSMinimumSystemVersion -string 14.0 "$app/Contents/Info.plist"
    plutil -insert SUFeedURL -string https://updates.example.com/appcast.xml "$app/Contents/Info.plist"
    plutil -insert SUPublicEDKey -string "$3" "$app/Contents/Info.plist"
    printf 'int main(void) { return 0; }\n' >"$TEMP/main.c"
    xcrun clang -arch arm64 -o "$app/Contents/MacOS/$PRODUCT" "$TEMP/main.c"
    codesign --force --sign - --options runtime "$app" 2>/dev/null
    ditto -c -k --sequesterRsrc --keepParent "$app" "$TEMP/dist/$PRODUCT-$1.zip"
}

self_test() {
    local private public other cast signature prefix=CLIPANY_DOWNLOAD_URL_PREFIX=https://downloads.example.com/v1.2.3/
    use_xcode
    TEMP="$(mktemp -d)"
    mkdir "$TEMP/dist"
    build_helper
    read -r private public <<<"$("$TEMP/ed25519" generate)"
    other="$("$TEMP/ed25519" generate | cut -d' ' -f1)"
    sample_zip 1.2.3 10203 "$public"
    sample_zip 1.2.4 99999 "SPARKLE_PUBLIC_ED_KEY_PLACEHOLDER"

    expect "--check-env names the missing key" 1 "SPARKLE_ED_PRIVATE_KEY" -- --check-env
    expect "--check-env names the missing URL" 1 "CLIPANY_DOWNLOAD_URL_PREFIX" -- --check-env
    expect "--check-env accepts well-formed values" 0 "variables are set" "SPARKLE_ED_PRIVATE_KEY=$private" "$prefix" -- --check-env
    expect "an http URL is refused" 2 "CLIPANY_DOWNLOAD_URL_PREFIX" "SPARKLE_ED_PRIVATE_KEY=$private" "${prefix/https/http}" -- 1.2.3
    expect "a placeholder URL is refused" 2 "CLIPANY_DOWNLOAD_URL_PREFIX" \
        "SPARKLE_ED_PRIVATE_KEY=$private" CLIPANY_DOWNLOAD_URL_PREFIX=https://github.com/OWNER/clipany/ -- 1.2.3
    expect "a key of another app is refused" 1 "doesn't belong to" "SPARKLE_ED_PRIVATE_KEY=$other" "$prefix" -- 1.2.3
    expect "an app with the placeholder key is refused" 1 "doesn't belong to" "SPARKLE_ED_PRIVATE_KEY=$private" "$prefix" -- 1.2.4
    expect "a missing ZIP is refused" 2 "run build-release.sh first" "SPARKLE_ED_PRIVATE_KEY=$private" "$prefix" -- 9.9.9
    expect "a sample is signed and its appcast verified" 0 "signature verified" "SPARKLE_ED_PRIVATE_KEY=$private" "$prefix" -- 1.2.3

    cast="$TEMP/dist/appcast.xml"
    report "the appcast has sparkle:edSignature" "$(grep -q 'sparkle:edSignature="[A-Za-z0-9+/=]\{88\}"' "$cast" && echo yes)"
    report "the enclosure is https" "$(grep -q 'url="https://downloads.example.com/v1.2.3/clipAny-1.2.3.zip"' "$cast" && echo yes)"
    report "no URL is http, apart from XML namespaces" "$(grep -v xmlns "$cast" | grep -q 'http://' || echo yes)"
    report "the minimum macOS version is in it" "$(grep -q '<sparkle:minimumSystemVersion>14.0' "$cast" && echo yes)"
    signature="$(sed -n 's/.*sparkle:edSignature="\([^"]*\)".*/\1/p' "$cast")"
    cp "$TEMP/dist/$PRODUCT-1.2.3.zip" "$TEMP/changed.zip"
    printf x >>"$TEMP/changed.zip"
    report "the signature doesn't fit a changed ZIP" "$("$TEMP/ed25519" verify "$public" "$signature" "$TEMP/changed.zip" || echo yes)"
    report "the private key is in no file" "$(grep -rqF "$private" "$TEMP" || echo yes)"

    if ((failures > 0)); then
        echo "make-appcast self-test: $failures check(s) failed" >&2
        return 1
    fi
    echo "make-appcast self-test: all checks passed"
}

case "${1:-}" in
    --check-env)
        check_env || exit 1
        say "the variables are set"
        ;;
    --self-test) self_test ;;
    "" | -*) fail "usage: $0 <version> | --check-env | --self-test" 2 ;;
    *) make_appcast "$1" ;;
esac
