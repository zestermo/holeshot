local sprites = require("lib.sprites")

-- The honours sheet, drawn by pixel-art/gridiron/honours.py: the sixteen rivalry trophies at 48 and 24 pixels
-- (in the order of T.TROPHIES) and the four medals of Great Moments at 24 and 12 (none, bronze, silver, gold).
local Honours = {}
local floor = math.floor
local sheet, quads

local function quad(kind, i, big)
  if not sheet then sheet, quads = sprites.sheet("gridiron_honours"), {} end
  local m = sheet.meta[kind]
  local key = kind .. i .. (big and "b" or "s")
  if not quads[key] then
    local size = big and m.big or m.small
    quads[key] = sprites.quad(sheet, (i - 1) * size, big and m.bigY or m.smallY, size, size)
  end
  return quads[key]
end

-- Trophy k with its top-left corner at x, y: 48 pixels square with big, else 24.
function Honours.trophy(k, x, y, big, alpha)
  local q = quad("trophy", k, big)
  love.graphics.setColor(1, 1, 1, alpha or 1)
  love.graphics.draw(sheet.image, q, floor(x), floor(y))
end

-- Medal j (0 none, 1 bronze, 2 silver, 3 gold) with its top-left corner at x, y: 24 pixels with big, else 12.
function Honours.medal(j, x, y, big, alpha)
  local q = quad("medal", j + 1, big)
  love.graphics.setColor(1, 1, 1, alpha or 1)
  love.graphics.draw(sheet.image, q, floor(x), floor(y))
end

return Honours
