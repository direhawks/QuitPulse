#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]]
export MACOSX_DEPLOYMENT_TARGET=13.0
cargo test --locked
cargo build --locked --release
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
curl -fsSL --proto '=https' --proto-redir '=https' https://github.com/sparkle-project/Sparkle/releases/download/2.11.2/Sparkle-for-Swift-Package-Manager.zip -o "$tmp/sp.zip"
echo "0510ce38ba0f7404ea1898c90eb6126990f995fca74e6d0e6145651e5896fa68  $tmp/sp.zip" | shasum -a 256 -c -
ditto -x -k "$tmp/sp.zip" "$tmp"
fw=$(find "$tmp" -type d -name Sparkle.framework -print -quit)
test -d "$fw"
out="$tmp/QuitPulse.app/Contents"
mkdir -p "$out"/{MacOS,Frameworks,Resources}
ditto "$fw" "$out/Frameworks/Sparkle.framework"
cp Info.plist "$out/"
cp LICENSE "$out/Resources/"
mkdir "$tmp/QuitPulse.iconset"
xcrun swiftc Icon.swift scripts/RenderIcon.swift -o "$tmp/render"
"$tmp/render" "$tmp/QuitPulse.iconset"
iconutil -c icns "$tmp/QuitPulse.iconset" -o "$out/Resources/QuitPulse.icns"
if [[ -n ${SPARKLE_PUBLIC_KEY:-} ]]; then
    plutil -insert SUPublicEDKey -string "$SPARKLE_PUBLIC_KEY" "$out/Info.plist"
fi
xcrun swiftc -O -swift-version 5 -target arm64-apple-macos13.0 -import-objc-header Bridge.h Icon.swift main.swift target/release/libquitpulse.a -F "$out/Frameworks" -framework Sparkle -framework AppKit -framework ApplicationServices -framework CoreGraphics -framework Security -framework SystemConfiguration -liconv -Xlinker -rpath -Xlinker @executable_path/../Frameworks -o "$out/MacOS/QuitPulse"
codesign --force --sign - "$tmp/QuitPulse.app"
codesign --verify --deep --strict "$tmp/QuitPulse.app"
mkdir -p build
rm -rf build/QuitPulse.app
mv "$tmp/QuitPulse.app" build/
