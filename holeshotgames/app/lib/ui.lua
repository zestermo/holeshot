local retro = require("lib.retro")
local sfx = require("lib.sfx")
local juice = require("lib.juice")

local ui = {}

local Menu = {}
Menu.__index = Menu

-- items: { label = string or function, run = function, toggle = true to also fire on left/right }
function ui.menu(items, scale)
  return setmetatable({
    items = items, sel = 1, s = scale or 2, t = 0,
    bar = juice.spring(0, 260, 17), pop = juice.spring(1, 300, 11), rock = juice.spring(0, 180, 7),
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
    self.pop:kick(5)
    self.rock:kick(a == "up" and -1.6 or 1.6)
    sfx.play("move")
  elseif a == "a" or ((a == "left" or a == "right") and item.toggle) then
    self.pop:kick(-7)
    self.rock:kick(a == "left" and -2.5 or 2.5)
    sfx.play("select")
    item.run()
  end
end

function Menu:height()
  return #self.items * (9 * self.s + 4) + 10
end

function Menu:draw(cx, y, w)
  local dt = math.min(love.timer.getDelta(), 1 / 20)
  local s = self.s
  local rowH = 9 * s + 4
  self.bar.target = (self.sel - 1) * rowH
  self.bar:update(dt)
  self.pop:update(dt)
  self.rock:update(dt)
  w = w or 0
  for i = 1, #self.items do w = math.max(w, retro.width(self:label(i), s) + 16 * s) end
  local x = math.floor(cx - w / 2)
  local t = love.timer.getTime()
  retro.panel(x - 6, y - 6, w + 12, #self.items * rowH + 10, "night")
  local by = y - 1 + self.bar.x
  retro.rect(x - 2, by, w + 4, rowH - 2, "wine")
  retro.rect(x - 2, by, w + 4, 1, "coral", 0.6)
  local sweep = (t * 110) % (w + 140) - 40
  if sweep > 0 and sweep < w - 4 then
    retro.rect(x - 2 + sweep, by, 5, rowH - 2, "white", 0.14)
    retro.rect(x + 6 + sweep, by, 2, rowH - 2, "white", 0.1)
  end
  for i = 1, #self.items do
    local ry = y + (i - 1) * rowH
    local on = i == self.sel
    local label = self:label(i)
    if on then
      local sc = s * self.pop.x
      local r = self.rock.x * 0.03 + math.sin(t * 3.2) * 0.025
      retro.text(">", x + 2 + math.sin(t * 6) * 1.5, ry + 1, { s = s, c = "sun" })
      juice.text(label, cx, ry + 1 + retro.font:getHeight() * s / 2, { s = sc, r = r, c = "white", shadow = "plum" })
    else
      retro.text(label, cx, ry + 1 + math.sin(t * 2 + i) * 0.6, { s = s, align = "center", c = "silver" })
    end
  end
end

function ui.dim(a)
  retro.rect(0, 0, retro.W, retro.H, "black", a or 0.6)
end

-- Draws a button hint like "A PLAY   B BACK" with each button letter in a coloured chip that gently bobs.
function ui.hints(list, x, y, align)
  if ui.skin and ui.skin.hints then return ui.skin.hints(list, x, y, align) end
  local parts, total = {}, 0
  for _, h in ipairs(list) do
    local w = retro.width(h[2]) + 13
    parts[#parts + 1] = { h[1], h[2], w }
    total = total + w + 8
  end
  total = total - 8
  if align == "center" then x = x - total / 2 elseif align == "right" then x = x - total end
  x = math.floor(x)
  local colors = { A = "red", B = "gold", X = "purple", Y = "green", L = "slate", R = "slate" }
  local t = love.timer.getTime()
  for k, p in ipairs(parts) do
    local chip = #p[1] == 1 and 9 or retro.width(p[1]) + 4
    local bob = math.sin(t * 3 + k * 1.3) * 0.8
    retro.rect(x + 1, y, chip, 9, "black", 0.5)
    retro.rect(x, y - 1 + bob, chip, 9, colors[p[1]] or "slate")
    retro.rect(x, y - 1 + bob, chip, 1, "white", 0.3)
    retro.text(p[1], x + chip / 2 + 0.5, y + bob, { align = "center", c = "white" })
    retro.text(p[2], x + chip + 4, y, { c = "cream", shadow = true })
    x = x + chip + 4 + retro.width(p[2]) + 8
  end
end

return ui
