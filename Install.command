#!/bin/bash
# Finder and Terminal use the same local build and update path.
set -eu
cd "$(dirname "$0")"
exec /bin/bash scripts/install.sh "$@"
