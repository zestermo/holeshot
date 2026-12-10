local retro = require("lib.retro")
local input = require("lib.input")
local fx = require("lib.fx")
local sfx = require("lib.sfx")
local save = require("lib.save")
local juice = require("lib.juice")
local ambient = require("lib.ambient")
local app = require("lib.app")
local D = require("crown.data")
local World = require("crown.world")
local sim = require("crown.sim")
local view = require("crown.view")
local hud = require("crown.hud")
local panels = require("crown.panels")
local Realm = require("crown.realm")
local map = require("crown.map")
local setup = require("crown.setup")
local Gov = require("crown.governor")
local Events = require("crown.events")
local Goals = require("crown.goals")
local Tech = require("crown.tech")
local Lessons = require("crown.lessons")
local life = require("crown.life")

local N = D.N
-- Three saved games. The first keeps the name the only save used to have.
local SLOTS, RECORD = { "crown_auto", "crown_slot2", "crown_slot3" }, "crown"
-- The D-pad walks the diamond grid: each press moves one tile along the edge nearest that direction.
local STEP = { up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } }
local PAINT = { road = "sun", res = "cream", farm = "lime", ind = "silver", com = "ice", clear = "coral" }
local ZONE = { res = D.RES, farm = D.FARM, ind = D.IND, com = D.COM }

local G = {
  title = "CROWN & COUNTRY",
  subtitle = "RAISE A NATION FROM ONE HALL",
  music = "calm",
  skin = "crown.skin",
  analog = true,
  help = {
    "Grow a village into a nation. X opens the build list. Hold A and move to paint roads and plots, then let go.",
    "Settlers build homes on plots near a road that reaches the town hall. Farmland feeds them; wells let homes grow.",
    "The left stick moves a free pointer and the D-pad steps tile by tile; the right stick moves the view. A looks at a tile.",
    "A turn is 60 ticks. R2 runs time faster, L2 slower. X opens the build tray: L1 and R1 turn its tabs.",
    "Select opens the world map. A on your land sends soldiers next door; X has recruits, claims, talks and End Turn.",
    "Battles are dice: attacker three, defender two, ties to the defender.",
  },
}

local rec

local function clamp(v, lo, hi)
  return math.max(lo, math.min(hi, v))
end

function G:load()
  view.load()
  rec = save.load(RECORD)
  if not rec.best then rec = { best = 0 } end
  if type(rec.slots) ~= "table" then rec.slots = {} end
end

-- What each slot holds, for the sheet that picks one: { filled, text } three times over.
function G:slots()
  local out = {}
  for k, name in ipairs(SLOTS) do
    local filled = save.exists(name)
    local info = rec.slots["s" .. k]
    local text = "Empty"
    if filled and type(info) == "table" then
      text = tostring(info.nation) .. ", turn " .. tostring(info.turn) .. ", " .. tostring(info.people) .. " people"
    elseif filled then
      text = "A saved game"
    end
    out[k] = { filled = filled, text = text }
  end
  return out
end

-- Continues the game in a slot, or goes to the charter if it cannot be read.
function G:resume(k)
  self.slot = k
  if pcall(self.restore, self) then
    self.setup = nil
    self:enter()
  else
    self.setup = setup.new(true)
  end
end

function G:best()
  if rec.best > 0 then return "Biggest town " .. rec.best end
end

function G:canContinue()
  for _, name in ipairs(SLOTS) do
    if save.exists(name) then return true end
  end
  return false
end

---------------------------------------------------------------- starting and saving

-- Every town but the capital pays into and spends from the capital's treasury: its gold is the capital's gold.
local function share(c, capital)
  rawset(c, "gold", nil)
  setmetatable(c, {
    __index = function(_, k)
      if k == "gold" then return capital.gold end
    end,
    __newindex = function(t, k, v)
      if k == "gold" then capital.gold = v else rawset(t, k, v) end
    end,
  })
end

-- A town: the land it stands on, its map and its books, who governs it, and where the player last looked.
local function newTown(land, world, city)
  local hall = world.hall
  return {
    land = land, world = world, city = city, governor = "off", cap = 40, effects = {},
    cur = { x = hall.x + 1, y = hall.y + 3 }, view = { cx = hall.x + 1, cy = hall.y + 2, zoom = 1 },
  }
end

-- Remembers where the camera was in the town on screen.
function G:keep()
  local t = self.towns[self.at]
  t.view.cx, t.view.cy, t.view.zoom = view.cx, view.cy, view.zoom
end

-- Makes town k the one on screen.
function G:look(k)
  local t = self.towns[k]
  self.at, self.world, self.city, self.cur = k, t.world, t.city, t.cur
  self.cur.fx, self.cur.fy = self.cur.x + 0.5, self.cur.y + 0.5
  view.cx, view.cy = t.view.cx, t.view.cy
  view.setZoom(t.view.zoom == 2 and 2 or 1)
  view.dirty()
  self.drag, self.tool, self.followT = nil, nil, 0
  if self.popCount then self.popCount = juice.counter(t.city.stat.pop) end
end

-- The number of the town on a land, or nil.
function G:townAt(land)
  for k, t in ipairs(self.towns) do
    if t.land == land then return k end
  end
  return nil
end

-- The capital's books carry the people of every town, for the rules that ask how big the nation is.
-- With them go what every town's schools, barracks and trade halls give the nation.
function G:countPeople()
  local n, study, muster, halls = 0, 0, 0, 0
  for _, t in ipairs(self.towns) do
    local s = t.city.stat
    n, study, muster, halls = n + s.pop, study + s.study, muster + s.muster, halls + s.halls
  end
  local cap = self.capital
  cap.people, cap.study, cap.muster, cap.halls = n, study, muster, halls
  return n
end

-- Gives every town its name and what the nation's discoveries and trade change.
function G:refreshTowns()
  local bonus = Realm.bonus(self.realm)
  local look = D.LOOK[self.realm.tech.era] or 1
  if view.look ~= look then
    view.look = look
    view.dirty()
  end
  -- Each age has its theme. The app plays self.music, so it is kept current for when music is switched back on.
  local track = D.MUSIC[self.realm.tech.era] or "calm"
  if self.music ~= track then
    self.music = track
    sfx.retune(track)
  end
  local terr = self.realm.atlas.terr
  for _, t in ipairs(self.towns) do
    t.name = terr[t.land].name
    local b = bonus
    if #t.effects > 0 then
      -- What the nation knows, with whatever weighs on this town just now.
      b = {}
      for k, v in pairs(bonus) do b[k] = v end
      for _, e in ipairs(t.effects) do
        for k, v in pairs(e.fx) do b[k] = (b[k] or 0) + v end
      end
    end
    t.city.bonus = b
    t.world.smoke = 1 + b.smoke   -- how much smoke takes off land value here
    t.world.look = look
    t.city.governed = t.governor ~= "off"
    t.city.market = self.capital.market
  end
end

-- Raises a hall on one of the player's lands. Returns true, or false and why not.
function G:found(land)
  local t = self.realm.atlas.terr[land]
  local cap = self.capital
  if t.owner ~= Realm.ME then return false, "That land is not yours." end
  if self:townAt(land) then return false, "A town stands here already." end
  if #self.towns >= D.TOWN_MAX then return false, "You can rule " .. D.TOWN_MAX .. " towns yourself, no more." end
  if cap.gold < D.TOWN_COST then return false, "A new town costs " .. D.TOWN_COST .. " gold." end
  cap.gold = cap.gold - D.TOWN_COST
  local city = sim.new()
  city.turn, city.tick, city.phase = cap.turn, cap.tick, cap.phase
  share(city, cap)
  city.log.gold0 = cap.gold
  local town = newTown(land, World.new(self.realm.seed + land * 7919), city)
  town.governor = "balanced"
  self.towns[#self.towns + 1] = town
  self:refreshTowns()
  sim.survey(town.world, city)
  self.realm.acted = true
  return true
end

-- Goes to another town behind the closing scroll.
function G:visit(k)
  self.drag = nil
  app.wipe(function()
    self:keep()
    self:look(k)
    self.screen, self.toast = "city", nil
    self:say("The town of " .. self.towns[k].name)
  end)
end

-- A town whose land a rival has taken is gone.
function G:loseTowns()
  local terr = self.realm.atlas.terr
  for k = #self.towns, 2, -1 do
    local t = self.towns[k]
    if terr[t.land].owner ~= Realm.ME then
      Realm.say(self.realm, "The town of " .. t.name .. " is lost with its land.", "wine", true)
      table.remove(self.towns, k)
      if self.at == k then self:look(1) elseif self.at > k then self.at = self.at - 1 end
    end
  end
end

-- Starts a new game from the choices made on the setup screen.
function G:begin(opts)
  local seed = os.time() % 1000000
  self.realm = Realm.new({ seed = seed, nation = opts.nation, size = opts.size, geo = opts.geo, level = opts.level })
  self.rng = love.math.newRandomGenerator(seed)
  self.towns = { newTown(self.realm.home, World.new(seed), sim.new()) }
  self:look(1)
  self.screen = "city"
  self.setup = nil
  self.lesson = nil
  self.known = {}
  self:enter()
  self.modal = map.advisor(self)
end

function G:restore()
  local data = save.load(SLOTS[self.slot])
  assert(data.version == D.VERSION, "Crown save is from another version")
  local realm = Realm.unpack(data.realm)
  local rng = love.math.newRandomGenerator(realm.seed)
  rng:setState(data.rng)
  -- A save from before there could be more than one town holds just the capital.
  local list = data.towns or { { land = realm.home, world = data.world, city = data.city, cur = data.cur, view = data.view } }
  local towns = {}
  for k, rec2 in ipairs(list) do
    assert(realm.atlas.terr[rec2.land], "Crown save has a town with no land")
    local t = newTown(rec2.land, World.unpack(rec2.world), sim.unpack(rec2.city))
    t.governor = Gov.RULES[rec2.governor] and rec2.governor or "off"
    t.cap = tonumber(rec2.cap) or 40
    for _, e in ipairs(type(rec2.effects) == "table" and rec2.effects or {}) do
      if type(e) == "table" and type(e.name) == "string" and type(e.turns) == "number" and type(e.fx) == "table" then
        local fx = {}
        for k, v in pairs(e.fx) do
          if Tech.NONE[k] and type(v) == "number" then fx[k] = v end
        end
        t.effects[#t.effects + 1] = { name = e.name, turns = e.turns, fx = fx }
      end
    end
    if type(rec2.cur) == "table" and type(rec2.cur.x) == "number" and type(rec2.cur.y) == "number" then
      t.cur = { x = clamp(math.floor(rec2.cur.x), 0, N - 1), y = clamp(math.floor(rec2.cur.y), 0, N - 1) }
    end
    if type(rec2.view) == "table" and type(rec2.view.cx) == "number" and type(rec2.view.cy) == "number" then
      t.view = { cx = clamp(rec2.view.cx, 0, N), cy = clamp(rec2.view.cy, 0, N), zoom = rec2.view.zoom == 2 and 2 or 1 }
    end
    towns[k] = t
  end
  assert(#towns >= 1 and towns[1].land == realm.home, "Crown save has no capital town")
  for k = 2, #towns do share(towns[k].city, towns[1].city) end
  self.towns, self.rng, self.realm = towns, rng, realm
  self:look(clamp(math.floor(tonumber(data.at) or 1), 1, #towns))
  self.tool = (PAINT[data.tool] or D.PLACE[data.tool]) and data.tool or nil
  self.screen = data.screen == "world" and "world" or "city"
  local lesson = tonumber(data.lesson)
  self.lesson = (lesson and Lessons.STEPS[lesson]) and lesson or nil
  -- A save from before anything was kept out of sight opens whatever it has grown into without a word.
  self.known = {}
  if type(data.known) == "table" then
    for _, u in ipairs(D.UNLOCKS) do self.known[u.id] = data.known[u.id] == true or nil end
  end
  self.quiet = type(data.known) ~= "table"
end

-- Opens what the realm has grown into. Each thing opens once and stays open; the news waits its turn in self.news.
function G:reveal(quiet)
  local known, r = self.known, self.realm
  local people = self.towns[1].city.stat.pop
  local works, trade = 0, 0
  for _, t in ipairs(self.towns) do
    local n = t.city.stat.count
    works = works + n.quarry + n.mine + n.works
    trade = trade + n.exchange
  end
  local met = {
    governor = #self.towns > 1,
    policies = next(r.policy) ~= nil,
    deals = next(r.deals) ~= nil or trade > 0,
    smoke = works > 0,
  }
  for _, u in ipairs(D.UNLOCKS) do
    if not known[u.id] and (met[u.id] or (u.people and people >= u.people)) then
      known[u.id] = true
      if not quiet then self.news[#self.news + 1] = u.say end
    end
  end
end

function G:saveGame()
  self:keep()
  local towns = {}
  for k, t in ipairs(self.towns) do
    towns[k] = {
      land = t.land, world = t.world:pack(), city = sim.pack(t.city), governor = t.governor, cap = t.cap, effects = t.effects,
      cur = { x = t.cur.x, y = t.cur.y }, view = { cx = t.view.cx, cy = t.view.cy, zoom = t.view.zoom },
    }
  end
  rec.slot = self.slot
  rec.slots["s" .. self.slot] = { nation = self.realm.nations[Realm.ME].name, turn = self.capital.turn, people = self:countPeople() }
  save.store(RECORD, rec)
  save.store(SLOTS[self.slot], {
    version = D.VERSION,
    towns = towns,
    at = self.at,
    realm = Realm.pack(self.realm),
    screen = self.screen,
    rng = self.rng:getState(),
    tool = self.tool or "",
    lesson = self.lesson or 0,
    known = self.known,
  })
end

function G:start(resume)
  self.playing, self.setup, self.modal, self.pending, self.ff = false, nil, nil, nil, false
  self.staged, self.fought, self.closing = nil, nil, nil
  self.queue = {}
  local filled, last = 0, 1
  for k, name in ipairs(SLOTS) do
    if save.exists(name) then filled, last = filled + 1, k end
  end
  self.slot = 1
  if resume and filled == 1 then
    self:resume(last)
  elseif resume and filled > 1 then
    self.setup = setup.new(false, "continue", self:slots(), rec.slot)
  elseif filled > 0 then
    self.setup = setup.new(false, "new", self:slots(), rec.slot)
  else
    self.setup = setup.new(resume)
  end
end

-- Common to a new game and a continued one: everything that is not saved.
function G:enter()
  self.capital = self.towns[1].city
  self.drag, self.modal, self.toast, self.lastPick, self.pending = nil, nil, nil, nil, nil
  self.ff, self.staged, self.fought = false, nil, nil
  self.speedIx, self.clock, self.followT = 1, 0, 0
  self.done, self.queue = {}, {}
  self:refreshTowns()
  for _, t in ipairs(self.towns) do sim.survey(t.world, t.city) end
  self.news, self.revealT = {}, 1
  self:reveal(self.quiet)
  self.quiet = nil
  self:countPeople()
  self.goldCount = juice.counter(math.floor(self.capital.gold))
  self.popCount = juice.counter(self.city.stat.pop)
  view.dirty()
  map.build(self)
  self.playing = true
  -- A letter about a town, and offers from other nations, that were still unanswered when the game was left.
  self.queue[#self.queue + 1] = map.event(self)
  for _, p in ipairs(self.realm.inbox) do self.queue[#self.queue + 1] = map.ask(self, p) end
  self:nextModal()
end

-- Leaving in the middle of the battles of a turn settles them at once, so a turn is never resolved twice.
function G:suspend()
  if not self.playing then return end
  if self.pending then
    local m = self.modal
    if m and m.kind == "battle" then map.finishBattle(self, m) end
    -- A battle that was about to come on screen.
    if self.staged then Realm.autoBattle(self.realm, self.staged) end
    self.staged, self.fought = nil, nil
    for _, b in ipairs(self.pending) do
      local fight = Realm.battle(self.realm, b)
      if fight then Realm.autoBattle(self.realm, fight) end
    end
    self.pending, self.modal = nil, nil
    self:closeTurn(true)
  elseif self.closing then
    -- The battles are over and the turn was about to be closed.
    self.closing, self.modal = nil, nil
    self:closeTurn(true)
  end
  self:saveGame()
end

---------------------------------------------------------------- small helpers

function G:say(text)
  self.toast = { text = text, t = 2.6, life = 2.6 }
end

function G:deny(text)
  self:say(text)
  sfx.play("error")
end

function G:moveTo(x, y)
  x, y = clamp(x, 0, N - 1), clamp(y, 0, N - 1)
  local cur = self.cur
  if x == cur.x and y == cur.y then return false end
  cur.x, cur.y = x, y
  self.followT = 1.2
  if self.drag then self:plan() end
  return true
end

function G:zoomTo(z)
  if view.zoom == z then return end
  view.setZoom(z)
  self.followT = 1.2
  sfx.play("move", z == 1 and 1.2 or 0.8)
end

function G:shift(by)
  local ix = clamp(self.speedIx + by, 1, #D.SPEEDS)
  if ix == self.speedIx then return end
  self.speedIx = ix
  sfx.play("move", 0.8 + ix * 0.15)
end

-- Shows the next waiting panel (turn report, world news, an offer from a rival), or none.
function G:nextModal()
  self.modal = table.remove(self.queue, 1)
end

-- The two views change behind the closing scroll.
function G:toWorld()
  self.drag = nil
  app.wipe(function()
    self.screen, self.toast = "world", nil
  end)
end

function G:toTown()
  self.map.mode, self.map.from = nil, nil
  app.wipe(function()
    self.screen, self.toast = "city", nil
  end)
end

function G:inspect()
  self.modal = panels.inspect(self, self.cur.x, self.cur.y)
  sfx.play("select")
end

-- Called by the build list.
function G:choose(id)
  self.lastPick = id
  self.modal = nil
  if id == "ledger" then
    self.modal = panels.ledger()
  elseif id == "research" then
    self.modal = map.research(self)
  elseif id == "governor" then
    self.modal = map.governor(self)
  elseif id == "alerts" then
    self.modal = map.alerts(self)
  elseif id == "lessons" then
    if self.lesson then
      self.lesson = nil
      self:say("The lessons are put away.")
    else
      Lessons.start(self)
    end
  elseif id == "finish" then
    self:finishTurn()
  else
    self.tool = id
  end
end

---------------------------------------------------------------- painting and placing

-- Works out which tiles the held drag covers and what it would cost. Roads run in an L, everything else fills a box.
function G:plan()
  local d, w = self.drag, self.world
  local x0, y0 = d.x, d.y
  local x1 = clamp(self.cur.x, x0 - D.MAX_DRAG, x0 + D.MAX_DRAG)
  local y1 = clamp(self.cur.y, y0 - D.MAX_DRAG, y0 + D.MAX_DRAG)
  local tiles, cost, count, seen = {}, 0, 0, {}
  d.why, d.razes = nil, false
  local function consider(x, y)
    local i = World.idx(x, y)
    local price, why
    if d.tool == "road" then
      if w.road[i] == 1 then return end
      price, why = w:roadCost(i)
    elseif d.tool == "clear" then
      price, why = w:clearCost(i)
      local b = w.at[i]
      if price and b then
        if seen[b] then price = 0 else seen[b] = true end
        d.razes = true
      end
    else
      local z = ZONE[d.tool]
      if w.zone[i] == z then return end
      price, why = w:zoneCost(i, z)
    end
    if price then
      tiles[#tiles + 1] = { x = x, y = y, ok = true }
      cost, count = cost + price, count + 1
    elseif why then
      d.why = why
      if d.tool == "road" then tiles[#tiles + 1] = { x = x, y = y, ok = false } end
    end
  end
  if d.tool == "road" then
    for x = x0, x1, x1 >= x0 and 1 or -1 do consider(x, y0) end
    if y1 ~= y0 then
      local sy = y1 > y0 and 1 or -1
      for y = y0 + sy, y1, sy do consider(x1, y) end
    end
  else
    for y = math.min(y0, y1), math.max(y0, y1) do
      for x = math.min(x0, x1), math.max(x0, x1) do consider(x, y) end
    end
  end
  d.tiles, d.cost, d.count = tiles, cost, count
end

-- Carries out the planned drag, paying for each tile as it goes and stopping when the gold runs out.
function G:commit()
  local d, w, c = self.drag, self.world, self.city
  self.drag = nil
  local spent, changed = 0, 0
  for _, t in ipairs(d.tiles) do
    if t.ok then
      local i = World.idx(t.x, t.y)
      local price
      if d.tool == "road" then
        if w.road[i] == 0 then price = w:roadCost(i) end
      elseif d.tool == "clear" then
        price = w:clearCost(i)
      else
        local z = ZONE[d.tool]
        if w.zone[i] ~= z then price = w:zoneCost(i, z) end
      end
      if price and spent + price <= c.gold then
        if d.tool == "road" then
          w:setRoad(i)
        elseif d.tool == "clear" then
          w:clear(i)
        else
          w:setZone(i, ZONE[d.tool])
        end
        spent, changed = spent + price, changed + 1
      end
    end
  end
  if changed == 0 then
    self:deny("Nothing was changed")
    return
  end
  c.gold = c.gold - spent
  sim.survey(w, c)
  sfx.play(d.tool == "clear" and "bump" or "place")
  if spent > 0 then
    local sx, sy = view.toScreen(self.cur.x + 0.5, self.cur.y + 0.5)
    fx.popup("-" .. spent, sx, sy - 12, "sun")
  end
end

-- A is no longer held: cheap, harmless jobs happen at once, dear or destructive ones wait for a second press.
function G:letGo()
  local d = self.drag
  if d.count == 0 then
    self.drag = nil
    if d.why then self:deny(d.why) end
    return
  end
  if d.cost > self.city.gold then
    self.drag = nil
    self:deny("Not enough gold: that needs " .. d.cost)
    return
  end
  if d.cost > D.CONFIRM_COST or d.razes then
    d.state = "confirm"
    sfx.play("select")
  else
    self:commit()
  end
end

function G:place(kind)
  local def, w, c, cur = D.PLACE[kind], self.world, self.city, self.cur
  local ok, why = w:canPlace(kind, cur.x, cur.y)
  if not ok then return self:deny(why) end
  if c.gold < def.cost then return self:deny("Not enough gold: that needs " .. def.cost) end
  c.gold = c.gold - def.cost
  w:add(kind, cur.x, cur.y, def.ticks)
  sim.survey(w, c)
  sfx.play("place")
  local sx, sy = view.toScreen(cur.x + 0.5, cur.y + 0.5)
  fx.popup("-" .. def.cost, sx, sy - 12, "sun")
end

function G:press()
  local d = self.drag
  if d then
    if d.state == "confirm" then self:commit() end
    return
  end
  local tool = self.tool
  if not tool then return self:inspect() end
  if D.PLACE[tool] then return self:place(tool) end
  self.drag = { tool = tool, x = self.cur.x, y = self.cur.y, state = "drag" }
  self:plan()
end

function G:back()
  if self.drag then
    self.drag = nil
    sfx.play("back")
  elseif self.tool then
    self.tool = nil
    sfx.play("back")
  elseif self.overlay then
    self.overlay = nil
    sfx.play("back")
  end
end

-- What the map laid over the town says, for the slip under the top bar.
function G:overlayLine()
  local o = self.overlay and D.MAPS[self.overlay]
  if not o then return nil end
  local s = self.city.stat
  local pop = math.max(1, s.pop)
  local function pc(v) return math.floor(v * 100 + 0.5) .. "%" end
  if s.pop == 0 then return o.name .. ": no one lives here yet" end
  if o.id == "water" then return "Water: " .. pc(s.covered / pop) .. " of people have a well" end
  if o.id == "care" then return "Healers: " .. pc(s.nearCare / pop) .. " in reach, " .. pc(s.tended) .. " tended" end
  if o.id == "school" then return "Schools: " .. pc(s.nearSchool / pop) .. " in reach, " .. pc(s.taught) .. " taught" end
  if o.id == "smoke" then return "Smoke: " .. pc(s.smoked) .. " of people live in it" end
  if o.id == "value" then return "Land value: " .. pc(s.value) .. ". Townhouses need " .. pc(D.TOWNHOUSE_VALUE) end
  return "Watch: " .. pc(s.nearGuard / pop) .. " in reach, " .. pc(s.guarded) .. " guarded"
end

---------------------------------------------------------------- time

function G:tick(quiet)
  local done = self.done
  -- Every town lives through the same tick; only the one on screen is celebrated.
  for k, t in ipairs(self.towns) do
    sim.tick(t.world, t.city, self.rng, k == self.at and done or nil)
  end
  self:countPeople()
  local sounded = false
  for k = #done, 1, -1 do
    local b = done[k]
    done[k] = nil
    if not quiet then
      local sx, sy = view.toScreen(b.x + b.w / 2, b.y + b.h / 2)
      if sx > 0 and sx < retro.W and sy > 24 and sy < 220 then
        fx.burst(sx, sy - 6, b.kind == "farm" and "lime" or "sun", 8, 50, 120)
        if not sounded then
          sfx.play("pop", 0.9 + love.math.random() * 0.3)
          sounded = true
        end
      end
    end
  end
end

function G:finishTurn()
  self.drag = nil
  self.ff = true
end

-- The 60 ticks are done. The world turn follows: the orders the player gave, with each attack fought on screen,
-- then the rivals, and only then the report and the next turn.
function G:endTurn()
  self.ff, self.drag = false, nil
  self.speedIx, self.clock = 1, 0
  self.pending = Realm.open(self.realm, self.capital)
  self:nextBattle()
end

-- The first battle of a turn comes on behind the closing scroll, and the last one leaves the same way; the ones
-- between follow straight on.
function G:nextBattle()
  while #self.pending > 0 do
    local fight = Realm.battle(self.realm, table.remove(self.pending, 1))
    if fight then
      self.staged = fight
      local function show()
        self.staged = nil
        self.screen = "world"
        map.focus(self, fight.to)
        self.modal = map.battle(self, fight)
      end
      if self.fought then
        show()
      else
        self.fought = self.screen
        app.wipe(show)
      end
      return
    end
  end
  self.pending = nil
  local back = self.fought
  self.fought = nil
  if back then
    self.closing = true
    app.wipe(function()
      self.closing = nil
      self.screen = back
      self:closeTurn(false)
    end)
  else
    self:closeTurn(false)
  end
end

-- One report for the whole nation: the sums of every town's, with each town's warnings under its name.
local SUMS = { "pop0", "pop", "taxes", "upkeep", "exports", "grown", "eaten", "homes", "farms", "upgrades", "works", "trade" }
local function merge(reports, towns)
  if #reports == 1 then return reports[1] end
  local first = reports[1]
  local out = { turn = first.turn, year = first.year, gold0 = first.gold0, gold = first.gold, notes = {} }
  for _, key in ipairs(SUMS) do
    out[key] = 0
    for _, r in ipairs(reports) do out[key] = out[key] + r[key] end
  end
  for k, r in ipairs(reports) do
    for _, note in ipairs(r.notes) do
      if #out.notes < 3 then out.notes[#out.notes + 1] = towns[k].name .. ": " .. note end
    end
  end
  return out
end

function G:closeTurn(quiet)
  local realm, cap = self.realm, self.capital
  self:countPeople()
  local ledger = Realm.close(realm, cap)
  self:loseTowns()
  self:refreshTowns()   -- anything learned or traded this turn counts from the next
  local convoys = Gov.convoys(self.towns, function(a, b) return Realm.joined(realm, a.land, b.land) end)
  for _, line in ipairs(convoys) do Realm.say(realm, line, "night", true) end
  local reports = {}
  for k, t in ipairs(self.towns) do reports[k] = sim.finishTurn(t.world, t.city) end
  local report = merge(reports, self.towns)
  report.world = ledger
  -- Governors plan the turn to come.
  for _, t in ipairs(self.towns) do
    local did = Gov.run(t)
    if #did > 0 then Realm.say(realm, "The governor of " .. t.name .. " " .. table.concat(did, ", ") .. ".", "night", true) end
  end
  -- What weighed on a town wears off, and something new may happen.
  for _, t in ipairs(self.towns) do Events.pass(t) end
  if not realm.event then
    local e, town, line = Events.roll(self)
    if e then realm.event = { id = e.id, land = town.land, line = line } end
  end
  self:refreshTowns()
  self:countPeople()
  local earned = Goals.check(self)
  for _, goal in ipairs(earned) do
    Realm.say(realm, (goal.victory and "Victory: " or "Milestone: ") .. goal.name .. ".", "sun", true)
  end
  report.gold = math.floor(cap.gold)
  local best = 0
  for _, t in ipairs(self.towns) do best = math.max(best, t.city.stat.pop) end
  if best > rec.best then
    rec.best = best
    save.store(RECORD, rec)
  end
  self:saveGame()
  if quiet then return end
  self.queue = { panels.report(report) }
  self.queue[#self.queue + 1] = map.news(self)
  if ledger.era then self.queue[#self.queue + 1] = map.era(self, ledger.era) end
  for _, goal in ipairs(earned) do self.queue[#self.queue + 1] = map.milestone(self, goal) end
  self.queue[#self.queue + 1] = map.event(self)
  for _, p in ipairs(realm.inbox) do self.queue[#self.queue + 1] = map.ask(self, p) end
  self:nextModal()
  sfx.play("clear")
end

---------------------------------------------------------------- input

function G:action(a)
  if self.setup then return setup.action(self, a) end
  if self.ff then return end
  if self.modal then
    panels.action(self, a)
    return
  end
  if self.screen == "world" then return map.action(self, a) end
  local step = STEP[a]
  if step then
    if self.drag and self.drag.state == "confirm" then return end
    local cur = self.cur
    if self:moveTo(cur.x + step[1], cur.y + step[2]) then cur.fx, cur.fy, cur.free = cur.x + 0.5, cur.y + 0.5, 0 end
  elseif a == "a" then
    self:press()
  elseif a == "b" then
    self:back()
  elseif a == "x" then
    self.drag = nil
    self.modal = panels.catalog(self)
    sfx.play("select")
  elseif a == "y" then
    -- The maps of reach, one after another, then none.
    self.drag = nil
    local k = (self.overlay or 0) + 1
    while D.MAPS[k] and D.MAPS[k].lock and not self.known[D.MAPS[k].lock] do k = k + 1 end
    self.overlay = k <= #D.MAPS and k or nil
    sfx.play("card", self.overlay and 1 or 0.8)
  elseif a == "l" then
    self:zoomTo(2)
  elseif a == "r" then
    self:zoomTo(1)
  elseif a == "l2" then
    self:shift(-1)
  elseif a == "r2" then
    self:shift(1)
  elseif a == "select" then
    self:toWorld()
  end
end

function G:update(dt)
  if self.setup then return setup.update(self, dt) end
  local c = self.city
  self.goldCount:update(dt, math.floor(c.gold))
  self.popCount:update(dt, c.stat.pop)
  if self.toast then
    self.toast.t = self.toast.t - dt
    if self.toast.t <= 0 then self.toast = nil end
  end
  if self.lesson and not self.ff then Lessons.update(self) end
  if self.screen == "city" then life.update(self, dt) end
  if not self.ff then
    self.revealT = (self.revealT or 0) - dt
    if self.revealT <= 0 then
      self.revealT = 1
      self:reveal()
    end
    if self.news[1] and not self.toast and not self.modal then
      self:say(table.remove(self.news, 1))
      sfx.play("win", 1.2)
    end
  end

  if self.ff then
    for _ = 1, D.FF_PER_FRAME do
      if c.tick < D.TURN_TICKS then self:tick(true) end
    end
    if c.tick >= D.TURN_TICKS then self:endTurn() end
    return
  end
  if self.modal then
    panels.update(self, dt)
    return
  end
  if self.screen == "world" then return map.update(self, dt) end

  -- The right stick moves the view.
  local lx, ly = input.stick("right")
  if lx ~= 0 or ly ~= 0 then
    view.pan(lx * D.PAN_SPEED * dt, ly * D.PAN_SPEED * dt)
    self.followT = 0
  end

  local d, cur = self.drag, self.cur
  local rx, ry = input.stick("left")
  if (rx ~= 0 or ry ~= 0) and not (d and d.state == "confirm") then
    -- The left stick moves a free pointer across the screen, and the tile under it is the one picked.
    cur.free, self.followT = 1.5, 1.2
    local tw, th = view.tile()
    local u = rx * D.CURSOR_SPEED * dt / (tw / 2)
    local v = ry * D.CURSOR_SPEED * 0.5 * dt / (th / 2)
    cur.fx = clamp(cur.fx + (u + v) / 2, 0, N - 0.01)
    cur.fy = clamp(cur.fy + (v - u) / 2, 0, N - 0.01)
    self:moveTo(math.floor(cur.fx), math.floor(cur.fy))
  elseif (cur.free or 0) > 0 then
    cur.free = cur.free - dt
  end
  -- The ring glides to the picked tile rather than jumping there.
  if not cur.sx or math.abs(cur.x - cur.sx) + math.abs(cur.y - cur.sy) > 6 then cur.sx, cur.sy = cur.x, cur.y end
  local glide = math.min(1, dt * 24)
  cur.sx, cur.sy = cur.sx + (cur.x - cur.sx) * glide, cur.sy + (cur.y - cur.sy) * glide
  if self.followT > 0 then
    self.followT = self.followT - dt
    view.follow(cur.x, cur.y, dt)
  end

  d = self.drag
  if d and d.state == "drag" and not input.down("a") then self:letGo() end

  local speed = D.SPEEDS[self.speedIx]
  if speed > 0 then
    self.clock = self.clock + dt * speed
    local ran = 0
    while self.clock >= 1 and ran < 4 do
      self.clock = self.clock - 1
      ran = ran + 1
      self:tick(false)
      if c.tick >= D.TURN_TICKS then
        self:endTurn()
        break
      end
    end
  end
end

---------------------------------------------------------------- drawing

function G:drawOverlays()
  local w, cur, tool, d = self.world, self.cur, self.tool, self.drag
  local t = love.timer.getTime()
  local pulse = 0.5 + 0.2 * math.sin(t * 6)
  local o = self.overlay and D.MAPS[self.overlay]
  if o then
    -- The ground in reach is washed pale; homes show green in reach and red out of it; the buildings that give it ring.
    -- Smoke is the other way about: red in it. Land value colours homes and empty housing plots by what they are worth.
    local map = w.reach[o.id]
    local function worth(i)
      local v = w:value(i)
      return v >= D.TOWNHOUSE_VALUE and "lime" or v >= 0.4 and "sun" or "red"
    end
    for i = 1, D.N * D.N do
      if not w.at[i] then
        if map and map[i] > 0 then
          local x, y = World.xy(i)
          view.tint(x, y, o.bad and "bark" or "white", o.bad and 0.3 or 0.16)
        elseif o.value and w.zone[i] == D.RES then
          local x, y = World.xy(i)
          view.tint(x, y, worth(i), 0.35)
        end
      end
    end
    for _, b in ipairs(w.list) do
      if b.kind == "house" and b.level >= 1 then
        local i = World.idx(b.x, b.y)
        if o.value then
          view.tint(b.x, b.y, worth(i), 0.55)
        else
          local ok = (map[i] > 0) ~= (o.bad == true)
          view.tint(b.x, b.y, ok and "lime" or "red", ok and 0.5 or 0.5 + 0.25 * math.sin(t * 5))
        end
      elseif D.REACH[b.kind] == o.id and b.level >= 1 then
        for dy = 0, b.h - 1 do
          for dx = 0, b.w - 1 do view.tint(b.x + dx, b.y + dy, "sun", 0.55) end
        end
      end
    end
  end
  if d then
    for _, tile in ipairs(d.tiles) do
      view.tint(tile.x, tile.y, tile.ok and PAINT[d.tool] or "red", tile.ok and pulse or 0.6)
    end
  elseif tool and D.PLACE[tool] then
    local def = D.PLACE[tool]
    if def.radius then
      for dy = -def.radius, def.radius do
        for dx = -def.radius, def.radius do
          local x, y = cur.x + dx, cur.y + dy
          if dx * dx + dy * dy <= def.radius * def.radius and World.inside(x, y) then view.tint(x, y, "ice", 0.22) end
        end
      end
    end
    local ok = w:canPlace(tool, cur.x, cur.y) and self.city.gold >= def.cost
    for dy = 0, def.h - 1 do
      for dx = 0, def.w - 1 do
        if World.inside(cur.x + dx, cur.y + dy) then view.tint(cur.x + dx, cur.y + dy, ok and "lime" or "red", 0.5) end
      end
    end
    view.ghost(tool, cur.x, cur.y, 0.8, ok and { 1, 1, 1 } or { 1, 0.5, 0.5 })
  end
  -- What a running lesson points at: a glow on the tiles and a bobbing mark over the first.
  if self.lesson and self.at == 1 and not d and not o then
    for k, m in ipairs(Lessons.marks(self)) do
      view.tint(m.x, m.y, "sun", 0.3 + 0.2 * math.sin(t * 5 + k))
      if k == 1 then
        local mx, my = view.toScreen(m.x, m.y)
        retro.text("~", mx - 3, my - 16 + math.sin(t * 4) * 3, { c = "white", shadow = true })
      end
    end
  end
  local rx, ry = cur.sx or cur.x, cur.sy or cur.y
  view.ring(rx, ry, "white", 0.7 + 0.3 * math.sin(t * 6))
  if (cur.free or 0) > 0 then
    -- The free pointer, tip on the exact spot.
    local px, py = view.toScreen(cur.fx, cur.fy)
    view.plain("i_point", math.floor(px), math.floor(py), math.min(1, cur.free * 3))
  else
    local sx, sy = view.toScreen(rx, ry)
    retro.text("~", sx - 3, sy - 11 + math.sin(t * 5) * 1.5, { c = "sun", shadow = true })
  end
end

function G:draw()
  if self.setup then return setup.draw(self) end
  local world = self.screen == "world"
  if world then
    map.draw(self)
  else
    retro.gradient(0, 0, retro.W, retro.H, "navy", "night", 0.5)
    view.drawMap(self.world, self.city)
    view.drawGlints(self.world)
    life.draw(self)
    self:drawOverlays()
    -- The slip hangs from behind the top bar, so it is drawn first.
    if not self.ff and not self.modal then hud.drawBanner(self, not self.drag and (self:overlayLine() or hud.tip(self)) or nil) end
    hud.drawTop(self)
    hud.drawBottom(self)
  end
  if self.ff then
    hud.drawFinishing(self)
  elseif self.modal then
    panels.draw(self)
  end
end

-- A floating two-by-two chunk of land for the title screen. things: { sprite, x, y } back to front.
local function island(cx, top, things)
  retro.color("brown")
  love.graphics.polygon("fill", cx - 32, top + 16, cx, top + 32, cx, top + 44, cx - 32, top + 26)
  retro.color("bark")
  love.graphics.polygon("fill", cx, top + 32, cx + 32, top + 16, cx + 32, top + 26, cx, top + 44)
  for d = 0, 2 do
    for x = math.max(0, d - 1), math.min(d, 1) do
      local y = d - x
      view.plain("grass" .. ((x + y) % 3 + 1), cx + (x - y) * 16 - 16, top + (x + y) * 8)
    end
  end
  for _, thing in ipairs(things) do
    local w, h = view.size(thing[1])
    view.plain(thing[1], cx + (thing[2] - thing[3]) * 16 - w / 2, top + (thing[2] + thing[3]) * 8 + 17 - h)
  end
end

local LEFT_ISLAND = { { "hall", 1, 1 } }
local RIGHT_ISLAND = { { "tree1", 0, 0 }, { "hut", 1, 0 }, { "cottage", 0, 1 }, { "well", 1, 1 } }
local SMALL_ISLAND = { { "tree2", 0, 0 }, { "tree1", 1, 0 }, { "house", 1, 1 } }

function G:drawTitle()
  retro.gradient(0, 0, retro.W, retro.H, "navy", "blue", 0.55)
  ambient.clouds(5, 24, 200, 5, "ice", "slate", 0.35, 6)
  ambient.sparkles(8, 0, 0, retro.W, 110, "sun")
  local t = love.timer.getTime()
  island(38, math.floor(150 + math.sin(t * 1.1) * 3), LEFT_ISLAND)
  island(282, math.floor(156 + math.sin(t * 1.3 + 2) * 3), RIGHT_ISLAND)
  island(288, math.floor(78 + math.sin(t * 0.9 + 4) * 2), SMALL_ISLAND)
end

return G
