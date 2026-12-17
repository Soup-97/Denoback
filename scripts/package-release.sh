#!/bin/zsh
# Builds Denoback.app and packs it as Denoback.dmg and .zip in build.noindex/ for a GitHub release.
#   DENOBACK_SERVER_URL=https://your-server ./scripts/package-release.sh
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build-app.sh
OUT=build.noindex
rm -f $OUT/Denoback.zip $OUT/Denoback.dmg
ditto -c -k --keepParent --sequesterRsrc build.noindex/Denoback.app $OUT/Denoback.zip

# Disk image: the app next to a link to /Applications, so installing is one drag.
STAGE=$(mktemp -d); trap 'rm -rf "$STAGE"' EXIT
cp -R build.noindex/Denoback.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname "Denoback" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov $OUT/Denoback.dmg
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" build.noindex/Denoback.app/Contents/Info.plist)
echo "Release ready: $OUT/Denoback.dmg ($(du -h $OUT/Denoback.dmg | cut -f1)), $OUT/Denoback.zip (version $VERSION)"
echo "Publish:  gh release create v$VERSION $OUT/Denoback.dmg $OUT/Denoback.zip --title \"Denoback $VERSION\""
