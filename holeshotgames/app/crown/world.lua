-- The city map: terrain, roads, zones and buildings, the distance maps built from them, and every edit the player can make.
local D = require("crown.data")

local N = D.N
local NN = N * N

local W = {}
W.__index = W

local function idx(x, y)
  return y * N + x + 1
end

local function inside(x, y)
  return x >= 0 and y >= 0 and x < N and y < N
end

W.idx, W.inside = idx, inside

function W.xy(i)
  return (i - 1) % N, math.floor((i - 1) / N)
end

-- Breadth-first distances from every tile where source(i) is true; spread(j) says whether the wave may enter tile j.
local function flood(source, spread, limit)
  local dist, queue, head = {}, {}, 1
  for i = 1, NN do
    if source(i) then
      dist[i] = 0
      queue[#queue + 1] = i
    else
      dist[i] = D.FAR
    end
  end
  local d
  local function try(j)
    if dist[j] > d and spread(j) then
      dist[j] = d
      queue[#queue + 1] = j
    end
  end
  while head <= #queue do
    local i = queue[head]
    head = head + 1
    d = dist[i] + 1
    if d <= limit then
      local x = (i - 1) % N
      if x > 0 then try(i - 1) end
      if x < N - 1 then try(i + 1) end
      if i > N then try(i - N) end
      if i <= NN - N then try(i + N) end
    end
  end
  return dist
end

local function anywhere()
  return true
end

local function buildable(t)
  return t == D.GRASS or t == D.SAND or t == D.FOREST
end

local function blank()
  return { terrain = {}, road = {}, zone = {}, at = {}, var = {}, list = {}, roadCount = 0 }
end

function W:fillVar()
  for y = 0, N - 1 do
    for x = 0, N - 1 do
      local h = (x * 374761 + y * 668265 + self.seed * 31) % 65521
      self.var[idx(x, y)] = (h * 7919) % 256
    end
  end
end

function W:computeWater()
  local terrain = self.terrain
  self.waterDist = flood(function(i) return terrain[i] == D.WATER end, anywhere, D.FAR - 1)
end

-- The value below which the given share of a list falls.
local function level(values, share)
  local sorted = {}
  for i = 1, #values do sorted[i] = values[i] end
  table.sort(sorted)
  return sorted[math.max(1, math.min(#sorted, math.floor(#sorted * share + 0.5)))]
end

function W.new(seed)
  local self = setmetatable(blank(), W)
  self.seed = seed
  local ox, oy = (seed % 997) * 1.37, (math.floor(seed / 997) % 997) * 2.11
  local height, woods = {}, {}
  for y = 0, N - 1 do
    for x = 0, N - 1 do
      local i = idx(x, y)
      height[i] = love.math.noise(x * 0.045 + ox, y * 0.045 + oy) * 0.65 + love.math.noise(x * 0.11 + oy, y * 0.11 + ox) * 0.35
      woods[i] = love.math.noise(x * 0.09 + ox + 40.5, y * 0.09 + oy + 40.5) * 0.7 + love.math.noise(x * 0.3 + oy, y * 0.3 + ox) * 0.3
    end
  end
  local sea = level(height, D.WATER_SHARE)
  local shore = level(height, D.WATER_SHARE + D.SAND_SHARE)
  local crag = level(height, 1 - D.ROCK_SHARE)
  local grove = level(woods, 1 - D.FOREST_SHARE)
  for i = 1, NN do
    local e, t = height[i], D.GRASS
    if e <= sea then
      t = D.WATER
    elseif e <= shore then
      t = D.SAND
    elseif e >= crag then
      t = D.ROCK
    elseif woods[i] >= grove then
      t = D.FOREST
    end
    self.terrain[i], self.road[i], self.zone[i] = t, 0, 0
  end
  self:fillVar()
  self:computeWater()

  -- The town hall goes on the most open ground near the middle, with water a short walk away.
  local best, bx, by = -math.huge, nil, nil
  for y = 10, N - 12 do
    for x = 10, N - 12 do
      local good = 0
      for dy = -3, 4 do
        for dx = -3, 4 do
          local t = self.terrain[idx(x + dx, y + dy)]
          if t == D.GRASS or t == D.SAND then good = good + 1 elseif t == D.FOREST then good = good + 0.5 end
        end
      end
      local wd = self.waterDist[idx(x, y)]
      local score = good - (math.abs(x - N / 2) + math.abs(y - N / 2)) * 0.25 + ((wd >= 3 and wd <= 9) and 12 or 0)
      if score > best then best, bx, by = score, x, y end
    end
  end
  for dy = -1, 3 do
    for dx = -2, 4 do
      self.terrain[idx(bx + dx, by + dy)] = D.GRASS
    end
  end
  self:computeWater()
  self.hall = self:add("hall", bx, by, 0)
  for dx = -2, 4 do self:setRoad(idx(bx + dx, by + 2)) end
  self.net, self.cov, self.gfx = true, true, true
  self:refresh()
  return self
end

function W:fertility(i)
  local f = 0.8 + 0.5 * math.max(0, 1 - self.waterDist[i] / 6)
  if self.terrain[i] == D.SAND then f = f * 0.6 end
  return math.floor(f * 100 + 0.5) / 100
end

-- Whether any tile within r of tile i has the terrain t.
function W:near(i, t, r)
  local x, y = W.xy(i)
  local terrain = self.terrain
  for dy = -r, r do
    for dx = -r, r do
      if inside(x + dx, y + dy) and terrain[idx(x + dx, y + dy)] == t then return true end
    end
  end
  return false
end

function W:attach(b)
  self.list[#self.list + 1] = b
  b.slot = #self.list
  for dy = 0, b.h - 1 do
    for dx = 0, b.w - 1 do
      local i = idx(b.x + dx, b.y + dy)
      self.at[i] = b
      if not D.BUILD[b.kind].private then self.zone[i] = 0 end
    end
  end
  self.gfx = true
  if D.BUILD[b.kind].radius then self.cov = true end
end

-- ticks > 0 starts the building as a site (level 0) that finishes after that many ticks.
function W:add(kind, x, y, ticks)
  local def = assert(D.BUILD[kind], "Unknown building " .. tostring(kind))
  local b = { kind = kind, x = x, y = y, w = def.w, h = def.h, level = ticks > 0 and 0 or 1, pop = 0, build = ticks,
    look = self.look or 1 }
  if kind == "farm" then b.fert = self:fertility(idx(x, y)) end
  self:attach(b)
  return b
end

function W:remove(b)
  for dy = 0, b.h - 1 do
    for dx = 0, b.w - 1 do
      self.at[idx(b.x + dx, b.y + dy)] = nil
    end
  end
  local last = self.list[#self.list]
  self.list[b.slot] = last
  last.slot = b.slot
  self.list[#self.list] = nil
  self.gfx = true
  if D.BUILD[b.kind].radius then self.cov = true end
end

-- 1 = joins y-1, 2 = joins x+1, 4 = joins y+1, 8 = joins x-1; matches the road sprites.
function W:roadMask(x, y)
  local r, m = self.road, 0
  if y > 0 and r[idx(x, y - 1)] == 1 then m = m + 1 end
  if x < N - 1 and r[idx(x + 1, y)] == 1 then m = m + 2 end
  if y < N - 1 and r[idx(x, y + 1)] == 1 then m = m + 4 end
  if x > 0 and r[idx(x - 1, y)] == 1 then m = m + 8 end
  return m
end

-- Rebuilds the road network, road reach and well cover after edits. Cheap to call when nothing changed.
function W:refresh()
  if self.net then
    self.net = false
    local road, hall = self.road, self.hall
    local start = {}
    for dy = -1, hall.h do
      for dx = -1, hall.w do
        local side = dx == -1 or dx == hall.w
        local ends = dy == -1 or dy == hall.h
        local x, y = hall.x + dx, hall.y + dy
        if side ~= ends and inside(x, y) and road[idx(x, y)] == 1 then start[idx(x, y)] = true end
      end
    end
    local conn = flood(function(i) return start[i] == true end, function(j) return road[j] == 1 end, D.FAR - 1)
    self.conn = conn
    self.access = flood(function(i) return road[i] == 1 and conn[i] < D.FAR end, anywhere, D.REACH_MAX)
  end
  if self.cov then
    self.cov = false
    -- One map for each thing a home can be in reach of: how many finished buildings of that sort reach each tile.
    local reach = {}
    for _, id in ipairs(D.REACH_IDS) do
      local t = {}
      for i = 1, NN do t[i] = 0 end
      reach[id] = t
    end
    for _, b in ipairs(self.list) do
      local id = D.REACH[b.kind]
      if id and b.level >= 1 then
        local map, r = reach[id], D.BUILD[b.kind].radius
        for dy = -r, r do
          for dx = -r, r do
            local x, y = b.x + dx, b.y + dy
            if dx * dx + dy * dy <= r * r and inside(x, y) then
              map[idx(x, y)] = map[idx(x, y)] + 1
            end
          end
        end
      end
    end
    self.reach = reach
    self.cover = reach.water
  end
  if self.scn or not self.scenic then
    -- Which tiles have open water or woods close by. Only felling trees changes it.
    self.scn = false
    local scenic, terrain, r = {}, self.terrain, D.SCENE_NEAR
    for i = 1, NN do
      local x, y = W.xy(i)
      local near = 0
      for dy = -r, r do
        for dx = -r, r do
          if near == 0 and inside(x + dx, y + dy) then
            local t = terrain[idx(x + dx, y + dy)]
            if t == D.WATER or t == D.FOREST then near = 1 end
          end
        end
      end
      scenic[i] = near
    end
    self.scenic = scenic
  end
end

-- What a plot is worth to live on, 0 to 1: water, healer, school and watch in reach, a pleasant view, a monument
-- near, and no smoke.
function W:value(i)
  local V, r = D.VALUE, self.reach
  local v = V.base + self.scenic[i] * V.scene
  if r.water[i] > 0 then v = v + V.water end
  if r.care[i] > 0 then v = v + V.care end
  if r.school[i] > 0 then v = v + V.school end
  if r.guard[i] > 0 then v = v + V.guard end
  if r.pride[i] > 0 then v = v + V.monument end
  if r.smoke[i] > 0 then v = v - V.smoke * (self.smoke or 1) end
  return math.max(0, math.min(1, v))
end

-- The edit checks return a cost, or nil and why not.

function W:roadCost(i)
  if self.road[i] == 1 then return 0 end
  local t = self.terrain[i]
  if t == D.WATER then return D.COST.bridge end   -- a bridge
  if not buildable(t) then return nil, D.TERRAIN_NAME[t] .. " is in the way" end
  if self.at[i] then return nil, "A building is in the way" end
  return D.COST.road + (t == D.FOREST and D.COST.trees or 0)
end

function W:setRoad(i)
  if self.road[i] == 1 then return end
  if self.terrain[i] == D.FOREST then self.terrain[i], self.scn = D.GRASS, true end
  self.zone[i], self.road[i] = 0, 1
  self.roadCount = self.roadCount + 1
  self.net, self.gfx = true, true
end

function W:zoneCost(i, z)
  if self.zone[i] == z then return 0 end
  local t = self.terrain[i]
  if not buildable(t) then return nil, "Can't zone " .. D.TERRAIN_NAME[t]:lower() end
  if self.road[i] == 1 then return nil, "A road is in the way" end
  if self.at[i] then return nil, "Clear the building first" end
  return D.COST.zone[z] + (t == D.FOREST and D.COST.trees or 0)
end

function W:setZone(i, z)
  if self.terrain[i] == D.FOREST then self.terrain[i], self.scn = D.GRASS, true end
  self.zone[i] = z
  self.gfx = true
end

-- nil with no reason means there is simply nothing on the tile to clear.
function W:clearCost(i)
  local b = self.at[i]
  if b then
    if b.kind == "hall" then return nil, "The town hall stays" end
    return D.COST.demolish
  end
  if self.road[i] == 1 then return D.COST.unroad end
  if self.zone[i] ~= 0 then return 0 end
  if self.terrain[i] == D.FOREST then return D.COST.trees end
  return nil
end

function W:clear(i)
  local b = self.at[i]
  if b then
    self:remove(b)
    self.zone[i] = 0
  elseif self.road[i] == 1 then
    self.road[i] = 0
    self.roadCount = self.roadCount - 1
    self.net = true
  elseif self.zone[i] ~= 0 then
    self.zone[i] = 0
  elseif self.terrain[i] == D.FOREST then
    self.terrain[i], self.scn = D.GRASS, true
  end
  self.gfx = true
end

-- x, y is the footprint's far corner: it spreads toward the viewer.
function W:canPlace(kind, x, y)
  local def = D.BUILD[kind]
  local near = false
  for dy = 0, def.h - 1 do
    for dx = 0, def.w - 1 do
      local tx, ty = x + dx, y + dy
      if not inside(tx, ty) then return false, "That is off the map" end
      local i = idx(tx, ty)
      local t = self.terrain[i]
      if t == D.FOREST then return false, "Clear the trees first" end
      if not buildable(t) then return false, "Can't build on " .. D.TERRAIN_NAME[t]:lower() end
      if self.road[i] == 1 then return false, "A road is in the way" end
      if self.at[i] then return false, "Something is built there" end
      if self.access[i] <= D.BUILD_REACH then near = true end
    end
  end
  if not near then return false, "Needs a road to the hall nearby" end
  if def.water then
    -- A port stands on the shore: some tile of it has water beside it.
    local wet = false
    for dy = -1, def.h do
      for dx = -1, def.w do
        local tx, ty = x + dx, y + dy
        if inside(tx, ty) and self.terrain[idx(tx, ty)] == D.WATER then wet = true end
      end
    end
    if not wet then return false, "A port must touch water" end
  end
  return true
end

function W:describe(i)
  local b = self.at[i]
  if b then
    if b.level == 0 then return "Building site" end
    if b.kind == "house" then return D.HOUSE[b.level].name end
    return D.BUILD[b.kind].name
  end
  if self.road[i] == 1 then return self.terrain[i] == D.WATER and "Bridge" or "Road" end
  if self.zone[i] ~= 0 then return D.ZONE_NAME[self.zone[i]] end
  return D.TERRAIN_NAME[self.terrain[i]]
end

-- Saves hold one character per tile for each layer, then the buildings as plain records.

local function layer(t)
  local out = {}
  for i = 1, NN do out[i] = string.char(48 + t[i]) end
  return table.concat(out)
end

function W:pack()
  local list = {}
  for k, b in ipairs(self.list) do
    list[k] = { kind = b.kind, x = b.x, y = b.y, level = b.level, pop = b.pop, build = b.build, look = b.look }
  end
  return { seed = self.seed, terrain = layer(self.terrain), road = layer(self.road), zone = layer(self.zone), list = list }
end

function W.unpack(data)
  local self = setmetatable(blank(), W)
  self.seed = data.seed
  assert(#data.terrain == NN and #data.road == NN and #data.zone == NN, "Crown save has the wrong map size")
  for i = 1, NN do
    local t = data.terrain:byte(i) - 48
    assert(D.TERRAIN_NAME[t], "Crown save has unknown terrain")
    self.terrain[i] = t
    self.road[i] = data.road:byte(i) - 48
    self.zone[i] = data.zone:byte(i) - 48
    if self.road[i] == 1 then self.roadCount = self.roadCount + 1 end
  end
  self:fillVar()
  self:computeWater()
  for _, r in ipairs(data.list) do
    local def = assert(D.BUILD[r.kind], "Crown save has an unknown building")
    assert(inside(r.x, r.y) and inside(r.x + def.w - 1, r.y + def.h - 1), "Crown save has a building off the map")
    local b = { kind = r.kind, x = r.x, y = r.y, w = def.w, h = def.h, level = r.level, pop = r.pop, build = r.build,
      look = (r.look == 2 or r.look == 3) and r.look or 1 }
    if b.kind == "farm" then b.fert = self:fertility(idx(b.x, b.y)) end
    self:attach(b)
    if b.kind == "hall" then self.hall = b end
  end
  assert(self.hall, "Crown save has no town hall")
  self.net, self.cov, self.gfx = true, true, true
  self:refresh()
  return self
end

return W
