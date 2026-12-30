#!/bin/bash
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)
zip="build/QuitPulse-$version.zip"
rm -f "$zip"
ditto -c -k --keepParent build/QuitPulse.app "$zip"
ditto build/QuitPulse.app "$tmp/QuitPulse.app"
xcrun swiftc -swift-version 5 Updates.swift tests/update/main.swift -o "$tmp/test"
"$tmp/test" "$zip" "$tmp/QuitPulse.app" "$version"
