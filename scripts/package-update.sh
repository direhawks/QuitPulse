#!/bin/bash
# Run on a trusted Mac after Developer ID signing, notarization and stapling.
set -euo pipefail
cd "$(dirname "$0")/.."
app=build/QuitPulse.app
plist="$app/Contents/Info.plist"
read_info() { /usr/libexec/PlistBuddy -c "Print :$1" "$plist"; }
version=$(read_info CFBundleShortVersionString)
number=$(read_info CFBundleVersion)
key=$(read_info SUPublicEDKey)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$number" =~ ^[1-9][0-9]*$ && -n "$key" ]]
[[ "$(read_info SUFeedURL)" == https://github.com/direhawks/QuitPulse/releases/latest/download/appcast.xml ]]
codesign --verify --deep --strict "$app"
spctl --assess --type execute "$app"
xcrun stapler validate "$app"
dest="build/update-$number"
[[ ! -e "$dest" ]]
tmp=$(mktemp -d build/.update.XXXXXXXX)
trap 'rm -rf "$tmp"' EXIT
file="QuitPulse-$version.zip"
base="https://github.com/direhawks/QuitPulse/releases/download/v$version/"
ditto -c -k --sequesterRsrc --keepParent "$app" "$tmp/$file"
generate_appcast --download-url-prefix "$base" "$tmp"
python3 - "$tmp" "$file" "$base" "$number" <<'PY'
import pathlib, sys, xml.etree.ElementTree as ET
folder, name, prefix, number = sys.argv[1:]
root = pathlib.Path(folder)
item = ET.parse(root/'appcast.xml').find('./channel/item')
entry = item.find('enclosure')
ns = '{http://www.andymatuschak.org/xml-namespaces/sparkle}'
if (entry.get('url') != prefix + name or not entry.get(ns+'edSignature')
    or item.findtext(ns+'version') != number
    or entry.get('length') != str((root/name).stat().st_size)):
    sys.exit('Invalid Sparkle update')
PY
mv "$tmp" "$dest"
