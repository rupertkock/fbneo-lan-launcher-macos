#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

output_dir="${1:-$PWD/build}"
mkdir -p "$output_dir"
output_dir="$(cd "$output_dir" && pwd)"
app="$output_dir/FBNeo LAN Launcher.app"
build_dir="$(mktemp -d)"
trap 'rm -rf "$build_dir"' EXIT
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/Info.plist"

for arch in arm64 x86_64; do
    xcrun swiftc -swift-version 5 -parse-as-library -O \
        -module-cache-path "$build_dir/modulecache" -target "$arch-apple-macosx13.0" \
        Launcher.swift -o "$build_dir/launcher-$arch"
done

xcrun lipo -create "$build_dir/launcher-arm64" "$build_dir/launcher-x86_64" \
    -output "$app/Contents/MacOS/FBNeoLANLauncher"
codesign --force --sign - "$app"
