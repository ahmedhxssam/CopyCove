#!/bin/bash
# Run with bash from a local checkout. No administrator permissions needed.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -s)" != Darwin ]] || (( $(sw_vers -productVersion | cut -d. -f1) < 14 )); then
    echo "CopyCove needs macOS 14 or later." >&2
    exit 1
fi
if ! xcrun --find swift >/dev/null 2>&1; then
    echo "Install Apple's Command Line Tools with xcode-select --install, then run this again." >&2
    exit 1
fi

apps="$HOME/Applications"
target="$apps/CopyCove.app"
if [[ -e "$target" || -L "$target" ]]; then
    echo "Already present: $target" >&2
    echo "Quit CopyCove and move this copy aside before reinstalling." >&2
    exit 1
fi

bash scripts/package.sh native
mkdir -p "$apps"
stage=$(mktemp -d "$apps/.CopyCove.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
ditto -x -k "dist/CopyCove-$(uname -m).zip" "$stage"
codesign --verify --strict "$stage/CopyCove.app"
if [[ -e "$target" || -L "$target" ]]; then
    echo "Another copy appeared during the build. Skipping installation." >&2
    exit 1
fi
mv "$stage/CopyCove.app" "$target"
echo "Installed $target"
open "$target"
