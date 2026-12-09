local retro = require("lib.retro")
local input = require("lib.input")
local sprites = require("lib.sprites")

-- Pictures of the console's buttons, drawn by pixel-art/gridiron/buttons.py: the four face buttons in their
-- colours, the shoulder buttons and triggers, the D-pad and a stick. A face button can be shown in its place in
-- the diamond of four, so the player sees which one it is without reading its letter.
local Pad = {}
local floor, max = math.floor, math.max
local sheet, quads
local OFF = { up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } }
local FACES = { "a", "b", "x", "y" }

local function quad(name)
  if not sheet then sheet, quads = sprites.sheet("gridiron_buttons"), {} end
  local m = sheet.meta[name]
  if not m then return nil end
  if not quads[name] then quads[name] = sprites.quad(sheet, m[1], m[2], m[3], m[4]) end
  return quads[name], m[3], m[4]
end

function Pad.width(name)
  local _, w = quad(name)
  return w or 0
end

-- Draws the picture with its top-left corner at x, y and returns its width.
function Pad.icon(name, x, y, a)
  local q, w = quad(name)
  if not q then return 0 end
  love.graphics.setColor(1, 1, 1, a or 1)
  love.graphics.draw(sheet.image, q, floor(x), floor(y))
  return w
end

-- Which way face button btn lies from the middle of the diamond: dx, dy, each -1, 0 or 1.
function Pad.offset(btn)
  local o = OFF[input.spot(btn)]
  return o[1], o[2]
end

-- The picture centred on cx, cy.
function Pad.centred(name, cx, cy, a)
  local q, w, h = quad(name)
  if not q then return end
  love.graphics.setColor(1, 1, 1, a or 1)
  love.graphics.draw(sheet.image, q, floor(cx - (w - 1) / 2), floor(cy - (h - 1) / 2))
end

-- The diamond centred on cx, cy: btn drawn whole in its place and a thin circle where each of the other three
-- sits. hot rings the button. A shoulder button has no place in the diamond and is drawn alone.
function Pad.diamond(btn, cx, cy, hot, a)
  cx, cy = floor(cx), floor(cy)
  local spot = input.spot(btn)
  if not spot then
    if hot then retro.rect(cx - 6, cy - 6, 13, 13, "white", a) end
    Pad.centred(btn, cx, cy, a)
    return
  end
  for _, f in ipairs(FACES) do
    local o = OFF[input.spot(f)]
    if f ~= btn then Pad.centred("ring", cx + o[1] * 5 + 0.5, cy + o[2] * 5 + 0.5, (a or 1) * 0.85) end
  end
  local o = OFF[spot]
  if hot then Pad.centred("halo", cx + o[1] * 5, cy + o[2] * 5, a) end
  Pad.centred(btn, cx + o[1] * 5, cy + o[2] * 5, a)
end

-- The move pad: all four face buttons, each in its place with what it does now written beside it, on a dark plate
-- whose top-left corner (side "left") or top-right corner (side "right") is at x, y. list[btn] is { label, ready };
-- a button with nothing to do is a thin circle, and one that is not ready is dim.
function Pad.moves(x, y, list, side)
  local lw, rw = 14, 14
  for _, f in ipairs(FACES) do
    local e, spot = list[f], input.spot(f)
    if e then
      local w = retro.width(e[1])
      if spot == "left" then lw = max(lw, w + 17) elseif spot == "right" then rw = max(rw, w + 27) else rw = max(rw, w + 18) end
    end
  end
  local w = lw + rw + 8
  x = floor(side == "right" and x - w or x)
  y = floor(y)
  local cx, cy = x + lw + 4, y + 15
  retro.rect(x, y, w, 31, "black", 0.5)
  retro.rect(x, y, w, 1, "white", 0.12)
  for _, f in ipairs(FACES) do
    local e, spot = list[f], input.spot(f)
    local o = OFF[spot]
    local bx, by = cx + o[1] * 9, cy + o[2] * 9
    if not e then
      Pad.centred("ring", bx + 0.5, by + 0.5, 0.6)
    else
      local k = e[2] == false and 0.3 or 1
      Pad.centred(f, bx, by, k)
      local c = e[2] == false and "silver" or "white"
      if spot == "left" then
        retro.text(e[1], bx - 7, by - 3, { align = "right", c = c, a = k, shadow = true })
      else
        retro.text(e[1], bx + 8, by - 3, { c = c, a = k, shadow = true })
      end
    end
  end
end

return Pad
