#!/usr/bin/env bash
# Build the release binary with SwiftPM and assemble a macOS .app bundle.
#
# Usage:   scripts/build_app.sh [--install]
#          --install   also copy the app to $INSTALL_DIR so it shows up in Launchpad
# Env:     CONFIG=release|debug        (default: release)
#          STAGE_DIR=<path>            (default: $TMPDIR/SessionHistoryExporter-build)
#          INSTALL_DIR=<path>          (default: /Applications)
#
# The bundle is assembled in STAGE_DIR, outside the project. macOS registers apps it
# finds in indexed folders such as Documents, and app updaters then report several
# copies of one app. The bundle is updated in place (files are overwritten, never
# deleted) and signed ad hoc so it runs on this Mac without notarization.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="SessionHistoryExporter"
CONFIG="${CONFIG:-release}"
STAGE_DIR="${STAGE_DIR:-${TMPDIR:-/tmp}/$APP_NAME-build}"
APP_DIR="${STAGE_DIR%/}/$APP_NAME.app"
INSTALL_DIR="${INSTALL_DIR:-/Applications}"

INSTALL=0
for arg in "$@"; do
    case "$arg" in
        --install) INSTALL=1 ;;
        -h|--help) sed -n '2,13p' "$0"; exit 0 ;;
        *) echo "Unknown option: $arg (see --help)" >&2; exit 2 ;;
    esac
done

cd "$ROOT"

echo "==> Building $APP_NAME ($CONFIG)"
swift build -c "$CONFIG" --product "$APP_NAME"
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

echo "==> Assembling $APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp -f "$BIN_DIR/$APP_NAME" "$APP_DIR/Contents/MacOS/$APP_NAME"
cp -f "$ROOT/packaging/Info.plist" "$APP_DIR/Contents/Info.plist"
if [[ -f "$ROOT/packaging/AppIcon.icns" ]]; then
    cp -f "$ROOT/packaging/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
fi
# Localized app names (InfoPlist.strings); their presence also tells macOS which
# languages the app supports for its menus.
for lproj in "$ROOT"/packaging/*.lproj; do
    cp -Rf "$lproj" "$APP_DIR/Contents/Resources/"
done

# A custom icon chosen in the app's Settings marks the bundle folder with Finder info,
# which codesign refuses. Clear the folder's extended attributes (metadata only, no
# files are removed); the app applies the chosen icon again at its next launch.
xattr -c "$APP_DIR"

echo "==> Signing (ad hoc)"
codesign --force --sign - --timestamp=none "$APP_DIR"

echo "==> Built: $APP_DIR"

if [[ "$INSTALL" == 1 ]]; then
    # ditto copies the bundle with its signature and metadata, merging into an
    # existing copy instead of deleting it first.
    echo "==> Installing to $INSTALL_DIR/$APP_NAME.app"
    ditto "$APP_DIR" "$INSTALL_DIR/$APP_NAME.app"
    echo "==> Installed: $INSTALL_DIR/$APP_NAME.app"
fi
