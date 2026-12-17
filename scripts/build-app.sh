#!/usr/bin/env bash
# Builds dist/Canica.app from the release build. Signs ad hoc unless CANICA_SIGN_IDENTITY is set.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

swift build --configuration release
bin_path="$(swift build --configuration release --show-bin-path)"

app="$root/dist/Canica.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"

cp "$bin_path/Canica" "$app/Contents/MacOS/Canica"
cp "$root/Resources/Info.plist" "$app/Contents/Info.plist"
cp "$root/Resources/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"
for lproj in "$root"/Resources/*.lproj; do
    cp -R "$lproj" "$app/Contents/Resources/"
done

codesign --force --options runtime --sign "${CANICA_SIGN_IDENTITY:--}" "$app"
codesign --verify --strict --verbose=2 "$app"

echo "$app"
