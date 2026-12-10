#!/bin/bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
dist="$root/dist"
app="$dist/ActionMonitor.app"
if [[ ! -d "$app" ]] || ! xcrun lipo "$app/Contents/MacOS/ActionMonitor" -verify_arch arm64 x86_64; then
    echo 'Build the universal app first: scripts/build-app.sh --arch universal' >&2
    exit 1
fi
codesign --verify --strict --all-architectures "$app"
stage=$(mktemp -d "$dist/.build-dmg.XXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/volume"
ditto "$app" "$stage/volume/ActionMonitor.app"
ln -s /Applications "$stage/volume/Applications"
name=ActionMonitor-universal.dmg
hdiutil create -quiet -volname ActionMonitor -fs HFS+ -format UDZO -srcfolder "$stage/volume" "$stage/$name"
hdiutil verify "$stage/$name"
mv -f "$stage/$name" "$dist/$name"
echo "$dist/$name"
