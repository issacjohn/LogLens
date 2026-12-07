#!/bin/zsh
# Builds the release app and a drag-to-Applications DMG in dist/.
# The DMG is ad-hoc signed; it is not notarized.
set -euo pipefail
here=${0:A:h}
repo=${here:h}
version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$repo/Info.plist.in" 2>/dev/null || echo 0.1)
"$repo/build.sh"

stage=$(mktemp -d)/LogLens
mkdir -p "$stage"
cp -R "$HOME/Applications/LogLens.app" "$stage/"
ln -s /Applications "$stage/Applications"

mkdir -p "$repo/dist"
dmg="$repo/dist/LogLens-$version.dmg"
rm -f "$dmg"
hdiutil create -volname "LogLens" -srcfolder "$stage" -ov -format UDZO "$dmg" >/dev/null
cd "$repo/dist" && shasum -a 256 "LogLens-$version.dmg" > SHA256.txt
echo "created $dmg"
du -h "$dmg"
