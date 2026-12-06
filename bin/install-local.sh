#!/bin/bash
# Build, test and install a local, ad-hoc signed WakaTime.app from this checkout.
#
# Usage: bin/install-local.sh [--install] [--skip-tests] [--version X] [--dry-run]
#   (no flags)    generate, test, lint and build; print where the app is. Changes nothing outside build/.
#   --install     also back up /Applications/WakaTime.app, install the new build and relaunch it.
#   --skip-tests  skip the unit tests (lint and build still run).
#   --version X   version to stamp; default <latest release tag>-local.<N>, N one above the installed build.
#   --dry-run     print the commands instead of running them.
#
# Each install has a new ad-hoc signature, so macOS drops its Accessibility permission: remove
# WakaTime in System Settings > Privacy & Security > Accessibility, add the new app and turn it on.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DEST="/Applications/WakaTime.app"
BACKUP_DIR="$HOME/.wakatime/backup"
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
        -h|--help) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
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

# Default version: <latest release tag>-local.<N>, N one above the installed local build of the same release.
if [ -z "$version" ]; then
    base="$(git -C "$REPO" tag --list 'v*' --sort=-v:refname | grep -v -- '-' | head -1 | sed 's/^v//')"
    [ -n "$base" ] || die "no release tag found; pass --version"
    current="$(installed_version)"
    n=1
    if [[ "$current" =~ ^${base//./\\.}-local(\.([0-9]+))?$ ]]; then
        n=$(( ${BASH_REMATCH[2]:-1} + 1 ))
    fi
    version="$base-local.$n"
fi
[[ "$version" =~ ^[0-9A-Za-z.+-]+$ ]] || die "version may only contain letters, digits and . + -"

echo "== WakaTime $version from $(git -C "$REPO" rev-parse --short HEAD)$(git -C "$REPO" diff --quiet HEAD || echo ' (uncommitted changes)')"

# Xcode 27 builds for macOS 12 at the lowest (project.yml says 10.15); ad-hoc signing needs no Apple team.
build_settings=(
    CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= CODE_SIGN_STYLE=Manual
    MACOSX_DEPLOYMENT_TARGET=12.0
    MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$version"
)
xcode=(xcodebuild -project "$REPO/WakaTime.xcodeproj" -scheme WakaTime -destination 'platform=macOS' -derivedDataPath "$DERIVED")

cd "$REPO"
run xcodegen --quiet
if ! $skip_tests; then
    echo "== tests"
    run "${xcode[@]}" test "${build_settings[@]}" -quiet
fi
echo "== swiftlint"
run ./Scripts/Lint/swiftlint lint --quiet --strict WakaTime WakaTimeTests "WakaTime Helper"
echo "== release build"
run "${xcode[@]}" -configuration Release build "${build_settings[@]}" -quiet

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
run mkdir -p "$BACKUP_DIR"
if [ -d "$APP_DEST" ]; then
    old="$(installed_version)"
    backup="$BACKUP_DIR/WakaTime-${old:-unknown}-$(date +%Y%m%d-%H%M%S).app"
    run osascript -e 'tell application "WakaTime" to quit' || true
    if ! $dry_run; then
        for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -xq WakaTime || break; sleep 1; done
        ! pgrep -xq WakaTime || die "WakaTime did not quit; quit it and run again"
    fi
    run mv "$APP_DEST" "$backup"
    echo "   previous build moved to $backup"
fi
run ditto "$BUILT_APP" "$APP_DEST"
run open "$APP_DEST"
echo "== installed WakaTime $version"
echo "Re-grant Accessibility: System Settings > Privacy & Security > Accessibility, remove WakaTime, add $APP_DEST, turn it on."
