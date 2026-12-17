#!/bin/bash
# Swap the installed T3 Code app for the custom build. Run from Terminal, not from inside T3 Code:
# it quits the app. Usage: custom/install.sh [--rollback]
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
DEST="/Applications/T3 Code (Beta).app"
BACKUPS=$HOME/backups/t3code
DATA=$HOME/.t3/userdata

if [ "${1:-}" = --rollback ]; then
  SRC=$(ls -dt "$BACKUPS"/*/app.bundle 2>/dev/null | head -1 || true)
  [ -n "$SRC" ] || { echo "No earlier app in $BACKUPS."; exit 1; }
else
  SRC=$(ls -d "$ROOT"/.custom-out/app/*.app 2>/dev/null | head -1 || true)
  [ -n "$SRC" ] || { echo "No build found. Run custom/update.sh first."; exit 1; }
fi
codesign --verify --deep --strict "$SRC"
running() { pgrep -f "^$(printf %s "$DEST" | sed 's/[()]/\\&/g')/Contents/MacOS/" >/dev/null; }
# A shell started by T3 Code dies with it, halfway through the swap.
p=$$
while [ "$p" -gt 1 ]; do
  case "$(ps -o command= -p "$p")" in *"T3 Code"*.app/*) echo "Run this from Terminal, not from inside T3 Code."; exit 1;; esac
  p=$(ps -o ppid= -p "$p" | tr -d ' ')
done
read -r -p "This quits T3 Code and stops any running threads. Continue? [y/N] " ok
[ "$ok" = y ] || [ "$ok" = Y ] || exit 0
if running; then
  osascript -e 'tell application id "com.t3tools.t3code" to quit' || true
  for _ in $(seq 60); do running || break; sleep 1; done
  running && { echo "T3 Code is still open. Quit it and run this again."; exit 1; }
  sleep 3
fi
B=$BACKUPS/$(date +%Y%m%d-%H%M%S); mkdir -p "$B"; chmod 700 "$BACKUPS" "$B"
echo "Backing up your data to $B"
cp -cRp "$DATA" "$B/userdata"
ditto "$SRC" "$DEST.new"
[ ! -e "$DEST" ] || mv "$DEST" "$B/app.bundle"
mv "$DEST.new" "$DEST"
open "$DEST"
echo "Done. To go back to the previous app: $ROOT/custom/install.sh --rollback"
