#!/usr/bin/env bash
# Build the release binary with SwiftPM and assemble a macOS .app bundle.
#
# Usage:   scripts/build_app.sh
# Env:     CONFIG=release|debug   (default: release)
#          DIST_DIR=<path>        (default: <repo>/dist)
#
# The bundle is updated in place (files are overwritten, never deleted) and
# signed ad hoc so it runs on this Mac without notarization.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="SessionHistoryExporter"
CONFIG="${CONFIG:-release}"
DIST_DIR="${DIST_DIR:-$ROOT/dist}"
APP_DIR="$DIST_DIR/$APP_NAME.app"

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

echo "==> Signing (ad hoc)"
codesign --force --sign - --timestamp=none "$APP_DIR"

echo "==> Done: $APP_DIR"
