#!/bin/bash
# Build from a trusted checkout, then install or update only this user's copy.
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { printf '%s\n' "$*" >&2; exit 1; }

launch=yes
case "$#:${1:-}" in
    0:) ;;
    1:--no-open) launch=no ;;
    *) fail "Usage: bash scripts/install.sh [--no-open]" ;;
esac

[[ "$(uname -s)" == Darwin ]] || fail "CopyCove needs macOS 14 or later."
os=$(sw_vers -productVersion)
(( ${os%%.*} >= 14 )) || fail "CopyCove needs macOS 14 or later. This Mac runs $os."
if ! xcrun --find swift >/dev/null 2>&1 || ! sdk=$(xcrun --sdk macosx --show-sdk-version 2>/dev/null); then
    fail "Install Apple's Command Line Tools with xcode-select --install, then try again."
fi
(( ${sdk%%.*} >= 14 )) || fail "Update Xcode or Command Line Tools to version 15 or later."

apps="$HOME/Applications"
target="$apps/CopyCove.app"
check_quit() {
    if pgrep -x -u "$(id -u)" CopyCove >/dev/null; then
        fail "Right-click CopyCove in the menu bar, choose Quit CopyCove, then run this again."
    elif [[ $? != 1 ]]; then
        fail "Could not check whether CopyCove is running."
    fi
}

is_copycove() {
    local app=$1
    [[ -d "$app" && ! -L "$app" && -x "$app/Contents/MacOS/CopyCove" ]] &&
        [[ "$(plutil -extract CFBundleIdentifier raw -o - "$app/Contents/Info.plist")" == com.ahmedhxssam.CopyCove ]] &&
        codesign --verify --strict "$app"
}

check_quit
mkdir -p "$apps"
previous="new"
if [[ -e "$target" || -L "$target" ]]; then
    previous=$(stat -f '%i' "$target")
    is_copycove "$target" || fail "Cannot verify the existing $target. Move it aside yourself before installing."
    echo "Updating $target"
else
    echo "Installing to $target"
fi

echo "Building CopyCove for this Mac. The first build may take a minute."
bash scripts/package.sh native
stage=$(mktemp -d "$apps/.CopyCove.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
ditto -x -k "dist/CopyCove-$(uname -m).zip" "$stage"
is_copycove "$stage/CopyCove.app" || fail "The new app failed validation. Installation stopped."
check_quit
if [[ "$previous" != new ]]; then
    is_copycove "$target" || fail "CopyCove changed during the build. Please try again."
fi

# Stage on the target volume. Swap a known copy atomically, or require an
# unused name for a fresh install. A failed rename leaves the old app intact.
swift - "$stage/CopyCove.app" "$target" "$previous" <<'SWIFT'
import Darwin

let args = CommandLine.arguments
let updating = args[3] != "new"
if updating {
    var entry = stat()
    guard lstat(args[2], &entry) == 0, String(entry.st_ino) == args[3] else {
        fputs("CopyCove changed during the build. Please try again.\n", stderr)
        exit(1)
    }
}
let flags = UInt32(updating ? RENAME_SWAP : RENAME_EXCL)
if renamex_np(args[1], args[2], flags) != 0 {
    perror("Could not install CopyCove")
    exit(1)
}
SWIFT

echo "Installed $target"
if [[ "$launch" == yes ]]; then
    open "$target" || fail "Open $target manually. For a trusted build, see https://support.apple.com/102445"
    echo "Look for the stacked squares in your menu bar. The default shortcut is Shift + Command + V."
fi
