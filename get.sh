#!/bin/bash
# One-line installer for Tuck. Downloads the latest release and runs install.sh.
#
#   curl -fsSL https://raw.githubusercontent.com/KtLN2k/tuck/main/get.sh | bash
set -euo pipefail

REPO=KtLN2k/tuck
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

echo "Downloading Tuck..."
curl -fsSL "https://github.com/$REPO/releases/latest/download/Tuck.zip" -o "$TMP/Tuck.zip"
ditto -x -k "$TMP/Tuck.zip" "$TMP"
bash "$TMP/Tuck/install.sh" "$@"
