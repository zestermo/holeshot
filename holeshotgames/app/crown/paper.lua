-- The one look every dialog in the game shares: a parchment sheet hung between two wooden rods that unrolls as it
-- opens, a carved heading with an ink rule that draws itself, ink text, and a wax seal that marks the lit row.
local retro = require("lib.retro")
local juice = require("lib.juice")
local skin = require("crown.skin")

local P = {}

local floor, min, max = math.floor, math.min, math.max

P.ink, P.faded = skin.ink, skin.faded
P.wax = retro.mix("wine", "black", 0.4)       -- lit rows and headings
P.bad = retro.pal.wine                        -- costs that cannot be paid, and warnings
P.good = retro.mix("green", "black", 0.5)
P.note = retro.mix("brown", "black", 0.15)    -- advice and things still to come

-- Panels were first written for dark boards; this maps the colour names their lines carry onto inks.
local TONE = {
  cream = P.ink, white = P.ink, night = P.ink, silver = P.faded, slate = P.faded, lime = P.good, green = P.good,
  coral = P.bad, wine = P.bad, red = P.bad, sun = P.note, gold = P.note, ice = retro.mix("navy", "black", 0.2),
}

function P.tone(name)
  if type(name) == "table" then return name end
  return TONE[name] or P.ink
end

local function clamp(v)
  return max(0, min(1, v))
end

local cur = { x = 0, y = 0, w = 0, shown = 0 }

-- Starts a sheet for a dialog that has been open t seconds. Draw the dialog's contents next, then call P.close.
-- Returns the y at which the contents start.
function P.open(x, y, w, h, t, title)
  local shown = floor(h * (1 - (1 - clamp(t / 0.3)) ^ 3))
  cur.x, cur.y, cur.w, cur.shown = x, y, w, shown
  skin.sheet(x, y, w, h, shown)
  retro.clip(x, y, w, shown)
  if not title then return y + 8 end
  title = skin.title(title)
  local tw = retro.displayWidth("crown_head", title)
  if tw <= w - 16 then
    skin.head(title, x + w / 2, y + 5, { align = "center", c = P.wax })
  else
    -- Too long for the sheet: carved a little smaller.
    local s = (w - 16) / tw
    skin.head(title, x + w / 2, y + 5 + floor(17 * (1 - s) / 2), { align = "center", c = P.wax, s = s })
    tw = w - 16
  end
  skin.rule(x + w / 2, y + 25, min(w - 24, tw + 44), (t - 0.12) / 0.35)
  return y + 33
end

function P.close()
  retro.clip()
  skin.rod(cur.x, cur.y - 4, cur.w)
  skin.rod(cur.x, cur.y + cur.shown - 1, cur.w)
end

-- The wax seal beside the lit row of a list. It slides to its row on a spring and stamps when the row changes.
-- m is the dialog, key says which row is lit, ry is that row's top. Returns the seal's row top as drawn.
function P.marker(m, key, x, ry, rowH)
  local dt = min(love.timer.getDelta(), 1 / 20)
  if not m.mark then
    m.mark, m.stamp = juice.spring(ry, 240, 19), juice.spring(1, 320, 12)
    m.markKey, m.movedT = key, m.t
  end
  if m.markKey ~= key then
    m.markKey, m.movedT = key, m.t
    m.stamp:kick(-3)
  end
  m.mark.target = ry
  m.mark:update(dt)
  m.stamp:update(dt)
  skin.seal(x, m.mark.x + rowH / 2 - 1, 0.8 * m.stamp.x)
  return m.mark.x
end

-- The ink line under the lit row. It draws itself again each time the row changes.
function P.underline(m, x, y, w)
  local k = clamp((m.t - (m.movedT or 0)) / 0.2)
  retro.rect(x, y, floor(w * k), 1, P.wax)
end

-- A thin ink line across a sheet.
function P.line(x, y, w)
  retro.rect(x, y, w, 1, P.faded, 0.7)
end

-- A number between two arrows, for dialogs that ask how many.
function P.amount(cx, y, n, lo, hi)
  local nudge = math.sin(love.timer.getTime() * 5) * 1.5
  local w = retro.displayWidth("crown_big", tostring(n))
  skin.big(tostring(n), cx, y, { align = "center", c = P.ink })
  retro.text("<", cx - w / 2 - 14 - nudge, y + 11, { c = n > lo and P.wax or P.faded })
  retro.text(">", cx + w / 2 + 9 + nudge, y + 11, { c = n < hi and P.wax or P.faded })
end

-- A wax seal that lands with a small overshoot. age is seconds since it was stamped.
function P.stamp(cx, cy, age, size, color)
  if age <= 0 then return end
  local s = size * (1 + 0.9 * math.exp(-age * 10) * math.cos(age * 16))
  skin.seal(cx, cy, s, color)
end

return P
