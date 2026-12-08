# Crown & Country — Game Design Document
**Holeshot | v0.3 | December 8, 2026 | Working title**

## 1. Vision
Build a living settlement from antiquity into a modern nation. Real-time isometric city building meets turn-based territorial strategy. Roads, zoning, infrastructure, services and industry create prosperity; research opens historical eras; trade, diplomacy and Risk-style conquest shape the world. Multiple fully playable cities with automated governors. Fictional nations in a historically plausible world. Gold-only construction costs, physical resources primarily for industry; simple taxes and policies; one numerical army strength per territory. Terraforming, bridges, tunnels and land reclamation. Balanced crises and hostile rivals. No online play, premium currencies or real-world waiting timers.

Design pillars: visible organic growth; understandable causes and effects; meaningful strategic choices; optional micromanagement; a beautiful miniature world. Historical buildings can survive as heritage sites. Victory milestones do not end the sandbox. Numeric defaults below are proposals.

## 2. New game and world
Choose nation name/preset, leader, seed, geography (continents/pangaea/archipelago/mixed), climate, resource abundance, difficulty and map size. Standard proposal: 60 territories, eight nations including player; small 30/4, large 90/12. Generate connected land regions and explicit sea routes; guarantee viable starting sites, food and expansion options, not identical resources. Each region stores owner, neighbors, terrain, climate, resource deposits, settlement ID, army strength, fortification and supply status. Neutral territories may be claimed peacefully or contested. Seeded generation and stable IDs enable reproducibility.

## 3. Time and turn cycle
Planning (paused) → development (60 simulation seconds per world turn) → world orders → resolution. City speeds pause/1×/2×/4×; fast-forward remaining budget executes same simulation ticks without rendering. All cities, including AI economies, advance on the same budget. Proposed fixed economic tick 1 simulated second, 60 ticks/turn; visual animation independent. Construction, taxes, consumption and research accrue only on ticks. No unlimited production while world is frozen. World orders can be prepared during development, committed once at resolution. Historical calendar advances by era-dependent increments, separate from economic ticks. Turn resolution: finalize development, validate orders, resolve diplomacy, movement/battles, ownership, trade deliveries, events, then next turn. Stable seeded ordering; show results before new turn. Save phase and tick index to prevent double resolution.

## 4. Hardware and controls
RG35XX Pro, Knulli, PortMaster LÖVE 11.5, LuaJIT/Lua 5.1, 320×240 logical/640×480 physical. Two analog sticks, four shoulders, ABXY, D-pad, Start/Select. Verify actual mappings; no dependency on stick clicks or function button. Start pauses. Proposed 0.20 radial deadzone and adjustable cursor speed. D-pad always offers precise movement.

| Input | City view | World view |
|---|---|---|
| Left stick | Pan camera | Pan map |
| Right stick | Move cursor | Move selection |
| D-pad | Step tile/menu | Neighbor/menu |
| A | Select/place/confirm | Select/order |
| B | Cancel/back | Cancel/back |
| X | Build catalog | Orders menu |
| Y | Inspect tile | Territory details |
| L1/R1 | Zoom out/in | Zoom out/in |
| L2/R2 | Slower/faster time | Adjust troop amount in transfer dialog |
| Select | City/world navigation | City/world navigation |
| Start | Pause | Pause |

Tools can override shoulders for rotation or elevation, with visible prompts and speed accessible through menu. Hold A to draw roads/zone rectangle, release to preview, A again to confirm expensive or destructive changes. B cancels without spending. Offer radial catalog and list alternative. Camera auto-follows cursor near screen edges; independent pan can be recentered. No destructive actions from stick movement alone.

## 5. City map and construction
Proposed 64×64 tile grid, 32×16 logical diamond at base zoom; three discrete zoom levels. Up to 12 fully managed player cities; additional territories remain abstract until a city is founded or transferred to management. Store terrain, height, road, zone, building ID, resource deposit, district and flags in compact arrays. Buildings have 1×1 to 4×4 footprints and anchor tile. Isometric projection screenX=(x−y)×16; screenY=(x+y)×8−height×heightStep; invert projection for cursor, test topmost visible tile at elevation. Draw ground, roads, then depth-sorted objects, effects and UI. Multi-tile structures use footprint-aware depth sorting.

Terrain: grass, forest, sand, rock, farmland, water, snow; discrete elevation. Roads auto-connect with adjacency masks. Bridges span water with valid endpoints, tunnels connect compatible elevations, reclamation converts shallow water to land. Terraforming previews affected tiles and cost; reject changes beneath occupied buildings or disconnected infrastructure unless explicitly demolished. No full fluid simulation. Roads and services use graph connectivity, cached until changes. Road painting supports straight/L-shaped paths; preview total cost and inaccessible tiles.

### Zoning
Residential, commercial, agriculture and industry; low/medium/high densities unlock by era. Zones cost gold to designate; private development does not repeatedly charge treasury unless subsidized. Special buildings manually placed: town hall, mines, schools, hospitals, utilities, barracks, monuments, ports, stations. Placement validates bounds, footprint, terrain, era, gold and access. Construction queues have tick durations, visible progress and cancellation refunds (proposed 50% of unspent cost). Physical goods are not hard construction prerequisites; industry shortages affect prosperity, not ability to place a building.

### Organic development
Each district computes demand, access and service coverage. Candidate development score = weighted demand + land value + road access + services − pollution − congestion; normalize to 0–100. At periodic ticks, choose eligible empty plots and upgrade candidates using seeded weighted selection. Require road access and positive demand; limit new buildings per tick. Residential growth needs jobs, food and housing demand; commerce needs customers and goods; industry needs workers, transport and inputs. Buildings deteriorate after sustained shortages, not a single bad tick. Heritage lock prevents automatic replacement of chosen historical structures. Inspect panel lists exact blockers and suggested remedies.

## 6. Economy and logistics
Gold is treasury currency; taxes and trade generate it. Construction and maintenance spend it. Resources are city inventories: food, timber, stone, iron, copper, coal, oil, rare minerals, lumber, bricks, tools, steel, machinery, consumer goods. Water and power are service capacities rather than stockpiled commodities. Research and culture are accumulated national progress, not physical goods. Workforce is derived from population. Early era uses few resources; unlock complexity gradually.

Per economic tick: allocate workforce → compute service availability → reserve inputs → produce outputs → consume household needs → update storage → calculate taxes/upkeep → update demand and population. Use two-phase inventory updates so building iteration order cannot create free production. Recipe output = baseRate × min(labor ratio, input ratio, service ratio) × productivity; consume inputs proportionally. Example recipes per normalized production batch: timber 2 → lumber 1; iron 2 + coal 1 → steel 1; steel 1 + tools 1 → machinery 1. Tune actual rates against playtests. Warehouses increase capacity; surplus may be exported; no negative inventory. Trade routes have capacity, cost and travel turns, blocked by war or disconnected routes. Gold balance = tax + export revenue − maintenance − import cost − construction. Show net forecast and shortage indicators.

Taxes: simple residential/commercial/industrial rates, proposed 0–20%; higher rates increase revenue but reduce demand and happiness. Policies: rationing, trade priority, conservation, public works, military recruitment, education investment. Policies have visible costs and effects. Bankruptcy recovery: suspend nonessential upgrades, emergency loan or aid with repayment; never silently erase the city.

## 7. Population and services
Aggregate households by district, not individual agents. Track population, housing, employment, happiness, health, education, safety, pollution and food security. Workforce proposal 45% of population, modified by health; jobs allocated by access and skill. Housing caps residents; migration responds to vacancies, jobs, happiness and food. Proposed per-turn growth = population × bounded growth rate (−3% to +5%) plus migration, limited by housing. Smooth happiness toward weighted service/food/jobs/tax score; sustained deprivation triggers decline or unrest. Explain each metric with contribution breakdown.

Service buildings provide capacity and road-distance coverage. Early wells, granaries and healers evolve into water networks, hospitals, schools, power and transit. Roads have capacity based on district demand; congestion reduces productivity and service reach. Vehicles and pedestrians are decorative representatives of aggregate flows, not individually simulated citizens. Overlay modes: zoning, roads, water, power, health, education, pollution, demand, land value. Each overlay has legend and non-color indicators.

## 8. Historical progression
Six eras: Ancient, Classical, Medieval, Renaissance, Industrial, Modern. Branching research tree target 90 technologies, around 15 per era across agriculture/industry, engineering, science/medicine, commerce/government, culture/education, military/transport. Research points from education and institutions; one active project plus queue, prerequisites form an acyclic graph. Era advancement requires key technologies and a milestone, not all nodes. Older buildings remain functional where sensible. Modern era continues indefinitely.

| Era | Sample technologies | Unlocks |
|---|---|---|
| Ancient | Agriculture, masonry, bronze, irrigation | Farms, wells, granaries, quarries, palisades |
| Classical | Writing, ironworking, engineering, currency | Academies, paved roads, aqueducts, markets |
| Medieval | Crop rotation, guilds, fortification, mills | Castles, guild halls, windmills, universities |
| Renaissance | Printing, banking, navigation, gunpowder | Banks, shipyards, observatories, improved defenses |
| Industrial | Steam, steelmaking, electricity, sanitation | Railways, factories, power plants, hospitals |
| Modern | Combustion, computing, aviation, renewables | Highways, airports, metros, laboratories, solar |

Research unlocks new mechanics and buildings rather than only bonuses. Proposed research cost curve 20–600 points across eras, tuned for 20–60+ hour campaigns. Full technology DAG and 120-building catalog are separate content deliverables. Building data schema: id, era, prerequisites, footprint, terrain constraints, gold cost, build ticks, upkeep, jobs, housing, inputs/outputs, service type/capacity/radius, defense contribution, sprite variants and upgrade IDs.

## 9. World strategy and warfare
One army-strength integer per territory, not individual regiments. Recruit strength using gold and available manpower; technology, morale, terrain, supply and city fortifications modify effectiveness. Moving strength requires adjacent owned region or valid transport route. Keep at least one strength behind when attacking from occupied territory. Orders reserve troops to prevent double spending. Attack, transfer, raid, siege, reinforce, retreat. No playable tactical combat.

### Proposed Risk-style combat
Attacker rolls up to 3 dice, defender up to 2, limited by available strength (attacker excludes mandatory garrison). Sort descending, compare pairs; defender wins ties. Each comparison removes one strength from loser. For larger armies use bounded batches of equivalent comparisons or scale army units so battles remain quick. Technology/terrain/fortification/supply grant bounded rerolls or ±1 modifiers, not opaque multipliers; exact modifier rules require balancing. Display estimated odds computed from same resolver, not a separate formula. Offer one-round, continue-until-threshold, and retreat options; automated opponents use same rules. Siege reduces fortification over turns at supply cost. Raid takes limited inventory/gold without ownership change. Capture transfers ownership and surviving troops; city remains intact with temporary disruption. No permanent elimination without warning; if capital falls, relocate to another owned city where possible.

### Diplomacy and AI
Fictional nations have stable leader archetypes (merchant, conqueror, scholar, diplomat) and relations −100 to +100. Actions: trade, nonaggression, alliance, embargo, territorial purchase, demand, war, peace. AI evaluates border threats, resources, army ratios, relations, opportunity cost and personality. Declare wars only with explicit state change and notice. AI has same economic budget, no free infinite armies; difficulty can apply disclosed efficiency modifiers. Resolve conflicting orders deterministically; invalid orders refund reserved resources. Fog of war optional; show known information and uncertainty.

## 10. Governors and city network
Every managed city remains visitable. Governor priorities balanced, agricultural, industrial, commercial, military, scientific, residential. Player sets spending cap, permitted tools, protected districts and demolition permission (off by default). Governor checks deficits first, then evaluates candidate projects by benefit/cost, queues a limited number per turn, and reports actions. Manual orders take priority. Intercity logistics transfer resources along connected routes; national treasury shared, city budgets tracked separately. City overview shows alerts, population, surplus, governor and queue. Founding requires controlled territory, gold and viable site; capture can inherit a generated city layout. Direct city cap and AI settlement abstraction require performance validation.

## 11. Events and victory
Events: drought, flood, fire, epidemic, recession, discovery, migration, unrest, festival, golden age. Trigger based on risk, cooldown and seeded randomness; warn where appropriate. Mitigation through services, reserves and policies. Avoid cascading irreversible destruction: localized damage, recovery actions and grace periods. Disasters do not advance while paused. Target 100+ authored event variants with choices and consequences. Milestones: population, prosperity, research, cultural heritage, territorial dominance, alliances, infrastructure. Victory paths military/economic/scientific/cultural; record achievement and allow continued play. Difficulty presets and optional reduced disaster frequency.

## 12. UI and screen flow
Title/save slots → world creation → tutorial → city view ↔ world view. Other screens: build catalog, tool preview, tile inspector, city dashboard, resource ledger, budget, overlays, research tree, city list/governors, diplomacy, military orders, battle results, event inbox, milestones, settings/help. Top HUD shows gold, population, turn and speed; bottom prompts contextual. Use short labels and 5×7 pixel font with larger key values. Menus paginate; tech tree navigates by prerequisite links and era tabs rather than requiring pixel-perfect cursor. Alert inbox prioritizes urgent shortages, with jump-to-city action. Confirm demolition, large expenditures and declarations of war. Tutorial teaches road, zone, service, turn, research and first trade/expansion in small steps.

## 13. Art and audio bible
Living isometric historical diorama: rich hue-shifted palettes, consistent upper-left light, warm windows, readable silhouettes, no borrowed assets. Terrain autotiles, elevation faces, roads/bridges/tunnels, water edges, vegetation, modular buildings. Each era has material and roof language: thatch/timber, stone/classical, medieval masonry, Renaissance brick, industrial steel/brick, modern glass/concrete. Preserve historical landmarks. Generate variants from modular roofs, walls, windows, decorations and foundations. Animations: water shimmer, smoke, flags, trees, windmills, construction scaffolds, tiny pedestrians, carts, trains, cars, boats, aircraft. Day/night and seasons are visual layers; gameplay effects only when explicitly modeled. World map uses parchment/atlas aesthetic, colored borders with patterns, readable army counters and animated dice. Original synthesized era themes, construction sounds, ambience, battle drums, UI clicks; independent volume controls. Reduced motion/flash options.

## 14. Technical architecture and saves
Entry games/civilization.lua returns G. Modules civilization/{world,terrain,city,roads,zoning,buildings,economy,population,services,technology,diplomacy,military,governor,events,simulation,renderer,screens}. Data-driven catalogs separate from simulation. Fixed economic ticks; batch offscreen city updates, dirty flags for connectivity and service maps, spatial culling, cached terrain chunks, bounded decorative agents. Only current city rendered. Use compact arrays and avoid per-frame allocations. Target stable 30 FPS minimum, 60 where possible; profile worst-case modern city with CRT enabled. No assumptions of desktop GLSL; test shaders on Mali.

Save version, seed/RNG states, world graph, nations, territories, cities/tile arrays/buildings, inventories, treasury, research, policies, relations, armies, orders, turn/phase/tick, events, governor settings, history and camera state. Stable IDs; no serialized functions or graphics objects. Atomic save with backup and migrations; validate ownership, inventories, references and pending orders. Autosave at turn boundaries and suspend; three slots. Use shared libraries and expanded input API. Python art generators under pixel-art/civilization; PNG+Lua layouts, sheets under 2048 px wide. Register civilization ID, launch script and HQ entry. Verify save redirection and runtime on hardware.

## 15. Delivery milestones and acceptance
1. Hardware input probe; isometric terrain, camera, cursor, road/zone placement, depth ordering.
2. Ancient vertical slice: housing, farms, jobs, gold, growth, services, turn budget and save.
3. World generation, rival AI, trade, diplomacy, Risk combat and territory capture.
4. Multiple cities, governors, logistics, research and six-era progression.
5. Full building/technology/event catalogs, terrain tools, visual and audio polish.
6. Balance, device stress tests, accessibility and regression.

Acceptance: same seed/orders produce same simulation; fast-forward equals normal tick execution; pause produces no economic progress; no negative inventory or duplicate troop spending; every territory has valid owner/adjacency; capture preserves valid city data; governor respects locks and budgets; roads and service changes invalidate caches; all eras reachable; 12-city stress test; save/resume at every phase; 30-minute device soak and long automated campaign. Target 120 buildings, 90 technologies, 100+ events, six eras and 20–60+ hours (aspirational).

## 16. Open decisions
Finalize title, nation presets, exact world sizes, terrain height limits, bridge/tunnel rules, construction refunds, research costs, era milestones, combat modifier math, governor budgets, victory thresholds and content catalogs. Latest selected preferences should be confirmed with Zach. Device mapping, performance, existing code integration and art generation have not been tested in this drafting session.
