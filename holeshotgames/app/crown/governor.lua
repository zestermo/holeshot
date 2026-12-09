-- Governors: a town left to one is kept fed, housed and watered within a spending limit, once a turn. A governor only
-- ever adds: it paints plots, lays road, digs wells and raises granaries, and never clears anything the player built.
-- Also here: the convoys that carry spare food between the player's towns.
local D = require("crown.data")
local World = require("crown.world")
local sim = require("crown.sim")

local G = {}

local N = D.N
local NN = N * N
local floor, min, max = math.floor, math.min, math.max

G.ORDER = { "off", "balanced", "farms", "homes", "works" }
G.RULES = {
  off = { name = "None", text = "You rule this town yourself." },
  balanced = { name = "Steward", text = "Sees to food first, then homes, water, stores and works.",
    steps = { "food", "homes", "water", "store", "works", "market", "goods", "care" } },
  farms = { name = "Reeve", text = "Fields and granaries before anything else.",
    steps = { "food", "store", "homes", "water", "works", "market", "goods" } },
  homes = { name = "Builder", text = "Homes and wells before anything else.",
    steps = { "homes", "water", "food", "store", "care", "market", "works", "goods" } },
  works = { name = "Foreman", text = "Works, markets and storehouses after food, before anything else.",
    steps = { "food", "works", "market", "goods", "homes", "water", "store", "care" } },
}
G.CAPS = { 20, 40, 80, 160 }

local DIRS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

-- Open ground a plot could be painted on.
local function open(w, i)
  local t = w.terrain[i]
  return w.zone[i] == 0 and not w.at[i] and w.road[i] == 0 and (t == D.GRASS or t == D.SAND)
end

-- Paints up to count plots of zone z on the best open ground within reach of a linked road.
-- Returns how many were painted and what they cost.
local function paint(w, z, reach, count, budget)
  local spots = {}
  for i = 1, NN do
    if w.access[i] <= reach and open(w, i) then
      local score
      if z == D.FARM then
        -- Fields go a step back from the road, on the richest soil.
        score = w:fertility(i) * 10 + w.access[i] * 2
      elseif z == D.IND then
        -- Works go where there is something to work: by woods or by rock.
        score = (w:near(i, D.FOREST, D.NEAR) and 10 or 0) + (w:near(i, D.ROCK, D.NEAR) and 12 or 0) + (reach - w.access[i])
      else
        score = (w.cover[i] > 0 and 6 or 0) + (reach - w.access[i]) * 3
      end
      spots[#spots + 1] = { i = i, score = score }
    end
  end
  table.sort(spots, function(a, b)
    if a.score ~= b.score then return a.score > b.score end
    return a.i < b.i
  end)
  local done, spent = 0, 0
  for k = 1, min(count, #spots) do
    local cost = w:zoneCost(spots[k].i, z)
    if cost and spent + cost <= budget then
      w:setZone(spots[k].i, z)
      done, spent = done + 1, spent + cost
    end
  end
  return done, spent
end

-- Lays a straight run of road out from the network toward the most unserved open ground.
local function extend(w, budget)
  local best, bestScore
  for i = 1, NN do
    if w.road[i] == 1 and w.conn[i] < D.FAR then
      local x, y = World.xy(i)
      for _, d in ipairs(DIRS) do
        local run, cost, gain = {}, 0, 0
        for step = 1, 6 do
          local tx, ty = x + d[1] * step, y + d[2] * step
          if not World.inside(tx, ty) then break end
          local j = World.idx(tx, ty)
          if w.road[j] == 1 or w.zone[j] ~= 0 or w.at[j] then break end
          local price = w:roadCost(j)
          if not price or w.terrain[j] == D.WATER then break end   -- governors do not build bridges
          run[#run + 1] = j
          cost = cost + price
          for side = -2, 2 do
            local sx, sy = tx + d[2] * side, ty + d[1] * side
            if side ~= 0 and World.inside(sx, sy) then
              local s = World.idx(sx, sy)
              if open(w, s) and w.access[s] > D.RES_REACH then gain = gain + 1 end
            end
          end
        end
        if #run >= 3 and cost <= budget then
          local score = gain - cost * 0.2 - w.conn[i] * 0.05
          if not best or score > bestScore then best, bestScore = { run = run, cost = cost }, score end
        end
      end
    end
  end
  if not best or bestScore <= 0 then return 0, 0 end
  for _, j in ipairs(best.run) do w:setRoad(j) end
  w:refresh()
  return #best.run, best.cost
end

-- Finds the best place for a building by a score for its far corner; nil if nowhere will do.
local function site(w, kind, score)
  local bx, by, best
  for y = 0, N - 1 do
    for x = 0, N - 1 do
      if w.access[World.idx(x, y)] <= D.BUILD_REACH + 1 and w:canPlace(kind, x, y) then
        local s = score(x, y)
        if s and (not best or s > best) then bx, by, best = x, y, s end
      end
    end
  end
  return bx, by
end

local function pending(w, kind)
  for _, b in ipairs(w.list) do
    if b.kind == kind and b.level == 0 then return true end
  end
  return false
end

-- One turn of a governor's work. The town's city record pays; returns what was done, as sentences for the news.
function G.run(town)
  local rule = G.RULES[town.governor]
  if not rule or not rule.steps then return {} end
  local w, c = town.world, town.city
  sim.survey(w, c)
  local s = c.stat
  local budget = min(town.cap, floor(c.gold))
  local did, short = {}, false
  local function pay(n)
    budget = budget - n
    c.gold = c.gold - n
  end
  for _, step in ipairs(rule.steps) do
    if step == "food" then
      local first = s.zonedFarm == 0 and s.farms == 0
      if (first or s.wantFarms or s.fed < 1) and s.plotsFarm < 3 then
        local n, cost = paint(w, D.FARM, D.FARM_REACH, 6, budget)
        if n > 0 then
          pay(cost)
          did[#did + 1] = "marked out " .. n .. (n == 1 and " field" or " fields")
        else
          short = true
        end
      end
    elseif step == "homes" then
      local first = s.zonedRes == 0 and s.homes == 0
      if (first or s.wantHomes > (s.cap - s.pop) + s.pendingCap) and s.plotsRes < 2 then
        local n, cost = paint(w, D.RES, D.RES_REACH, 4, budget)
        if n > 0 then
          pay(cost)
          did[#did + 1] = "marked out " .. n .. (n == 1 and " home plot" or " home plots")
        else
          short = true
        end
      end
    elseif step == "water" then
      local cost = D.BUILD.well.cost
      if s.homes >= 4 and s.coveredHomes < s.homes and budget >= cost and not pending(w, "well") then
        local dry = {}
        for _, b in ipairs(w.list) do
          if b.kind == "house" and w.cover[World.idx(b.x, b.y)] == 0 then dry[#dry + 1] = b end
        end
        local r2 = D.BUILD.well.radius * D.BUILD.well.radius
        local x, y = site(w, "well", function(px, py)
          local n = 0
          for _, b in ipairs(dry) do
            local dx, dy = b.x - px, b.y - py
            if dx * dx + dy * dy <= r2 then n = n + 1 end
          end
          return n > 0 and n or nil
        end)
        if x then
          w:add("well", x, y, D.BUILD.well.ticks)
          pay(cost)
          did[#did + 1] = "dug a well"
        end
      end
    elseif step == "works" then
      if s.spare >= 2 and s.plotsInd < 2 then
        local n, cost = paint(w, D.IND, D.IND_REACH, 3, budget)
        if n > 0 then
          pay(cost)
          did[#did + 1] = "marked out " .. n .. (n == 1 and " works plot" or " works plots")
        else
          short = true
        end
      end
    elseif step == "market" then
      if s.count.shop + s.pending.shop < floor(s.pop / D.SHOP_PEOPLE) and s.plotsCom < 1 then
        local n, cost = paint(w, D.COM, D.COM_REACH, 1, budget)
        if n > 0 then
          pay(cost)
          did[#did + 1] = "marked out a market plot"
        else
          short = true
        end
      end
    elseif step == "care" then
      -- One service a turn, the cheapest need first: a healer for an untended town, the watch, a school, a trade
      -- hall. Never more of one than the town's people could fill.
      local want, map
      local function has(kind) return s.count[kind] + s.pending[kind] end
      if s.pop >= 40 and s.tended < 0.9 and has("healer") <= s.pop / D.BUILD.healer.serves then
        want, map = "healer", w.reach.care
      elseif s.pop >= 60 and s.guarded < 0.9 and has("watch") <= s.pop / D.BUILD.watch.guards then
        want, map = "watch", w.reach.guard
      elseif s.pop >= 80 and s.taught < 0.7 and has("school") <= s.pop / D.BUILD.school.serves then
        want, map = "school", w.reach.school
      elseif s.pop >= 120 and has("exchange") == 0 then
        want = "exchange"
      end
      if want and budget >= D.BUILD[want].cost and not pending(w, want) then
        local hall = w.hall
        -- Where it reaches the most people who have none in reach; by the hall when everyone already has.
        local out = {}
        if map then
          for _, b in ipairs(w.list) do
            if b.kind == "house" and b.level >= 1 and map[World.idx(b.x, b.y)] == 0 then out[#out + 1] = b end
          end
        end
        local r2 = (D.BUILD[want].radius or 0) ^ 2
        local x, y = site(w, want, function(px, py)
          local near = -(math.abs(px - hall.x) + math.abs(py - hall.y))
          if #out == 0 then return near end
          local n = 0
          for _, b in ipairs(out) do
            local dx, dy = b.x - px, b.y - py
            if dx * dx + dy * dy <= r2 then n = n + b.pop + 1 end
          end
          return n > 0 and n * 100 + near or nil
        end)
        if x then
          w:add(want, x, y, D.BUILD[want].ticks)
          pay(D.BUILD[want].cost)
          did[#did + 1] = "raised a " .. D.BUILD[want].name:lower()
        end
      end
    elseif step == "goods" then
      local cost = D.BUILD.store.cost
      local full = false
      for _, g in ipairs(D.GOODS) do
        if c.stock[g] >= s.hold * 0.98 then full = true end
      end
      if full and budget >= cost and not pending(w, "store") then
        local hall = w.hall
        local x, y = site(w, "store", function(px, py)
          return -(math.abs(px - hall.x) + math.abs(py - hall.y))
        end)
        if x then
          w:add("store", x, y, D.BUILD.store.ticks)
          pay(cost)
          did[#did + 1] = "raised a storehouse"
        end
      end
    elseif step == "store" then
      local cost = D.BUILD.granary.cost
      if s.storage > 0 and c.food >= s.storage * 0.98 and budget >= cost and not pending(w, "granary") then
        local hall = w.hall
        local x, y = site(w, "granary", function(px, py)
          return -(math.abs(px - hall.x) + math.abs(py - hall.y))
        end)
        if x then
          w:add("granary", x, y, D.BUILD.granary.ticks)
          pay(cost)
          did[#did + 1] = "raised a granary"
        end
      end
    end
  end
  -- Nowhere left to paint: more road opens new ground for next turn.
  if short and budget > 0 then
    local n, cost = extend(w, budget)
    if n > 0 then
      pay(cost)
      did[#did + 1] = "laid " .. n .. " tiles of road"
    end
  end
  sim.survey(w, c)
  return did
end

-- Spare food goes by road from the fullest town to each hungry one it can reach. linked(a, b) says whether two
-- towns' lands are joined by the player's own lands. Returns sentences for the news.
function G.convoys(towns, linked)
  local said = {}
  local turn = D.TURN_TICKS
  for _, to in ipairs(towns) do
    local c = to.city
    local want = c.stat.need * turn * 0.5 - c.food
    local room = c.stat.storage - c.food
    if c.stat.pop > 0 and want > 0 and room > 1 then
      local from, spare = nil, 10
      for _, t in ipairs(towns) do
        local have = t.city.food - t.city.stat.need * turn
        if t ~= to and have > spare and linked(t, to) then from, spare = t, have end
      end
      if from then
        local n = floor(min(D.CONVOY, spare, room, want + c.stat.need * turn * 0.5))
        if n >= 1 then
          from.city.food = from.city.food - n
          c.food = c.food + n
          said[#said + 1] = n .. " food went by road from " .. from.name .. " to " .. to.name .. "."
        end
      end
    end
  end
  -- Goods too: a town with little of something is sent some by the joined town that has most of it, so a town
  -- with woods and a town with rock can keep each other's workshops going.
  local carried = {}
  for _, g in ipairs(D.GOODS) do
    for _, to in ipairs(towns) do
      local have = to.city.stock[g]
      if to.city.stat.pop > 0 and have < 15 then
        local from, most = nil, 30
        for _, t in ipairs(towns) do
          if t ~= to and t.city.stock[g] > most and linked(t, to) then from, most = t, t.city.stock[g] end
        end
        if from then
          local n = floor(min(D.CONVOY_GOODS, (most - have) / 2, to.city.stat.hold - have))
          if n >= 1 then
            from.city.stock[g] = from.city.stock[g] - n
            to.city.stock[g] = have + n
            carried[g] = (carried[g] or 0) + n
          end
        end
      end
    end
  end
  local parts = {}
  for _, g in ipairs(D.GOODS) do
    if carried[g] then parts[#parts + 1] = carried[g] .. " " .. D.GOOD[g].name:lower() end
  end
  if #parts > 0 then said[#said + 1] = "Convoys carried " .. table.concat(parts, ", ") .. " between your towns." end
  return said
end

return G
