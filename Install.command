#!/bin/bash
# Finder entry point. All work happens in the same audited build script as a terminal install.
set -eu
cd "$(dirname "$0")"
printf '\nBuilding CopyCove for this Mac. A first build may take a minute.\n\n'
if bash scripts/install.sh; then
    printf '\nLook for the stacked squares in your menu bar.\n'
else
    printf '\nCopyCove could not finish installing. See the message above.\n'
    exit 1
fi
