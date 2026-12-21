#!/usr/bin/env bash
# Pack the built app into the ZIP that is attached to a GitHub Release.
#
# Usage:   scripts/build_app.sh && scripts/package_release.sh
# Env:     DIST_DIR=<path>             (default: <repo>/dist), where the ZIP goes
#          STAGE_DIR=<path>            (default: $TMPDIR/SessionHistoryExporter-build)
#
# The version comes from the built app. The Homebrew tap expects this exact file
# name, a single app at the top level and an arm64 executable. The signed copy stays
# in STAGE_DIR: an app left in the project would count as a second installation.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="SessionHistoryExporter"
DIST_DIR="${DIST_DIR:-$ROOT/dist}"
INSTALL_DIR="${INSTALL_DIR:-/Applications}"
STAGE_DIR="${STAGE_DIR:-${TMPDIR:-/tmp}/$APP_NAME-build}"
APP_DIR="${STAGE_DIR%/}/$APP_NAME.app"

LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$ROOT/packaging/Info.plist")"

# App updaters (Homebrew front ends such as Stein) stop when macOS knows more than one copy
# of this app. Fails with the list of copies other than the installed one.
check_other_copies() {
    local others
    if ! others="$(xcrun swift "$ROOT/scripts/registered_copies.swift" "$BUNDLE_ID" "$INSTALL_DIR/$APP_NAME.app")"; then
        echo "macOS has other copies of $APP_NAME registered:" >&2
        echo "$others" >&2
        echo "Remove them (left over from older builds), or app updaters will refuse to update it." >&2
        return 1
    fi
}

case "${1:-}" in
    "") ;;
    -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1 (see --help)" >&2; exit 2 ;;
esac

[[ -d "$APP_DIR" ]] || { echo "Build the app first: scripts/build_app.sh" >&2; exit 1; }

plist_value() { /usr/libexec/PlistBuddy -c "Print :$1" "$2/Info.plist"; }
VERSION="$(plist_value CFBundleShortVersionString "$APP_DIR/Contents")"
if [[ "$VERSION" != "$(plist_value CFBundleShortVersionString "$ROOT/packaging")" ]]; then
    echo "The built app is version $VERSION, not the one in packaging/Info.plist. Build it again." >&2
    exit 1
fi
if ! file -b "$APP_DIR/Contents/MacOS/$APP_NAME" | grep -q 'arm64'; then
    echo "The release ZIP needs an arm64 build (Apple silicon)." >&2
    exit 1
fi

ZIP="$DIST_DIR/$APP_NAME-$VERSION.zip"
# A published file must never change, so do not replace an existing one silently.
[[ ! -e "$ZIP" ]] || { echo "$ZIP already exists. Move it away first." >&2; exit 1; }

# Debug symbols hold the folder paths of the Mac that built the app. Strip them from a
# copy, then sign that copy with the release certificate. Every release has to use the
# same one: macOS and Homebrew then treat an update as the app the user already allowed.
RELEASE_APP="${STAGE_DIR%/}/release/$APP_NAME.app"
mkdir -p "${STAGE_DIR%/}/release" "$DIST_DIR"
ditto --norsrc --noextattr --noqtn "$APP_DIR" "$RELEASE_APP"
strip -S "$RELEASE_APP/Contents/MacOS/$APP_NAME"
/usr/bin/python3 -I "$ROOT/scripts/release_signing.py" sign "$RELEASE_APP"
if grep -qaF "$HOME/" "$RELEASE_APP/Contents/MacOS/$APP_NAME"; then
    echo "The executable still contains paths of this Mac. Not packing it." >&2
    exit 1
fi

# Leave out Finder metadata; the signature is stored in regular files.
ditto -c -k --norsrc --noextattr --noqtn --keepParent "$RELEASE_APP" "$ZIP"
"$LSREGISTER" -u "$RELEASE_APP" >/dev/null 2>&1 || true
echo "==> Packed: $ZIP"
shasum -a 256 "$ZIP"
# Publishing is the next step; catch copies that would stop the update test first.
check_other_copies
