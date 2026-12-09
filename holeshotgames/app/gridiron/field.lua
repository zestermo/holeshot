local retro = require("lib.retro")
local juice = require("lib.juice")
local sprites = require("lib.sprites")

-- The field is measured in yards: x runs 0..120 (end zones at 0-10 and 110-120), y runs 0..53.33 from the far
-- sideline to the near one. The view is tilted, so a yard is 6 px across and 4 px down; height lifts things by PZ.
-- Those are the wide camera's numbers. F.zoom scales PX, PY, PZ and the margins MT and MB together: 1 is the wide
-- camera and F.CLOSE the close one, so anything drawn on the field must read them each frame and multiply its own
-- pixel sizes by F.zoom.
local BASE = { PX = 6, PY = 4, PZ = 5, MT = 20, MB = 14 }
local F = { PX = 6, PY = 4, PZ = 5, LEN = 120, WID = 53.33, TOP = 24, VIEW = 192, MT = 20, MB = 14, zoom = 1, CLOSE = 1.5 }
F.MID = F.WID / 2

local cam = { x = 0, y = 0, want = 1 }
local floor = math.floor
local TURF_A, TURF_B = retro.pal.green, retro.mix("green", "lime", 0.16)
local APRON = retro.mix("green", "black", 0.45)
local CROWD = { "red", "sun", "sky", "white", "coral", "silver", "pink", "lime" }

-- What the ground looks like today. tier is the stadium level (1..5), fill the share of seats taken (0..1),
-- weather "clear", "rain" or "snow", night true for a game under lights, logo the home club's id or nil,
-- wind { x, y } in miles an hour as the screen shows it (x toward the right end, y toward the near sideline).
F.scene = { tier = 3, fill = 0.8, weather = "clear", night = false, wind = { x = 0, y = 0 } }

function F.setScene(o)
  o = o or {}
  F.scene = { tier = o.tier or 3, fill = o.fill or 0.8, weather = o.weather or "clear", night = o.night or false, logo = o.logo,
    wind = o.wind or { x = 0, y = 0 } }
end

-- The wide camera paints the 32-pixel badge at midfield; closer in, the 48-pixel one, shrunk while the camera
-- is still on its way.
local logoSheet, logoQuads
local function midfieldLogo(tid)
  if not logoSheet then
    logoSheet = sprites.sheet("gridiron_logos")
    logoQuads = { wide = {}, close = {} }
  end
  local m = logoSheet.meta
  local close = F.zoom > 1
  local size, set = close and m.field or m.big, close and logoQuads.close or logoQuads.wide
  set[tid] = set[tid] or sprites.quad(logoSheet, (tid - 1) * size, close and m.fieldY or 0, size, size)
  local sx, sy = F.sx(60), F.sy(F.MID)
  if sx < -size or sx > retro.W + size then return end
  local k = close and F.zoom / F.CLOSE or 1
  love.graphics.setColor(1, 1, 1, 0.6)
  love.graphics.draw(logoSheet.image, set[tid], floor(sx - size * k / 2), floor(sy - size * k / 2), 0, k, k)
end

function F.sx(x)
  return x * F.PX - cam.x
end

function F.sy(y)
  return F.TOP + F.MT + y * F.PY - cam.y
end

local function target(x, y, lead)
  local z = F.zoom
  local tx = (x + (lead or 0)) * F.PX - retro.W / 2
  local ty = F.MT + y * F.PY - F.VIEW / 2
  local worldH = F.MT + F.WID * F.PY + F.MB
  return math.max(-30 * z, math.min(F.LEN * F.PX - retro.W + 30 * z, tx)), math.max(0, math.min(worldH - F.VIEW, ty))
end

-- Scales the field about the middle of the view.
local function scale(z)
  local cx, cy = (cam.x + retro.W / 2) / F.PX, (cam.y + F.VIEW / 2 - F.MT) / F.PY
  F.zoom = z
  for k, v in pairs(BASE) do F[k] = v * z end
  cam.x, cam.y = cx * F.PX - retro.W / 2, F.MT + cy * F.PY - F.VIEW / 2
end

-- Asks for the wide camera (1) or the close one (F.CLOSE). F.follow moves there over about a quarter of a second;
-- now = true, or the next F.snapTo, jumps.
function F.setZoom(z, now)
  cam.want = z
  if now then scale(z) end
end

function F.snapTo(x, y, lead)
  if F.zoom ~= cam.want then scale(cam.want) end
  cam.x, cam.y = target(x, y, lead)
end

function F.follow(dt, x, y, lead, speed)
  if F.zoom ~= cam.want then
    local step = dt * 1.8
    scale(F.zoom < cam.want and math.min(cam.want, F.zoom + step) or math.max(cam.want, F.zoom - step))
  end
  local tx, ty = target(x, y, lead)
  local k = math.min(1, dt * (speed or 5))
  cam.x = cam.x + (tx - cam.x) * k
  cam.y = cam.y + (ty - cam.y) * k
end

local function hash(i)
  local v = math.sin(i * 127.1) * 43758.5453
  return v - math.floor(v)
end

local function posts(x)
  local z = F.zoom
  local sx = F.sx(x)
  if sx < -20 * z or sx > retro.W + 20 * z then return end
  local y0, y1, ym = F.sy(F.MID - 3.1), F.sy(F.MID + 3.1), F.sy(F.MID)
  local w = floor(2 * z)
  -- A dark edge keeps the posts clear of the paint in the end zone.
  retro.rect(sx - 1, y0 - 34 * z - 1, w + 2, 22 * z + 1, "black", 0.55)
  retro.rect(sx - 1, y1 - 34 * z - 1, w + 2, 22 * z + 1, "black", 0.55)
  retro.rect(sx - 1, y0 - 12 * z, w + 2, y1 - y0 + 1, "black", 0.55)
  retro.rect(sx, ym - 12 * z, w, 12 * z, "gold")
  retro.rect(sx, y0 - 12 * z, w, y1 - y0, "sun")
  retro.rect(sx, y0 - 34 * z, w, 22 * z, "sun")
  retro.rect(sx, y1 - 34 * z, w, 22 * z, "sun")
  retro.rect(sx + w, ym - 2 * z, 1, 2 * z, "black", 0.3)
end

local function endZone(x0, team)
  local sx = F.sx(x0)
  if sx > retro.W or sx + 10 * F.PX < 0 then return end
  local h = F.WID * F.PY
  retro.rect(sx, F.sy(0), 10 * F.PX, h, retro.mix(team.jersey, "green", 0.3))
  retro.dither(sx, F.sy(0), 10 * F.PX, h, "black", 0.12)
  juice.text(team.name, sx + 5 * F.PX, F.sy(F.MID), { s = F.zoom > 1.2 and 4 or 3, r = x0 == 0 and -math.pi / 2 or math.pi / 2, c = team.helmet, shadow = "black", a = 0.9 })
end

-- left and right are the teams whose end zones sit at x = 0 and x = 110. los and gain are field x values or nil.
function F.draw(left, right, los, gain)
  local z = F.zoom
  local top, h = F.sy(0), F.WID * F.PY
  retro.rect(0, F.TOP, retro.W, F.VIEW, APRON)

  -- The far stand: a bigger stadium has more rows, and empty seats show when the crowd is thin.
  local sc = F.scene
  local wall = top - F.MT
  if wall + 14 * z > F.TOP then
    local rows = sc.tier >= 4 and 3 or (sc.tier >= 2 and 2 or 1)
    local standH = (rows * 4 + 2) * z
    local y0 = wall + 12 * z - standH
    retro.rect(0, wall - 4 * z, retro.W, 16 * z, sc.tier >= 3 and "night" or APRON)
    retro.rect(0, y0, retro.W, standH, "steel")
    local pitch = 4 * z
    local first = floor(cam.x / pitch)
    for i = first, first + retro.W / pitch + 1 do
      for r = 0, rows - 1 do
        local k = hash(i + r * 31.7)
        local taken = hash(i * 1.37 + r * 9.1) < sc.fill
        local x = i * pitch + (r % 2) * 2 * z - cam.x
        if taken then
          retro.rect(x, y0 + (1 + r * 4 + floor(k * 2)) * z, 2 * z, 2 * z, CROWD[1 + floor(k * 97) % #CROWD])
        else
          retro.rect(x, y0 + (2 + r * 4) * z, 2 * z, z, "slate", 0.6)
        end
      end
    end
    if sc.tier >= 5 then
      -- floodlight banks along the roof
      for i = floor(cam.x / (80 * z)), floor((cam.x + retro.W) / (80 * z)) + 1 do
        local x = (i * 80 + 30) * z - cam.x
        retro.rect(x, y0 - 3 * z, 14 * z, 3 * z, "silver")
        retro.rect(x + z, y0 - 2 * z, 12 * z, z, sc.night and "white" or "sun")
      end
    end
    retro.rect(0, wall + 12 * z, retro.W, 2 * z, "night")
  end

  -- Band edges are cut on whole pixels so no seam shows while the camera is moving in or out.
  for band = 2, 21 do
    local sx, ex = floor(F.sx(band * 5)), floor(F.sx(band * 5 + 5))
    if sx < retro.W and ex > 0 then
      retro.rect(sx, top, ex - sx, h, band % 2 == 0 and TURF_A or TURF_B)
    end
  end
  endZone(0, left)
  endZone(110, right)
  if sc.logo then midfieldLogo(sc.logo) end

  local y1, y2 = F.sy(20), F.sy(33.33)
  local edge, num = floor(2 * z), z > 1.2 and 3 or 2
  for yd = 10, 110 do
    local sx = floor(F.sx(yd))
    if sx > -18 and sx < retro.W + 18 then
      if yd % 5 == 0 then
        local goal = yd == 10 or yd == 110
        retro.rect(sx, top, goal and edge or 1, h, "white", goal and 1 or 0.7)
        if yd % 10 == 0 and not goal then
          local n = 50 - math.abs(yd - 60)
          retro.text(n, sx + 1, F.sy(7), { s = num, align = "center", c = "white", a = 0.5 })
          retro.text(n, sx + 1, F.sy(43), { s = num, align = "center", c = "white", a = 0.5 })
        end
      else
        retro.rect(sx, y1, 1, 3 * z, "white", 0.55)
        retro.rect(sx, y2, 1, 3 * z, "white", 0.55)
      end
    end
  end

  local x0, len = F.sx(0), F.LEN * F.PX
  retro.rect(x0 - edge, top - edge, len + edge * 2, edge, "white")
  retro.rect(x0 - edge, top + h, len + edge * 2, edge, "white")
  retro.rect(x0 - edge, top, edge, h, "white")
  retro.rect(x0 + len, top, edge, h, "white")

  if gain and gain < 110 then retro.rect(F.sx(gain), top, edge, h, "sun", 0.85) end
  if los then retro.rect(F.sx(los), top, 1, h, "sky", 0.9) end

  posts(0)
  posts(F.LEN)
end

-- Rain, snow and the dark of a night game, drawn over the players.
function F.drawWeather()
  local sc = F.scene
  local t = love.timer.getTime()
  if sc.night then retro.rect(0, F.TOP, retro.W, F.VIEW, "navy", 0.16) end
  if sc.weather == "rain" then
    retro.rect(0, F.TOP, retro.W, F.VIEW, "steel", 0.1)
    for i = 1, 46 do
      local x = (hash(i) * 400 - t * 60 - cam.x * 0.5) % (retro.W + 20) - 10
      local y = F.TOP + (hash(i + 0.37) * F.VIEW + t * (260 + hash(i + 0.9) * 80)) % F.VIEW
      retro.rect(x, y, 1, 5, "ice", 0.55)
    end
  elseif sc.weather == "snow" then
    retro.rect(0, F.TOP, retro.W, F.VIEW, "white", 0.07)
    for i = 1, 40 do
      local x = (hash(i) * 400 + math.sin(t * 1.3 + i) * 6 - cam.x * 0.5) % (retro.W + 20) - 10
      local y = F.TOP + (hash(i + 0.37) * F.VIEW + t * (26 + hash(i + 0.9) * 22)) % F.VIEW
      retro.rect(x, y, 2, 2, "white", 0.85)
    end
  end
end

return F
