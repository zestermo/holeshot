#!/bin/bash
# Starts the Holeshot launcher or one game on a Linux or macOS PC. Needs LOVE 11.5 from love2d.org.
#   pc/play.sh                     the launcher, full screen
#   pc/play.sh launcher window     the launcher in a window
#   pc/play.sh <game id> [window]  one game. Ids: merge conquest solitaire tiles blocks
#                                  lasthand heist showdown gridiron crown
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WHAT="${1:-launcher}"
MODE="fullscreen"
[ "$2" = "window" ] && MODE="window"

# Set LOVE to the program's path if it is somewhere unusual.
if [ -z "$LOVE" ]; then
  if command -v love >/dev/null 2>&1; then
    LOVE="love"
  elif [ -x "/Applications/love.app/Contents/MacOS/love" ]; then
    LOVE="/Applications/love.app/Contents/MacOS/love"
  else
    echo "LOVE 11.5 was not found. Install it from https://love2d.org/ and run this again."
    exit 1
  fi
fi

if [ "$WHAT" != "launcher" ]; then
  exec "$LOVE" "$ROOT/holeshotgames/app" "$WHAT" "$MODE"
fi

# The launcher writes the chosen game to a file and closes; this runs the game, then opens the launcher again.
# No file means the player left the launcher.
LF="$(mktemp)"
BOOT="boot"
while true; do
  rm -f "$LF"
  "$LOVE" "$ROOT/holeshot/hq" "$LF" "$BOOT" pc "$MODE"
  BOOT="resume"
  [ -f "$LF" ] || break
  IFS=$'\t' read -r kind target _ < "$LF"
  rm -f "$LF"
  target="${target%$'\r'}"
  # The file names a console script such as "Gridiron Dynasty.sh"; its last line ends with the game's id.
  id=""
  if [ "$kind" = "port" ] && [ -f "$ROOT/$target" ]; then
    id="$(sed -n 's/.*launch\.sh" *\([a-z]*\).*/\1/p' "$ROOT/$target")"
  fi
  [ -n "$id" ] && "$LOVE" "$ROOT/holeshotgames/app" "$id" "$MODE"
done
