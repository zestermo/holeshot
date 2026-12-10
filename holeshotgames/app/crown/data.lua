-- Every number the slice is tuned by lives here.
local D = {}

D.VERSION = 2
D.N = 64               -- the city map is N x N tiles
D.FAR = 9999           -- "not reached" in the distance maps

D.TURN_TICKS = 60      -- economic ticks in one turn
D.FF_PER_FRAME = 3     -- ticks run per frame while a turn is being finished
D.CROP_TICKS = 20      -- fields move on a growth stage this often
D.START_YEAR, D.YEARS_PER_TURN = -3000, 20
D.SPEEDS = { 0, 1, 2, 4 }

D.GRASS, D.FOREST, D.SAND, D.ROCK, D.WATER = 1, 2, 3, 4, 5
D.TERRAIN_NAME = { "Grassland", "Woodland", "Sand", "Rock", "Water" }
D.WATER_SHARE, D.SAND_SHARE, D.ROCK_SHARE, D.FOREST_SHARE = 0.15, 0.05, 0.07, 0.28

D.RES, D.FARM, D.IND, D.COM = 1, 2, 3, 4
D.ZONE_NAME = { "Housing plot", "Farm plot", "Works plot", "Market plot" }

D.START_GOLD, D.START_FOOD = 350, 60
D.COST = { road = 3, zone = { 2, 1, 4, 4 }, trees = 3, demolish = 2, unroad = 1, bridge = 20 }   -- bridge: a road tile over water
D.CONFIRM_COST = 40    -- a painted job dearer than this waits for a second A press
D.FOLK_PEOPLE, D.FOLK_MAX = 5, 36   -- one walker on the roads for this many people, and the most there may be
D.MAX_DRAG = 24        -- longest side of a painted rectangle or road, in tiles

D.RES_REACH, D.FARM_REACH, D.BUILD_REACH, D.REACH_MAX = 2, 3, 2, 3
D.IND_REACH, D.COM_REACH = 2, 2
D.NEAR = 2             -- how far a works plot looks for woods or rock

D.BUILD = {
  hall = { name = "Town hall", w = 2, h = 2, jobs = 6, storage = 150, upkeep = 0, ticks = 0, guards = 40, radius = 9 },
  well = { name = "Well", w = 1, h = 1, cost = 30, jobs = 1, upkeep = 1, ticks = 8, radius = 6 },
  -- The granary can no longer be built: the storehouse holds food too. Towns saved with one keep it.
  granary = { name = "Granary", w = 2, h = 2, cost = 60, jobs = 2, storage = 250, upkeep = 2, ticks = 14 },
  store = { name = "Storehouse", w = 2, h = 2, cost = 90, jobs = 3, storage = 250, holds = 120, upkeep = 3, ticks = 14 },
  -- Services cost gold to run and nothing else.
  school = { name = "School", w = 2, h = 2, cost = 120, jobs = 3, upkeep = 5, ticks = 20, study = 4, serves = 100, radius = 9 },
  healer = { name = "Healer", w = 1, h = 1, cost = 70, jobs = 2, upkeep = 2, ticks = 10, serves = 60, growth = 0.01, radius = 7 },
  watch = { name = "Watch post", w = 1, h = 1, cost = 50, jobs = 2, upkeep = 2, ticks = 10, guards = 80, radius = 7 },
  barracks = { name = "Barracks", w = 2, h = 2, cost = 150, jobs = 3, upkeep = 6, ticks = 24, muster = 6, guards = 120, radius = 9 },
  exchange = { name = "Trade hall", w = 2, h = 2, cost = 110, jobs = 3, upkeep = 2, ticks = 18, lift = 0.5, trade = 20 },
  monument = { name = "Monument", w = 1, h = 1, cost = 250, jobs = 0, upkeep = 5, ticks = 40, mood = 0.05, radius = 10 },
  port = { name = "Port", w = 2, h = 2, cost = 180, jobs = 4, upkeep = 6, ticks = 24, fish = 0.3, water = true },
  -- private: raised by the townsfolk on a plot, which stays painted under it.
  house = { name = "Home", w = 1, h = 1, ticks = 6, private = true },
  farm = { name = "Farm", w = 1, h = 1, jobs = 2, ticks = 4, private = true },
  -- rate: goods per tick when fully staffed.
  camp = { name = "Lumber camp", w = 1, h = 1, jobs = 2, ticks = 6, private = true, makes = "timber", rate = 0.15 },
  quarry = { radius = 3, name = "Quarry", w = 1, h = 1, jobs = 2, ticks = 8, private = true, makes = "stone", rate = 0.12 },
  mine = { radius = 4, name = "Mine", w = 1, h = 1, jobs = 2, ticks = 10, private = true, makes = "ore", rate = 0.2 },
  works = { radius = 4, name = "Workshop", w = 1, h = 1, jobs = 2, ticks = 8, private = true, makes = "wares", rate = 0.2 },
  shop = { name = "Shop", w = 1, h = 1, jobs = 2, ticks = 6, private = true, sells = 0.2 },
}
-- What a town keeps in its stores besides food. price: gold for each one that does not fit.
D.GOODS = { "timber", "stone", "ore", "wares" }
D.GOOD = {
  timber = { name = "Timber", icon = "i_timber", price = 0.1 },
  stone = { name = "Stone", icon = "i_stone", price = 0.12 },
  ore = { name = "Ore", icon = "i_ore", price = 0.15 },
  wares = { name = "Wares", icon = "i_wares", price = 0.4 },
}
D.SERVICES_LIST = { "school", "healer", "watch", "barracks", "exchange", "monument", "port" }
-- Which map of reach each building with a radius adds to, and the maps the player can lay over the town with Y.
D.REACH = { well = "water", healer = "care", school = "school", watch = "guard", barracks = "guard", hall = "guard",
  quarry = "smoke", mine = "smoke", works = "smoke", monument = "pride" }
D.REACH_IDS = { "water", "care", "school", "guard", "smoke", "pride" }
-- bad: being in reach is the trouble. value: not a reach map at all but the land value worked out from the others.
D.MAPS = {
  { id = "water", name = "Water" },
  { id = "care", name = "Healers" },
  { id = "school", name = "Schools" },
  { id = "guard", name = "Watch" },
  { id = "smoke", name = "Smoke", bad = true, lock = "smoke" },
  { id = "value", name = "Value", value = true, lock = "value" },
}
-- Land value, 0 to 1: what each thing in reach of a plot adds, and what smoke takes away. scene is open water or
-- woods within D.SCENE_NEAR tiles.
D.VALUE = { base = 0.2, water = 0.2, care = 0.1, school = 0.1, guard = 0.1, scene = 0.15, monument = 0.15, smoke = 0.35 }
D.SCENE_NEAR = 2
D.VALUE_TAX = 0.3          -- taxes swing by this much between a town of worthless land and one of the best
D.HEALTH_SMOKE = 0.2       -- health lost in a town where everyone lives in smoke
-- Health, schooling and safety, each 0 to 1.
D.HEALTH_BASE, D.HEALTH_WATER, D.HEALTH_CARE = 0.3, 0.35, 0.35   -- health is these three shares added up
D.HEALTH_WORK = 0.15       -- share of the workforce lost to illness in a town with no health at all
D.LEARN_WORKS = 0.25       -- how much more a workshop makes in a fully schooled town
D.SAFE_BASE = 0.3          -- safety of a town with no one guarded
D.THEFT = 0.2              -- share of taxes lost to thieves in a town with no safety at all
-- What the mood is made of. They add up to 1; a monument and discoveries come on top.
D.MOOD = { base = 0.3, jobs = 0.2, water = 0.15, tax = 0.15, wares = 0.1, health = 0.04, learning = 0.03, safety = 0.03 }
D.STOCK_BASE = 60          -- of each good a town hall holds
D.WARES_NEED = 0.002       -- wares one resident buys per tick, where a shop has them
D.WARES_PRICE = 0.5        -- gold the treasury takes on each of them
D.SHOP_PEOPLE = 30         -- residents one shop serves
D.HOUSE_NEEDS = { timber = 4, stone = 4 }   -- taken from the stores when a cottage grows into a house
D.HOUSE = {
  { name = "Hut", cap = 4, sprite = "hut" },
  { name = "Cottage", cap = 8, sprite = "cottage" },
  { name = "House", cap = 12, sprite = "house" },
  { name = "Townhouse", cap = 18, sprite = "townhouse" },
}
-- What the player places by hand, as opposed to the homes and fields that settlers raise on plots.
-- The farmland paint tool shares the id "farm" with the field building, so test this table, never D.BUILD.
D.PLACE = {}
for kind, def in pairs(D.BUILD) do
  if def.cost then D.PLACE[kind] = def end
end
D.UPGRADE_TICKS = 8
D.UPGRADE_HAPPY = { 0.55, 0.7, 0.8 }   -- town happiness a hut, a cottage, then a house needs before it grows
D.TOWNHOUSE_NEEDS = { stone = 4, wares = 4 }   -- what a house takes from the stores to grow into a townhouse
D.TOWNHOUSE_VALUE = 0.6    -- and the land value its plot must have

D.WORKFORCE = 0.45         -- share of residents who work
D.FARM_RATE = 0.2          -- food per tick from one fully staffed field on plain soil
D.STAFF_MARGIN = 1.05      -- the fields are staffed to grow this much of what is eaten before anyone works elsewhere
D.FOOD_NEED = 0.02         -- food one resident eats per tick
D.FOOD_MARGIN = 1.2        -- farms keep spreading until they could grow this much of what is eaten
D.EXPORT_PRICE = 0.1       -- gold for each food that does not fit in storage
D.TAX_START, D.TAX_MAX = 10, 20
D.TAX_PER_WORKER = 0.0025  -- gold per worker, per tick, per tax point
-- One setting with three steps. Tax weighs on the mood, and on what shops sell and works make: D.TAX_DRAG more at
-- no tax, as much less at twice the starting rate.
D.TAX_LEVELS = {
  { name = "Low", rate = 5, text = "Happier people, busier shops." },
  { name = "Fair", rate = 10, text = "The middle road." },
  { name = "High", rate = 15, text = "More gold, sour mood, slow shops." },
}
D.TAX_DRAG = 0.3
-- What stays out of sight until the realm has grown into it. people: in the capital. say: the news when it opens.
D.UNLOCKS = {
  { id = "governor", people = 40, say = "New: a Governor can run a town. X, Town" },
  { id = "policies", people = 60, say = "New: Policies, in the world map's Orders" },
  { id = "deals", people = 100, say = "New: Trade goods, in the world map's Orders" },
  { id = "smoke", say = "New: the Smoke map. Y cycles the maps" },
  { id = "value", people = 80, say = "New: the Land value map. Y cycles the maps" },
}
-- Which of the three looks buildings take in each age: thatch and timber, then masonry and brick, then brick,
-- steel and concrete. A building keeps the look of the age it was raised or last grew in until the town renews it.
D.LOOK = { 1, 1, 2, 2, 3, 3 }
D.MUSIC = { "calm", "agora", "abbey", "court", "foundry", "avenue" }   -- the theme of each age (tracks in lib/sfx.lua)
D.SERVICES = 0.3           -- gold per resident, per turn: watchmen, clerks and the upkeep of streets
D.GOV_WAGE, D.GOV_WAGE_HEAD = 2, 0.1   -- a governor's pay per turn, and more for each resident governed
D.ROAD_UPKEEP = 0.1        -- gold per road tile, per turn
D.DEV_EVERY = 5            -- ticks between rounds of private building
D.SPARE_HOMES = 3          -- empty beds a happy town keeps building ahead of demand
D.GROW_MIN, D.GROW_MAX = -0.03, 0.05   -- natural growth per turn at the worst and best happiness
D.MOVE_IN_BASE, D.MOVE_IN_MAX = 0.06, 0.5

D.PAN_SPEED = 150          -- camera, screen units per second
D.CURSOR_SPEED = 120       -- the left stick's free pointer, screen units per second

D.TOOLS = {
  { id = "road", name = "Road", price = D.COST.road, per = true, icon = "o_road10",
    text = "Links plots to the hall. Hold A and move to paint. A bridge over water is " .. D.COST.bridge .. " gold." },
  { id = "res", name = "Housing", price = D.COST.zone[D.RES], per = true, icon = "o_hut",
    text = "Settlers build homes on plots within 2 tiles of a road." },
  { id = "farm", name = "Farmland", price = D.COST.zone[D.FARM], per = true, icon = "o_crop3",
    text = "Fields give food and work. Soil is richer near water." },
  { id = "ind", name = "Works", price = D.COST.zone[D.IND], per = true, icon = "o_camp",
    text = "Camps by woods, quarries and mines by rock. Workshops turn timber and ore into wares." },
  { id = "com", name = "Market", price = D.COST.zone[D.COM], per = true, icon = "o_shop",
    text = "Shops sell wares to the town: gold for you and a better mood. One serves 30 people." },
  { id = "well", name = "Well", price = D.BUILD.well.cost, icon = "o_well",
    text = "Water for homes within 6 tiles, so huts can grow. Needs clear ground by a road." },
  { id = "store", name = "Storehouse", price = D.BUILD.store.cost, icon = "o_store", half = true,
    text = "Holds 250 more food and 120 more of each good. What does not fit is sold cheap." },
  { id = "healer", name = "Healer", price = D.BUILD.healer.cost, icon = "o_healer",
    text = "Tends 60 people within 7 tiles. A healthy town works harder, grows faster and sickens less." },
  { id = "watch", name = "Watch post", price = D.BUILD.watch.cost, icon = "o_watch",
    text = "Guards 80 people within 7 tiles. A safe town loses less to thieves, fire and unrest." },
  { id = "school", name = "School", price = D.BUILD.school.cost, icon = "o_school", half = true,
    text = "Teaches 100 people within 9 tiles: 4 study a turn and better workshops." },
  { id = "exchange", name = "Trade hall", price = D.BUILD.exchange.cost, icon = "o_exchange", half = true,
    text = "Surplus food and goods sell for half as much again. Trade may pay 20 more a turn." },
  { id = "barracks", name = "Barracks", price = D.BUILD.barracks.cost, icon = "o_barracks", half = true,
    text = "Your army may be 6 soldiers larger, and 120 people are guarded." },
  { id = "port", name = "Port", price = D.BUILD.port.cost, icon = "o_port", half = true,
    text = "Must touch water. Fishing boats land 18 food a turn." },
  { id = "monument", name = "Monument", price = D.BUILD.monument.cost, icon = "o_monument", half = true,
    text = "Lifts the town's mood by 5 points and the land value within 10 tiles." },
  { id = "clear", name = "Clear", icon = "i_clear", big = "t_clear",
    text = "Removes roads, plots, buildings and trees." },
  { id = "ledger", name = "Town ledger", icon = "i_ledger", big = "t_ledger",
    text = "Taxes, food, work and the mood of the town." },
  { id = "alerts", name = "Alerts", icon = "i_alert", big = "t_alerts",
    text = "What needs you, in every town. A takes you there." },
  { id = "governor", name = "Governor", icon = "i_gov", big = "t_govern", lock = "governor",
    text = "Leave this town to a governor, within a spending limit." },
  { id = "research", name = "Research", icon = "i_lore", big = "t_study",
    text = "Choose what your scholars study. Each discovery changes a rule for good." },
  { id = "lessons", name = "Lessons", icon = "i_lore", big = "t_lesson",
    text = "Starts the advisor's nine lessons, or puts them away." },
  { id = "finish", name = "Finish turn", icon = "i_time", big = "t_end",
    text = "Runs the rest of this turn at once." },
}
D.TOOL = {}
for _, t in ipairs(D.TOOLS) do D.TOOL[t.id] = t end
-- The build tray shows the tools on three tabs, six to a row, each with a short label under its picture.
D.TABS = { "Plots", "Buildings", "Town" }
D.TRAY = { {}, {}, {} }
for _, r in ipairs({
  { "road", 1, "Road" }, { "res", 1, "Homes" }, { "farm", 1, "Farms" }, { "ind", 1, "Works" }, { "com", 1, "Market" }, { "clear", 1, "Clear" },
  { "well", 2, "Well" }, { "store", 2, "Store" }, { "healer", 2, "Healer" }, { "watch", 2, "Watch" },
  { "school", 2, "School" }, { "exchange", 2, "Trade" }, { "barracks", 2, "Army" }, { "port", 2, "Port" }, { "monument", 2, "Statue" },
  { "ledger", 3, "Ledger" }, { "alerts", 3, "Alerts" }, { "research", 3, "Study" }, { "governor", 3, "Govern" }, { "lessons", 3, "Lesson" },
  { "finish", 3, "End" },
}) do
  local t = assert(D.TOOL[r[1]], "Unknown tool in the tray")
  t.tab, t.short = r[2], r[3]
  table.insert(D.TRAY[r[2]], t)
end

---------------------------------------------------------------- the world

-- cw x ch map cells, each drawn 4 units wide; lands is the number of territories, nations includes the player.
D.WORLD_SIZES = {
  { id = "small", name = "Small", cw = 80, ch = 56, lands = 30, nations = 4 },
  { id = "standard", name = "Standard", cw = 112, ch = 80, lands = 60, nations = 8 },
  { id = "large", name = "Large", cw = 144, ch = 96, lands = 90, nations = 12 },
}
D.GEOS = {
  { id = "continents", name = "Continents", land = 0.4, freq = 0.04, pull = 0.55 },
  { id = "pangaea", name = "One great land", land = 0.46, freq = 0.035, pull = 0.7 },
  { id = "islands", name = "Islands", land = 0.3, freq = 0.08, pull = 0 },
  { id = "mixed", name = "Mixed", land = 0.4, freq = 0.055, pull = 0 },
}
-- ai scales what rival nations earn (shown to the player); peace is how many turns pass before a rival may attack you.
D.LEVELS = {
  { id = "easy", name = "Gentle", ai = 0.8, peace = 14 },
  { id = "normal", name = "Fair", ai = 1, peace = 8 },
  { id = "hard", name = "Harsh", ai = 1.25, peace = 5 },
}
D.MIN_ISLE = 10            -- landmasses smaller than this many cells sink

-- yield: gold a turn; def: added to the defender's best die; reroll: low defender dice rolled again.
-- prize: what each such land beyond the home land does for the whole realm, up to D.PRIZE_CAP of a kind.
D.LAND = {
  plains = { name = "Plains", yield = 5, def = 0, reroll = 0, glyph = nil, prize = { key = "farm", per = 0.04, text = "farms +4%" } },
  forest = { name = "Forest", yield = 4, def = 0, reroll = 1, glyph = "w_tree", prize = { key = "craft", per = 0.04, text = "works +4%" } },
  hills = { name = "Hills", yield = 4, def = 1, reroll = 0, glyph = "w_hill", prize = { key = "tax", per = 0.03, text = "taxes +3%" } },
  mountains = { name = "Mountains", yield = 2, def = 1, reroll = 1, glyph = "w_peak", prize = { key = "lore", per = 0.04, text = "study +4%" } },
  desert = { name = "Desert", yield = 2, def = 0, reroll = 0, glyph = "w_dune", prize = { key = "trade", per = 0.06, text = "trade +6%" } },
  tundra = { name = "Tundra", yield = 2, def = 0, reroll = 0, glyph = "w_dune", prize = { key = "store", per = 25, text = "food stores +25" } },
}
D.PRIZE_CAP = 5
-- Gold carried off when a land is taken in battle: more from a developed land, three times as much from a capital,
-- half from a land with no ruler.
D.PLUNDER = { base = 12, dev = 10, yield = 4, capital = 3 }

-- kind: merchant, conqueror, scholar or diplomat. charge is the emblem on the shield, so nations differ by more than colour.
D.NATIONS = {
  { name = "Roseland", leader = "Queen Rosalind", kind = "diplomat", color = { 0.80, 0.22, 0.34 }, charge = 2 },
  { name = "Stumpholm", leader = "Chief Alder", kind = "scholar", color = { 0.22, 0.52, 0.27 }, charge = 12 },
  { name = "Bridgemark", leader = "Lord Spann", kind = "merchant", color = { 0.22, 0.38, 0.78 }, charge = 7 },
  { name = "Nitrovia", leader = "Khan Flare", kind = "conqueror", color = { 0.92, 0.52, 0.12 }, charge = 4 },
  { name = "Torquard", leader = "Duke Camden", kind = "merchant", color = { 0.52, 0.27, 0.66 }, charge = 1 },
  { name = "Blitzmark", leader = "King Rusher", kind = "conqueror", color = { 0.24, 0.24, 0.28 }, charge = 3 },
  { name = "Hoodmere", leader = "Jarl Frost", kind = "conqueror", color = { 0.36, 0.56, 0.62 }, charge = 5 },
  { name = "Pistonia", leader = "Lady Marlow", kind = "scholar", color = { 0.10, 0.56, 0.50 }, charge = 9 },
  { name = "Chromark", leader = "Count Sterling", kind = "merchant", color = { 0.86, 0.46, 0.66 }, charge = 6 },
  { name = "Drafton", leader = "Queen Zephyra", kind = "diplomat", color = { 0.30, 0.62, 0.90 }, charge = 8 },
  { name = "Endzonia", leader = "Prince Halden", kind = "diplomat", color = { 0.58, 0.56, 0.16 }, charge = 10 },
  { name = "Talgate", leader = "Chief Ember", kind = "scholar", color = { 0.54, 0.22, 0.14 }, charge = 11 },
}
D.NEUTRAL_COLOR = { 0.62, 0.56, 0.44 }
-- base: where relations settle; war: how readily the nation attacks; odds: the army ratio it wants before attacking.
D.KIND = {
  merchant = { name = "Merchant", base = 10, war = 5, odds = 1.8 },
  conqueror = { name = "Conqueror", base = -15, war = 30, odds = 1.3 },
  scholar = { name = "Scholar", base = 0, war = 0, odds = 1.8 },
  diplomat = { name = "Diplomat", base = 20, war = -10, odds = 2 },
}

D.START_ARMY = 3
D.RECRUIT_COST = 12        -- gold for one army strength
D.ARMY_UPKEEP = 0.5        -- gold a rival pays per soldier, per turn
D.ARMY_PAY = 1             -- gold the player pays per soldier, per turn
D.MANPOWER_BASE = 4        -- army strength any nation can keep
D.MANPOWER_POP = 0.1       -- more for each resident of the player's towns
D.FORT_COST, D.FORT_MAX = 40, 3
D.CLAIM_BASE, D.CLAIM_PER = 30, 15   -- gold to take a neutral land in peace: base plus this for each of its defenders
D.SIEGE_COST, D.SIEGE_MIN = 15, 2    -- a siege costs gold and needs this many troops; it knocks one level off the walls
D.RAID_GOLD = 12           -- gold a raid carries off for each fight it wins
D.DEV_COST, D.DEV_MAX, D.DEV_YIELD = 30, 5, 3
D.CAPITAL_YIELD = 6
D.TRADE_BASE, D.TRADE_SHARE, D.TRADE_MAX, D.TRADE_SETUP = 4, 0.05, 20, 30
D.TRADE_FOOD = 0.25        -- each trade partner lifts the price of sold food by this share
D.TOWN_COST, D.TOWN_MAX = 150, 6   -- gold to found a town, and how many the player may rule directly
D.CONVOY = 60              -- most food one convoy carries between towns in a turn
D.CONVOY_GOODS = 20        -- most of one good a convoy carries to a town in a turn
D.TRADE_PER_HEAD = 0.25    -- all trade together pays no more than this much gold per person in the player's towns
-- Deals: what traders on an open route buy from and sell to the capital. price is gold for one when sold; buying
-- costs D.DEAL_MARKUP times that. load is how many fit in one of the D.DEAL_CARTS loads each route carries a turn.
D.DEAL_GOODS = { "food", "timber", "stone", "ore", "wares" }
D.DEAL = {
  food = { name = "Food", price = 0.3, load = 3 },
  timber = { name = "Timber", price = 0.3, load = 1 },
  stone = { name = "Stone", price = 0.4, load = 1 },
  ore = { name = "Ore", price = 0.5, load = 1 },
  wares = { name = "Wares", price = 1.2, load = 1 },
}
D.DEAL_CARTS, D.DEAL_MARKUP = 20, 2
D.DEAL_LOW, D.DEAL_HIGH = 0.3, 0.6   -- a buying deal fills the stores to this share; a selling deal sells what is over this
-- Laws for the whole nation. cost is gold a turn, paid when the law is put in force and at each turn's end after;
-- fx is added to what the nation's discoveries give (see T.NONE in tech.lua).
D.POLICIES = {
  { id = "ration", name = "Rationing", cost = 0, fx = { eat = -0.25, happy = -0.06 },
    text = "People eat a quarter less. Mood falls 6 points." },
  { id = "traders", name = "Trade priority", cost = 10, fx = { trade = 0.25, carry = 0.5 },
    text = "Trade pays a quarter more and traders carry half as much again." },
  { id = "conserve", name = "Conservation", cost = 0, fx = { smoke = -0.5, craft = -0.15 },
    text = "Smoke harms health and land value half as much. Camps, quarries, mines and workshops make 15% less." },
  { id = "works", name = "Public works", cost = 15, fx = { build = 1, happy = 0.03 },
    text = "Everything is built twice as fast. Mood rises 3 points." },
  { id = "muster", name = "Recruitment drive", cost = 0, fx = { levy = 6, happy = -0.04 },
    text = "The army may be 6 stronger. Mood falls 4 points." },
  { id = "schools", name = "Education", cost = 12, fx = { lore = 0.25, learn = 0.5 },
    text = "Study gains a quarter and each school teaches half as many again." },
}
D.GIFT = 50
D.SACK_SHARE = 0.4         -- of the treasury, carried off when the capital is sacked
D.TRUCE_TURNS, D.PACT_TURNS = 6, 12
D.MAP_PAN = 170            -- world map camera, units per second
D.MAP_POINTER = 120        -- world map pointer, units per second

return D
