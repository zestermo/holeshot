# Gridiron Dynasty — Game Design Document
**Dad’s HQ | v0.3 | December 8, 2026 | Working title**

## 1. Vision and scope
A premium offline arcade American football game with a persistent professional franchise simulation. The player is coach, general manager and owner. Play offense directly; watch simulated defensive drives and optionally call defensive strategies. Real-world-inspired cities, entirely fictional fixed team identities, realistic athletes with unlockable traits, and timeless retro presentation with modern facilities are the design direction. Dynamic difficulty adapts to performance. No licensed assets, online services, purchases or touchscreen requirements.

Confirmed requirements include 22 starters plus reserves, hybrid receiver selection and directional passing, adjustable match length and quick simulation. Other numbers in this document are proposed tuning defaults, not validated requirements.

## 2. Career and core loop
Create a coach, choose a franchise, choose difficulty and quarter length (1/2/3/5 minutes), then inherit a generated roster and league history. Optional fantasy draft and three independent career slots. Weekly loop: review news and injuries → train/recover → scout opponent → set depth chart and playbook → play or simulate → review results. A single Auto Prepare action handles all optional tasks; it previews consequential spending and never trades a player without permission. Offseason: retirements, expiring contracts, free agency, scouting, draft, training camp. Continue indefinitely; championships are milestones, not endings.

## 3. Hardware and input
RG35XX Pro, Knulli, PortMaster LÖVE 11.5, LuaJIT/Lua 5.1; 320×240 logical canvas at 640×480 output. Physical D-pad, ABXY, L1/L2/R1/R2, two analog sticks, Start/Select. Do not depend on stick clicks or OS function button. Verify SDL mappings on device. Start always pauses. Keep original l/r aliases for older games. Proposed radial deadzone 0.20, rescale remaining range; configurable sensitivity and remapping. Provide assisted controls and keyboard equivalents.

| Input | Pre-snap | Passing | Ball carrier |
|---|---|---|---|
| Left stick | Inspect formation | QB movement | Movement |
| Right stick | Inspect routes | Aim offset | Directional juke |
| A | Snap | Receiver 1 | Stiff arm |
| B | Play menu | Receiver 2 | Spin |
| X | Audible | Receiver 3 | Hurdle |
| Y | Routes | Receiver 4 | Dive/slide |
| L1 | Previous play | Receiver 5 | Protect ball |
| R1 | Next play | Throw away | Contextual move |
| L2 | Formation menu | Precision modifier | Controlled movement |
| R2 | Run play shortcut | Scramble | Sprint |
| Select | Clock options | Timeout only if legal | No action |

A quick receiver tap throws an assisted pass; holding selects and previews a target, releasing throws. Right stick adjusts target relative to predicted receiver position. Do not require simultaneous right-stick and face-button use: aim offset persists briefly after stick release, and assisted passing requires no aiming. L2 can latch precision mode for accessibility. Test ergonomics before finalizing. D-pad substitutes for left-stick movement. Menus use D-pad or left stick, A confirm, B back, shoulders page.

## 4. Match rules and state machine
States: kickoff → possession → play selection → pre-snap → live play → dead ball → adjudication → next down/possession → quarter break → final. Implement four downs, ten yards to gain, touchdowns (6), field goals (3), extra points (1), two-point conversions (2), safeties (2), turnovers, touchbacks and overtime. Proposed simplified overtime: each team receives a possession, then sudden death if tied; regular season may tie after one extra period. Playoffs continue until winner. Define clock behavior for incompletions, out of bounds, timeouts and possession changes; accelerate dead-ball time in short matches. No live simulation while paused. Save at dead-ball boundaries; suspend mid-play restores pre-snap checkpoint without rerolling the random seed.

## 5. On-field simulation
Horizontal scrolling field; offense always attacks right. Model field in yards (100×53.33 plus end zones), independent of pixels. 11-on-11, fixed 60 Hz simulation, interpolated rendering. Each player has position, velocity, facing, stamina, assignment and animation state. Use spatial bins or simple pair checks for 22 players; no rigid-body engine. Camera follows ball with look-ahead and clamps to field edges. Receiver indicators and offscreen arrows stay readable.

### Passing
Predict receiver location from route and velocity at estimated flight time. Proposed flight time = clamp(distance / throwSpeed, 0.25, 2.5) seconds; lob speed 18 yd/s, normal 25, bullet 34, modified by arm strength. Recompute once after initial estimate. Ball has planar trajectory plus parabolic height; defenders can intercept only within reach and height limits. Accuracy error uses seeded random dispersion, increasing under pressure, movement, fatigue and poor weather. Receiver catch probability uses catching, separation, throw error and defender contest; clamp nontrivial chances to 5–95%. Clearly missed passes cannot be caught by probability alone. Show projected landing marker, not guaranteed outcome.

### Running and blocking
Acceleration and turn rate depend on attributes. Proposed top speeds 5–10 yd/s; sprint increases speed by 15% for limited stamina. Stiff arm favors strength, spin/juke favors agility, hurdle risks fumble. Moves have cooldowns and recovery frames. Blocking assignments select nearby threats, establish engagements and resolve shedding based on relative ratings and leverage. Tackles require physical reach; contested outcomes depend on speed, strength, angle, stamina and ball security. Avoid repeated collision rolls each frame: resolve once per engagement with cooldown. Fumbles produce a loose ball recoverable by either side.

### Playbook
Target 60 authored plays across singleback, I-formation, shotgun, pistol, trips, empty and goal line. Each data record contains formation, 11 starting offsets, eligible receiver slots, route waypoints, blocking assignments, handoff timing and mirrored variant. Start with 12 plays: slants, outs, curls, mesh, four verticals, flood, screen, play action, inside zone, stretch, power and sneak. Favorite 8–12 for game-day access. Validate legal personnel and routes automatically.

### Defensive AI and simulation
On-field opponents use assignment states: rush, contain, man coverage, zone coverage, pursuit, tackle. Read QB and ball with reaction delay; do not know hidden inputs. Offscreen defensive possessions use the same player ratings and a drive model: down, distance, field position, clock, play choice, yardage, turnover and penalty outcomes. Present animated miniature field, commentary and named player statistics. Optional calls: balanced, blitz, run focus, deep coverage; each has counterplay. Skip animation without changing outcome. Quick-sim uses this drive model for both teams; calibrate against played games.

## 6. League and roster
Proposed 32 teams, two conferences, eight divisions, 17-game season, 14 playoff teams. Generate a valid schedule with balanced home/away games and division matchups; use deterministic tiebreakers (record, head-to-head, division/conference record, point differential, seeded draw). Fictional fixed identities; original names, logos, uniforms and stadiums. Example teams: Carolina Copperheads, Chicago Foundry, Detroit Motors, Arizona Scorpions. Remaining identities need authoring and name clearance.

32 players per team: QB 2, RB 2, WR 4, TE 2, OL 7, DL 5, LB 4, CB 2, S 2, K 1, P 1. Total 22 starters, eight positional reserves and two specialists. Cross-train compatible positions; emergency replacements prevent invalid lineups. Draft seven rounds provisionally; roster cuts and free-agent pool handle excess players.

### Attributes and progression
Ratings 1–99; common speed, acceleration, agility, strength, stamina, durability, awareness, discipline, consistency, composure. Position ratings: QB accuracy/arm/reads; RB vision/security/elusiveness; WR catching/routes/separation; TE receiving/blocking; OL pass/run blocking/footwork; DL rush/shedding; LB pursuit/coverage/tackling; DB coverage/reaction/interception; K/P power/accuracy. Overall is position-weighted, not an independent gameplay stat. Hidden potential and development curve drive progression; age affects physical decline. XP from snaps, training and milestones; diminishing gains near potential. Traits unlocked through achievements or development, e.g. Clutch, Mentor, Ironman, Deep Threat, Ball Hawk, Fan Favorite. Negative traits such as Hothead create tradeoffs. No supernatural effects.

### Franchise AI
Teams assess roster needs, cap room, age, contention window and positional value. Trade value combines projected contribution, contract surplus and draft value; reject exploitative offers and cap violations. Draft AI balances needs and scout uncertainty. Free agents compare money, role, team success and loyalty. Injuries use exposure, fatigue and durability; recovery has a clear timetable. Morale responds to playing time, wins, contracts and events; cap modifiers to avoid runaway feedback.

## 7. Ownership and economy
Separate salary cap from operating treasury. Proposed cap 100 normalized salary units per season; all contracts and AI use same units. Treasury income = attendance × ticket price + merchandise + sponsorship + league share; expenses = staff + stadium operations + upgrades + other operating costs. Show projections before purchases. Stadium tiers change seating, turf, lighting, scoreboard and crowds. Other facilities: medical, scouting, training, locker room, offices, merchandise. Upgrade benefits diminish by tier; no direct conversion of treasury to cap space. Emergency budget recovery prevents permanent softlock.

## 8. Difficulty and accessibility
Rookie/Pro/All-Star/Legend set base reaction, accuracy assistance and AI tactics. Dynamic difficulty is optional and bounded: evaluate rolling five-game performance, adjust between matches only, never secretly alter a live pass. Proposed adjustment range ±10% around preset AI reaction/decision parameters; show setting and allow reset. No hidden roster inflation. Assisted passing, simplified running, adjustable quarter length, animation skip, reduced shake/flash, readable high-contrast prompts and autosave.

## 9. UI and presentation
At 320×240 reserve 24 px top HUD, 24 px bottom prompts; use 5×7 font for secondary text, larger headings and numbers. Screens: title/save select; career setup; coach office dashboard; schedule/standings; roster/depth chart; player profile; contracts/trades; scouting/draft; training; finances/facilities; playbook; match; defensive drive; box score; awards; museum; settings/help. Each screen has one obvious primary action and predictable back behavior. List screens show 6–9 rows with paging; detail screens use tabs. Museum accumulates trophies, jerseys, records and championship photographs. Never rely on color alone.

## 10. Art and audio bible
Premium 16-bit sports cartridge with modern indie polish. Original 16–24 px tall players, hue-shifted team palettes, clear silhouettes, upper-left light, contact shadows. Modular helmets, uniforms, skin tones and body builds; procedural portraits. Sprite states: idle, run (6–8 frames), backpedal, throw, catch, handoff, block, tackle, fall, dive, juke, celebration. Directional variants and mirroring where safe. Stadium layers: turf, lines, end zones, sideline, crowd, scoreboard, lighting, rain/snow/confetti. UI: spring transitions, rolling stats, rare player card glints, touchdown typography. Replay stores short position snapshots rather than video. Original synthesized themes for office, match, suspense, victory; whistles, tackles, crowd swells and UI clicks. Separate music/SFX volume.

## 11. Data and implementation
Entry games/football.lua returns G per existing contract. Modules football/{match,physics,ball,playbook,ai,drive,league,schedule,players,contracts,draft,finance,events,stats,renderer,screens}. Data tables separate content from logic. Player IDs stable across trades; team IDs stable across seasons. Save schema: version, seed/RNG state, settings, coach, season/week, teams, players, contracts, picks, schedule/results, current match checkpoint, finances, history, UI resume location. Serialize plain data only; atomic temp/backup strategy; validate references and migrate versions. Cap detailed play logs to recent games, retain aggregate historical records. No executable untrusted save loading.

Use shared retro/juice/fx/ui/sfx/save/sprites/ambient/input modules where compatible. Add analog API and shoulder aliases without breaking eight existing games. Python/Pillow/numpy sprite generators under pixel-art/football; PNG+Lua layouts, sheets under 2048 px wide. Register football ID, launcher entry and HQ metadata. PortMaster runtime and save paths follow build guide; verify actual filesystem redirection.

## 12. Delivery milestones and acceptance
1. Hardware input probe, field camera, 22 moving sprites, stable frame pacing.
2. Vertical slice: snap, pass, catch, run, tackle, down/clock/scoring, one opponent, full match.
3. Defensive drive model and quick-sim; statistical calibration across seeded seasons.
4. Franchise roster, schedule, standings, progression, contracts, draft and AI.
5. Ownership, events, museum, full content and art/audio polish.
6. Device soak tests, save migration, accessibility and regression tests.

Acceptance: no illegal roster/schedule states; every match terminates; no stuck possession; no duplicate stats after resume; deterministic quick-sim for same seed/orders; full career can run 20 simulated seasons; controls usable without stick clicks; readable HUD on actual screen; target 60 FPS gameplay, minimum stable 30 FPS subject to profiling. Test at least 30 minutes on hardware and compare CRT on/off. Content targets: 32 teams, 60 plays, 80+ events, 30–100+ hour replayability (aspirational).

## 13. Open decisions
Finalize name, team catalog, penalty scope, overtime and clock simplifications, pass timing/assistance, exact trait unlock rules, economy units, difficulty adaptation and portrait pipeline. Confirm latest selected preferences with Zach; all tuning numbers and full-release content counts remain proposals. Existing games and device runtime have not been inspected or tested in this drafting session.
