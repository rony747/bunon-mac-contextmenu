#!/bin/bash
# Sign, install and register the Finder extension. Re-run after every build.
set -euo pipefail
cd "$(dirname "$0")/.."

BUILT="$(pwd)/build/Build/Products/Release/BunonContext.app"
APP="/Applications/BunonContext.app"
APPEX="$BUILT/Contents/PlugIns/BunonFinderSync.appex"

[ -d "$BUILT" ] || { echo "missing build: $BUILT" >&2; exit 1; }

pkill -x BunonContext 2>/dev/null || true
# Finder keeps one process per window; stale instances keep serving the old menu
# (and duplicate the root item), so restart all of them.
pkill -f BunonFinderSync.appex 2>/dev/null || true
sleep 0.5

codesign --force --sign - --entitlements Sources/FinderExtension/FinderExtension.entitlements "$APPEX"
codesign --force --sign - "$BUILT"
codesign --verify --strict "$APPEX"
codesign --verify --strict "$BUILT"

rm -rf "$APP"
ditto "$BUILT" "$APP"

pluginkit -a "$APP/Contents/PlugIns/BunonFinderSync.appex"
pluginkit -e use -i com.bunon.context.finder

echo "installed: $APP"
pluginkit -m -i com.bunon.context.finder -vv 2>&1 | head -3
