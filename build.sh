#!/bin/zsh
# Builds LogLens and installs it to ~/Applications/LogLens.app.
# Build products live in ~/Library/Developer/LogLens, outside the repo.
#
# The Command Line Tools on this Mac ship a broken SwiftPM (its manifest
# library is missing symbols), so this project compiles with swiftc directly.
#
# Usage: ./build.sh            release build, install
#        ./build.sh --debug    debug build, install
#        ./build.sh --open     install, then quit the running copy and open the new one
set -euo pipefail
here=${0:A:h}
name="LogLens"
scratch="$HOME/Library/Developer/$name/build"
config=release
flags=(-O)
[[ " $* " == *" --debug "* ]] && { config=debug; flags=(-Onone -g); }

# Sign with your Apple Development certificate when you have one. Otherwise
# sign ad hoc, which is fine for your own Mac.
identity="${SIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
  identity=$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 -o '"Apple Development: [^"]*"' | tr -d '"' || true)
fi
[[ -n "$identity" ]] || identity=-

mkdir -p "$scratch"
bin="$scratch/$name"
sources=("$here"/Sources/LogLens/**/*.swift(N))
[[ ${#sources[@]} -gt 0 ]] || { echo "no Swift sources found"; exit 1; }

echo "Compiling ${#sources[@]} Swift files ($config)…"
swiftc "${flags[@]}" -swift-version 6 -parse-as-library \
  -target arm64-apple-macosx15.0 \
  -o "$bin" "${sources[@]}"

app="$HOME/Applications/$name.app"
mkdir -p "$HOME/Applications"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/$name"
cp "$here/Vendor/bin/evtx_dump" "$app/Contents/Resources/evtx_dump"
chmod +x "$app/Contents/Resources/evtx_dump"
if [[ -f "$here/fixtures/sample-security.evtx" ]]; then
  cp "$here/fixtures/sample-security.evtx" "$app/Contents/Resources/sample-security.evtx"
fi
cp "$here/Vendor/evtx_dump-LICENSE.txt" "$app/Contents/Resources/evtx_dump-LICENSE.txt"
cp "$here/THIRD_PARTY_NOTICES.md" "$app/Contents/Resources/THIRD_PARTY_NOTICES.md"
sed -e "s/__BUILD__/$(date +%Y%m%d%H%M)/" "$here/Info.plist.in" > "$app/Contents/Info.plist"

# The icon. With Xcode's actool, compile Icon/AppIcon.icon (Liquid Glass).
# Without actool, draw the flat .icns with tools/make_icon.swift.
mkdir -p "$here/Resources"
car="$here/Resources/Assets.car"
icns="$here/Resources/AppIcon.icns"
if xcrun --find actool >/dev/null 2>&1 && [[ -d "$here/Icon/AppIcon.icon" ]]; then
  if [[ ! -f "$car" || -n "$(find "$here/Icon/AppIcon.icon" -newer "$car" | head -1)" ]]; then
    "$here/tools/make_icon.sh" || echo "actool icon build skipped"
  fi
fi
if [[ ! -f "$icns" || -n "$(find "$here/tools/make_icon.swift" -newer "$icns" | head -1)" ]]; then
  swift "$here/tools/make_icon.swift" "$icns" || echo "icon draw skipped"
fi
[[ -f "$car" ]] && cp -X "$car" "$app/Contents/Resources/"
[[ -f "$icns" ]] && cp -X "$icns" "$app/Contents/Resources/"

xattr -cr "$app" 2>/dev/null || true
# Sign the bundled helper first, then the app that contains it.
codesign --force --sign "$identity" "$app/Contents/Resources/evtx_dump" >/dev/null 2>&1 || true
codesign --force --sign "$identity" "$app" 2>&1 | grep -v "replacing existing signature" || true
echo "installed $app (signed: ${identity})"

if [[ " $* " == *" --open "* ]]; then
  osascript -e "quit app \"$name\"" 2>/dev/null || true
  sleep 0.5
  open "$app"
fi
