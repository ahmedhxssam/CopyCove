#!/bin/bash
# Build a universal release by default. The installer only needs the host architecture.
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ "$(uname -s)" != Darwin ]]; then
    echo "CopyCove needs macOS 14 or later to build." >&2
    exit 1
fi

case "${1:-universal}" in
    universal) archs=(arm64 x86_64); name=CopyCove-macOS ;;
    native)    archs=("$(uname -m)"); name="CopyCove-$(uname -m)" ;;
    *) echo "Usage: bash scripts/package.sh [universal|native]" >&2; exit 2 ;;
esac
version=$(cat VERSION)
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "VERSION must contain a numeric major.minor.patch version." >&2
    exit 1
fi

mkdir -p dist
stage=$(mktemp -d "$PWD/dist/.package.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/CopyCove.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"

# Build each slice independently so SwiftPM also works without the Xcode build system.
slices=()
for arch in "${archs[@]}"; do
    args=(--configuration release --arch "$arch" --product CopyCove)
    swift build "${args[@]}"
    bin=$(swift build "${args[@]}" --show-bin-path)
    cp "$bin/CopyCove" "$stage/$arch"
    slices+=("$stage/$arch")
done
executable="$contents/MacOS/CopyCove"
if [[ "${#slices[@]}" == 1 ]]; then
    cp "${slices[0]}" "$executable"
else
    xcrun lipo -create "${slices[@]}" -output "$executable"
fi
chmod 755 "$executable"
xcrun lipo "$executable" -verify_arch "${archs[@]}"

plist="$contents/Info.plist"
cp Resources/Info.plist "$plist"
plutil -replace CFBundleShortVersionString -string "$version" "$plist"
plutil -replace CFBundleVersion -string "$version" "$plist"
plutil -lint "$plist"
swift scripts/icon.swift "$stage/CopyCove.iconset"
iconutil -c icns "$stage/CopyCove.iconset" -o "$contents/Resources/CopyCove.icns"
cp LICENSE "$contents/Resources/LICENSE.txt"

# The signature is local only. Public builds have no Apple Developer ID or notarization.
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --verbose=2 "$app"
ditto -c -k --keepParent "$app" "$stage/$name.zip"
(
    cd "$stage"
    shasum -a 256 "$name.zip" > "$name.zip.sha256"
)
mv "$stage/$name.zip" "$stage/$name.zip.sha256" dist/
echo "Built dist/$name.zip"
