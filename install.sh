#!/bin/bash
# Installs Tuck into ~/Applications, opens it, and opens it at every login.
#
#   bash install.sh
#   bash install.sh --no-login     # don't open at login
set -euo pipefail
cd "$(dirname "$0")"

LOGIN=1
while [ $# -gt 0 ]; do
  case "$1" in
    --no-login) LOGIN=0; shift ;;
    *) echo "unknown option: $1" >&2; exit 1 ;;
  esac
done

DEST="$HOME/Applications/Tuck.app"
[ -x bin/Tuck.app/Contents/MacOS/tuck ] || ./build.sh

# Quit a running copy before replacing it. Notes are saved as you type.
pkill -x tuck 2>/dev/null && sleep 1 || true

mkdir -p "$HOME/Applications"
rm -rf "$DEST"
cp -R bin/Tuck.app "$DEST"
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true
mkdir -p "$HOME/Library/Application Support/Tuck"
cp uninstall.sh "$HOME/Library/Application Support/Tuck/uninstall.sh"

if [ "$LOGIN" = 1 ]; then "$DEST/Contents/MacOS/tuck" login on; else "$DEST/Contents/MacOS/tuck" login off; fi
open "$DEST"

echo
echo "Tuck is installed. Move the pointer to the right edge of the screen to see your notes."
echo "Shortcuts: Control-Option-N new note, Control-Option-T last note,"
echo "           Control-Option-L all tasks, Control-Option-H hide the tabs."
