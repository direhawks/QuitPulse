#!/bin/bash
# First installation only. Use the same signed and stapled app as the update.
set -euo pipefail
cd "$(dirname "$0")/.."
app=build/QuitPulse.app
: "${DEVELOPER_ID:?Set the Developer ID Application identity}"
: "${NOTARY_PROFILE:?Set the notarytool Keychain profile name}"
spctl --assess --type execute "$app"
xcrun stapler validate "$app"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
dest="build/QuitPulse-$version.dmg"
[[ ! -e "$dest" ]]
tmp=$(mktemp -d build/.installer.XXXXXXXX)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/volume"
ditto "$app" "$tmp/volume/QuitPulse.app"
ln -s /Applications "$tmp/volume/Applications"
image="$tmp/QuitPulse.dmg"
hdiutil create -volname QuitPulse -srcfolder "$tmp/volume" -format UDZO "$image"
codesign --timestamp --sign "$DEVELOPER_ID" "$image"
xcrun notarytool submit "$image" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$image"
xcrun stapler validate "$image"
hdiutil verify "$image"
mv "$image" "$dest"
