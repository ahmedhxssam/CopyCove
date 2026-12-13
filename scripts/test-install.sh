#!/bin/bash
# Exercise the installer in an isolated home. On macOS, use the actual Swift
# filesystem operation. Fake packaging, signing and launching on both platforms.
set -euo pipefail
cd "$(dirname "$0")/.."
temp=$(mktemp -d "${TMPDIR:-/tmp}/copycove.XXXXXXXX")
trap 'rm -rf "$temp"' EXIT
export HOME="$temp/Test User"
unset BUILD VERSION PGREP
app="$HOME/Applications/CopyCove.app"
mkdir -p "$temp/bin" "$temp/scripts" "$HOME/Applications"
cp Install.command "$temp/"
cp scripts/install.sh "$temp/scripts/"
cd "$temp"

cat > scripts/package.sh <<'SH'
set -eu
[[ "$1" == native ]]
case "${BUILD:-}" in
    fail) echo 'Build failed' >&2; exit 1 ;;
    race)
        target="$HOME/Applications/CopyCove.app"
        if [[ -d "$target" ]]; then
            mv "$target" "$HOME/Original.app"
            cp -R "$HOME/Original.app" "$target"
            echo 'other build' > "$target/Contents/MacOS/CopyCove"
        else
            echo 'another copy' > "$target"
        fi ;;
esac
SH

cat > bin/tool <<'SH'
#!/bin/bash
set -eu
case "${0##*/}" in
    uname) [[ $1 == -s ]] && echo Darwin || echo arm64 ;;
    sw_vers) echo 14.0 ;;
    xcrun) echo 15.0 ;;
    pgrep) exit "${PGREP:-1}" ;;
    ditto)
        contents="$4/CopyCove.app/Contents"
        mkdir -p "$contents/MacOS"
        echo com.ahmedhxssam.CopyCove > "$contents/Info.plist"
        echo "${VERSION:-initial}" > "$contents/MacOS/CopyCove"
        chmod +x "$contents/MacOS/CopyCove" ;;
    plutil) cat "$6" ;;
    codesign) ! grep -q broken "$3/Contents/MacOS/CopyCove" ;;
    open) echo "$1" > "$HOME/opened" ;;
    stat) /usr/bin/stat -c %i "$3" ;;
    swift)
        if [[ "$4" != new ]]; then
            [[ "$(stat -f '%i' "$3")" == "$4" ]] || { echo 'changed during' >&2; exit 1; }
            mv "$3" "${2%/*}/old"
        else
            [[ ! -e "$3" && ! -L "$3" ]] || { echo 'Could not install' >&2; exit 1; }
        fi
        mv "$2" "$3" ;;
esac
SH
chmod +x bin/tool
for tool in pgrep ditto plutil codesign open; do ln -s tool "bin/$tool"; done
if [[ "$(uname -s)" != Darwin ]]; then
    for tool in uname sw_vers xcrun stat swift; do ln -s tool "bin/$tool"; done
fi
export PATH="$temp/bin:$PATH"

reject() {
    if bash Install.command --no-open > log 2>&1; then
        echo "Unexpected success" >&2; exit 1
    fi
    grep -q "$1" log || { cat log >&2; exit 1; }
}

PGREP=0 reject 'Quit CopyCove'
PGREP=2 reject 'Could not check'
ln -s "$HOME" "$app"
reject 'Cannot verify the existing'
[[ -L "$app" ]]
rm "$app"
BUILD=race reject 'Could not install'
[[ "$(cat "$app")" == 'another copy' ]]
rm "$app"
bash Install.command --no-open
[[ ! -e "$HOME/opened" ]]
executable="$app/Contents/MacOS/CopyCove"
[[ "$(cat "$executable")" == initial ]]
echo com.example.OtherApp > "$app/Contents/Info.plist"
reject 'Cannot verify the existing'
echo com.ahmedhxssam.CopyCove > "$app/Contents/Info.plist"
BUILD=fail reject 'Build failed'
VERSION=broken reject 'failed validation'
[[ "$(cat "$executable")" == initial ]]
VERSION=updated bash Install.command
[[ "$(cat "$executable")" == updated && "$(cat "$HOME/opened")" == "$app" ]]
BUILD=race reject 'changed during'
[[ "$(cat "$executable")" == 'other build' ]]
[[ "$(cat "$HOME/Original.app/Contents/MacOS/CopyCove")" == updated ]]
if compgen -G "$HOME/Applications/.CopyCove.*" >/dev/null; then exit 1; fi
echo "Installer checks passed."
