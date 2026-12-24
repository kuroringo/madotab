#!/bin/bash
# Build the private version, signed with a stable identity so macOS keeps the granted permissions.
# Usage: scripts/build-private.sh   ->  build/DockDoor.app
set -euo pipefail
cd "$(dirname "$0")/.."
xcodebuild -project DockDoor.xcodeproj -scheme DockDoor -configuration Release \
  -derivedDataPath build/derived -destination 'generic/platform=macOS' ARCHS=arm64 \
  MARKETING_VERSION=1.42.7 CURRENT_PROJECT_VERSION=1.42.7-private CODE_SIGNING_ALLOWED=NO build -quiet
rm -rf build/DockDoor.app
ditto build/derived/Build/Products/Release/DockDoor.app build/DockDoor.app
xattr -cr build/DockDoor.app
codesign --force --options runtime --timestamp=none --entitlements DockDoor/DockDoor.entitlements \
  --sign "Developer ID Application: Makoto Takekawa (MJQ6G6J9XF)" build/DockDoor.app
codesign --verify --strict --deep build/DockDoor.app
echo "build/DockDoor.app"
