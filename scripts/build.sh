#!/bin/bash
# Build Bunon Context (ad-hoc signing is applied later by install.sh).
set -euo pipefail
cd "$(dirname "$0")/.."

/opt/homebrew/bin/xcodegen generate >/dev/null
xcodebuild -project BunonContext.xcodeproj -scheme BunonContext \
  -configuration Release -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -4

echo "built: $(pwd)/build/Build/Products/Release/BunonContext.app"
