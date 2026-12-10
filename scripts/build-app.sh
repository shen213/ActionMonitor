#!/bin/bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
arch=host
identity=-
usage() { echo 'Usage: scripts/build-app.sh [--arch host|universal] [--sign <identity>]'; }

while (( $# )); do
    case "$1" in
        --arch|--sign)
            [[ $# -ge 2 && -n "$2" && "$2" != --* ]] || { usage >&2; exit 2; }
            if [[ "$1" == --arch ]]; then arch=$2; else identity=$2; fi
            shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; exit 2 ;;
    esac
done

case "$arch" in
    host) slices=("$(uname -m)") ;;
    universal) slices=(arm64 x86_64) ;;
    *) usage >&2; exit 2 ;;
esac

dist="$root/dist"
mkdir -p "$dist"
stage=$(mktemp -d "$dist/.build-app.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/ActionMonitor.app"
contents="$app/Contents"
exe="$contents/MacOS/ActionMonitor"
mkdir -p "$contents/MacOS" "$contents/Resources"
inputs=()
for slice in "${slices[@]}"; do
    args=(-c release --triple "${slice}-apple-macosx13.0" --product ActionMonitor)
    swift build "${args[@]}"
    bin=$(swift build "${args[@]}" --show-bin-path)
    inputs+=("$bin/ActionMonitor")
done
if [[ "$arch" == universal ]]; then
    xcrun lipo -create "${inputs[@]}" -output "$exe"
else
    cp "${inputs[0]}" "$exe"
fi
chmod 755 "$exe"
cp Resources/Info.plist "$contents/Info.plist"
cp Resources/AppIcon.icns "$contents/Resources/AppIcon.icns"
plutil -lint "$contents/Info.plist"
sign=(--force --sign "$identity")
if [[ "$identity" != - ]]; then sign+=(--options runtime --timestamp); fi
codesign "${sign[@]}" "$app"
codesign --verify --strict --all-architectures --verbose=2 "$app"
xcrun lipo "$exe" -verify_arch "${slices[@]}"

# Keep the previous successful build until its replacement has passed verification.
if [[ -e "$dist/ActionMonitor.app" ]]; then mv "$dist/ActionMonitor.app" "$stage/previous.app"; fi
if ! mv "$app" "$dist/ActionMonitor.app"; then
    if [[ -e "$stage/previous.app" ]]; then mv "$stage/previous.app" "$dist/ActionMonitor.app"; fi
    exit 1
fi
echo "$dist/ActionMonitor.app"
