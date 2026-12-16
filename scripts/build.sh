#!/bin/bash
# Build Bunon Context (ad-hoc signing is applied later by install.sh).
set -euo pipefail
cd "$(dirname "$0")/.."

# `xcode-select` may still point at Command Line Tools on a Mac that has Xcode
# installed; xcodebuild needs the full toolchain.
if ! /usr/bin/xcodebuild -version >/dev/null 2>&1; then
  XCODE_APP="$(ls -d /Applications/Xcode*.app 2>/dev/null | head -n 1 || true)"
  if [ -n "$XCODE_APP" ]; then
    export DEVELOPER_DIR="$XCODE_APP/Contents/Developer"
  fi
fi
if ! /usr/bin/xcodebuild -version >/dev/null 2>&1; then
  echo "Xcode is required to build Bunon Context." >&2
  exit 1
fi

XCODEGEN="$(command -v xcodegen || true)"
if [ -z "$XCODEGEN" ]; then
  for candidate in /opt/homebrew/bin/xcodegen /usr/local/bin/xcodegen; do
    if [ -x "$candidate" ]; then
      XCODEGEN="$candidate"
      break
    fi
  done
fi
if [ -z "$XCODEGEN" ]; then
  echo "xcodegen is required: brew install xcodegen" >&2
  exit 1
fi

"$XCODEGEN" generate >/dev/null
xcodebuild -project BunonContext.xcodeproj -scheme BunonContext \
  -configuration Release -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -4

echo "built: $(pwd)/build/Build/Products/Release/BunonContext.app"
