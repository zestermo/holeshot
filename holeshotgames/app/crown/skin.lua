local retro = require("lib.retro")
local sfx = require("lib.sfx")
local juice = require("lib.juice")

-- Crown & Country's own look for everything the shared shell draws, and the pieces its own panels reuse.
-- The language is a royal chronicle: parchment sheets on wooden rods, roman capitals as if cut in stone,
-- ink rules that draw themselves and wax seals that stamp. Text is mixed case (S.mixed).
local S = { mixed = true }
local lg = love.graphics
local W, H = retro.W, retro.H
local floor, min, max, sin = math.floor, math.min, math.max, math.sin
local PAPER = retro.pal.cream
local PAPER_LO = retro.mix("cream", "brown", 0.28)
local PAPER_HI = retro.mix("cream", "white", 0.5)
local INK = retro.mix("bark", "black", 0.35)
local FADED = retro.mix("bark", "cream", 0.2)
local WAX = retro.pal.wine
local WAX_LO = retro.mix("wine", "black", 0.4)
S.ink, S.faded, S.paper = INK, FADED, PAPER

local function clamp(v)
  return max(0, min(1, v))
end

local function ease(t, k)
  return 1 - math.exp(-max(0, t) * (k or 10))
end

local function hash(i)
  local v = sin(i * 127.1) * 43758.5453
  return v - floor(v)
end

-- "NEW GAME" becomes "New Game", which the display faces draw as a capital and small capitals.
function S.title(s)
  return (tostring(s):lower():gsub("(%a)(%a*)", function(a, b) return a:upper() .. b end))
end

function S.head(s, x, y, o)
  return retro.display("crown_head", s, x, y, o)
end

function S.big(s, x, y, o)
  return retro.display("crown_big", s, x, y, o)
end

-- A wooden rod with a brass knob at each end; scrolls hang from these.
function S.rod(x, y, w)
  retro.rect(x - 5, y + 1, w + 10, 5, "black", 0.35)
  retro.rect(x - 5, y, w + 10, 5, "bark")
  retro.rect(x - 5, y, w + 10, 1, "brown")
  retro.rect(x - 5, y + 4, w + 10, 1, "black", 0.4)
  for _, kx in ipairs({ x - 8, x + w + 4 }) do
    retro.rect(kx, y - 1, 4, 7, "gold")
    retro.rect(kx, y - 1, 4, 1, "sun")
    retro.rect(kx, y + 5, 4, 1, "brown")
  end
end

-- A sheet of parchment with worn edges. It can be drawn part unrolled: shown is how many pixels of h are out.
function S.sheet(x, y, w, h, shown)
  shown = shown or h
  if shown <= 0 then return end
  retro.clip(x - 2, y, w + 4, shown)
  retro.rect(x + 2, y + 2, w, h, "black", 0.3)
  retro.rect(x, y, w, h, PAPER)
  retro.rect(x, y, w, 2, PAPER_HI)
  retro.rect(x, y, 2, h, PAPER_LO)
  retro.rect(x + w - 2, y, 2, h, PAPER_LO)
  -- Nicks along both edges and a few foxed patches, fixed by position so they never shimmer.
  for i = 0, floor(h / 5) do
    if hash(i + x) < 0.45 then retro.rect(x, y + i * 5, 1, 2, "black", 0.28) end
    if hash(i + x + 40) < 0.45 then retro.rect(x + w - 1, y + i * 5 + 2, 1, 2, "black", 0.28) end
  end
  for i = 1, 5 do
    local px, py = x + 8 + hash(i * 3 + w) * (w - 30), y + 8 + hash(i * 7 + h) * (h - 24)
    retro.dither(px, py, 10 + floor(hash(i) * 14), 4 + floor(hash(i + 9) * 5), PAPER_LO, 0.5)
  end
  retro.clip()
end

-- A rule in ink with a diamond at its middle. k is how much of it has been drawn, 0..1.
function S.rule(cx, y, w, k, c)
  local half = floor(w / 2 * clamp(k))
  if half < 2 then return end
  retro.rect(cx - half, y, half * 2, 1, c or INK)
  retro.rect(cx - 1, y - 1, 3, 3, c or INK)
  retro.rect(cx, y - 2, 1, 5, c or INK)
  retro.rect(cx - half, y - 1, 1, 3, c or INK)
  retro.rect(cx + half - 1, y - 1, 1, 3, c or INK)
end

-- A wax seal with a little crown pressed into it. s scales it; it is about 13 pixels across at 1.
function S.seal(cx, cy, s, c)
  s = s or 1
  retro.circle(cx + 1, cy + 1.5, 6.5 * s, "black", 0.35)
  retro.circle(cx, cy, 6.5 * s, c and retro.mix(c, "black", 0.4) or WAX_LO)
  retro.circle(cx - 0.5, cy - 0.5, 5.3 * s, c or WAX)
  retro.circle(cx - 2 * s, cy - 2.4 * s, 1.4 * s, "white", 0.25)
  if s > 0.7 then
    local x, y = floor(cx - 3), floor(cy - 1)
    retro.rect(x, y + 2, 7, 2, "sun")
    retro.rect(x, y, 1, 2, "sun")
    retro.rect(x + 3, y - 1, 1, 3, "sun")
    retro.rect(x + 6, y, 1, 2, "sun")
  end
end

-- ---------------------------------------------------------------- menu

local Menu = {}
Menu.__index = Menu

function S.menu(items)
  return setmetatable({
    items = items, sel = 1, born = love.timer.getTime(), moved = love.timer.getTime(),
    mark = juice.spring(0, 240, 19), stamp = juice.spring(1, 320, 12),
  }, Menu)
end

function Menu:label(i)
  local l = self.items[i].label
  return S.title(type(l) == "function" and l() or l)
end

function Menu:action(a)
  local item = self.items[self.sel]
  if a == "up" or a == "down" then
    self.sel = a == "up" and (self.sel - 2) % #self.items + 1 or self.sel % #self.items + 1
    self.moved = love.timer.getTime()
    self.stamp:kick(-3)
    sfx.play("card")
  elseif a == "a" or ((a == "left" or a == "right") and item.toggle) then
    self.stamp:kick(7)
    self.moved = love.timer.getTime() - 0.12
    sfx.play("place")
    item.run()
  end
end

function Menu:draw(cx, y)
  local dt = min(love.timer.getDelta(), 1 / 20)
  local now = love.timer.getTime()
  local n = #self.items
  local rowH = n > 6 and 17 or 19
  local w = 150
  for i = 1, n do w = max(w, retro.displayWidth("crown_head", self:label(i)) + 56) end
  local h = n * rowH + 14
  local x = floor(cx - w / 2)
  local age = now - self.born
  local shown = floor(h * (1 - (1 - clamp(age / 0.42)) ^ 3))
  self.mark.target = (self.sel - 1) * rowH
  self.mark:update(dt)
  self.stamp:update(dt)
  -- The charter unrolls from its top rod; the bottom rod rides the paper's edge.
  S.sheet(x, y, w, h, shown)
  retro.clip(x, y, w, shown)
  local my = y + 8 + self.mark.x
  for i = 1, n do
    local ry = y + 8 + (i - 1) * rowH
    local on = i == self.sel
    S.head(self:label(i), cx + 4, ry - 1, { align = "center", c = on and WAX_LO or INK, a = on and 1 or 0.86 })
  end
  local lw = retro.displayWidth("crown_head", self:label(self.sel))
  S.rule(cx + 4, my + rowH - 4, lw + 16, (now - self.moved) / 0.22, WAX_LO)
  S.seal(x + 15, my + rowH / 2 - 2, self.stamp.x)
  retro.clip()
  S.rod(x, y - 4, w)
  S.rod(x, y + shown - 1, w)
end

-- ---------------------------------------------------------------- title, pause, help

function S.drawTitle(game, menu, t, best)
  -- The name is set one letter at a time, each settling into place.
  local name = S.title(game.title)
  local total = retro.displayWidth("crown_big", name)
  local x = floor(W / 2 - total / 2)
  retro.rect(0, 6, W, 36, "black", 0.28 * ease(t, 6))
  for i = 1, #name do
    local ch = name:sub(i, i)
    local k = ease(t - 0.05 - i * 0.035, 12)
    local cw = retro.displayWidth("crown_big", name:sub(1, i)) - retro.displayWidth("crown_big", name:sub(1, i - 1))
    if k > 0.02 then S.big(ch, x, 9 - (1 - k) * 7, { c = "sun", a = k }) end
    x = x + cw
  end
  S.rule(W / 2, 39, total + 22, (t - 0.5) / 0.5, retro.pal.gold)
  if game.subtitle then
    S.head(S.title(game.subtitle), W / 2, 43, { align = "center", c = "cream", a = ease(t - 0.7, 6) })
  end
  menu:draw(W / 2, 72)
  if best then
    local bw = retro.width(best) + 22
    S.sheet(floor(W / 2 - bw / 2), 224, bw, 12)
    retro.text(best, W / 2, 227, { align = "center", c = INK })
  end
end

function S.drawPause(menu, t)
  retro.rect(0, 0, W, H, "bark", 0.5 * ease(t, 12))
  retro.rect(0, 0, W, H, "black", 0.35 * ease(t, 12))
  local k = ease(t, 9)
  retro.rect(0, 4, W, 42, "black", 0.5 * k)
  S.big("The Court Rests", W / 2, 10 - (1 - k) * 12, { align = "center", c = "sun", a = k })
  S.rule(W / 2, 40, 230, (t - 0.15) / 0.4, retro.pal.gold)
  menu:draw(W / 2, 56)
end

-- The help page is a long scroll let down from the top of the screen.
function S.drawHelp(game, t)
  retro.rect(0, 0, W, H, "black", 0.62 * ease(t, 12))
  local x, y, w, h = 18, 12, W - 36, H - 26
  local shown = floor(h * (1 - (1 - clamp(t / 0.5)) ^ 3))
  S.sheet(x, y, w, h, shown)
  retro.clip(x, y, w, shown)
  S.head("How to Rule", W / 2, y + 7, { align = "center", c = WAX_LO })
  S.rule(W / 2, y + 26, 150, (t - 0.3) / 0.4)
  local ty = y + 34
  for _, para in ipairs(game.help) do
    for _, line in ipairs(retro.wrap(para, w - 28)) do
      retro.text(line, x + 14, ty, { c = INK })
      ty = ty + 10
    end
    ty = ty + 4
  end
  S.hints({ { "A", "BACK" } }, W / 2, y + h - 16, "center", INK)
  retro.clip()
  S.rod(x, y - 4, w)
  S.rod(x, y + shown - 1, w)
end

-- ---------------------------------------------------------------- button hints

local CHIP = { A = "red", B = "gold", X = "purple", Y = "green", L = "slate", R = "slate" }

-- Each button is a small wax seal. ink is the label colour, for hints that sit on parchment.
function S.hints(list, x, y, align, ink)
  local total = 0
  for _, h in ipairs(list) do
    total = total + (#h[1] == 1 and 11 or retro.width(h[1]) + 6) + 3 + retro.width(S.title(h[2])) + 9
  end
  total = total - 9
  if align == "center" then x = x - total / 2 elseif align == "right" then x = x - total end
  x = floor(x)
  for _, h in ipairs(list) do
    local c = CHIP[h[1]] or "slate"
    local chip
    if #h[1] == 1 then
      chip = 11
      retro.circle(x + 5.5, y + 4.5, 6, "black", 0.4)
      retro.circle(x + 5, y + 3.5, 5.6, retro.mix(c, "black", 0.4))
      retro.circle(x + 5, y + 3.5, 4.6, c)
      retro.text(h[1], x + 5.5, y, { align = "center", c = "white" })
    else
      chip = retro.width(h[1]) + 6
      retro.rect(x, y - 2, chip, 11, retro.mix(c, "black", 0.4))
      retro.rect(x + 1, y - 1, chip - 2, 9, c)
      retro.text(h[1], x + chip / 2, y, { align = "center", c = "white" })
    end
    local label = S.title(h[2])
    if ink then
      retro.text(label, x + chip + 3, y, { c = ink })
    else
      retro.text(label, x + chip + 3, y, { c = "cream", shadow = true })
    end
    x = x + chip + 3 + retro.width(label) + 9
  end
end

-- ---------------------------------------------------------------- the wipe

-- A scroll closes over the scene from above and below, a seal is pressed where the halves meet, and it opens again.
S.wipe = {
  dur = 0.9,
  sound = "card",
  draw = function(p)
    local k
    if p < 0.5 then k = 1 - (1 - clamp(p / 0.4)) ^ 3 else k = (1 - clamp((p - 0.58) / 0.42)) ^ 3 end
    local half = floor(H / 2 * k)
    if half <= 0 then return end
    for side = 0, 1 do
      local y = side == 0 and 0 or H - half
      retro.rect(0, y, W, half, PAPER)
      retro.clip(0, y, W, half)
      for i = 1, 9 do
        local px, py = hash(i * 5) * (W - 30), (side == 0 and half - H / 2 or H - half) + hash(i * 11) * (H / 2 - 12)
        retro.dither(px, py, 14 + floor(hash(i) * 20), 5 + floor(hash(i + 3) * 6), PAPER_LO, 0.5)
      end
      retro.clip()
      local edge = side == 0 and half - 5 or H - half
      retro.rect(0, edge + 1, W, 5, "black", 0.35)
      retro.rect(0, edge, W, 5, "bark")
      retro.rect(0, edge, W, 1, "brown")
    end
    local s = clamp((p - 0.36) / 0.1) * (1 - clamp((p - 0.62) / 0.1))
    if s > 0.05 then
      local punch = 1 + max(0, 0.5 - math.abs(p - 0.46) * 8) * 0.5
      S.seal(W / 2, H / 2, 2.2 * s * punch)
    end
  end,
}

return S
