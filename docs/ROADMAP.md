# Roadmap and decisions

Status as of 2026-12-08. The design documents for the two final games are beside this file: `Gridiron_Dynasty_GDD.md` and `Crown_and_Country_GDD.md`.

## Where things stand

- **Holeshot launcher:** rebuilt as a box-art home screen (shelves by genre, baked fonts and icons, boot splash, sounds, staging-light launch). The latest layout pass has not been run or reviewed on screen. Box art exists for all 18 listed games.
- **Eight games:** Orchard Drop, Conquest, Patience, Doubles, Crate Packer, Last Hand, Hi-Lo Heist, Showdown. Written, with sprites and the motion pass (`lib/juice.lua`).
- **Shared upgrade for the two final games:** written. `lib/input.lua` has both sticks, L2/R2 and release events; `lib/save.lua` parses saves as data and writes by temp file and rename.
- **Gridiron Dynasty and Crown & Country:** not started.
- **Nothing has been run in LÖVE or on the console.** See "Check first" below.

## The console

Anbernic RG35XX Pro on Knulli, games started through PortMaster's LÖVE 11.5 runtime.

- 640×480 screen. Games draw in 320×240 units onto a 640×480 canvas.
- D-pad, A/B/X/Y, L1/R1, L2/R2, Start, Select, two analog sticks, speakers.
- Do not depend on stick clicks or the function button.
- Start always opens the pause menu.
- Saves persist on the SD card in `ports/holeshotgames/saves`.

## Name and tone

The product is called Holeshot, after the drag-racing term for winning off the line. It should feel like a sleek, cool piece of software. Nothing in the launcher, games, file names or docs refers to who it was made for. Themes to draw on for names and art: Portland, Oregon; NHRA drag racing; cars; football.

## Decisions made on the design documents

- **Originality:** both games are original designs in their genres. Neither copies another game's name, teams, art, screens or music. "Risk" stays out of in-game text.
- **Game ids:** `gridiron` and `crown`, replacing `football` and `civilization` in the documents.
- **Gridiron field:** slightly tilted, about 6 px per yard across and 4 down, 14–16 px players, camera scrolls a little vertically. The document's numbers did not fit 192 px of play area.
- **Crown zoom:** two levels (32×16 base, 16×8 overview with simplified generated tiles), not three.
- **Crown rivals:** rival nations run on a district-level model. Only the player's managed cities are simulated tile by tile.
- **Crown world map:** a scrolling atlas with an info panel for the selected territory.
- **Crown fast-forward:** ticks are spread across frames behind a progress bar.
- **Saves:** three career slots plus autosave per game, named like `gridiron_slot1`.
- **Model:** both games are built with Claude Fable.

## Still open

- Gridiron: kicking controls (field goals, punts, kickoffs, returns), penalty scope, overtime details.
- Crown: bridge and tunnel rules, combat modifier maths, victory thresholds.
- Whether headless simulation runs for balance are done by Claude or by Zach. Default: Zach runs all checks.

## Build order

1. Gridiron slice: field, camera, 22 players, snap, pass, catch, run, tackle, downs, clock, scoring, one full match.
2. Crown slice: isometric terrain, cursor, roads, zoning, then an Ancient-era city with housing, farms, jobs, gold, growth and the turn budget.
3. Gridiron franchise and league; Crown world map, rivals and combat.
4. Content and polish for both.

Steps 1 and 2 are independent and can be built in parallel.

## Check first

- One older game: menus, movement and high scores after the input and save rewrite.
- L2/R2 on the console. They are read as trigger axes, which depends on the console's button mapping.
- The glint and swirl shaders on the console's graphics chip.
- A/B orientation (`nintendo_layout` in `holeshotgames/app/settings.lua` and `holeshot/hq/config.lua`).
