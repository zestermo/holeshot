# Roadmap and decisions

Status as of 2026-12-08. The design documents for the two final games are beside this file: `Gridiron_Dynasty_GDD.md` and `Crown_and_Country_GDD.md`.

## Where things stand

- **Holeshot launcher:** rebuilt as a box-art home screen (shelves by genre, baked fonts and icons, boot splash, sounds, staging-light launch). The latest layout pass has not been reviewed on screen. Box art exists for all 20 listed games.
- **Eight games:** Orchard Drop, Conquest, Patience, Doubles, Crate Packer, Last Hand, Hi-Lo Heist, Showdown. Written, with sprites and the motion pass (`lib/juice.lua`).
- **Shared app:** both sticks, L2/R2 and release events; saves parsed as data, written by temp file and rename, with a fall-back to the `.bak` copy when the main file is unreadable. The title and pause menus have an OPTIONS page: music and sound volume in four steps, screen filter, stick dead zone, button layout and screen shake.
- **Gridiron Dynasty:** the whole career runs. A coach picks one of 32 clubs, a level, a quarter length and one of three save slots, keeps the club's squad or rebuilds every squad in a 32-round fantasy draft, then plays or simulates a 17-game season, a 14-team playoff and an offseason (review, contracts, draft, free agency, training camp) for as many years as he likes. On the field: 11 against 11, a 60-play playbook, passing, running moves, blocking, tackling, kickoffs with live returns, loose-ball fumbles, flags, overtime, slow-motion replays, a kicking meter for every kick and four difficulty levels with an optional adaptive level. Off it: roster, depth chart, training, scouting, trades, finances, seven facilities, weekly events with choices, news, a museum and league history. See "How Gridiron is built" below.
- **Crown & Country:** the build-order step 2 slice runs: a generated map, isometric view at two zooms, camera and cursor, road and plot painting, housing and farmland that develop on their own, a town hall, wells and granaries, gold, food, population, the 60-tick turn with pause and three speeds, a turn report and one autosave. Build-order step 3 also runs: a new-game screen (nation, world size, land shape, rivals), a generated parchment world map of lands, rival nations with their own economy and wars, orders (recruit, walls, claim, attack, raid), diplomacy and trade, dice battles, world news and offers from rivals. From step 4, research is in: 36 discoveries in six fields across six ages, one studied and four queued, with rivals climbing the ages too; up to six towns sharing one treasury, each founded on a land the player holds and visited from the orders list; governors (Steward, Reeve, Builder) that paint plots, dig wells and raise granaries within a gold limit; food convoys between joined towns; town events with two answers each (ten kinds); eleven milestones and four victories kept in a chronicle; and three save slots. Goods are in: works and market zones that raise lumber camps, quarries, mines, workshops and shops on their own; timber, stone, ore and wares kept in town stores, carried between joined towns by convoy and sold when the stores are full; cottages that need timber and stone to grow into houses. So are six placed services (school, healer, barracks, trade hall, monument, port) and the storehouse, each with upkeep, staff and an effect shown in the town ledger, and governors (now four, with a Foreman) that zone works and raise healers, watch posts, schools and trade halls. Town stats are in: health (wells and healers), schooling (schools) and safety (the town hall, watch posts and barracks). Each building reaches the homes within a radius and serves a set number of people; the stats change the workforce, what workshops make, the taxes lost to thieves, the mood and the odds of sickness, fire and unrest. Y lays four maps of reach over the town (water, healers, schools, watch), and the town ledger has a Town Life page. An alert list, made afresh from the state of the nation and every town, is in the build list, the orders list and as a count in the top bar; choosing an alert goes to its town with the right map laid over it. A new reign offers nine advisor's lessons, each finished by doing the thing it names. Quarries, mines and workshops smoke the tiles around them; every plot has a land value from what is in reach of it (water, healer, school, watch, a monument, open water or woods) less smoke; settlers take the best land first, taxes follow the average value, and a full house on good land grows into a townhouse, a fourth housing level. Smoke and Value are the fifth and sixth maps on Y. Orders on the world map has six national policies (rationing, trade priority, conservation, public works, a recruitment drive, education), each with a stated cost and effect, and Trade goods, where a deal to buy or sell food, timber, stone, ore or wares is carried out each turn by the traders of every open trade route. The town ledger has three tax rates, for homes, shops and works. Homes, shops, workshops and the hall are drawn in three looks (thatch and timber; masonry and brick; brick, steel and concrete), and a town is rebuilt in the new look over about six turns after an age that changes it. Claude runs it from a harness outside the repository: 15 turns in one town and 13 turns with six governed towns ran without an error, at 170 frames a second or better on a PC. Balance is still rough.
- **Each has its own look.** A game can name a skin module that takes over the shared title, menus, pause, help, button hints and the cover drawn between screens, and each has two display faces baked by `pixel-art/gamefonts/build.py`. Gridiron's skin (broadcast plates in the club's colours, scoreboard, play sheet, banners, whistle wipe) covers every screen. Crown's skin (parchment, rods, ink, seals, scroll wipe) covers the shell, and `crown/paper.lua` puts every town and world-map panel on the same parchment with a sliding seal marker.
- **Both are registered** in the shared app and the launcher, with launch scripts and box art.
- **Run on a PC, not yet on the console.** Both games have been launched and driven by script in LÖVE 11.5 on Windows: every Gridiron office screen, a week played through the real menus, a full season and offseason, 20 simulated seasons in a row (no illegal rosters, every match ends, the save reloads), a fantasy draft from first pick to last, and 49 whole matches played by a scripted player at the four levels. Nothing has been run on the console itself. See "Check on the console" below.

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

## How Gridiron is built

`games/gridiron.lua` is a thin router. Everything else is in `gridiron/`:

- `skin.lua`: the game's look. It restyles the shared shell (title, menus, pause, help, hints, the whistle wipe) and gives the other modules their pieces: leaning plates, boards and the two display faces. `skin.colors` is set to the coach's club colours when a career opens.
- `gui.lua`: a stack of screens and the shared widgets (lists, tabs, dialogs, club badges, player portraits). Changing screen slides the new one in behind a streak of the club colours; the lit row of every list is a plate on a spring.
- `office.lua` and `front.lua`: every screen off the field. `office.lua` has the hub, game day, standings, schedule, playoffs, leaders, scouting, training, news and the weekly event dialog; `front.lua` adds roster, depth chart, contracts, free agents, trades, finances, facilities, playbook, museum, settings, the offseason and the save slots.
- `match.lua`: one match as a state machine (huddle, pre-snap, live play, after the play, conversion, kick, kickoff return, replay, the opponent's drive, final). `sim.lua` is the live play, the kickoff return, the loose ball and the replay's stored frames. `kick.lua` is the kicking meter (field goals, extra points, punts and kickoffs). `field.lua` draws the ground, the stand, the weather and the midfield badge.
- `drive.lua`: the play-by-play model for the opponent's drives and for every simulated game.
- `career.lua`, `league.lua`, `players.lua`, `schedule.lua`, `teams.lua`, `names.lua`, `playbook.lua`, `events.lua`: the franchise data and rules.

Decisions made while building it:

- **Season:** 17 games in 17 weeks, no bye weeks. Seven clubs from each conference reach the playoffs; the top seed sits out the first round.
- **Simulated games** use the career's quarter length, so a simulated score is comparable to a played one.
- **Trades** are players for players. Draft picks are not traded.
- **Player ids are never reused in a season.** A player who leaves keeps a blank record until the offseason frees his number, so old statistics cannot point at the wrong man.
- **Money:** the salary cap (100 units) and the club's cash are separate. Cash pays for facilities only, and a club that runs out is bailed out by the league at a cost in fans.
- **Adaptive level:** looks at the last five results, moves between matches only, stays within 10% either way, and can be switched off or reset under SETTINGS.
- **Weather and crowd** are fixed by the career's seed for each game, so reloading does not change them. Rain and snow make passes a little less accurate.
- **Traits** come with some players and are earned by others at the end of a season (most interceptions, best long-ball receiver, award winners, the champions' passer). Nobody carries more than two.
- **Events** are stored on the career until answered, so quitting cannot dodge one.
- **Kickoffs:** when the coach's club receives, the return is played on the field. When it kicks off, the power meter decides where the other side starts (between its 10 and its 48). A kick downed in the end zone comes out to the 25.
- **Flags in live play** are called by the match, not by the players' movement: false start and offside before the snap (5 yards), holding on a gain of 4 or more (10 yards, the play is wiped out), pass interference on a broken-up pass and roughing on a sack (15 yards and a first down). A careless offensive line is flagged more. No flag moves the ball more than half the distance to the goal line, and none is called on a two-point try. Flags are never declined.
- **Fumbles:** the ball comes loose and skips away; the D-pad steers the nearest team-mate to it and the first man of either side to reach it has it. Out of bounds it stays with the side that lost it. Nobody runs with a recovered fumble.
- **Overtime:** each side gets the ball once, then the next score wins. A regular-season game still level after one extra quarter is a draw; a playoff goes on until there is a winner.
- **Replays** keep 30 frames a second of the last nine seconds of a play. Every touchdown is shown again at about half speed before the conversion, and Y on any result banner shows that play again. A skips.
- **Fantasy draft:** every rostered player goes into one pool and the 32 clubs pick in a snake order. The other clubs' picks tick past between the coach's turns (A hurries them); the scouts can make one pick or all of them. The career is saved each time the coach's turn comes, and a career saved mid-draft reopens in the draft.
- **Levels**, measured with a scripted player who reads the open receiver and steers away from tacklers, as Portland (a below-average club) over seven two-minute-quarter matches each: ROOKIE 7 wins, average 36 to 12; PRO 6 wins, 21 to 11; ALL-STAR 4 wins, 20 to 10; LEGEND 3 wins, 13 to 13. A person has not been measured.

Still simplified in Gridiron:

- The other side's kickoff returns, punts and kicks at goal are rolled, not played.
- The free kick after a safety is not played: the other side starts on its 40.
- A flag is always accepted, and there is no challenge or review.
- A resumed match restarts from the last dead ball or kickoff.

## Provisional choices in the Crown slice

- The map is flat: no elevation, bridges, tunnels or reclamation yet.
- Four zones: housing, farmland, works and market. What a works plot becomes depends on the land: a lumber camp within two tiles of forest, a quarry or mine within two of rock, otherwise a workshop, and never more workshops than the camps and mines (or the stores) can supply. One shop opens for every 30 people.
- Fields are staffed first, up to 105% of what the town eats; only the hands left over work in works, shops and services. A service short of the good it uses runs at half strength.
- Goods have no world market yet: a full store sells the overflow at a fixed price, and convoys move at most 20 of a good a turn to a joined town that is short.
- A well covers a plain six-tile radius, not road distance.
- The treasury stops at zero instead of going into debt.
- Select switches between the town and the world map; the turn is finished from the build list or the orders list.
- Orders are given at any time in a turn and carried out when its 60 ticks are done; there is no separate orders phase.
- The capital cannot be annexed: if it falls it is sacked (40% of the treasury) and a six-turn truce follows. A rival that loses its capital moves it, or falls when it has no land left.
- Rival attacks are settled at once and reported as news; only the player's own attacks are played as dice battles.
- Combat modifiers: hills and mountains add 1 to the defender's best die; forest, mountains and walls let the defender roll a low die again; walls of level 2 or more add another 1; an attacker by sea or cut off from the capital loses 1.
- Outlying lands pay a flat yield until a town is founded on them (150 gold, six towns at most). An ally does not pull the player into its wars. No fog of war, events or victory conditions yet.
- Three save slots (`crown_auto`, `crown_slot2`, `crown_slot3`); Continue opens the one last used first.
- Services reach homes within a plain radius (healer 7, watch post 7, school 9, barracks 9, town hall 9), not road distance. Health is 30% plus 35% for well water plus 35% for healers; a town with no health loses 15% of its workforce, one with no safety 20% of its taxes; a fully schooled town's workshops make 25% more.
- Alerts are not stored or dismissed: one is listed for as long as its cause lasts. The lessons cover the first town and the world map only, and are offered once at the start of a new game (X, Lessons starts or stops them later).
- Density is the four housing levels (hut 4, cottage 8, house 12, townhouse 18), not separate zones. A townhouse needs land value 60%, mood 80%, 4 stone and 4 wares. Smoke reaches 3 tiles from a quarry and 4 from a mine or workshop, takes 35 points off land value and up to 20 off health; there is no congestion.
- Goods trade is one deal per good for the whole nation, through the capital's stores: each open route carries 20 loads a turn (a load is 1 good or 3 food), buying fills a store to 30% and costs double the selling price, selling takes what is over 60%. Routes keep the cost, travel turns and war or cut-road blocking they already had. Policies are paid when put in force and at each turn's end, and one the treasury cannot pay is ended.
- Tax rates: every worker pays at the rate of where they work (shops; camps, quarries, mines and workshops; homes for the fields and services). The homes rate weighs on the mood; the shops rate on what shops sell and how many open; the works rate on what works make, 30% more at no tax and 30% less at 20%.
- Per-age art is three looks over the six ages (two ages each), not six, and covers homes, shops, workshops and the hall; the other buildings have one look. A building keeps the look of the age it was raised or last grew in until the town renews it; the hall always has the current one.
- Still missing against the design document: elevation and bridges, per-age music, a look for each of the six ages. The full list is kept by the Crown session.

## Still open

- Gridiron: nothing from the design document is left unbuilt. What it still needs is a person playing it on the console: the feel of the four levels, the speed of the kicking meter, and the frame rate.
- Crown: bridge and tunnel rules, victory thresholds, rival, treasury and goods balance.

## How the games are checked

Claude launches the games in LÖVE and drives them with scripted button presses, takes screenshots and reads them, and runs headless seasons for balance. The scripts and the harness are kept outside the repository. Nothing in the repository is a test.

## Build order

1. Gridiron slice: field, camera, 22 players, snap, pass, catch, run, tackle, downs, clock, scoring, one full match.
2. Crown slice: isometric terrain, cursor, roads, zoning, then an Ancient-era city with housing, farms, jobs, gold, growth and the turn budget.
3. Gridiron franchise and league; Crown world map, rivals and combat.
4. Content and polish for both.

Steps 1 and 2 are done. Gridiron's halves of steps 3 and 4 are done, short of play on the console. Crown's half of step 3 is done and has been run (setup, world map, orders, an attack and dice battle, quit and continue). Crown's half of step 4 is under way: research, towns, governors, events, victories, goods, services, town stats, reach maps, the alert list and the lessons are in. What is left is on the "still missing" line above.

## Check on the console

- Gridiron Dynasty: `love holeshotgames/app gridiron`. Start a career (try the fantasy draft once), play a match (a kickoff return, a pass, a run with the moves on L2, R2 and Y, a field goal on the meter, a punt, a replay with Y on a result banner), then quit mid-match and continue. Simulate a few weeks from GAME DAY with X. Tuning numbers are at the top of `gridiron/sim.lua`, `gridiron/drive.lua` and `gridiron/match.lua` (`M.DIFFS`).
- Crown & Country: `love holeshotgames/app crown`. X opens the build list; hold A and move to paint roads and plots. R2 starts time; Select finishes the turn. Quit mid-turn and after a turn, then continue. Paint Works and Market plots and watch camps, mines, workshops and shops appear; the town ledger has Life, Stores and Services pages (A turns the page). Y cycles the reach maps over the town; B clears them. Start a new game and take the advisor's lessons; open Alerts from the build list. Put works plots beside housing and look at the Smoke and Value maps. On the world map open Orders, then Policies and Trade goods. Tuning numbers are in `crown/data.lua`.
- Frame rate in a Gridiron match and in Crown's close zoom.
- One older game: menus, movement and high scores after the input and save rewrite.
- L2/R2 on the console. They are read as trigger axes, which depends on the console's button mapping.
- The glint and swirl shaders on the console's graphics chip.
- A/B orientation: OPTIONS has BUTTONS (as printed, or swapped); the defaults are `nintendo_layout` in `holeshotgames/app/settings.lua` and `holeshot/hq/config.lua`.
