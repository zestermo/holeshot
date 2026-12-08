#!/bin/bash
# Shared by the five game scripts in the ports folder; each passes its game id as $1.

XDG_DATA_HOME=${XDG_DATA_HOME:-$HOME/.local/share}

if [ -d "/opt/system/Tools/PortMaster/" ]; then
  controlfolder="/opt/system/Tools/PortMaster"
elif [ -d "/opt/tools/PortMaster/" ]; then
  controlfolder="/opt/tools/PortMaster"
elif [ -d "$XDG_DATA_HOME/PortMaster/" ]; then
  controlfolder="$XDG_DATA_HOME/PortMaster"
else
  controlfolder="/roms/ports/PortMaster"
fi

source "$controlfolder/control.txt"
get_controls
[ -f "${controlfolder}/mod_${CFW_NAME}.txt" ] && source "${controlfolder}/mod_${CFW_NAME}.txt"

GAMEDIR="/$directory/ports/dadsgames"
GAME_ID="$1"

> "$GAMEDIR/log-$GAME_ID.txt" && exec > >(tee "$GAMEDIR/log-$GAME_ID.txt") 2>&1

export XDG_DATA_HOME="$GAMEDIR/saves"
export XDG_CONFIG_HOME="$GAMEDIR/saves"
mkdir -p "$XDG_DATA_HOME"
export SDL_GAMECONTROLLERCONFIG="$sdl_controllerconfig"

LOVE_RUNTIME="$controlfolder/runtimes/love_11.5/love.txt"
if [ ! -f "$LOVE_RUNTIME" ]; then
  echo "Missing $LOVE_RUNTIME"
  pm_message "The LOVE 11.5 runtime is missing. Install any LOVE-based port from PortMaster once, then try again."
  sleep 5
  pm_finish
  exit 1
fi
source "$LOVE_RUNTIME"
pm_platform_helper "$LOVE_BINARY"

cd "$GAMEDIR" || exit 1
$LOVE_RUN "$GAMEDIR/app" "$GAME_ID" fullscreen

pm_finish
