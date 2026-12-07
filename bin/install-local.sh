#!/bin/bash
# Build, test and install a local WakaTime.app from this checkout, signed with a local identity.
#
# Usage: bin/install-local.sh [--install] [--skip-tests] [--version X] [--dry-run]
#   (no flags)    generate, test, lint and build; print where the app is. Changes nothing outside build/.
#   --install     also back up /Applications/WakaTime.app, install the new build and relaunch it.
#   --skip-tests  skip the unit tests (lint and build still run).
#   --version X   version to stamp; default VERSION, plus +<commit> unless HEAD is tagged waka-v<VERSION>.
#   --dry-run     print the commands instead of running them.
#
# Signing: with the "WakaTime Local Signing" identity from bin/create-signing-identity.sh (or the one in
# SIGN_IDENTITY), macOS keeps the Accessibility permission across builds. Without it the build is ad-hoc
# signed, and every install needs Accessibility re-granted: remove WakaTime in System Settings >
# Privacy & Security > Accessibility, add the new app and turn it on.
#
# APP_DEST and BACKUP_DIR override where --install puts the app and its backup, for trying the install on
# a scratch path. The running WakaTime is only quit and relaunched when APP_DEST is the default.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEFAULT_APP_DEST="/Applications/WakaTime.app"
APP_DEST="${APP_DEST:-$DEFAULT_APP_DEST}"
BACKUP_DIR="${BACKUP_DIR:-$HOME/.wakatime/backup}"
DERIVED="$REPO/build/DerivedData"
BUILT_APP="$DERIVED/Build/Products/Release/WakaTime.app"

install=false
skip_tests=false
dry_run=false
version=""
while [ $# -gt 0 ]; do
    case "$1" in
        --install) install=true ;;
        --skip-tests) skip_tests=true ;;
        --dry-run) dry_run=true ;;
        --version) version="${2:?--version needs a value}"; shift ;;
        -h|--help) sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "unknown option: $1" >&2; exit 2 ;;
    esac
    shift
done

run() {
    if $dry_run; then
        printf '+'; printf ' %q' "$@"; printf '\n'
    else
        "$@"
    fi
}

die() { echo "error: $*" >&2; exit 1; }

command -v xcodegen >/dev/null || die "xcodegen not found (brew install xcodegen)"
command -v xcodebuild >/dev/null || die "xcodebuild not found (install Xcode)"

installed_version() {
    /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_DEST/Contents/Info.plist" 2>/dev/null || true
}

# Default version: the fork's own semver from VERSION. A build of the commit tagged waka-v<VERSION> is
# that version; any other build adds the commit (and .dirty for uncommitted changes) as build metadata.
# Fork tags carry the waka- prefix because upstream's v1.0.0 to v5.x tags already use the plain names.
if [ -z "$version" ]; then
    version="$(tr -d '[:space:]' < "$REPO/VERSION")"
    [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "VERSION must be MAJOR.MINOR.PATCH"
    if [ "$(git -C "$REPO" tag --points-at HEAD --list "waka-v$version")" != "waka-v$version" ]; then
        version="$version+$(git -C "$REPO" rev-parse --short HEAD)"
    fi
    git -C "$REPO" diff --quiet HEAD || version="$version.dirty"
fi
[[ "$version" =~ ^[0-9A-Za-z.+-]+$ ]] || die "version may only contain letters, digits and . + -"

echo "== WakaTime $version from $(git -C "$REPO" rev-parse --short HEAD)$(git -C "$REPO" diff --quiet HEAD || echo ' (uncommitted changes)')"

SIGN_IDENTITY="${SIGN_IDENTITY:-WakaTime Local Signing}"
if grep -qF "\"$SIGN_IDENTITY\"" < <(security find-identity -v -p codesigning); then
    identity="$SIGN_IDENTITY"
    echo "== signing with \"$identity\""
else
    identity="-"
    echo "== ad-hoc signing (no \"$SIGN_IDENTITY\" identity; run bin/create-signing-identity.sh to keep Accessibility across builds)"
fi

# Neither signing needs an Apple team.
build_settings=(
    DEVELOPMENT_TEAM= CODE_SIGN_STYLE=Manual
    MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$version"
)
# Tests run ad-hoc: a real identity turns on the hardened runtime, whose library validation stops the
# test bundle loading into the app. Only the Release build is signed with the identity.
test_signing=(CODE_SIGN_IDENTITY=-)
release_signing=(CODE_SIGN_IDENTITY="$identity")
xcode=(xcodebuild -project "$REPO/WakaTime.xcodeproj" -scheme WakaTime -destination 'platform=macOS' -derivedDataPath "$DERIVED")

cd "$REPO"
run xcodegen --quiet
if ! $skip_tests; then
    echo "== tests"
    run "${xcode[@]}" test "${build_settings[@]}" "${test_signing[@]}" -quiet
fi
echo "== swiftlint"
run ./Scripts/Lint/swiftlint lint --quiet --strict WakaTime WakaTimeTests "WakaTime Helper"
echo "== release build"
run "${xcode[@]}" -configuration Release build "${build_settings[@]}" "${release_signing[@]}" -quiet

if ! $dry_run; then
    built="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$BUILT_APP/Contents/Info.plist")"
    [ "$built" = "$version" ] || die "built app reports version $built, expected $version"
fi
echo "== built $BUILT_APP"

if ! $install; then
    echo "Not installed (pass --install)."
    exit 0
fi

echo "== install"
signer() { codesign -dv --verbose=2 "$1" 2>&1 | sed -n 's/^Authority=//p' | head -1; }
previous_signer=""
[ -d "$APP_DEST" ] && previous_signer="$(signer "$APP_DEST")"
# The new build is copied next to APP_DEST (same volume, so the final mv is a rename) and checked before
# the previous app is touched. A failed copy or check then leaves the installed app as it was, and a failed
# swap puts the previous app back (WAKA-111).
staged="$(dirname "$APP_DEST")/.WakaTime-staging-$$.app"
$dry_run || trap 'rm -rf "$staged"' EXIT
run ditto "$BUILT_APP" "$staged"
run codesign --verify --deep --strict "$staged"
if ! $dry_run; then
    staged_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$staged/Contents/Info.plist")"
    [ "$staged_version" = "$version" ] || die "staged app reports version $staged_version, expected $version"
fi
# Quitting and relaunching go by app name, so they would hit the installed WakaTime even when APP_DEST
# points somewhere else.
manage_running=false
[ "$APP_DEST" = "$DEFAULT_APP_DEST" ] && manage_running=true
run mkdir -p "$BACKUP_DIR"
backup=""
if [ -d "$APP_DEST" ]; then
    old="$(installed_version)"
    backup="$BACKUP_DIR/WakaTime-${old:-unknown}-$(date +%Y%m%d-%H%M%S).app"
    if $manage_running; then
        run osascript -e 'tell application "WakaTime" to quit' || true
        if ! $dry_run; then
            for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -xq WakaTime || break; sleep 1; done
            ! pgrep -xq WakaTime || die "WakaTime did not quit; quit it and run again"
        fi
    fi
    run mv "$APP_DEST" "$backup"
    echo "   previous build moved to $backup"
fi
if ! run mv "$staged" "$APP_DEST"; then
    if [ -n "$backup" ]; then
        run mv "$backup" "$APP_DEST" || die "install failed and the previous build could not be restored; it is at $backup"
        die "install failed; previous build restored to $APP_DEST"
    fi
    die "install failed"
fi
if ! $manage_running; then
    echo "== installed WakaTime $version to $APP_DEST (not relaunched: APP_DEST is not $DEFAULT_APP_DEST)"
    exit 0
fi
# Start it with a clean environment, as Finder or the Dock would. `open` passes the caller's
# environment to the app, and tools that clean up processes carrying their markers (T3 Code kills
# anything with its thread variables) then kill WakaTime minutes after the install.
run env -i HOME="$HOME" USER="$USER" LOGNAME="${LOGNAME:-$USER}" PATH=/usr/bin:/bin:/usr/sbin:/sbin open "$APP_DEST"
echo "== installed WakaTime $version"
if [ "$identity" = "-" ] || [ "$previous_signer" != "$identity" ]; then
    echo "Re-grant Accessibility: System Settings > Privacy & Security > Accessibility, remove WakaTime, add $APP_DEST, turn it on."
else
    echo "Signed by the same identity as the previous build, so Accessibility should still be granted."
fi
