#!/bin/bash
# Build the version for distribution, have Apple notarize it and pack it:
# build/release/MadoTab-<version>.zip
# Usage: TEAM_ID=XXXXXXXXXX scripts/release.sh
# Needs that team's account in Xcode and its Developer ID certificate.
set -euo pipefail
cd "$(dirname "$0")/.."
team=${TEAM_ID:?}
out=$PWD/build/release
archive=$out/MadoTab.xcarchive
[ -z "$(git status --porcelain)" ] || { echo "Commit first: a release has to match a commit" >&2; exit 1; }

scripts/build.sh --release
[ "$(codesign -dv build/MadoTab.app 2>&1 | sed -n 's/^TeamIdentifier=//p')" = "$team" ] || { echo "Not signed by team $team" >&2; exit 1; }
version=$(plutil -extract CFBundleShortVersionString raw build/MadoTab.app/Contents/Info.plist)

# Xcode's exporter submits to the notary with the account stored in Xcode. It
# expects an archive, so the finished app is wrapped in one.
rm -rf "$out"
mkdir -p "$archive/Products/Applications"
ditto build/MadoTab.app "$archive/Products/Applications/MadoTab.app"
/usr/libexec/PlistBuddy \
  -c 'Add :ArchiveVersion integer 2' -c 'Add :Name string MadoTab' -c 'Add :SchemeName string MadoTab' \
  -c "Add :CreationDate date $(LC_ALL=C date)" \
  -c 'Add :ApplicationProperties dict' \
  -c 'Add :ApplicationProperties:ApplicationPath string Applications/MadoTab.app' \
  -c 'Add :ApplicationProperties:CFBundleIdentifier string io.github.kuroringo.madotab' \
  -c "Add :ApplicationProperties:CFBundleShortVersionString string $version" \
  -c "Add :ApplicationProperties:CFBundleVersion string $(plutil -extract CFBundleVersion raw build/MadoTab.app/Contents/Info.plist)" \
  -c 'Add :ApplicationProperties:SigningIdentity string Developer ID Application' \
  -c "Add :ApplicationProperties:Team string $team" \
  "$archive/Info.plist" >/dev/null
cat > "$out/export.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>developer-id</string>
<key>destination</key><string>upload</string>
<key>signingStyle</key><string>automatic</string>
<key>teamID</key><string>$team</string>
</dict></plist>
PLIST
xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist "$out/export.plist" \
  -exportPath "$out/upload" -allowProvisioningUpdates | tail -3

echo "Submitted. Waiting for Apple…"
for _ in $(seq 60); do
  sleep 20
  if xcodebuild -exportNotarizedApp -archivePath "$archive" -exportPath "$out" >"$out/notary.log" 2>&1; then break; fi
done
xcrun stapler validate "$out/MadoTab.app"
spctl -a -vv "$out/MadoTab.app"
ditto -c -k --keepParent "$out/MadoTab.app" "$out/MadoTab-$version.zip"
shasum -a 256 "$out/MadoTab-$version.zip"
