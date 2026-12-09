local retro = require("lib.retro")
local sfx = require("lib.sfx")
local juice = require("lib.juice")
local Logo = require("gridiron.logos")
local Pad = require("gridiron.pad")

-- Gridiron Dynasty's own look for everything the shared shell draws: the title, the menus, the pause and help
-- pages, the button hints and the wipe between screens. The language is a stadium broadcast: slanted plates like
-- jersey stripes, block lettering with a keyline, and bars that sweep across the screen.
-- S.colors is the pair of palette names the plates use; the office sets it to the coach's club.
local S = { colors = { "wine", "sun" } }
local lg = love.graphics
local W, H = retro.W, retro.H
local floor, min, max, sin = math.floor, math.min, math.max, math.sin
local LEAN = 0.32
local PLATE = retro.mix("steel", "night", 0.6)

local function clamp(v)
  return max(0, min(1, v))
end

local function ease(t, k)
  return 1 - math.exp(-max(0, t) * (k or 10))
end

-- Overshoots a little, then settles: plates arrive like this.
local function back(t)
  t = clamp(t) - 1
  return 1 + 2.4 * t * t * t + 1.4 * t * t
end

-- A plate leaning to the right. x is its bottom-left corner.
function S.plate(x, y, w, h, c, a)
  if w <= 0 then return end
  retro.color(c, a)
  local k = h * LEAN
  lg.polygon("fill", x + k, y, x + w + k, y, x + w, y + h, x, y + h)
end

function S.head(s, x, y, o)
  return retro.display("gridiron_head", s, x, y, o)
end

function S.big(s, x, y, o)
  return retro.display("gridiron_big", s, x, y, o)
end

-- Hash marks that march along a plate, like the chain crew's sticks.
local function hashes(x, y, w, h, c, a)
  local t = love.timer.getTime()
  local step = 9
  local off = (t * 14) % step
  for i = -1, floor(w / step) do
    local hx = x + i * step + off
    if hx >= x and hx + 3 <= x + w then S.plate(hx, y, 3, h, c, a) end
  end
end

-- ---------------------------------------------------------------- menu

local Menu = {}
Menu.__index = Menu

function S.menu(items)
  return setmetatable({
    items = items, sel = 1, born = love.timer.getTime(),
    bar = juice.spring(0, 320, 22), shove = juice.spring(0, 300, 13),
  }, Menu)
end

function Menu:label(i)
  local l = self.items[i].label
  return type(l) == "function" and l() or l
end

function Menu:action(a)
  local item = self.items[self.sel]
  if a == "up" or a == "down" then
    self.sel = a == "up" and (self.sel - 2) % #self.items + 1 or self.sel % #self.items + 1
    self.shove:kick(a == "up" and -60 or 60)
    sfx.play("move")
  elseif a == "a" or ((a == "left" or a == "right") and item.toggle) then
    self.shove:kick(a == "left" and -140 or 140)
    sfx.play("select")
    item.run()
  end
end

function Menu:draw(cx, y)
  local dt = min(love.timer.getDelta(), 1 / 20)
  local n = #self.items
  local rowH = n > 6 and 18 or 21
  local ph = rowH - 4
  local w = 128
  for i = 1, n do w = max(w, retro.displayWidth("gridiron_head", self:label(i)) + 46) end
  local age = love.timer.getTime() - self.born
  self.bar.target = (self.sel - 1) * rowH
  self.bar:update(dt)
  self.shove:update(dt)
  local x0 = floor(cx - w / 2)
  local main, trim = S.colors[1], S.colors[2]
  for i = 1, n do
    local k = back((age - (i - 1) * 0.04) / 0.3)
    local x = x0 - (1 - k) * (W * 0.9)
    local ry = y + (i - 1) * rowH
    S.plate(x + 2, ry + 2, w, ph, "black", 0.45)
    S.plate(x, ry, w, ph, PLATE, 0.96)
    S.plate(x, ry, 4, ph, "slate")
    S.plate(x + w - 2, ry, 2, ph, "steel")
    if i ~= self.sel then S.head(self:label(i), x + w / 2 + 3, ry - 3, { align = "center", c = "silver" }) end
  end
  -- The lit plate rides a spring between rows and juts out past the others.
  local k = back((age - (self.sel - 1) * 0.04) / 0.3)
  local x = x0 - (1 - k) * (W * 0.9) - 6
  local by = y + self.bar.x
  local out = 16 + self.shove.x * 0.06
  S.plate(x + 3, by + 2, w + out, ph + 1, "black", 0.5)
  S.plate(x, by - 1, w + out, ph + 2, main)
  S.plate(x, by - 1, w + out, 2, "white", 0.22)
  S.plate(x, by - 1, 6, ph + 2, trim)
  S.plate(x + 8, by - 1, 2, ph + 2, trim)
  hashes(x + w + out - 30, by + ph - 3, 26, 3, trim, 0.9)
  S.head(self:label(self.sel), x + (w + out) / 2 + 4, by - 3, { align = "center", c = "white" })
end

-- ---------------------------------------------------------------- title, pause, help

function S.drawTitle(game, menu, t, best)
  local now = love.timer.getTime()
  local k = back(t / 0.45)
  local x = (k - 1) * W
  S.plate(x - 30, 7, W + 60, 36, "black", 0.6)
  S.plate(x - 30, 5, W + 60, 34, "night", 0.92)
  S.plate(x - 30, 39, W + 60, 3, S.colors[2])
  S.plate(x - 30, 5, W + 60, 2, S.colors[1])
  S.big(game.title, W / 2 + x, 7, { align = "center", c = "sun" })
  -- A streak of light crosses the wordmark now and then.
  local sweep = (now * 0.45) % 1
  if sweep < 0.35 and t > 0.6 then
    retro.clip(0, 5, W, 34)
    S.plate(-40 + sweep / 0.35 * (W + 80), 5, 10, 34, "white", 0.18)
    S.plate(-22 + sweep / 0.35 * (W + 80), 5, 3, 34, "white", 0.14)
    retro.clip()
  end
  if game.subtitle then
    local sw = retro.width(game.subtitle) + 28
    local k2 = back((t - 0.18) / 0.4)
    local sx = W - k2 * (W / 2 + sw / 2)
    S.plate(sx, 45, sw, 12, S.colors[1])
    S.plate(sx, 45, 4, 12, S.colors[2])
    retro.text(game.subtitle, sx + sw / 2 + 2, 48, { align = "center", c = "white" })
  end
  menu:draw(W / 2, 66)
  -- Every club's emblem rolls past along the bottom.
  local step, n = 44, 32
  local off = (now * 12) % (n * step)
  for i = 1, n do
    local lx = ((i - 1) * step - off) % (n * step) - step
    if lx < W then Logo.draw(i, lx, 190, 32, min(1, t * 1.5) * 0.92) end
  end
  if best then
    local bw = retro.width(best) + 24
    S.plate(W / 2 - bw / 2, 226, bw, 11, "black", 0.55)
    retro.text(best, W / 2 + 2, 228, { align = "center", c = "sun" })
  end
end

function S.drawPause(menu, t)
  retro.rect(0, 0, W, H, "black", 0.62 * ease(t, 12))
  local k = back(t / 0.32)
  S.plate(-30, 8, (W + 70) * k, 34, S.colors[1], 0.96)
  S.plate(-30, 8, (W + 70) * k, 3, S.colors[2])
  S.plate(-30, 39, (W + 70) * k, 3, S.colors[2])
  if k > 0.4 then S.big("TIMEOUT", W / 2, 9 + (1 - ease(t - 0.1, 14)) * -8, { align = "center", c = "white" }) end
  menu:draw(W / 2, 52)
end

-- The help page is the coach's chalkboard. game.help is a list of pages (see gridiron.howto): a picture of that
-- part of the game, then each button with what it does there. Left and right turn the pages.
function S.drawHelp(game, t, page)
  retro.rect(0, 0, W, H, "black", 0.7 * ease(t, 12))
  local slide = (1 - back(t / 0.4)) * H
  lg.push()
  lg.translate(0, slide)
  local board = retro.mix("teal", "black", 0.55)
  retro.rect(10, 8, W - 20, H - 16, "bark")
  retro.rect(12, 10, W - 24, H - 20, "brown")
  retro.rect(16, 14, W - 32, H - 28, board)
  retro.dither(16, 14, W - 32, H - 28, "white", 0.03)
  retro.rect(16, H - 18, W - 32, 4, "bark")
  retro.rect(40, H - 20, 14, 3, "white")
  retro.rect(60, H - 20, 9, 3, "sun")
  local n = #game.help
  page = page or 1
  local pg = game.help[page] or game.help[1]
  S.head(pg.title, 24, 14, { c = "cream" })
  retro.text(page .. " OF " .. n, W - 24, 20, { c = "sun", align = "right" })
  retro.rect(24, 35, W - 48, 1, "white", 0.5)
  local y = 42
  if pg.pic then
    -- The picture is pinned to the board like a photograph.
    local px, py, pw, ph = 24, 40, W - 48, 78
    retro.rect(px - 2, py - 2, pw + 4, ph + 4, "black", 0.5)
    retro.rect(px - 1, py - 1, pw + 2, ph + 2, "cream")
    retro.clip(px, py + slide, pw, ph)
    pg.pic(px, py, pw, ph, love.timer.getTime())
    retro.clip()
    y = py + ph + 6
  end
  for _, r in ipairs(pg.rows or {}) do
    local tx = 24
    if r[1] then
      local keys = type(r[1]) == "table" and r[1] or { r[1] }
      for _, k in ipairs(keys) do tx = tx + S.key(k, tx + 2, y) + 3 end
      tx = 64
    end
    local lines = retro.wrap(r[2], W - 24 - tx)
    for i, line in ipairs(lines) do retro.text(line, tx, y + (i - 1) * 9, { c = "white" }) end
    y = y + #lines * 9 + 4
  end
  for _, para in ipairs(pg.text or {}) do
    for _, line in ipairs(retro.wrap(para, W - 56)) do
      retro.text(line, 26, y, { c = "white" })
      y = y + 10
    end
    y = y + 5
  end
  -- A dot for every page along the chalk tray, the open one lit.
  for i = 1, n do retro.rect(W / 2 - n * 4 + (i - 1) * 8 + 2, H - 24, 4, 2, i == page and "sun" or "white", i == page and 1 or 0.35) end
  S.hints({ { "L-R", "PAGE" }, { "A", "BACK" } }, W - 26, H - 33, "right")
  lg.pop()
end

-- ---------------------------------------------------------------- button hints

-- A hint is a button and what it does. Buttons the console has are shown as pictures of themselves (the face
-- buttons in their colours, the shoulders and triggers as bars, the D-pad as a cross); anything else is a word on
-- a plate.
local ICON = {
  A = { "a" }, B = { "b" }, X = { "x" }, Y = { "y" }, L = { "l" }, R = { "r" }, L2 = { "l2" }, R2 = { "r2" },
  ["D-PAD"] = { "dpad" }, ["L-R"] = { "dpad_h" }, ["UP-DOWN"] = { "dpad_v" }, ["L/R"] = { "l", "r" },
  ["A-L"] = { "a", "b", "x", "y", "l" }, STICK = { "stick" },
}

local function keyWidth(k)
  local ic = ICON[k]
  if not ic then return retro.width(k) + 7 end
  local w = #ic - 1
  for _, n in ipairs(ic) do w = w + Pad.width(n) end
  return w
end

-- Draws the button k with its left edge at x on the text line y, and returns its width.
function S.key(k, x, y)
  local ic = ICON[k]
  local w = keyWidth(k)
  if not ic then
    S.plate(x - 1, y, w, 9, "black", 0.5)
    S.plate(x - 2, y - 1, w, 9, "slate")
    S.plate(x - 2, y - 1, w, 1, "white", 0.3)
    retro.text(k, x + w / 2, y, { align = "center", c = "white" })
    return w
  end
  local ix = x
  for _, n in ipairs(ic) do
    local iw = Pad.width(n)
    Pad.icon(n, ix, y - (iw > 9 and n:sub(1, 4) == "dpad" and 2 or 1))
    ix = ix + iw + 1
  end
  return w
end

function S.hints(list, x, y, align)
  local total = 0
  for _, h in ipairs(list) do total = total + keyWidth(h[1]) + 3 + retro.width(h[2]) + 8 end
  total = total - 8
  if align == "center" then x = x - total / 2 elseif align == "right" then x = x - total end
  x = floor(x)
  for _, h in ipairs(list) do
    local w = S.key(h[1], x, y)
    retro.text(h[2], x + w + 3, y, { c = "cream", shadow = true })
    x = x + w + 3 + retro.width(h[2]) + 8
  end
end

-- ---------------------------------------------------------------- the wipe

-- Eight leaning bars race across from the left, the lower ones a beat behind; then their tails follow them out.
S.wipe = {
  dur = 0.72,
  sound = "whistle",
  draw = function(p)
    local bars = 8
    local bh = H / bars
    local span = W + 110
    for i = 0, bars - 1 do
      local lag = i * 0.035
      local head = back((p - lag) / 0.42) * span
      local tail = p > 0.5 and back((p - 0.5 - lag) / 0.42) * span or 0
      local x0, x1 = -70 + tail, -70 + head
      if x1 > x0 then
        local y = floor(i * bh)
        S.plate(x0, y, x1 - x0, bh + 1, i % 2 == 0 and S.colors[1] or "night")
        S.plate(x0, y + bh - 3, x1 - x0, 1, S.colors[2], 0.8)
        S.plate(x1 - 7, y, 7, bh + 1, S.colors[2])
        S.plate(x1 - 12, y, 2, bh + 1, "white", 0.7)
        if tail > 0 then S.plate(x0, y, 3, bh + 1, "white", 0.5) end
      end
    end
  end,
}

-- A dark board with a band of the club colours along its top: the huddle, the drive log, the save slots.
function S.panel(x, y, w, h, a)
  retro.rect(x + 2, y + 2, w, h, "black", 0.35)
  retro.rect(x, y, w, h, "night", a or 0.93)
  retro.rect(x, y, w, 2, S.colors[1])
  S.plate(x + w - 32, y, 14, 2, S.colors[2])
  S.plate(x + w - 14, y, 4, 2, S.colors[2])
  retro.rect(x, y + h - 1, w, 1, "black", 0.5)
end

return S
