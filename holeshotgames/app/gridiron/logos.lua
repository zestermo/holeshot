local sprites = require("lib.sprites")
local T = require("gridiron.teams")

-- The emblem sheet: every club, the league, the two conferences, then the spare emblems, each drawn at 96, 48, 32 and 16 pixels
-- by pixel-art/gridiron/logos.py. A club's emblem has the club's id; Logo.LEAGUE and Logo.conf(n) give the rest.
local Logo = { LEAGUE = 33, SIZES = { 96, 48, 32, 16 } }
local floor = math.floor
local sheet, quads

local function open()
  sheet, quads = sprites.sheet("gridiron_logos"), {}
  Logo.LEAGUE = sheet.meta.league
end

-- The emblem of conference 1 (Pacific) or 2 (Atlantic).
function Logo.conf(n)
  if not sheet then open() end
  return sheet.meta.conf[n]
end

-- The emblems no club wears, for a coach founding his own: first (the id of the first one) and list, each entry
-- the name that goes with the emblem and the two colours it is drawn in.
function Logo.spare()
  if not sheet then open() end
  return sheet.meta.spare or { first = 0, list = {} }
end

-- Draws emblem id with its top-left corner at x, y. size is 96, 48, 32 (the default) or 16; alpha and scale
-- are optional, and scale is only for an emblem on its way to its place, never for a size that is not drawn.
-- A club is drawn with the emblem it wears in the career that is open (T.custom); raw draws emblem id itself.
function Logo.draw(id, x, y, size, alpha, scale, raw)
  if not sheet then open() end
  if not raw and T[id] then id = T[id].logo end
  size = size or 32
  local m = sheet.meta
  local key = size * 100 + id
  local q = quads[key]
  if not q then
    q = sprites.quad(sheet, ((id - 1) % m.cols) * size, m.top[size] + floor((id - 1) / m.cols) * size, size, size)
    quads[key] = q
  end
  love.graphics.setColor(1, 1, 1, alpha or 1)
  love.graphics.draw(sheet.image, q, floor(x), floor(y), 0, scale or 1, scale or 1)
end

return Logo
