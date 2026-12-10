-- The small life of a town: people and carts on the roads, smoke over the works, boats off the ports, birds over
-- the woods, wind in the crops. None of it is saved and none of it touches the game's numbers or its dice.
local retro = require("lib.retro")
local D = require("crown.data")
local view = require("crown.view")

local L = {}

local N = D.N
local floor, min, max, sin, cos = math.floor, math.min, math.max, math.sin, math.cos
local random = love.math.random

local SHIRTS = { "coral", "sun", "ice", "lime", "cream", "wine", "blue", "white" }
local STEPS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

-- A number from 0 to 1 that is always the same for the same tile or building.
local function hash(a, b)
  return ((a * 73856093 + b * 19349663) % 1021) / 1021
end

local function isRoad(w, x, y)
  return x >= 0 and y >= 0 and x < N and y < N and w.road[y * N + x + 1] == 1
end

-- Anything on this tile tall enough to hide a walker behind it.
local function tall(w, x, y)
  if x < 0 or y < 0 or x >= N or y >= N then return false end
  local i = y * N + x + 1
  local b = w.at[i]
  if b then return b.kind ~= "farm" end
  return w.road[i] == 0 and w.terrain[i] == D.FOREST
end

local function roads(w)
  local list = {}
  for i = 1, N * N do
    if w.road[i] == 1 then list[#list + 1] = i end
  end
  return list
end

local function place(w, folk, p)
  local i = folk.roads[random(#folk.roads)]
  p.x, p.y = (i - 1) % N, floor((i - 1) / N)
  p.nx, p.ny, p.px, p.py, p.p = p.x, p.y, p.x, p.y, 1
  p.life = 20 + random() * 30
end

local function spawn(w, folk, cart)
  local p = { cart = cart, speed = cart and 1.9 + random() * 0.5 or 0.8 + random() * 0.7, color = SHIRTS[random(#SHIRTS)],
    lane = (random() - 0.5) * 0.36, bob = random() * 6 }
  place(w, folk, p)
  return p
end

-- Where a walker goes next: any road beside it but the one it came from, unless that is all there is.
local function turn(w, p)
  local found, n = {}, 0
  for _, s in ipairs(STEPS) do
    local x, y = p.x + s[1], p.y + s[2]
    if isRoad(w, x, y) and not (x == p.px and y == p.py) then
      n = n + 1
      found[n] = s
    end
  end
  local s = n > 0 and found[random(n)]
  p.px, p.py = p.x, p.y
  if s then
    p.nx, p.ny = p.x + s[1], p.y + s[2]
  elseif isRoad(w, p.px, p.py) then
    p.nx, p.ny = p.x, p.y   -- a dead end: stand a moment, then the way back is open
    p.px, p.py = -1, -1
  end
  p.p = 0
end

function L.update(game, dt)
  local town = game.towns[game.at]
  local w, s = town.world, town.city.stat
  local folk = town.folk
  if not folk then
    folk = { list = {}, roadCount = -1, check = 0 }
    town.folk = folk
  end
  folk.check = folk.check - dt
  if folk.roadCount ~= w.roadCount or folk.check <= 0 then
    folk.roads, folk.roadCount, folk.check = roads(w), w.roadCount, 3
  end
  local list = folk.list
  if #folk.roads < 2 then
    for k = #list, 1, -1 do list[k] = nil end
    return
  end
  -- One walker for every few people, and a cart for every works and shop, within reason.
  local c = s.count
  local carts = min(8, c.camp + c.quarry + c.mine + c.works + c.shop + c.exchange * 2)
  local want = min(D.FOLK_MAX, floor(s.pop / D.FOLK_PEOPLE)) + carts
  local haveCarts = 0
  for _, p in ipairs(list) do
    if p.cart then haveCarts = haveCarts + 1 end
  end
  if #list < want then
    list[#list + 1] = spawn(w, folk, haveCarts < carts)
  elseif #list > want then
    list[#list] = nil
  end
  for _, p in ipairs(list) do
    p.life = p.life - dt
    if not isRoad(w, p.x, p.y) or (p.life <= 0 and p.p >= 1) then
      place(w, folk, p)
    elseif p.p >= 1 then
      turn(w, p)
    else
      p.p = min(1, p.p + p.speed * dt)
      if p.p >= 1 then p.x, p.y = p.nx, p.ny end
    end
  end
end

-- The tiles on screen, a little generously.
local function bounds()
  local x0, y0, x1, y1 = N, N, 0, 0
  for _, p in ipairs({ { 0, 0 }, { retro.W, 0 }, { 0, retro.H }, { retro.W, retro.H } }) do
    local fx, fy = view.toTile(p[1], p[2])
    x0, y0 = min(x0, floor(fx)), min(y0, floor(fy))
    x1, y1 = max(x1, floor(fx)), max(y1, floor(fy))
  end
  return max(0, x0 - 1), max(0, y0 - 1), min(N - 1, x1 + 1), min(N - 1, y1 + 1)
end

-- Puffs rising from a point: n of them, one after another, drifting with the wind.
local function smoke(x, y, t, seed, color, k, rise, alpha)
  for j = 0, 2 do
    local phase = (t * 0.35 + j / 3 + seed) % 1
    local size = max(1, floor((2 + phase * 3) * k))
    retro.rect(floor(x + phase * 8 * k + sin(phase * 6 + seed * 9) * 1.5 * k), floor(y - phase * rise * k), size, size, color,
      min(1, (1 - phase) * alpha * 1.5))
  end
end

local function person(x, y, color, k, t, bob)
  local up = (floor(t * 6 + bob) % 2 == 0) and 1 or 0
  if k >= 1 then
    retro.rect(x - 1, y, 3, 1, "black", 0.25)
    retro.rect(x, y - 3 - up, 2, 3, color, 1)
    retro.rect(x, y - 5 - up, 2, 2, "cream", 1)
  else
    retro.rect(x, y - 2, 1, 2, color, 1)
  end
end

local function cart(x, y, k, t, bob)
  if k >= 1 then
    local up = (floor(t * 8 + bob) % 2 == 0) and 1 or 0
    retro.rect(x - 2, y, 6, 1, "black", 0.25)
    retro.rect(x - 2, y - 3, 5, 3, "bark", 1)
    retro.rect(x - 2, y - 5 + up, 5, 2, "cream", 1)
    retro.rect(x - 2, y - 1, 1, 1, "black", 1)
    retro.rect(x + 2, y - 1, 1, 1, "black", 1)
  else
    retro.rect(x - 1, y - 2, 2, 2, "bark", 1)
  end
end

-- What each kind of building does while it stands. x, y is the middle of the top of its sprite; fx, fy the screen
-- point of its front corner; k is 1 at town zoom and a half when zoomed out.
local ACTS = {}

function ACTS.works(b, x, y, fx, fy, k, t, seed)
  smoke(x - 5 * k, y + 4 * k, t, seed, "steel", k, 22, 0.7)
  smoke(x + 6 * k, y + 7 * k, t * 1.2, seed + 0.4, "slate", k, 18, 0.55)
end

function ACTS.mine(b, x, y, fx, fy, k, t, seed)
  smoke(x + 4 * k, y + 5 * k, t * 0.8, seed, "slate", k, 16, 0.5)
end

function ACTS.quarry(b, x, y, fx, fy, k, t, seed)
  -- Dust kicked up now and then, and the glint of a pick.
  local phase = (t * 0.5 + seed) % 1
  if phase < 0.5 then retro.rect(floor(x - 6 * k + phase * 10 * k), floor(y + 10 * k - phase * 6 * k), 2 * k, 2 * k, "cream", (0.5 - phase) * 0.9) end
  if (t * 2 + seed * 7) % 1 < 0.12 then retro.rect(floor(x + 3 * k), floor(y + 9 * k), 1, 1, "white", 1) end
end

function ACTS.camp(b, x, y, fx, fy, k, t, seed)
  -- A cooking fire beside the camp.
  local fxp, fyp = floor(fx - 9 * k), floor(fy - 4 * k)
  retro.rect(fxp, fyp, 2 * k, 2 * k, (floor(t * 9 + seed * 5) % 2 == 0) and "sun" or "coral", 1)
  smoke(fxp, fyp - 2 * k, t, seed, "white", k, 14, 0.4)
end

function ACTS.house(b, x, y, fx, fy, k, t, seed)
  -- Two homes in three keep a fire in.
  if b.level >= 1 and seed < 0.66 then smoke(x + 2 * k, y + 3 * k, t * 0.7, seed, "white", k, 15, 0.5) end
end

function ACTS.well(b, x, y, fx, fy, k, t, seed)
  local phase = (t * 0.9 + seed) % 1
  if phase < 0.35 then retro.rect(floor(x), floor(y + 6 * k + phase * 14 * k), 1, 1 + k, "ice", 1 - phase * 2) end
end

function ACTS.watch(b, x, y, fx, fy, k, t, seed)
  -- The lamp at the top of the post.
  retro.rect(floor(x - k), floor(y + 5 * k), 2 * k, 2 * k, "sun", 0.55 + 0.45 * sin(t * 3 + seed * 6))
end

function ACTS.monument(b, x, y, fx, fy, k, t, seed)
  local phase = (t * 0.4 + seed) % 1
  if phase < 0.18 then
    local a = sin(phase / 0.18 * math.pi)
    local gx, gy = floor(x), floor(y + 4 * k)
    retro.rect(gx - 2, gy, 5, 1, "white", a)
    retro.rect(gx, gy - 2, 1, 5, "white", a)
  end
end

function ACTS.barracks(b, x, y, fx, fy, k, t, seed)
  -- A sentry pacing the front of the yard.
  local pace = sin(t * 0.8 + seed * 6)
  person(floor(fx + pace * 9 * k), floor(fy - 1 - math.abs(pace) * 0), "wine", k, t, seed * 6)
  if k >= 1 then retro.rect(floor(fx + pace * 9) + 2, floor(fy) - 8, 1, 7, "slate", 1) end
end

function ACTS.shop(b, x, y, fx, fy, k, t, seed)
  -- A customer at the door, off and on.
  if (t * 0.15 + seed) % 1 < 0.5 then person(floor(fx - 5 * k), floor(fy - 3 * k), SHIRTS[1 + floor(seed * 7)], k, 0, 0) end
end

function ACTS.school(b, x, y, fx, fy, k, t, seed)
  -- Children in the yard at playtime.
  if (t * 0.05 + seed) % 1 < 0.4 then
    for j = 0, 2 do
      local a = t * 2.2 + j * 2.1
      person(floor(fx + cos(a) * 6 * k), floor(fy - 2 * k + sin(a) * 3 * k), SHIRTS[2 + j], k * 0.5, t, j)
    end
  end
end

function ACTS.exchange(b, x, y, fx, fy, k, t, seed)
  -- A pennant over the trade hall.
  local wave = floor(t * 5 + seed * 4) % 2
  retro.rect(floor(x), floor(y - 3 * k), 1, 5 * k, "bark", 1)
  retro.rect(floor(x) + 1, floor(y - 3 * k) + wave, 3 * k, 2 * k, "sun", 1)
end

-- Work going on at a building site: dust, and a hammer catching the light.
local function site(x, y, k, t, seed)
  local phase = (t * 1.1 + seed) % 1
  retro.rect(floor(x - 5 * k + seed * 10 * k), floor(y - 3 * k - phase * 6 * k), 2 * k, 2 * k, "cream", (1 - phase) * 0.6)
  if (t * 3 + seed * 5) % 1 < 0.15 then retro.rect(floor(x + (seed - 0.5) * 12 * k), floor(y - 5 * k), 1, 1, "sun", 1) end
end

-- A fishing boat off a port, on the first open water found beside it.
local function boat(w, b, k, t, seed)
  for d = 1, 2 do
    for _, s in ipairs(STEPS) do
      local x, y = b.x + (s[1] > 0 and b.w - 1 or 0) + s[1] * d, b.y + (s[2] > 0 and b.h - 1 or 0) + s[2] * d
      if x >= 0 and y >= 0 and x < N and y < N then
        local i = y * N + x + 1
        if w.terrain[i] == D.WATER and w.road[i] == 0 and not w.at[i] then
          local sx, sy = view.toScreen(x + 0.5 + sin(t * 0.3 + seed * 6) * 0.3, y + 0.5 + cos(t * 0.23 + seed * 4) * 0.3)
          sx, sy = floor(sx), floor(sy + sin(t * 2 + seed) * 1.2)
          if k >= 1 then
            retro.rect(sx - 3, sy, 7, 2, "bark", 1)
            retro.rect(sx - 2, sy + 2, 5, 1, "white", 0.35)
            retro.rect(sx, sy - 6, 1, 6, "bark", 1)
            retro.rect(sx + 1, sy - 6, 3, 4, "cream", 1)
          else
            retro.rect(sx - 1, sy, 3, 1, "bark", 1)
            retro.rect(sx, sy - 2, 1, 2, "cream", 1)
          end
          return
        end
      end
    end
  end
end

function L.draw(game)
  local town = game.towns[game.at]
  local w = town.world
  local t = love.timer.getTime()
  local tw, th = view.tile()
  local k = tw / 32
  local x0, y0, x1, y1 = bounds()

  -- Wind across the crops, and birds wheeling over the woods.
  local at, terrain, var, road = w.at, w.terrain, w.var, w.road
  for y = y0, y1 do
    for x = x0, x1 do
      local i = y * N + x + 1
      local b = at[i]
      if b and b.kind == "farm" and b.level >= 1 then
        local phase = (t * 0.45 - (x + y) * 0.11) % 1
        if phase < 0.22 then
          local sx, sy = view.toScreen(x + 0.5, y + 0.5)
          local a = sin(phase / 0.22 * math.pi) * 0.4
          retro.rect(floor(sx - 5 * k + var[i] % 5), floor(sy - 2 * k), 4 * k, 1, "white", a)
          retro.rect(floor(sx + 2 * k - var[i] % 3), floor(sy + 1 * k), 3 * k, 1, "white", a)
        end
      elseif not b and terrain[i] == D.FOREST and road[i] == 0 and var[i] % 13 == 0 then
        local a = t * 0.5 + var[i]
        local sx, sy = view.toScreen(x + 0.5, y + 0.5)
        sx, sy = floor(sx + cos(a) * 22 * k), floor(sy - 26 * k + sin(a) * 7 * k)
        local flap = floor(t * 5 + var[i]) % 2
        retro.rect(sx - 2, sy - flap, 2, 1, "black", 0.8)
        retro.rect(sx + 1, sy - flap, 2, 1, "black", 0.8)
        retro.rect(sx, sy + 1 - flap, 1, 1, "black", 0.8)
      end
    end
  end

  -- People and carts, hidden where a building or a tree stands in front of them.
  local folk = town.folk
  if folk then
    local hx, hy = (tw / 2) / 2, th / 2
    for _, p in ipairs(folk.list) do
      local fx, fy = p.x + (p.nx - p.x) * p.p, p.y + (p.ny - p.y) * p.p
      if p.p >= 1 then fx, fy = p.x, p.y end
      local tx, ty = floor(fx + 0.5), floor(fy + 0.5)
      if tx >= x0 and tx <= x1 and ty >= y0 and ty <= y1 and not tall(w, tx + 1, ty + 1) then
        local sx, sy = view.toScreen(fx + 0.5 + p.lane, fy + 0.5 - p.lane)
        sx, sy = floor(sx), floor(sy)
        if p.cart then cart(sx, sy, k, t, p.bob) else person(sx, sy, p.color, k, t, p.bob) end
      end
    end
  end

  -- What the buildings in view are doing.
  for _, b in ipairs(w.list) do
    local bx, by = b.x + b.w - 1, b.y + b.h - 1
    if bx >= x0 and bx <= x1 and by >= y0 and by <= y1 and b.kind ~= "farm" then
      local seed = hash(b.x, b.y)
      local fx, fy = view.toScreen(bx + 0.5, by + 1)
      if b.level == 0 then
        site(fx, fy - th / 2, k, t, seed)
      else
        local act = ACTS[b.kind]
        if act then
          local _, h = view.size(view.spriteFor(b))
          act(b, fx, fy + 1 - h * k, fx, fy, k, t, seed)
        end
        if b.kind == "port" then boat(w, b, k, t, seed) end
      end
    end
  end
end

return L
