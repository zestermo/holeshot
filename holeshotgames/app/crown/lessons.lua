-- The advisor's lessons: nine things to do in the first turns, one at a time, each done by doing it.
local sfx = require("lib.sfx")

local D = require("crown.data")
local World = require("crown.world")

local L = {}

local function stat(g) return g.towns[1].city.stat end

-- Bare ground a plot could be painted on.
local function bare(w, i)
  local t = w.terrain[i]
  return w.zone[i] == 0 and w.road[i] == 0 and not w.at[i] and (t == D.GRASS or t == D.SAND)
end

-- Up to `want` tiles of the capital that pass `pick`, nearest the hall first.
local function near(g, want, pick)
  local w = g.towns[1].world
  local hx, hy = w.hall.x, w.hall.y
  local found = {}
  for i = 1, D.N * D.N do
    if pick(w, i) then
      local x, y = World.xy(i)
      found[#found + 1] = { x = x, y = y, d = math.abs(x - hx) + math.abs(y - hy) }
    end
  end
  table.sort(found, function(a, b)
    if a.d ~= b.d then return a.d < b.d end
    if a.y ~= b.y then return a.y < b.y end
    return a.x < b.x
  end)
  for k = #found, want + 1, -1 do found[k] = nil end
  return found
end

-- Three tiles straight on from an end of the road.
local AHEAD = { [1] = { 0, 1 }, [2] = { -1, 0 }, [4] = { 0, -1 }, [8] = { 1, 0 } }
local function roadAhead(g)
  local w = g.towns[1].world
  for i = 1, D.N * D.N do
    if w.road[i] == 1 then
      local x, y = World.xy(i)
      local d = AHEAD[w:roadMask(x, y)]
      if d then
        local run = {}
        for k = 1, 3 do
          local tx, ty = x + d[1] * k, y + d[2] * k
          local j = World.inside(tx, ty) and World.idx(tx, ty)
          if j and w.road[j] == 0 and w.terrain[j] ~= D.WATER and w:roadCost(j) then run[#run + 1] = { x = tx, y = ty } end
        end
        if #run == 3 then return run end
      end
    end
  end
  return {}
end

-- tool: what the build tray opens on while the lesson runs. mark: tiles worth pointing at.
L.STEPS = {
  -- A town begins with a stretch of road, so the first lesson counts from what was there when it began.
  { text = "X, Road: hold A and move along the glow", tool = "road", mark = roadAhead, done = function(g)
    local n = g.towns[1].world.roadCount
    g.lessonRoads = g.lessonRoads or n
    return n >= g.lessonRoads + 3
  end },
  { text = "X, Housing: paint plots beside the road", tool = "res",
    mark = function(g) return near(g, 4, function(w, i) return bare(w, i) and w.access[i] <= 1 end) end,
    done = function(g) return stat(g).zonedRes + stat(g).homes >= 4 end },
  { text = "X, Farmland: paint fields near the road", tool = "farm",
    mark = function(g) return near(g, 4, function(w, i) return bare(w, i) and w.access[i] >= 2 and w.access[i] <= D.FARM_REACH end) end,
    done = function(g) return stat(g).zonedFarm + stat(g).farms >= 4 end },
  { text = "R2 runs time. Or X, Town, End", tool = "finish", done = function(g) return g.capital.turn >= 2 end },
  { text = "X, Well: place it among the homes", tool = "well",
    mark = function(g)
      return near(g, 1, function(w, i)
        local x, y = World.xy(i)
        return bare(w, i) and w.access[i] <= 2 and w:canPlace("well", x, y)
      end)
    end,
    done = function(g) return stat(g).count.well + stat(g).pending.well >= 1 end },
  { text = "Y shows who the well reaches", done = function(g) return g.overlay ~= nil end },
  { text = "X, Town, Ledger: taxes and mood", tool = "ledger", done = function(g) return g.modal ~= nil and g.modal.kind == "ledger" end },
  { text = "Select opens the world map", done = function(g) return g.screen == "world" end },
  { text = "X on the world map gives orders", done = function(g) return g.modal ~= nil and g.modal.title == "Orders" end },
}

-- The tiles the running lesson points at, worked out a few times a second.
function L.marks(game)
  local s = game.lesson and L.STEPS[game.lesson]
  if not s or not s.mark then return {} end
  local now = love.timer.getTime()
  local m = game.lessonMarks
  if not m or m.lesson ~= game.lesson or now - m.at > 0.4 then
    m = { lesson = game.lesson, at = now, list = s.mark(game) }
    game.lessonMarks = m
  end
  return m.list
end

-- Begins the lessons from the first.
function L.start(game)
  game.lesson, game.lessonRoads = 1, nil
end

-- The line for the slip under the top bar, or nil when no lesson is running.
function L.text(game)
  local s = game.lesson and L.STEPS[game.lesson]
  return s and (game.lesson .. "/" .. #L.STEPS .. "  " .. s.text) or nil
end

-- Called every frame. Moves past every lesson already done, with one word of praise for the lot.
function L.update(game)
  local s = game.lesson and L.STEPS[game.lesson]
  if not s or not s.done(game) then return end
  while s and s.done(game) do
    game.lesson = game.lesson + 1
    s = L.STEPS[game.lesson]
  end
  if s then
    sfx.play("pop", 1.2)
    game:say("Well done.")
  else
    sfx.play("win")
    game.lesson = nil
    game:say("The lessons are over. X, Alerts shows what needs you.")
  end
end

return L
