#!/usr/bin/env bash
# Regenerate packaging/AppIcon.icns and the README icon previews from the icon
# drawing code (Sources/SessionHistoryUI/Icons/AppIconArtwork.swift).
# Run it after changing that file; build_app.sh only copies the result.
#
# Usage:   scripts/render_icons.sh
# Output:  packaging/AppIcon.icns       the bundled icon (AppIconStyle.bundled, "graphite")
#          docs/images/icon-<style>.png 256 px previews of all four icons
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$ROOT/.build/icons"
mkdir -p "$WORK/modcache"
cd "$ROOT"

echo "==> Compiling the icon renderer"
CLANG_MODULE_CACHE_PATH="$WORK/modcache" swiftc -O \
    -sdk "$(xcrun --sdk macosx --show-sdk-path)" \
    -module-cache-path "$WORK/modcache" \
    -module-name IconRenderer -parse-as-library \
    Sources/SessionHistoryUI/Icons/AppIconArtwork.swift scripts/render_icons.swift \
    -o "$WORK/render_icons"

echo "==> Rendering icons"
"$WORK/render_icons" "$ROOT/packaging/AppIcon.icns" "$ROOT/docs/images"

echo "==> Done"
