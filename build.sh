#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]]
export MACOSX_DEPLOYMENT_TARGET=13.0
cargo test --locked
cargo build --locked --release
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
xcrun swiftc -swift-version 5 -D CLEAN_TEST CleanRule.swift tests/clean/main.swift -o "$tmp/clean-tests"
"$tmp/clean-tests"
out="$tmp/QuitPulse.app/Contents"
mkdir -p "$out"/{MacOS,Resources}
cp Info.plist "$out/"
cp LICENSE "$out/Resources/"
mkdir "$tmp/QuitPulse.iconset"
xcrun swiftc Icon.swift scripts/RenderIcon.swift -o "$tmp/render"
"$tmp/render" "$tmp/QuitPulse.iconset"
iconutil -c icns "$tmp/QuitPulse.iconset" -o "$out/Resources/QuitPulse.icns"
xcrun swiftc -O -swift-version 5 -target arm64-apple-macos13.0 -import-objc-header Bridge.h Icon.swift Updates.swift CleanRule.swift AutoClean.swift PulsePanel.swift main.swift target/release/libquitpulse.a -framework AppKit -framework ApplicationServices -framework CoreGraphics -framework Security -framework SystemConfiguration -liconv -o "$out/MacOS/QuitPulse"
codesign --force --sign - "$tmp/QuitPulse.app"
codesign --verify --deep --strict "$tmp/QuitPulse.app"
mkdir -p build
rm -rf build/QuitPulse.app
mv "$tmp/QuitPulse.app" build/
app=build/QuitPulse.app
"$app/Contents/MacOS/QuitPulse" --smoke-test
if [[ "${PREVIEW:-0}" == 1 ]]; then
    rm -f build/overview.png
    xcrun swiftc -D SNAPSHOT -swift-version 5 -import-objc-header Bridge.h Icon.swift Updates.swift CleanRule.swift AutoClean.swift PulsePanel.swift main.swift scripts/Snapshot.swift target/release/libquitpulse.a -framework AppKit -framework ApplicationServices -framework CoreGraphics -framework Security -framework SystemConfiguration -liconv -o "$tmp/preview"
    "$tmp/preview"
    test -s build/overview.png
fi
