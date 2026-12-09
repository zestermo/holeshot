-- The isometric camera and everything drawn on the map. Zoom 1 is the 32x16 town view, zoom 2 the 16x8 overview.
local retro = require("lib.retro")
local sprites = require("lib.sprites")
local D = require("crown.data")

local N = D.N
local SX, SY = 160, 122          -- where the camera's centre sits on screen
local EDGE_X, EDGE_TOP, EDGE_BOTTOM = 44, 50, 196

local V = { zoom = 1, cx = N / 2, cy = N / 2 }

local sheet, batch
local quads, sizes = {}, {}
local sets = {}                  -- per zoom: plain sprite name -> quad and size
local builtZoom

local GROUND = {
  [D.GRASS] = { "grass1", "grass2", "grass3" },
  [D.FOREST] = { "floor1" },
  [D.SAND] = { "sand1", "sand2" },
  [D.ROCK] = { "rock1" },
  [D.WATER] = { "water1", "water2" },
}
local PLOT = { [D.RES] = "plot_res", [D.FARM] = "plot_farm", [D.IND] = "plot_ind", [D.COM] = "plot_com" }
local ROAD, CROP, FILL, BRIDGE = {}, {}, {}, {}
for m = 0, 15 do ROAD[m], BRIDGE[m] = "road" .. m, "bridge" .. m end
for k = 0, 3 do FILL[k] = "fill" .. k end
for stage = 0, 3 do CROP[stage] = "crop" .. stage end

function V.load()
  if sheet then return end
  sheet = sprites.sheet("crown")
  for name, r in pairs(sheet.meta.sprites) do
    quads[name] = sprites.quad(sheet, r[1], r[2], r[3], r[4])
    sizes[name] = r
  end
  for zoom, prefix in ipairs({ "", "o_" }) do
    local set = { q = {}, s = {} }
    for name in pairs(sheet.meta.sprites) do
      if not name:match("^%a_") then   -- o_ overview, i_ icons and w_ world-map pieces have no second size
        set.q[name] = assert(quads[prefix .. name], "Crown sheet is missing " .. prefix .. name)
        set.s[name] = sizes[prefix .. name]
      end
    end
    sets[zoom] = set
  end
  batch = love.graphics.newSpriteBatch(sheet.image, 10000)
end

function V.dirty()
  builtZoom = nil
end

function V.tile()
  if V.zoom == 1 then return 32, 16 end
  return 16, 8
end

-- Screen position of tile-space (0, 0), kept on the half-unit grid so sprites land on whole canvas pixels.
function V.origin()
  local tw, th = V.tile()
  local wx, wy = (V.cx - V.cy) * tw / 2, (V.cx + V.cy) * th / 2
  return math.floor((SX - wx) * 2 + 0.5) / 2, math.floor((SY - wy) * 2 + 0.5) / 2
end

-- fx, fy are tile coordinates and may be fractional: a tile's own corner is its top point.
function V.toScreen(fx, fy)
  local tw, th = V.tile()
  local ox, oy = V.origin()
  return ox + (fx - fy) * tw / 2, oy + (fx + fy) * th / 2
end

function V.toTile(sx, sy)
  local tw, th = V.tile()
  local ox, oy = V.origin()
  local u, v = (sx - ox) / (tw / 2), (sy - oy) / (th / 2)
  return (u + v) / 2, (v - u) / 2
end

-- Moves the camera by a distance in screen units.
function V.pan(dx, dy)
  local tw, th = V.tile()
  local u, v = dx / (tw / 2), dy / (th / 2)
  V.cx = math.max(0, math.min(N, V.cx + (u + v) / 2))
  V.cy = math.max(0, math.min(N, V.cy + (v - u) / 2))
end

-- Eases the camera until the tile is back inside the comfortable middle of the screen.
function V.follow(x, y, dt)
  local sx, sy = V.toScreen(x + 0.5, y + 0.5)
  local dx, dy = 0, 0
  if sx < EDGE_X then dx = sx - EDGE_X elseif sx > retro.W - EDGE_X then dx = sx - (retro.W - EDGE_X) end
  if sy < EDGE_TOP then dy = sy - EDGE_TOP elseif sy > EDGE_BOTTOM then dy = sy - EDGE_BOTTOM end
  if dx ~= 0 or dy ~= 0 then
    local k = math.min(1, dt * 8)
    V.pan(dx * k, dy * k)
  end
end

function V.setZoom(z)
  V.zoom = z
end

function V.spriteFor(b)
  if b.level == 0 then return "site" end
  local name = b.kind == "house" and D.HOUSE[b.level].sprite or b.kind
  -- The hall is always kept in the look of the age; the rest wear the age they were raised in.
  local look = b.kind == "hall" and V.look or b.look or 1
  if look > 1 and quads[name .. look] then return name .. look end
  return name
end

local function rebuild(w, c)
  local tw, th = V.tile()
  local hw, hh = tw / 2, th / 2
  local set = sets[V.zoom]
  local q, s = set.q, set.s
  local terrain, road, zone, at, var = w.terrain, w.road, w.zone, w.at, w.var
  local stage = math.min(3, 1 + math.floor(c.tick / D.CROP_TICKS))
  batch:clear()
  for y = 0, N - 1 do
    for x = 0, N - 1 do
      local i = y * N + x + 1
      local b = at[i]
      local name
      if road[i] == 1 then
        name = (terrain[i] == D.WATER and BRIDGE or ROAD)[w:roadMask(x, y)]
      elseif b and b.kind == "farm" then
        name = CROP[b.level >= 1 and stage or 0]
      elseif not b and PLOT[zone[i]] then
        name = PLOT[zone[i]]
      else
        local g = GROUND[b and D.GRASS or terrain[i]]
        name = g[var[i] % #g + 1]
      end
      local px, py = (x - y) * hw - hw, (x + y) * hh
      batch:add(q[name], px, py)
      if road[i] == 1 and terrain[i] ~= D.WATER then
        -- Where a corner is ringed by road, pave it, so wide roads and squares have no grass in the middle.
        local n, e = y > 0 and road[i - N] == 1, x < N - 1 and road[i + 1] == 1
        local s2, w2 = y < N - 1 and road[i + N] == 1, x > 0 and road[i - 1] == 1
        if n and w2 and road[i - N - 1] == 1 then batch:add(q[FILL[0]], px, py) end
        if n and e and road[i - N + 1] == 1 then batch:add(q[FILL[1]], px, py) end
        if s2 and e and road[i + N + 1] == 1 then batch:add(q[FILL[2]], px, py) end
        if s2 and w2 and road[i + N - 1] == 1 then batch:add(q[FILL[3]], px, py) end
      end
    end
  end
  -- Everything that stands up, back to front. A building is drawn from the tile of its footprint nearest the viewer.
  for d = 0, 2 * N - 2 do
    for x = math.max(0, d - N + 1), math.min(d, N - 1) do
      local y = d - x
      local i = y * N + x + 1
      local b = at[i]
      local name
      if b then
        if b.kind ~= "farm" and x == b.x + b.w - 1 and y == b.y + b.h - 1 then name = V.spriteFor(b) end
      elseif road[i] == 0 then
        if terrain[i] == D.FOREST then
          name = var[i] % 3 == 0 and "tree2" or "tree1"
        elseif terrain[i] == D.ROCK and var[i] % 2 == 0 then
          name = "boulder"
        end
      end
      if name then
        local r = s[name]
        batch:add(q[name], (x - y) * hw - r[3] / 2, (x + y) * hh + th + 1 - r[4])
      end
    end
  end
end

function V.drawMap(w, c)
  if w.gfx or builtZoom ~= V.zoom then
    rebuild(w, c)
    w.gfx = false
    builtZoom = V.zoom
  end
  local ox, oy = V.origin()
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(batch, ox, oy)
end

-- Glints on the water in view; town zoom only.
function V.drawGlints(w)
  if V.zoom ~= 1 then return end
  local t = love.timer.getTime()
  local x0, y0, x1, y1 = N, N, 0, 0
  for _, p in ipairs({ { 0, 14 }, { retro.W, 14 }, { 0, 228 }, { retro.W, 228 } }) do
    local fx, fy = V.toTile(p[1], p[2])
    x0, y0 = math.min(x0, math.floor(fx)), math.min(y0, math.floor(fy))
    x1, y1 = math.max(x1, math.floor(fx)), math.max(y1, math.floor(fy))
  end
  x0, y0, x1, y1 = math.max(0, x0), math.max(0, y0), math.min(N - 1, x1), math.min(N - 1, y1)
  local ox, oy = V.origin()
  local terrain, var = w.terrain, w.var
  for y = y0, y1 do
    for x = x0, x1 do
      local i = y * N + x + 1
      if terrain[i] == D.WATER and w.road[i] == 0 then
        local v = var[i]
        local phase = (t * 0.5 + v / 256) % 1
        if v % 3 == 0 and phase < 0.3 then
          retro.rect(ox + (x - y) * 16 + v % 11 - 6, oy + (x + y) * 8 + 4 + v % 7, 3, 1, "white", math.sin(phase / 0.3 * math.pi) * 0.7)
        end
      end
    end
  end
end

local function stamp(name, x, y, color, alpha)
  local tw, th = V.tile()
  local ox, oy = V.origin()
  retro.color(color, alpha)
  love.graphics.draw(sheet.image, sets[V.zoom].q[name], ox + (x - y) * tw / 2 - tw / 2, oy + (x + y) * th / 2)
end

-- A flat tint over one tile.
function V.tint(x, y, color, alpha)
  stamp("tile", x, y, color, alpha)
end

-- The outline of one tile.
function V.ring(x, y, color, alpha)
  stamp("ring", x, y, color, alpha)
end

-- A see-through building standing with its far corner on tile x, y.
function V.ghost(kind, x, y, alpha, tint)
  local def = D.BUILD[kind]
  local tw, th = V.tile()
  local ox, oy = V.origin()
  local fx, fy = x + def.w - 1, y + def.h - 1
  local r = sets[V.zoom].s[kind]
  love.graphics.setColor(tint[1], tint[2], tint[3], alpha)
  love.graphics.draw(sheet.image, sets[V.zoom].q[kind], ox + (fx - fy) * tw / 2 - r[3] / 2, oy + (fx + fy) * th / 2 + th + 1 - r[4])
end

-- Any sprite by its full sheet name, for the HUD, the panels and the title screen.
function V.plain(name, x, y, alpha, scale)
  love.graphics.setColor(1, 1, 1, alpha or 1)
  love.graphics.draw(sheet.image, assert(quads[name], "No crown sprite " .. name), x, y, 0, scale or 1, scale or 1)
end

-- The sheet image and a quad from it, for the modules that build their own sprite batches.
function V.image()
  return sheet.image
end

function V.quad(name)
  return assert(quads[name], "No crown sprite " .. name)
end

function V.size(name)
  local r = assert(sizes[name], "No crown sprite " .. name)
  return r[3], r[4]
end

return V
