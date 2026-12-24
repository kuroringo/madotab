#!/bin/bash
# Build the private version, signed with a stable identity so macOS keeps the granted permissions.
# Usage: scripts/build-private.sh   ->  build/MadoTab.app
set -euo pipefail
cd "$(dirname "$0")/.."
xcodebuild -project DockDoor.xcodeproj -scheme DockDoor -configuration Release \
  -derivedDataPath build/derived -destination 'generic/platform=macOS' ARCHS=arm64 \
  MARKETING_VERSION=1.42.7 CURRENT_PROJECT_VERSION=1.42.7.1 CODE_SIGNING_ALLOWED=NO build -quiet
rm -rf build/MadoTab.app
ditto build/derived/Build/Products/Release/MadoTab.app build/MadoTab.app
python3 scripts/rename-strings.py build/MadoTab.app DockDoor/Localizable.xcstrings
xattr -cr build/MadoTab.app
codesign --force --options runtime --timestamp=none --entitlements DockDoor/DockDoor.entitlements \
  --sign "Developer ID Application: Makoto Takekawa (MJQ6G6J9XF)" build/MadoTab.app
codesign --verify --strict --deep build/MadoTab.app
echo "build/MadoTab.app"
