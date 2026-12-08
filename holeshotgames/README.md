# Holeshot Games

Eight small games that share one LÖVE 11.5 app and one retro look: a 320×240 pixel canvas scaled 2× to the RG35XX Pro's screen, a 24-colour palette, a built-in 5×7 pixel font, generated chiptune music and sound effects, and an optional CRT scanline filter. Every title screen carries the Holeshot emblem, a blue monkey with a sunflower for one eye.

| id | Game | Size |
| --- | --- | --- |
| `merge` | Orchard Drop: a fruit-and-veg merge-drop game | large |
| `conquest` | Conquest: a territory war game against AI generals | large |
| `solitaire` | Patience: Klondike solitaire | small |
| `tiles` | Doubles: a sliding number-tile puzzle | small |
| `blocks` | Crate Packer: an 8×8 block-placement puzzle | small |
| `lasthand` | Last Hand: blackjack by candlelight against The House, with charms, table rules and a powder keg for ties | card |
| `heist` | Hi-Lo Heist: higher-or-lower up a loot ladder, with alarms, heat events and kit | card |
| `showdown` | Showdown: wild-card five-card draw against Red Fox, who cheats, so accuse him | card |

## Run on your PC

```powershell
& "C:\Program Files\LOVE\love.exe" holeshotgames\app merge
```

Swap `merge` for any id above; use `lovec.exe` instead of `love.exe` to see errors in a console. Keys: arrows, Z = A, X = B, S = X, A = Y, Q = L, W = R, Enter or Esc = Start, Backspace = Select.

## On the device

Copy `holeshotgames/` and the eight scripts (`Orchard Drop.sh`, `Conquest.sh`, `Patience.sh`, `Doubles.sh`, `Crate Packer.sh`, `Last Hand.sh`, `Hi-Lo Heist.sh`, `Showdown.sh`) into `roms/ports`. Each script hands its id to `holeshotgames/launch.sh`, which runs the shared app through PortMaster's LÖVE 11.5 runtime. The Holeshot launcher lists the first five under "Holeshot Originals" and the card games under "The Back Room". Logs go to `holeshotgames/log-<id>.txt` and saves to `holeshotgames/saves/`. Every `.sh` file needs LF line endings.

## Look

- Pixel art at 320×240 logical, rendered onto a 640×480 canvas (`retro.SS = 2`), so pixels stay chunky while rotated, tilted and scaled sprites move smoothly.
- Motion everywhere: springy menus with a sliding highlight and glint, waving title letters, panels that pop or slide in, punchy rotating popups, twinkling sparks, smooth rotating screen shake, flashes, and number counters that roll and bounce.
- The card games use 3D-tilting cards that sway, lean into their motion, flip and glint. Last Hand has a swirling painted backdrop, a table in perspective and parallax as the camera follows play. Hi-Lo Heist's skyline sinks in parallax layers as you climb.
- The CRT filter (on by default; switch to "crisp" under Screen in any menu) adds a slight curve, glow on bright pixels, scanlines, an RGB aperture mask, a vignette and a warm grade.
- Backdrops are alive: drifting toon clouds, falling leaves, fireflies and stars at night, glints on water. Orchard Drop's sky follows the real time of day.
- Hand-built sprite sheets in `app/assets/`:
  - **fruit**: 11 fruit, each drawn at 16 roll angles with the light held top-left, plus Harvest icons.
  - **cards**: a full deck with real pip layouts, a king, queen and jack in four suit colours, a navy card back with the monkey medallion, and a jester-hat monkey joker.
  - **crates**: painted crates in every colour, small tray crates and dock planks.
  - **digits**: chunky tile numbers for Doubles, tinted per tile.
  - **generals**: the Conquest portraits (the monkey in an officer's cap for the player, then Red Fox, Old Bear, Grey Owl) and the crate icon.
  - **monkey**: the emblem at 40 px and 24 px. The build script also writes the 40 px copy to `holeshot/hq/monkey.png` for the launcher header.
  - **lasthand**: The House, lit and snuffed candles, two flame frames, the powder keg and the eight charm icons.

### Redrawing the art

Each sheet comes from a script in `pixel-art/<sheet>/build.py`. The monkey lives in `pixel-art/monkey/monkey.py`, which the cards and generals scripts import, so rebuild those two after changing him. Each script also writes a zoomed `preview.png` beside itself. Never edit the PNGs by hand: change the script and run it again. It writes the PNG and its `.lua` layout file straight into `app/assets/`. The scripts need Python 3 with Pillow and numpy, plus `pixel-art/pixelstudio.py`, which is included.

```powershell
cd pixel-art\fruit; python build.py
```

## Personalise

`app/settings.lua`: the player's name, the rival generals' names in Conquest, and the A/B button layout. The Conquest panel shows nine letters of each name. Seat order picks the portrait: the player, then fox, bear and owl.

## Writing a game

A game is `app/games/<id>.lua` returning a table:

```lua
local G = {
  title = "ORCHARD DROP",            -- drawn big on the title screen
  subtitle = "A HARVEST PUZZLE",     -- optional
  music = "orchard",                 -- "orchard", "march", "calm" or "smoke" (lib/sfx.lua)
  help = { "Paragraph one.", "Paragraph two." },
}

function G:load() end                -- optional, once at startup
function G:start(resume) end         -- new game; resume is true only when canContinue() said yes
function G:update(dt) end
function G:action(a) end             -- "up" "down" "left" "right" "a" "b" "x" "y" "l" "r" "l2" "r2" "select"
function G:draw() end                -- draw the whole 320x240 frame

-- Optional:
function G:drawTitle() end           -- title-screen backdrop (title text and menu are drawn on top)
function G:updateTitle(dt) end
function G:best() end                -- string under the title menu, e.g. "BEST 1200", or nil
function G:canContinue() end         -- true to show CONTINUE on the title menu
function G:suspend() end             -- called when leaving mid-game; also called from the title, so check your own state
function G:release(a) end            -- button let go, same names as action; for hold-then-release controls
G.analog = true                      -- left stick stops sending "up"/"down"/"left"/"right" during play; read it yourself

return G
```

Start is reserved for the pause menu. Directions repeat while held (0.28 s, then every 0.07 s). For smooth movement, read `input.axisX()` or `input.down("left")` in `update`.

To end a game: `require("lib.app").gameOver{ title = "GAME OVER", lines = { "SCORE 120", "BEST 300" }, win = false }`. The shared screen offers Play again (A) or Title (B).

Shared modules:

- `lib.retro`: `W`, `H`, `pal`, `color(name, a)`, `mix(a, b, t)`, `rect`, `frame`, `circle`, `dither`, `gradient`, `panel(x, y, w, h, "dark"|"paper"|"wood"|"night")`, `text(s, x, y, { c, a, s, align, shadow })`, `width(s, scale)`, `wrap(s, width, scale)`. Text is drawn upper-case; `^` and `~` print as up and down arrows.
- `lib.fx`: `burst(x, y, colour, n, speed, gravity)`, `popup(text, x, y, colour, scale)`, `shake(amount)`, `flash(colour, alpha)`. Main draws fx on top of the game and resets it at every start.
- `lib.juice`: `spring(x, k, d)` (`update`, `kick`, `set`, `target`), `counter(v)` (`update(dt, value)`, `text`, `scale`), `punch(t, amount, freq, decay)`, `card(image, quad, cx, cy, { r, s, sx, tx, ty, lift, glint, seed, sway, decorate })`, `sprite`, `shine`, `text(s, cx, cy, { s, r, c, shadow, glint })`, `wave(s, cx, y, opts)`, `swirl(x, y, w, h, { dark, mid, light })`, `table(top, bottom, farInset, felt, rim, glow)`. Positions are in 320×240 units; fractional values are fine.
- `lib.sfx`: `play(name, pitch)` with move, select, back, drop, bump, merge, pop, place, clear, card, dice, hit, error, win, lose, drum.
- `lib.save`: `load(ns)` returns a table (empty the first time), `store(ns, tbl)`, `remove(ns)`, `exists(ns)`. Plain data only (numbers, strings, booleans, tables with string or number keys). Saves are parsed as data, never executed, and written by temp file and rename with a `.bak` of the previous save. For slots, use names like `gridiron_slot1`. On the console they live in `ports/holeshotgames/saves` on the SD card.
- `lib.ui`: `menu(items, scale)`, `dim(a)`, `hints({ { "A", "PLAY" }, { "B", "BACK" } }, x, y, align)`.
- `lib.input`: `down(action)` (includes `"l2"`/`"r2"`), `stick("left"|"right")` returns x, y in -1..1 with a 0.2 radial deadzone (`input.deadzone`), `move()` is the left stick or the D-pad, `axisX()`. Keyboard: Z/X/S/A = A/B/X/Y, Q/W = L1/R1, E/R = L2/R2, T/F/G/H = left stick, I/J/K/L = right stick, arrows = D-pad, Enter = Start, Backspace = Select.
- `lib.ambient`: stateless background life driven by the clock: `clouds(n, y0, y1, speed, body, shade, alpha, seed)`, `cloud(...)`, `fireflies`, `leaves`, `sparkles`, `shimmer`.
- `lib.sprites`: `sheet(name)` loads `assets/<name>.png` and its `assets/<name>.lua` layout once, `quad(sheet, x, y, w, h)`, `draw(sheet, quad, x, y, alpha, ox, oy)` (floors to whole pixels).
