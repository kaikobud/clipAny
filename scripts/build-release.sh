#!/usr/bin/env bash
# Builds and packages a release of clipAny (T-086, architecture §12.3 steps 2 to 4).
#
#   scripts/build-release.sh [--dry-run] <version>            both phases
#   scripts/build-release.sh [--dry-run] --app <version>      archive, export, verify → clipAny.app
#   scripts/build-release.sh [--dry-run] --package <version>  clipAny.app → ZIP, DMG, SHA-256 sums
#   scripts/build-release.sh --sums <version>                 SHA-256 sums again, after the DMG was stapled
#   scripts/build-release.sh --check-env                      are the release variables set?
#   scripts/build-release.sh --self-test                      versions and variables are checked
#
# --adhoc-release (T-114, ADR-0016: no Apple Developer ID) goes with any of the above:
# the Release archive is signed ad hoc with the Hardened Runtime and
# CODE_SIGN_ENTITLEMENTS=App/clipAny-AdHoc.entitlements (exactly
# disable-library-validation, so Sparkle loads), passed here only: project.yml keeps the
# empty entitlements. No export, notarization or stapling, and the DMG is not signed.
# A real --adhoc-release needs CLIPANY_APPCAST_URL and CLIPANY_SPARKLE_PUBLIC_KEY only;
# with --dry-run it needs nothing. The Developer ID path below stays, unused.
#
# The phases are separate because the app is notarized and stapled in between (T-087):
# a ZIP can't be stapled, so the app inside must be.
#
# --dry-run needs no credentials: the app is signed ad hoc and the artefacts are for
# checking the pipeline only (an ad-hoc Hardened Runtime build can't load Sparkle, so it
# can't be started). Nothing is uploaded in either mode, and the app is never started.
#
# A real release needs (placeholders only in the repository):
#   CLIPANY_TEAM_ID             10-character Team ID
#   CLIPANY_APPCAST_URL         https URL of the appcast
#   CLIPANY_SPARKLE_PUBLIC_KEY  base64 EdDSA public key
#   CLIPANY_CODE_SIGN_IDENTITY  optional, "Developer ID Application" by default
# Optional in both modes:
#   CLIPANY_DIST_DIR            where the artefacts go (dist/ by default)
#   CLIPANY_DERIVED_DATA        build folder, outside the checkout (see the Makefile)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SELF="$ROOT/scripts/build-release.sh"
cd "$ROOT"
export PATH="$ROOT/.tools/bin:$PATH"

DERIVED_DATA="${CLIPANY_DERIVED_DATA:-$HOME/Library/Developer/Xcode/DerivedData/clipAny}"
WORK="$DERIVED_DATA/release"
DIST="${CLIPANY_DIST_DIR:-$ROOT/dist}"
PRODUCT=clipAny
APP="$WORK/$PRODUCT.app"
IDENTITY="${CLIPANY_CODE_SIGN_IDENTITY:-Developer ID Application}"
DRY_RUN=0
ADHOC_RELEASE=0
ADHOC_ENTITLEMENTS=App/clipAny-AdHoc.entitlements

say() { echo "build-release: $*"; }
fail() {
    echo "build-release: ERROR: $1" >&2
    exit "${2:-1}"
}

# X.Y.Z, each part 0 to 99 without leading zeros.
check_version() {
    [[ "$1" =~ ^(0|[1-9][0-9]?)\.(0|[1-9][0-9]?)\.(0|[1-9][0-9]?)$ ]] || fail "'$1' is not a version X.Y.Z with parts 0 to 99" 2
}

# CFBundleVersion. Sparkle compares it, so it must grow with every version: 1.2.3 → 10203.
build_number() {
    local major minor patch
    IFS=. read -r major minor patch <<<"$1"
    echo $((major * 10000 + minor * 100 + patch))
}

check_env() {
    local missing=0 key="${CLIPANY_SPARKLE_PUBLIC_KEY:-}" url="${CLIPANY_APPCAST_URL:-}"
    # An ad-hoc release has no team.
    if ! ((ADHOC_RELEASE)) && ! [[ "${CLIPANY_TEAM_ID:-}" =~ ^[A-Z0-9]{10}$ ]]; then
        echo "build-release: CLIPANY_TEAM_ID must be the 10-character Team ID" >&2
        missing=1
    fi
    if ! [[ "$url" =~ ^https://[^/[:space:]]+/ ]] || [[ "$url" =~ ^https://[^/]*\.invalid/ || "$url" == *OWNER* ]]; then
        echo "build-release: CLIPANY_APPCAST_URL must be the real https URL of the appcast" >&2
        missing=1
    fi
    if ! python3 -I -c 'import base64, sys; sys.exit(len(base64.b64decode(sys.argv[1], validate=True)) != 32)' "$key" 2>/dev/null; then
        echo "build-release: CLIPANY_SPARKLE_PUBLIC_KEY must be a base64 EdDSA public key (32 bytes)" >&2
        missing=1
    fi
    return "$missing"
}

# The app is signed as a release, is the version asked for, and has no debug code.
check_app() {
    local app="$1" version="$2" value
    if ((ADHOC_RELEASE)); then
        scripts/verify-signature.sh --adhoc-release "$app" || return 1
    elif ((DRY_RUN)); then
        scripts/verify-signature.sh --adhoc "$app" || return 1
    else
        scripts/verify-signature.sh "$app" || return 1
    fi
    value="$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")"
    [[ "$value" == "$version" ]] || fail "$app is version $value, not $version"
    value="$(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")"
    [[ "$value" == "$(build_number "$version")" ]] || fail "$app is build $value, not $(build_number "$version")"
    value="$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")"
    [[ "$value" != *.debug ]] || fail "$app is a Debug build ($value)"
    if grep -aq 'ClipAnyUITestMode' "$app/Contents/MacOS/$PRODUCT"; then
        fail "$app contains DEBUG launch options"
    fi
}

archive_and_export() {
    local version="$1" archive="$WORK/$PRODUCT.xcarchive"
    local -a settings=(ARCHS=arm64 "MARKETING_VERSION=$version" "CURRENT_PROJECT_VERSION=$(build_number "$version")") actions=(archive)
    if ((ADHOC_RELEASE)); then
        settings+=("CODE_SIGN_ENTITLEMENTS=$ADHOC_ENTITLEMENTS")
        if ! ((DRY_RUN)); then
            check_env || fail "set the variables above, or use --dry-run" 2
            settings+=("CLIPANY_APPCAST_URL=$CLIPANY_APPCAST_URL" "CLIPANY_SPARKLE_PUBLIC_KEY=$CLIPANY_SPARKLE_PUBLIC_KEY")
            actions=(clean archive)
        fi
    elif ! ((DRY_RUN)); then
        check_env || fail "set the variables above, or use --dry-run" 2
        settings+=(
            "CLIPANY_TEAM_ID=$CLIPANY_TEAM_ID" "CLIPANY_CODE_SIGN_IDENTITY=$IDENTITY" CLIPANY_CODE_SIGN_FLAGS=--timestamp
            "CLIPANY_APPCAST_URL=$CLIPANY_APPCAST_URL" "CLIPANY_SPARKLE_PUBLIC_KEY=$CLIPANY_SPARKLE_PUBLIC_KEY"
        )
        actions=(clean archive)
    fi
    rm -rf "${DERIVED_DATA:?}/release"
    mkdir -p "$WORK"

    xcodegen generate --quiet
    say "archiving $PRODUCT $version ($(build_number "$version"))"
    xcodebuild -scheme clipAny -configuration Release -destination 'generic/platform=macOS' \
        -derivedDataPath "$DERIVED_DATA" -archivePath "$archive" "${settings[@]}" "${actions[@]}" -quiet
    if ((DRY_RUN || ADHOC_RELEASE)); then
        # Exporting needs a Developer ID certificate; the archived app is taken as it is.
        ditto "$archive/Products/Applications/$PRODUCT.app" "$APP"
    else
        cp scripts/ExportOptions.plist "$WORK/ExportOptions.plist"
        plutil -replace teamID -string "$CLIPANY_TEAM_ID" "$WORK/ExportOptions.plist"
        plutil -replace signingCertificate -string "$IDENTITY" "$WORK/ExportOptions.plist"
        xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist "$WORK/ExportOptions.plist" \
            -exportPath "$WORK/export" -quiet
        ditto "$WORK/export/$PRODUCT.app" "$APP"
    fi
    check_app "$APP" "$version"
}

package() {
    local version="$1" name="$PRODUCT-$1" zip dmg staging unpacked mounted status=0
    [[ -d "$APP" ]] || fail "no $APP; run --app first" 2
    check_app "$APP" "$version"
    mkdir -p "$DIST"
    zip="$DIST/$name.zip"
    dmg="$DIST/$name.dmg"
    # Nothing from an earlier run may be published by mistake.
    rm -f "${DIST:?}/${name:?}.zip" "${DIST:?}/${name:?}.dmg" "${DIST:?}/${name:?}.sha256"
    staging="$(mktemp -d "$WORK/dmg.XXXXXX")"
    unpacked="$(mktemp -d "$WORK/unzipped.XXXXXX")"
    mounted="$(mktemp -d "$WORK/mounted.XXXXXX")"

    ditto -c -k --sequesterRsrc --keepParent "$APP" "$zip"
    ditto "$APP" "$staging/$PRODUCT.app"
    ln -s /Applications "$staging/Applications"
    hdiutil create -quiet -volname "$PRODUCT" -srcfolder "$staging" -format UDZO -fs HFS+ "$dmg"
    if ! ((DRY_RUN || ADHOC_RELEASE)); then
        codesign --force --sign "$IDENTITY" --timestamp "$dmg"
        codesign --verify --strict "$dmg"
    fi

    # What a user gets out of each is still correctly signed.
    ditto -x -k "$zip" "$unpacked"
    check_app "$unpacked/$PRODUCT.app" "$version"
    hdiutil verify -quiet "$dmg"
    hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$mounted" "$dmg"
    (check_app "$mounted/$PRODUCT.app" "$version" && [[ "$(readlink "$mounted/Applications")" == /Applications ]]) || status=1
    hdiutil detach -quiet "$mounted"
    ((status == 0)) || fail "the contents of $dmg are not correct"

    say "wrote $zip and $dmg"
    write_sums "$version"
}

# Stapling changes the DMG, so a release writes the sums again when nothing changes any more.
write_sums() {
    local name="$PRODUCT-$1" file
    for file in "$DIST/$name.zip" "$DIST/$name.dmg"; do
        [[ -f "$file" ]] || fail "no $file" 2
    done
    (cd "$DIST" && shasum -a 256 "$name.zip" "$name.dmg" >"$name.sha256")
    say "wrote $DIST/$name.sha256"
}

failures=0
# expect <label> <expected exit status> <expected text> <variables…> -- <arguments…>
expect() {
    local label="$1" want="$2" text="$3" output status=0
    local -a variables=()
    shift 3
    while [[ "$1" != -- ]]; do
        variables+=("$1")
        shift
    done
    shift
    output="$(env -u CLIPANY_TEAM_ID -u CLIPANY_APPCAST_URL -u CLIPANY_SPARKLE_PUBLIC_KEY \
        ${variables[@]+"${variables[@]}"} bash "$SELF" "$@" 2>&1)" || status=$?
    if [[ $status -eq $want && "$output" == *"$text"* ]]; then
        echo "ok    $label"
    else
        echo "FAIL  $label (exit $status, expected $want with \"$text\"):"
        sed 's/^/        /' <<<"$output"
        failures=$((failures + 1))
    fi
}

self_test() {
    local version key=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=
    local team=CLIPANY_TEAM_ID=ABCDE12345 url=CLIPANY_APPCAST_URL=https://updates.example.com/appcast.xml
    for version in 1 1.2 1.2.3.4 v1.2.3 01.2.3 1.2.100 1.2.3-beta "1.2.3 " ../1.2.3; do
        expect "version '$version' is refused" 2 "is not a version" -- --dry-run "$version"
    done
    if [[ "$(build_number 0.0.0) $(build_number 1.2.3) $(build_number 2.0.0)" == "0 10203 20000" ]]; then
        echo "ok    build numbers grow with the version"
    else
        echo "FAIL  build numbers"
        failures=$((failures + 1))
    fi
    if [[ "$(plutil -extract teamID raw scripts/ExportOptions.plist) $(plutil -extract method raw scripts/ExportOptions.plist)" == "TEAM_ID_PLACEHOLDER developer-id" ]]; then
        echo "ok    ExportOptions.plist is for Developer ID and has no real team"
    else
        echo "FAIL  scripts/ExportOptions.plist"
        failures=$((failures + 1))
    fi
    expect "--check-env names the missing team" 1 "CLIPANY_TEAM_ID" -- --check-env
    expect "--check-env names the missing appcast" 1 "CLIPANY_APPCAST_URL" -- --check-env
    expect "--check-env names the missing key" 1 "CLIPANY_SPARKLE_PUBLIC_KEY" -- --check-env
    expect "--check-env accepts well-formed values" 0 "variables are set" "$team" "$url" "CLIPANY_SPARKLE_PUBLIC_KEY=$key" -- --check-env
    expect "an http appcast is refused" 1 "CLIPANY_APPCAST_URL" \
        "$team" CLIPANY_APPCAST_URL=http://updates.example.com/appcast.xml "CLIPANY_SPARKLE_PUBLIC_KEY=$key" -- --check-env
    expect "the placeholder appcast is refused" 1 "CLIPANY_APPCAST_URL" \
        "$team" CLIPANY_APPCAST_URL=https://updates.example.invalid/appcast.xml "CLIPANY_SPARKLE_PUBLIC_KEY=$key" -- --check-env
    expect "the placeholder key is refused" 1 "CLIPANY_SPARKLE_PUBLIC_KEY" \
        "$team" "$url" CLIPANY_SPARKLE_PUBLIC_KEY=SPARKLE_PUBLIC_ED_KEY_PLACEHOLDER -- --check-env
    local dist
    dist="$(mktemp -d)"
    printf zip >"$dist/$PRODUCT-1.2.3.zip"
    printf dmg >"$dist/$PRODUCT-1.2.3.dmg"
    (cd "$dist" && shasum -a 256 "$PRODUCT-1.2.3.zip" "$PRODUCT-1.2.3.dmg" >"$PRODUCT-1.2.3.sha256")
    printf stapled >>"$dist/$PRODUCT-1.2.3.dmg"
    expect "--sums runs after stapling" 0 "wrote" "CLIPANY_DIST_DIR=$dist" -- --sums 1.2.3
    if (cd "$dist" && shasum -s -a 256 -c "$PRODUCT-1.2.3.sha256" 2>/dev/null); then
        echo "ok    the sums fit the stapled DMG"
    else
        echo "FAIL  the sums don't fit the stapled DMG"
        failures=$((failures + 1))
    fi
    expect "--sums refuses a missing artefact" 2 "no $dist/$PRODUCT-1.2.4.zip" "CLIPANY_DIST_DIR=$dist" -- --sums 1.2.4
    rm -rf "${dist:?}"
    expect "a real release without variables stops before building" 2 "or use --dry-run" -- --app 1.2.3

    # --adhoc-release (T-114): no Team ID and no identity; the appcast URL and key still.
    expect "--adhoc-release --check-env accepts a release without a team" 0 "variables are set" \
        "$url" "CLIPANY_SPARKLE_PUBLIC_KEY=$key" -- --adhoc-release --check-env
    expect "--adhoc-release --check-env names the missing appcast" 1 "CLIPANY_APPCAST_URL" -- --adhoc-release --check-env
    expect "--adhoc-release --check-env names the missing key" 1 "CLIPANY_SPARKLE_PUBLIC_KEY" -- --adhoc-release --check-env
    expect "--adhoc-release refuses the placeholder appcast" 1 "CLIPANY_APPCAST_URL" \
        CLIPANY_APPCAST_URL=https://updates.example.invalid/appcast.xml "CLIPANY_SPARKLE_PUBLIC_KEY=$key" -- --adhoc-release --check-env
    local output
    output="$(env -u CLIPANY_TEAM_ID -u CLIPANY_APPCAST_URL -u CLIPANY_SPARKLE_PUBLIC_KEY bash "$SELF" --adhoc-release --check-env 2>&1 || true)"
    if [[ "$output" != *CLIPANY_TEAM_ID* ]]; then
        echo "ok    --adhoc-release never asks for a Team ID"
    else
        echo "FAIL  --adhoc-release asks for a Team ID:"
        sed 's/^/        /' <<<"$output"
        failures=$((failures + 1))
    fi
    expect "a real ad-hoc release without variables stops before building" 2 "or use --dry-run" -- --adhoc-release --app 1.2.3
    if ((failures > 0)); then
        echo "build-release self-test: $failures check(s) failed" >&2
        return 1
    fi
    echo "build-release self-test: all checks passed"
}

use_xcode() {
    DEVELOPER_DIR="$(scripts/select-xcode.sh 2>/dev/null)" || {
        scripts/select-xcode.sh >/dev/null
        return 1
    }
    export DEVELOPER_DIR
}

PHASE=both
while (($# > 0)); do
    case "$1" in
        --dry-run) DRY_RUN=1 ;;
        --adhoc-release) ADHOC_RELEASE=1 ;;
        --app) PHASE=app ;;
        --package) PHASE=package ;;
        --sums) PHASE=sums ;;
        --check-env) PHASE=check ;;
        --self-test)
            self_test
            exit 0
            ;;
        -*) fail "unknown option $1" 2 ;;
        *) break ;;
    esac
    shift
done
if [[ "$PHASE" == check ]]; then
    check_env || exit 1
    say "the release variables are set"
    exit 0
fi
(($# == 1)) || fail "usage: $0 [--dry-run] [--adhoc-release] [--app | --package | --sums] <version> | [--adhoc-release] --check-env | --self-test" 2
check_version "$1"
if [[ "$PHASE" == sums ]]; then
    write_sums "$1"
    exit 0
fi
use_xcode
[[ "$PHASE" == package ]] || archive_and_export "$1"
[[ "$PHASE" == app ]] || package "$1"
