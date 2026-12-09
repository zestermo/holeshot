# Holeshot

A game launcher and a set of original games for the RG35XX Pro running Knulli. The launcher is a LÖVE 11.5 app that PortMaster starts like any other port. It is a home screen of box-art cards on shelves: Favourites (once any exist), Holeshot Originals, one shelf per genre, then All Games in alphabetical order. It always opens on the first card of the top shelf. The backdrop takes its glow from the selected game's cover, and starting a game runs the staging lights down to green beside the game's box art.

The original games live in `holeshotgames/`: eight finished ones, Gridiron Dynasty (a football career game) and Crown & Country (an isometric city builder with a world map, playable and still being built). See `holeshotgames/README.md`.

## On a new machine

1. Clone this repository.
2. Install LÖVE 11.5 from love2d.org to run the launcher and games.
3. Only if you want to redraw sprites: Python 3 with `pip install pillow numpy`, then run a `pixel-art/<sheet>/build.py`.

`docs/ROADMAP.md` has the current status, the console's capabilities, the decisions made so far and what to build next. `docs/` also holds the design documents for the two final games. `holeshotgames/README.md` explains how to run each game on a PC and how to write a new one.

## Layout

```
Holeshot.sh          -> copy to the device's ports folder
*.sh (ten games)     -> copy to the ports folder too
holeshotgames/       -> the original games, copy to the ports folder
pixel-art/           -> scripts that draw the games' sprite sheets (stays on the PC)
docs/                -> roadmap, decisions and design documents (stays on the PC)
holeshot/
  hq/                -> the launcher (LÖVE app)
    main.lua         menu, input, drawing
    config.lua       colours, sounds on/off, button layout
    games.lua        the genre list and every game
    logo.png         the wordmark, written by pixel-art/covers/build.py
    fonts/           the title and UI fonts, written by pixel-art/fonts/build.py
    icons.png        shelf and status icons, written by pixel-art/icons/build.py
    covers/          box art, one <game id>.png per game, written by pixel-art/covers/build.py
    photos/          optional .jpg/.png backdrops; one is picked per day
```

On the device it ends up as:

```
/userdata/roms/ports/Holeshot.sh
/userdata/roms/ports/holeshot/hq/...
```

## Run it on your PC

1. Install LÖVE 11.5 from love2d.org.
2. From the repository folder:

```powershell
& "C:\Program Files\LOVE\love.exe" holeshot\hq
```

Keys: arrows to move between shelves and cards, Enter or Z to play, Esc or X to leave, F to toggle a favourite. On the console: D-pad or left stick, A to play, X for favourite, B to leave. On PC, choosing a game shows a "would launch" message instead of starting it.

## Personalise

- `config.lua`: `colors`, `sounds`.
- `games.lua`: `genres` is the shelf order; empty genres are hidden. Each game has one line with its `genre`; `original = true` puts it on the Holeshot Originals shelf as well. `port` is the launch script's exact file name in the ports folder. `rom` is for emulated games such as the PS1 Risk entry, which is commented out until you have the disc image.
- `covers/`: every game needs `covers/<id>.png`, a 3:4 PNG (240×320 works well) named after its `id`; the launcher stops with a message if one is missing. All current covers are drawn by `pixel-art/covers/build.py`; the Gridiron Dynasty and Crown & Country covers are painted at full size (240×320) by `pixel-art/covers/boxart.py`, which it imports. That script and `pixel-art/fonts/build.py` use Windows display fonts, so run them on Windows. `python build.py <id> <id>` draws only the covers named, which helps on a machine without the Office display fonts the older covers use.
- `photos/`: any landscape photos. They're darkened behind the menu so text stays readable.

## Put it on the device

1. In Knulli, turn on Wi-Fi and the network share, then open the share from Windows Explorer.
2. Copy `Holeshot.sh` and the `holeshot` folder into `roms/ports`.
3. Install the ports listed in `games.lua` from PortMaster.
4. In Knulli, update the game list (or restart). "Holeshot" then appears under Ports.

`Holeshot.sh` must keep Unix (LF) line endings. If Windows tools convert it to CRLF, it won't start.

## Check on the device first

These are the guesses most likely to need adjusting:

- **A and B:** if A goes back and B chooses, set `nintendo_layout = false` in `config.lua`.
- **LÖVE runtime:** the script uses PortMaster's `love_11.5` runtime, the same one Balatro's port uses. If you see "runtime is missing", install any LÖVE-based port once.
- **Launch hand-off:** pick a port such as DreamChess, quit it, and make sure Holeshot comes back. The log is at `holeshot/log.txt`.
- **ROM games:** `emulatorlauncher -system psx -rom <path>` is the Batocera command Knulli inherits. Try it with the Risk entry before relying on it.
- **Battery:** if the percentage never appears, find the right file under `/sys/class/power_supply/` and set `battery_path`.
