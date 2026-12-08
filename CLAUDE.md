# Holeshot

A game launcher and original games for the Anbernic RG35XX Pro (Knulli, PortMaster, LÖVE 11.5). Read these before working:

- `docs/ROADMAP.md`: current status, the console's capabilities, decisions made, open questions and build order.
- `README.md`: the launcher, its layout and how to run it on a PC.
- `holeshotgames/README.md`: the games, the shared library API and how to write a new game.
- `docs/Gridiron_Dynasty_GDD.md` and `docs/Crown_and_Country_GDD.md`: design documents for the two final games. Where they disagree with the roadmap, the roadmap wins.

## Rules for this project

- The product is called Holeshot. Nothing in the app, file names or docs may refer to who it was made for. Themes for names and art: Portland, Oregon; NHRA drag racing; cars; football.
- Gridiron Dynasty and Crown & Country are built with Claude Fable, including any sessions or subagents started for them.
- Games must be original. Genre and mechanics are fine; never copy another game's name, characters, art, music, levels or look.
- Target the console: 640×480 screen, games drawn in 320×240 units, D-pad, A/B/X/Y, L1/R1, L2/R2, Start, Select, two analog sticks, speakers. No stick clicks. Start always pauses.
- Art is drawn by the Python scripts in `pixel-art/`; never edit generated PNGs by hand. Draw large artwork at its final size; do not enlarge small sprites. The covers, fonts and icons scripts use Windows display fonts.
- Never write or run tests, linters or verification scripts. Report what changed and what to check.
- Every game in `holeshot/hq/games.lua` needs box art at `holeshot/hq/covers/<id>.png`.
