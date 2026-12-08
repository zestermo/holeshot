#!/bin/bash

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

PORTSDIR="/$directory/ports"
GAMEDIR="$PORTSDIR/holeshot"
LAUNCHFILE="$GAMEDIR/launch.txt"

> "$GAMEDIR/log.txt" && exec > >(tee "$GAMEDIR/log.txt") 2>&1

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

# HQ writes the chosen game to launch.txt and quits; we run it, then reopen HQ. No file means "exit HQ".
BOOT="boot"
while true; do
  rm -f "$LAUNCHFILE"
  cd "$GAMEDIR" || exit 1
  $LOVE_RUN "$GAMEDIR/hq" "$LAUNCHFILE" "$BOOT"
  BOOT="resume"
  [ -f "$LAUNCHFILE" ] || break

  IFS=$'\t' read -r kind target rompath < "$LAUNCHFILE"
  echo "Holeshot launching: $kind | $target | $rompath"
  case "$kind" in
    port) bash "$PORTSDIR/$target" ;;
    rom) emulatorlauncher -system "$target" -rom "$rompath" ;;
    *) echo "Unknown launch kind '$kind' in $LAUNCHFILE"; break ;;
  esac
done

pm_finish
