#!/bin/zsh
# Builds Denoback.app and packs it as build/Denoback.dmg (and .zip) for a GitHub release.
#   DENOBACK_SERVER_URL=https://your-server ./scripts/package-release.sh
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build-app.sh
rm -f build/Denoback.zip build/Denoback.dmg
ditto -c -k --keepParent --sequesterRsrc build/Denoback.app build/Denoback.zip

# Disk image: the app next to a link to /Applications, so installing is one drag.
STAGE=$(mktemp -d); trap 'rm -rf "$STAGE"' EXIT
cp -R build/Denoback.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname "Denoback" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov build/Denoback.dmg
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" build/Denoback.app/Contents/Info.plist)
echo "Release ready: build/Denoback.dmg ($(du -h build/Denoback.dmg | cut -f1)), build/Denoback.zip (version $VERSION)"
echo "Publish:  gh release create v$VERSION build/Denoback.dmg build/Denoback.zip --title \"Denoback $VERSION\""
