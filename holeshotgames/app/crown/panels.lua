-- The town's dialogs: build list, town ledger, tile notes and the end-of-turn report. Time stands still while one
-- is open. Each is a parchment sheet from crown.paper; the world screen's dialogs live in crown.map.
local retro = require("lib.retro")
local ui = require("lib.ui")
local sfx = require("lib.sfx")
local input = require("lib.input")
local D = require("crown.data")
local World = require("crown.world")
local sim = require("crown.sim")
local view = require("crown.view")
local hud = require("crown.hud")
local paper = require("crown.paper")
local Lessons = require("crown.lessons")

local P = {}

-- crown.map is loaded on first use because it needs this module's friends.
local function map()
  return require("crown.map")
end

local stickDir, stickT = nil, 0
local floor = math.floor

local function round(v)
  return floor(v + 0.5)
end

local function signed(v)
  v = round(v)
  return (v >= 0 and "+" or "") .. v
end

local function percent(v)
  return round(v * 100) .. "%"
end

local function close(game)
  game.modal = nil
  sfx.play("back")
end

---------------------------------------------------------------- build list

-- The tools on the tray's tab that the realm has grown into.
local function fill(game, m)
  m.list = {}
  for _, t in ipairs(D.TRAY[m.tab]) do
    if not t.lock or game.known[t.lock] then m.list[#m.list + 1] = t end
  end
  m.sel = math.max(1, math.min(m.sel, #m.list))
end

function P.catalog(game)
  -- Opens on the tool a running lesson asks for, or else on the one picked last.
  local step = game.lesson and Lessons.STEPS[game.lesson]
  local tool = D.TOOL[step and step.tool or game.lastPick or "road"]
  local m = { kind = "catalog", tab = tool and tool.tab or 1, sel = 1, t = 0, hop = 0 }
  fill(game, m)
  for k, t in ipairs(m.list) do
    if t == tool then m.sel = k end
  end
  return m
end

local COLS, CELL_W, CELL_H = 6, 40, 46

-- The picture for a tool in the tray: the full-size sprite where one fits the cell, else its small one.
local trayArt = {}
local function art(tool)
  local name = trayArt[tool.id]
  if not name then
    name = tool.big or tool.icon
    local big = name:match("^o_(.+)$")
    if big and not tool.half then
      local bw, bh = view.size(big)
      if bw <= CELL_W - 4 and bh <= 32 then name = big end
    end
    trayArt[tool.id] = name
  end
  return name
end

-- L1 and R1 turn the tabs; the D-pad walks the pictures.
local function catalogAction(game, m, a)
  local n = #m.list
  local to
  if a == "l" or a == "r" then
    m.tab = (m.tab + (a == "l" and -2 or 0)) % #D.TABS + 1
    fill(game, m)
    m.hop = 1
    sfx.play("card", 1.15)
  elseif a == "left" or a == "right" then
    to = (m.sel + (a == "left" and -2 or 0)) % n + 1
  elseif a == "up" then
    if m.sel > COLS then to = m.sel - COLS end
  elseif a == "down" then
    if m.sel <= COLS and n > COLS then to = math.min(n, m.sel + COLS) end
  elseif a == "a" then
    sfx.play("place")
    game:choose(m.list[m.sel].id)
  elseif a == "b" or a == "x" then
    close(game)
  end
  if to and to ~= m.sel then
    m.sel, m.hop = to, 1
    sfx.play("card")
  end
end

local function catalogDraw(game, m)
  m.hop = math.max(0, (m.hop or 0) - love.timer.getDelta() * 7)
  local list = m.list
  local gold = game.city.gold
  local x, w = 28, 264
  local h = 33 + 15 + 2 * CELL_H + 8 + 12 + 30 + 18
  local y = floor((retro.H - h) / 2) + 1
  local y0 = paper.open(x, y, w, h, m.t, "Build")
  for k, name in ipairs(D.TABS) do
    local cx = x + w / 2 + (k - 2) * 78
    retro.text(name, cx, y0 - 3, { c = k == m.tab and paper.wax or paper.faded, align = "center" })
    if k == m.tab then paper.line(cx - retro.width(name) / 2, y0 + 7, retro.width(name)) end
  end
  local gx, gy = x + 12, y0 + 15
  for k, tool in ipairs(list) do
    local cx, cy = gx + (k - 1) % COLS * CELL_W, gy + floor((k - 1) / COLS) * CELL_H
    local on = k == m.sel
    local lift = 0
    if on then
      retro.rect(cx, cy, CELL_W - 2, CELL_H - 2, "sun", 0.4)
      retro.rect(cx, cy + CELL_H - 3, CELL_W - 2, 1, "bark", 0.7)
      lift = 1 + floor(m.hop * 3 + 0.5)
    end
    local name = art(tool)
    local iw, ih = view.size(name)
    view.plain(name, cx + floor((CELL_W - 2 - iw) / 2), cy + 33 - ih - lift)
    local dear = tool.price and tool.price > gold
    retro.text(tool.short, cx + (CELL_W - 2) / 2, cy + 34, { c = on and paper.wax or dear and paper.bad or paper.ink, align = "center" })
  end
  local tool = list[m.sel]
  local ty = gy + 2 * CELL_H + 6
  paper.line(x + 10, ty - 4, w - 20)
  retro.text(tool.name, x + 12, ty, { c = paper.wax })
  if tool.price then
    retro.text(tool.price .. " gold" .. (tool.per and " a tile" or ""), x + w - 12, ty, { c = tool.price > gold and paper.bad or paper.faded, align = "right" })
  end
  for k, line in ipairs(retro.wrap(tool.text, w - 24)) do
    if k <= 3 then retro.text(line, x + 12, ty + 2 + k * 10, { c = paper.ink }) end
  end
  hud.hints({ { "L1", "" }, { "R1", "Tab" }, { "A", "Choose" }, { "B", "Back" } }, x + w - 12, y + h - 14, "right", paper.ink)
  paper.close()
end

---------------------------------------------------------------- town ledger

function P.ledger()
  return { kind = "ledger", t = 0 }
end

-- Which of the three tax steps the town is on.
local function taxLevel(c)
  for k, level in ipairs(D.TAX_LEVELS) do
    if level.rate == c.tax then return k end
  end
  return 2
end

local function ledgerAction(game, m, a)
  local c = game.city
  local first = (m.page or 1) == 1
  if first and (a == "left" or a == "right") then
    local k = taxLevel(c) + (a == "left" and -1 or 1)
    if D.TAX_LEVELS[k] then
      c.tax = D.TAX_LEVELS[k].rate
      sim.survey(game.world, c)
      sfx.play("move")
    else
      sfx.play("error")
    end
  elseif a == "a" or a == "y" then
    -- The other page.
    m.page = (m.page or 1) % 4 + 1
    m.t = 0.2
    sfx.play("card")
  elseif a == "b" or a == "x" then
    close(game)
  end
end

local WORKS = { "camp", "quarry", "mine", "works", "shop", "store" }

-- The second page: what is in the stores, what comes and goes each turn, and the works that make it.
local function storesDraw(game, m)
  local c, s = game.city, game.city.stat
  local x, y, w, h = 36, 16, 248, 208
  local ly = paper.open(x, y, w, h, m.t, "Town Stores")
  local turn = D.TURN_TICKS
  retro.text("In store", x + 136, ly - 3, { c = paper.faded, align = "right" })
  retro.text("A turn", x + w - 14, ly - 3, { c = paper.faded, align = "right" })
  ly = ly + 9
  for _, g in ipairs(D.GOODS) do
    local def = D.GOOD[g]
    view.plain(def.icon, x + 14, ly - 1)
    retro.text(def.name, x + 28, ly, { c = paper.ink })
    retro.text(floor(c.stock[g]) .. " of " .. s.hold, x + 136, ly, { c = c.stock[g] >= s.hold and paper.note or paper.ink, align = "right" })
    local net = (s.made[g] - s.used[g]) * turn
    retro.text("+" .. round(s.made[g] * turn) .. " -" .. round(s.used[g] * turn), x + w - 14, ly, { c = net < -0.5 and paper.bad or paper.ink, align = "right" })
    ly = ly + 12
  end
  ly = ly + 3
  paper.line(x + 12, ly - 3, w - 24)
  local col = 0
  for _, kind in ipairs(WORKS) do
    local n = s.count[kind]
    local cx = x + 14 + col * 112
    retro.text(D.BUILD[kind].name, cx, ly, { c = paper.faded })
    retro.text(tostring(n) .. (s.pending[kind] > 0 and (" +" .. s.pending[kind]) or ""), cx + 96, ly, { c = paper.ink, align = "right" })
    col = col + 1
    if col == 2 then col, ly = 0, ly + 11 end
  end
  ly = ly + 3
  paper.line(x + 12, ly - 3, w - 24)
  local function row(label, value, bad)
    retro.text(label, x + 14, ly, { c = paper.faded })
    retro.text(value, x + w - 14, ly, { c = bad and paper.bad or paper.ink, align = "right" })
    ly = ly + 11
  end
  row("Works and shops staffed", percent(s.labor), s.otherJobs > 0 and s.labor < 0.6)
  row("Hands to spare", tostring(floor(s.spare)))
  row("Shops meet", percent(s.waresScore) .. " of what people want", s.count.shop > 0 and s.waresScore < 0.5)
  local note = "A cottage takes " .. D.HOUSE_NEEDS.timber .. " timber and " .. D.HOUSE_NEEDS.stone .. " stone to grow into a house."
  if s.short then note = "The workshops are short of timber or ore." end
  for k, part in ipairs(retro.wrap(note, w - 28)) do
    if k <= 2 then retro.text(part, x + 14, ly + 2 + (k - 1) * 10, { c = s.short and paper.bad or paper.faded }) end
  end
  hud.hints({ { "A", "Services" }, { "B", "Back" } }, x + w - 12, y + h - 14, "right", paper.ink)
  paper.close()
end

-- The third page: every service the town has and what it gives just now.
-- The second page: how well the town lives, and what that changes.
local function lifeDraw(game, m)
  local c, s = game.city, game.city.stat
  local x, y, w, h = 36, 10, 248, 220
  local ly = paper.open(x, y, w, h, m.t, "Town Life")
  local function row(label, value, color, lead)
    retro.text(label, x + 14, ly, { c = lead and paper.ink or paper.faded })
    retro.text(value, x + w - 14, ly, { c = color or paper.ink, align = "right" })
    ly = ly + 10
  end
  local function grade(v)
    return v < 0.5 and paper.bad or v >= 0.8 and paper.good or paper.ink
  end
  local pop = math.max(1, s.pop)
  local turn = D.TURN_TICKS
  row("Health", percent(s.health), grade(s.health), true)
  row("  Well water in reach", percent(s.waterScore))
  row("  A healer in reach", percent(s.nearCare / pop))
  row("  Tended by the healers", percent(s.tended))
  row("  Living in smoke", percent(s.smoked), s.smoked >= 0.1 and paper.bad or nil)
  row("  Fit for work", percent(1 - D.HEALTH_WORK * (1 - s.health)))
  ly = ly + 4
  paper.line(x + 12, ly - 3, w - 24)
  row("Schooling", percent(s.learning), grade(s.learning), true)
  row("  A school in reach", percent(s.nearSchool / pop))
  row("  Workshops make", "+" .. round(D.LEARN_WORKS * s.learning * 100) .. "%")
  ly = ly + 4
  paper.line(x + 12, ly - 3, w - 24)
  row("Safety", percent(s.safety), grade(s.safety), true)
  row("  The watch in reach", percent(s.nearGuard / pop))
  row("  Guarded", percent(s.guarded))
  row("  Lost to thieves", "-" .. round(s.theft * turn) .. " gold a turn", s.theft * turn >= 1 and paper.bad or nil)
  ly = ly + 4
  paper.line(x + 12, ly - 3, w - 24)
  row("Land value", percent(s.value), grade(s.value), true)
  row("  Taxes for it", signed(round(D.VALUE_TAX * (s.value - 0.5) * 100)) .. "%")
  hud.hints({ { "A", "Stores" }, { "B", "Back" } }, x + w - 12, y + h - 14, "right", paper.ink)
  paper.close()
end

local function servicesDraw(game, m)
  local c, s = game.city, game.city.stat
  local x, y, w, h = 36, 10, 248, 220
  local ly = paper.open(x, y, w, h, m.t, "Town Services")
  local turn = D.TURN_TICKS
  local function gives(kind)
    local def = D.BUILD[kind]
    if kind == "school" then return "+" .. round(s.study) .. " study a turn" end
    if kind == "healer" then return percent(s.tended) .. " tended" end
    if kind == "watch" then return percent(s.guarded) .. " guarded" end
    if kind == "barracks" then return "+" .. s.muster .. " to the army's size" end
    if kind == "exchange" then return "surplus sells x" .. string.format("%.1f", s.lift) end
    if kind == "monument" then return "+" .. round(s.pride * 100) .. " mood" end
    return "+" .. round(s.fish * turn) .. " food a turn"
  end
  for _, kind in ipairs(D.SERVICES_LIST) do
    local def = D.BUILD[kind]
    local n = s.count[kind]
    local have = n > 0
    retro.text(def.name, x + 14, ly, { c = have and paper.ink or paper.faded })
    retro.text(tostring(n) .. (s.pending[kind] > 0 and (" +" .. s.pending[kind]) or ""), x + 92, ly, { c = have and paper.ink or paper.faded, align = "right" })
    retro.text(have and gives(kind) or "none", x + w - 14, ly, { c = have and paper.ink or paper.faded, align = "right" })
    ly = ly + 11
    if have and def.uses then
      local short = s.supply[kind] < 0.95
      local good = D.GOOD[def.uses[1]].name:lower()
      retro.text(short and ("  short of " .. good .. ": half strength") or ("  takes " .. (n * def.uses[2]) .. " " .. good .. " a turn"), x + 14, ly,
        { c = short and paper.bad or paper.faded })
      ly = ly + 11
    end
  end
  ly = ly + 3
  paper.line(x + 12, ly - 3, w - 24)
  local upkeep = 0
  for _, kind in ipairs(D.SERVICES_LIST) do upkeep = upkeep + s.count[kind] * D.BUILD[kind].upkeep end
  if ly <= y + h - 40 then
    retro.text("Their upkeep", x + 14, ly, { c = paper.faded })
    retro.text(upkeep > 0 and ("-" .. upkeep .. " gold a turn") or "none", x + w - 14, ly, { c = paper.ink, align = "right" })
    ly = ly + 11
  end
  if ly <= y + h - 40 and s.otherJobs > 0 and s.labor < 0.95 then
    retro.text("Only " .. percent(s.labor) .. " staffed: they give less.", x + 14, ly, { c = paper.bad })
  end
  hud.hints({ { "A", "Ledger" }, { "B", "Back" } }, x + w - 12, y + h - 14, "right", paper.ink)
  paper.close()
end

local function ledgerDraw(game, m)
  if m.page == 2 then return lifeDraw(game, m) end
  if m.page == 3 then return storesDraw(game, m) end
  if m.page == 4 then return servicesDraw(game, m) end
  local c, s = game.city, game.city.stat
  local x, y, w, h = 36, 10, 248, 220
  local ly = paper.open(x, y, w, h, m.t, "Town Ledger")
  local function row(label, value, bad)
    retro.text(label, x + 14, ly, { c = paper.faded })
    retro.text(value, x + w - 14, ly, { c = bad and paper.bad or paper.ink, align = "right" })
    ly = ly + 10
  end
  local parts = { sim.taxParts(c) }
  local turn = D.TURN_TICKS
  row("People", s.pop .. " of " .. s.cap .. " beds")
  row("At work", s.employed .. " of " .. s.workforce .. " (" .. s.jobs .. " jobs)", s.employed < s.workforce)
  row("Food stored", floor(c.food) .. " of " .. s.storage)
  local net = (s.grown - s.need) * turn
  row("Food a turn", "+" .. round(s.grown * turn) .. " -" .. round(s.need * turn) .. " = " .. signed(net), net < 0)
  row("Taxes a turn", "+" .. round((s.taxes > 0 and s.taxes or (parts[1] + parts[2] + parts[3]) * (1 + c.bonus.tax)) * turn) .. " gold")
  row("Upkeep a turn", "-" .. round(s.upkeep) .. " gold")
  ly = ly + 4
  paper.line(x + 12, ly - 3, w - 24)
  row("Mood", percent(c.happy) .. ", heading for " .. percent(s.target), c.happy < 0.45)
  row("  Work for all", percent(s.jobScore))
  row("  Well water", percent(s.waterScore))
  row("  Enough food", percent(s.fed))
  row("  Light taxes", percent(s.taxScore))
  row("  Wares in the shops", percent(s.waresScore))
  row("  Health, schools, safety", percent((D.MOOD.health * s.health + D.MOOD.learning * s.learning + D.MOOD.safety * s.safety)
    / (D.MOOD.health + D.MOOD.learning + D.MOOD.safety)))
  ly = ly + 4
  paper.line(x + 12, ly - 3, w - 24)
  local nudge = math.sin(love.timer.getTime() * 5) * 1.5
  -- One tax setting: left and right step it, and the line under says what the step costs.
  local k = taxLevel(c)
  local level = D.TAX_LEVELS[k]
  retro.text("Taxes", x + 14, ly + 1, { c = paper.wax })
  retro.text("<", x + 58 - nudge, ly + 1, { c = k > 1 and paper.wax or paper.faded })
  retro.text(level.name, x + 82, ly + 1, { c = paper.ink, align = "center" })
  retro.text(">", x + 102 + nudge, ly + 1, { c = k < #D.TAX_LEVELS and paper.wax or paper.faded })
  retro.text("+" .. round((parts[1] + parts[2] + parts[3]) * (1 + c.bonus.tax) * turn) .. " gold a turn", x + w - 14, ly + 1,
    { c = paper.ink, align = "right" })
  retro.text(level.text, x + 14, ly + 13, { c = paper.note or paper.faded })
  hud.hints({ { "A", "Life" }, { "B", "Back" } }, x + w - 12, y + h - 14, "right", paper.ink)
  paper.close()
end

---------------------------------------------------------------- tile notes

function P.inspect(game, x, y)
  local w, c, s = game.world, game.city, game.city.stat
  local i = World.idx(x, y)
  local b = w.at[i]
  local lines = {}
  local function add(text, color)
    lines[#lines + 1] = { text, color or "cream" }
  end
  local soil = "Soil x" .. string.format("%.1f", w:fertility(i))
  if b and b.level == 0 then
    add("Being built: " .. b.build .. " ticks to go.")
  elseif b and b.kind == "house" then
    local home = D.HOUSE[b.level]
    local watered = w.cover[i] > 0
    add("Residents: " .. b.pop .. " of " .. home.cap)
    add(watered and "Has well water." or "No well in reach.", watered and "lime" or "coral")
    if s.pop >= 40 then
      local out = {}
      if w.reach.care[i] == 0 then out[#out + 1] = "healer" end
      if w.reach.school[i] == 0 then out[#out + 1] = "school" end
      if w.reach.guard[i] == 0 then out[#out + 1] = "watch" end
      if #out == 0 then
        add("A healer, a school and the watch are in reach.", "lime")
      else
        add("Out of reach: " .. table.concat(out, ", ") .. ".", "sun")
      end
    end
    local worth, smoky = w:value(i), w.reach.smoke[i] > 0
    add("Land value " .. percent(worth) .. (smoky and ", in smoke." or "."), smoky and "coral" or worth >= D.TOWNHOUSE_VALUE and "lime" or nil)
    if b.build > 0 then
      add("Growing: " .. b.build .. " ticks to go.", "sun")
    elseif b.level < #D.HOUSE then
      if not watered then
        add("Needs a well nearby to grow.", "sun")
      elseif b.pop < home.cap then
        add("Grows once it is full.", "sun")
      elseif c.happy < D.UPGRADE_HAPPY[b.level] then
        add("Needs a happier town to grow: " .. percent(D.UPGRADE_HAPPY[b.level]) .. ".", "sun")
      elseif b.level == 2 and (c.stock.timber < D.HOUSE_NEEDS.timber or c.stock.stone < D.HOUSE_NEEDS.stone) then
        add("Needs " .. D.HOUSE_NEEDS.timber .. " timber and " .. D.HOUSE_NEEDS.stone .. " stone in the stores to grow.", "sun")
      elseif b.level == 3 and worth < D.TOWNHOUSE_VALUE then
        add("Needs land value " .. percent(D.TOWNHOUSE_VALUE) .. " to grow into a townhouse.", "sun")
      elseif b.level == 3 and (c.stock.stone < D.TOWNHOUSE_NEEDS.stone or c.stock.wares < D.TOWNHOUSE_NEEDS.wares) then
        add("Needs " .. D.TOWNHOUSE_NEEDS.stone .. " stone and " .. D.TOWNHOUSE_NEEDS.wares .. " wares in the stores to grow.", "sun")
      else
        add("Ready to grow.", "lime")
      end
    end
  elseif b and b.kind == "farm" then
    add(soil .. ". Work for " .. D.BUILD.farm.jobs .. ".")
    add("Fields are " .. percent(s.farmLabor) .. " staffed.", s.farmLabor < 0.95 and "sun" or "lime")
  elseif b and b.kind == "hall" then
    add("The heart of town. Roads must lead here.")
    add("Work for " .. D.BUILD.hall.jobs .. ". Stores " .. D.BUILD.hall.storage .. " food.")
  elseif b and b.kind == "well" then
    add("Waters homes within " .. D.BUILD.well.radius .. " tiles.")
    add("Upkeep " .. D.BUILD.well.upkeep .. " gold a turn.")
  elseif b and b.kind == "granary" then
    add("Stores " .. D.BUILD.granary.storage .. " food. Work for " .. D.BUILD.granary.jobs .. ".")
    add("Upkeep " .. D.BUILD.granary.upkeep .. " gold a turn.")
  elseif b and b.kind == "school" then
    add("Teaches " .. D.BUILD.school.serves .. " people within " .. D.BUILD.school.radius .. " tiles. " .. round(s.study) .. " study a turn.")
    add("Upkeep " .. D.BUILD.school.upkeep .. " gold a turn. Work for " .. D.BUILD.school.jobs .. ".")
  elseif b and b.kind == "healer" then
    add("Tends " .. D.BUILD.healer.serves .. " people within " .. D.BUILD.healer.radius .. " tiles.")
    add(percent(s.tended) .. " of the town is tended.", s.tended < 0.95 and "sun" or "lime")
    add("Upkeep " .. D.BUILD.healer.upkeep .. " gold a turn. Work for " .. D.BUILD.healer.jobs .. ".")
  elseif b and b.kind == "watch" then
    add("Guards " .. D.BUILD.watch.guards .. " people within " .. D.BUILD.watch.radius .. " tiles.")
    add(percent(s.guarded) .. " of the town is guarded.", s.guarded < 0.95 and "sun" or "lime")
    add("Upkeep " .. D.BUILD.watch.upkeep .. " gold a turn. Work for " .. D.BUILD.watch.jobs .. ".")
  elseif b and b.kind == "barracks" then
    add("The army may be " .. s.muster .. " larger. Guards " .. D.BUILD.barracks.guards .. " people.")
    add("Upkeep " .. D.BUILD.barracks.upkeep .. " gold a turn. Work for " .. D.BUILD.barracks.jobs .. ".")
  elseif b and b.kind == "exchange" then
    add("Surplus food and goods sell for x" .. string.format("%.1f", s.lift) .. ".")
    add("All trade may pay " .. D.BUILD.exchange.trade .. " more gold a turn.")
    add("Upkeep " .. D.BUILD.exchange.upkeep .. " gold a turn. Work for " .. D.BUILD.exchange.jobs .. ".")
  elseif b and b.kind == "monument" then
    add("Lifts the town's mood by " .. round(s.pride * 100) .. " points.", "lime")
    add("Upkeep " .. D.BUILD.monument.upkeep .. " gold a turn.")
  elseif b and b.kind == "port" then
    add("Boats land " .. round(s.fish * D.TURN_TICKS) .. " food a turn.", "lime")
    add("Upkeep " .. D.BUILD.port.upkeep .. " gold a turn. Work for " .. D.BUILD.port.jobs .. ".")
  elseif b and b.kind == "store" then
    add("Holds " .. D.BUILD.store.storage .. " more food and " .. D.BUILD.store.holds .. " more of each good.")
    add("Upkeep " .. D.BUILD.store.upkeep .. " gold a turn. Work for " .. D.BUILD.store.jobs .. ".")
  elseif b and b.kind == "shop" then
    add("Sells wares to " .. D.SHOP_PEOPLE .. " people. Work for " .. D.BUILD.shop.jobs .. ".")
    add("The shops meet " .. percent(s.waresScore) .. " of what people want.", s.waresScore < 0.5 and "sun" or "lime")
  elseif b and D.BUILD[b.kind].makes then
    local def = D.BUILD[b.kind]
    if b.kind == "works" then
      add("Turns timber and ore into wares. Work for " .. def.jobs .. ".")
      if s.short then add("Short of timber or ore.", "coral") end
    else
      add("Makes " .. D.GOOD[def.makes].name:lower() .. ". Work for " .. def.jobs .. ".")
    end
    add("Works are " .. percent(s.labor) .. " staffed.", s.labor < 0.95 and "sun" or "lime")
  elseif w.road[i] == 1 then
    if w.conn[i] < D.FAR then
      add("Linked to the town hall.", "lime")
    else
      add("Not linked to the town hall.", "coral")
      add("Join it to a road that reaches the hall.", "sun")
    end
  elseif w.zone[i] == D.RES then
    add("Land value " .. percent(w:value(i)) .. (w.reach.smoke[i] > 0 and ", in smoke." or "."), w.reach.smoke[i] > 0 and "coral" or nil)
    if w.access[i] > D.RES_REACH then
      add("Needs a linked road within " .. D.RES_REACH .. " tiles.", "coral")
    elseif s.fed < 0.8 then
      add("Settlers stay away while food is short.", "sun")
    elseif s.wantHomes <= (s.cap - s.pop) + s.pendingCap then
      add("No one needs a home yet. More work draws settlers.", "sun")
    else
      add("Settlers will build here soon.", "lime")
    end
  elseif w.zone[i] == D.IND then
    local woods, rock = w:near(i, D.FOREST, D.NEAR), w:near(i, D.ROCK, D.NEAR)
    add(woods and rock and "Woods and rock are near: a camp, quarry or mine." or woods and "Woods are near: a lumber camp."
      or rock and "Rock is near: a quarry or a mine." or "No woods or rock near: a workshop.")
    if w.access[i] > D.IND_REACH then
      add("Needs a linked road within " .. D.IND_REACH .. " tiles.", "coral")
    elseif not woods and not rock and (s.count.camp == 0 or s.count.mine == 0) then
      add("A workshop waits for a lumber camp and a mine.", "sun")
    elseif s.spare < 2 then
      add("No hands to spare yet.", "sun")
    else
      add("Craftsmen will build here soon.", "lime")
    end
  elseif w.zone[i] == D.COM then
    if w.access[i] > D.COM_REACH then
      add("Needs a linked road within " .. D.COM_REACH .. " tiles.", "coral")
    elseif s.count.shop + s.pending.shop >= floor(s.pop / D.SHOP_PEOPLE) then
      add("One shop serves " .. D.SHOP_PEOPLE .. " people. No more are needed yet.", "sun")
    elseif s.spare < 2 then
      add("No hands to spare yet.", "sun")
    else
      add("A shopkeeper will build here soon.", "lime")
    end
  elseif w.zone[i] == D.FARM then
    add(soil .. ".")
    if w.access[i] > D.FARM_REACH then
      add("Needs a linked road within " .. D.FARM_REACH .. " tiles.", "coral")
    elseif not s.wantFarms then
      add("No one needs more fields yet.", "sun")
    else
      add("Farmers will sow here soon.", "lime")
    end
  else
    local t = w.terrain[i]
    if t == D.FOREST then
      add("Trees cost " .. D.COST.trees .. " gold to clear.")
    elseif t == D.ROCK or t == D.WATER then
      add("Nothing can be built here.")
    else
      add("Open land. " .. soil .. ".")
      add(w.access[i] <= D.REACH_MAX and "A linked road is close by." or "No linked road close by.")
    end
  end
  return { kind = "inspect", title = w:describe(i), lines = lines, t = 0 }
end

local function inspectDraw(game, m)
  local x, w = 40, 240
  local rows = {}
  for _, line in ipairs(m.lines) do
    for _, part in ipairs(retro.wrap(line[1], w - 28)) do rows[#rows + 1] = { part, line[2] } end
  end
  local h = 33 + #rows * 10 + 22
  local y = 218 - h
  local y0 = paper.open(x, y, w, h, m.t, m.title)
  for k, r in ipairs(rows) do
    retro.text(r[1], x + 14, y0 + (k - 1) * 10, { c = paper.tone(r[2]) })
  end
  hud.hints({ { "B", "Back" } }, x + w - 12, y + h - 14, "right", paper.ink)
  paper.close()
end

---------------------------------------------------------------- end-of-turn report

function P.report(r)
  return { kind = "report", r = r, t = 0 }
end

local function reportDraw(game, m)
  local r = m.r
  local x, y, w, h = 42, 10, 236, 218
  local ly = paper.open(x, y, w, h, m.t, "Turn " .. r.turn .. " Complete")
  retro.text(r.year, x + w / 2, ly - 3, { c = paper.faded, align = "center" })
  ly = ly + 10
  -- The rows ink in one at a time.
  local function row(label, value, bad)
    local a = math.max(0, math.min(1, (m.t - 0.25 - (ly - y) * 0.004) * 8))
    retro.text(label, x + 14, ly, { c = paper.faded, a = a })
    retro.text(value, x + w - 14, ly, { c = bad and paper.bad or paper.ink, align = "right", a = a })
    ly = ly + 10
  end
  row("People", r.pop0 .. " > " .. r.pop .. " (" .. signed(r.pop - r.pop0) .. ")", r.pop < r.pop0)
  row("Gold", r.gold0 .. " > " .. r.gold .. " (" .. signed(r.gold - r.gold0) .. ")", r.gold < r.gold0)
  row("  Taxes", "+" .. round(r.taxes))
  row("  Food and goods sold", "+" .. round(r.exports + (r.trade or 0)))
  row("  Upkeep", "-" .. round(r.upkeep))
  local world = r.world
  if world then
    -- Deals for goods count with trade, and policies with the army, to keep the page to its rows.
    row("  Lands and trade", signed(world.tribute + world.trade + world.loot + world.sold - world.bought))
    row(world.policy > 0 and "  Army and policies" or "  Army pay", "-" .. round(world.army + world.policy), world.deserted > 0)
  end
  -- Whatever the rows above do not explain: building, orders, an event's price, a sacked treasury.
  local rest = (r.gold - r.gold0) - (round(r.taxes) + round(r.exports + (r.trade or 0)) - round(r.upkeep))
  if world then rest = rest - (round(world.tribute + world.trade + world.loot + world.sold - world.bought) - round(world.army + world.policy)) end
  if rest <= -3 then row("  Built, bought and lost", tostring(rest), true)
  elseif rest >= 3 then row("  Other gains", "+" .. rest) end
  if world then row("Study", "+" .. round(world.study)) end
  row("Food grown", round(r.grown))
  row("Food eaten", round(r.eaten))
  row("New homes", r.homes .. (r.upgrades > 0 and (" and " .. r.upgrades .. " grew") or ""))
  row("New fields", r.farms .. ((r.works or 0) > 0 and (" and " .. r.works .. " works") or ""))
  ly = ly + 3
  for _, note in ipairs(r.notes) do
    for _, line in ipairs(retro.wrap(note, w - 28)) do
      if ly <= y + h - 28 then retro.text(line, x + 14, ly, { c = paper.bad }) end
      ly = ly + 10
    end
  end
  hud.hints({ { "A", "Go on" } }, x + w / 2, y + h - 14, "center", paper.ink)
  -- The turn is sealed.
  paper.stamp(x + w - 22, y + 16, m.t - 0.55, 1.25)
  paper.close()
end

---------------------------------------------------------------- shared

function P.action(game, a)
  local m = game.modal
  if m.world then
    map().modalAction(game, m, a)
  elseif m.kind == "catalog" then
    catalogAction(game, m, a)
  elseif m.kind == "ledger" then
    ledgerAction(game, m, a)
  elseif m.kind == "inspect" then
    if a == "a" or a == "b" or a == "y" then close(game) end
  elseif m.kind == "report" then
    if (a == "a" or a == "b") and m.t > 0.6 then
      sfx.play("select")
      game:nextModal()
    end
  end
end

-- The left stick stands in for the D-pad in dialogs, with the same hold-to-repeat rhythm.
function P.update(game, dt)
  local m = game.modal
  m.t = m.t + dt
  if m.kind == "report" and not m.sealed and m.t > 0.55 then
    m.sealed = true
    sfx.play("place")
  end
  if m.world then map().modalUpdate(game, m, dt) end
  if game.modal ~= m then return end
  local sx, sy = input.stick("left")
  local dir = nil
  if sy < -0.5 then dir = "up" elseif sy > 0.5 then dir = "down" elseif sx < -0.5 then dir = "left" elseif sx > 0.5 then dir = "right" end
  if dir ~= stickDir then
    stickDir, stickT = dir, 0.28
    if dir then P.action(game, dir) end
  elseif dir then
    stickT = stickT - dt
    if stickT <= 0 then
      stickT = 0.1
      P.action(game, dir)
    end
  end
end

function P.draw(game)
  local m = game.modal
  ui.dim(0.5 * math.min(1, m.t * 8))
  if m.world then
    map().modalDraw(game, m)
  elseif m.kind == "catalog" then
    catalogDraw(game, m)
  elseif m.kind == "ledger" then
    ledgerDraw(game, m)
  elseif m.kind == "inspect" then
    inspectDraw(game, m)
  elseif m.kind == "report" then
    reportDraw(game, m)
  end
end

return P
