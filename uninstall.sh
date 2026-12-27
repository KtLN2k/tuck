#!/bin/bash
# Removes Tuck. Your notes stay in ~/Library/Application Support/Tuck unless you add --delete-notes.
set -uo pipefail

DATA="$HOME/Library/Application Support/Tuck"
pkill -x tuck 2>/dev/null
rm -f "$HOME/Library/LaunchAgents/local.tuck.plist"
rm -rf "$HOME/Applications/Tuck.app"

if [ "${1:-}" = "--delete-notes" ]; then
  rm -rf "$DATA"
  echo "Tuck and your notes are removed."
else
  rm -f "$DATA/uninstall.sh"
  echo "Tuck is removed. Your notes are still in $DATA"
fi
