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
    notarized)
        archs=(arm64 x86_64)
        name=CopyCove-notarized
        : "${COPYCOVE_IDENTITY:?Set COPYCOVE_IDENTITY to your Developer ID Application signing identity}"
        : "${COPYCOVE_PROFILE:?Set COPYCOVE_PROFILE to your notarytool Keychain profile name}"
        xcrun --find notarytool >/dev/null
        xcrun --find stapler >/dev/null
        ;;
    *) echo "Usage: bash scripts/package.sh [universal|native|notarized]" >&2; exit 2 ;;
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

# Only the explicit maintainer command submits a build to Apple. Never
# downgrade a failed Developer ID build to an ad hoc release.
if [[ "$name" == CopyCove-notarized ]]; then
    codesign --force --options runtime --timestamp --sign "$COPYCOVE_IDENTITY" "$app"
    codesign --verify --strict --verbose=2 "$app"
    ditto -c -k --keepParent "$app" "$stage/submission.zip"
    xcrun notarytool submit "$stage/submission.zip" --keychain-profile "$COPYCOVE_PROFILE" \
        --wait --output-format json > "$stage/result.json"
    cat "$stage/result.json"
    [[ "$(plutil -extract status raw -o - "$stage/result.json")" == Accepted ]] || exit 1
    xcrun stapler staple "$app"
    xcrun stapler validate "$app"
    spctl --assess --type execute --verbose "$app"
else
    codesign --force --sign - --timestamp=none "$app"
fi
codesign --verify --strict --verbose=2 "$app"
ditto -c -k --keepParent "$app" "$stage/$name.zip"
(
    cd "$stage"
    shasum -a 256 "$name.zip" > "$name.zip.sha256"
)
mv "$stage/$name.zip" "$stage/$name.zip.sha256" dist/
echo "Built dist/$name.zip"

# Give Finder users a drag-to-Applications install, from the same verified app.
if [[ "$name" == CopyCove-macOS ]]; then
    mkdir "$stage/volume"
    ditto "$app" "$stage/volume/CopyCove.app"
    ln -s /Applications "$stage/volume/Applications"
    hdiutil create -volname CopyCove -format UDZO -fs HFS+ \
        -srcfolder "$stage/volume" "$stage/CopyCove.dmg"
    hdiutil verify "$stage/CopyCove.dmg"
    (cd "$stage" && shasum -a 256 CopyCove.dmg > CopyCove.dmg.sha256)
    mv "$stage/CopyCove.dmg" "$stage/CopyCove.dmg.sha256" dist/
    echo "Built dist/CopyCove.dmg"
fi
