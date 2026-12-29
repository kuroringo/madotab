#!/bin/bash
# Build and sign build/MadoTab.app.
#
# Signs with the Developer ID certificate in the keychain when there is one,
# otherwise ad hoc. macOS keeps the granted permissions across builds only with
# a certificate. Set MADOTAB_SIGN_IDENTITY to choose ("-" for ad hoc).
# With --release, the signature is timestamped (used by scripts/release.sh).
set -euo pipefail
cd "$(dirname "$0")/.."
timestamp=--timestamp=none
if [ "${1:-}" = --release ]; then timestamp=--timestamp; fi
xcodebuild -project MadoTab.xcodeproj -scheme MadoTab -configuration Release \
  -derivedDataPath build/derived -destination 'generic/platform=macOS' ARCHS=arm64 \
  CODE_SIGNING_ALLOWED=NO build -quiet
rm -rf build/MadoTab.app
ditto build/derived/Build/Products/Release/MadoTab.app build/MadoTab.app
cp LICENSE NOTICE build/MadoTab.app/Contents/Resources/
xattr -cr build/MadoTab.app
identity=${MADOTAB_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Developer ID Application/ { print $2; exit }')}
codesign --force --options runtime "$timestamp" --entitlements MadoTab/MadoTab.entitlements \
  --sign "${identity:--}" build/MadoTab.app
codesign --verify --strict --deep build/MadoTab.app
echo "build/MadoTab.app"
