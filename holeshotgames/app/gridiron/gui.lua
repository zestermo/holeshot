local retro = require("lib.retro")
local sfx = require("lib.sfx")
local ui = require("lib.ui")
local juice = require("lib.juice")
local skin = require("gridiron.skin")

-- Screens and widgets for the franchise: a stack of screens, lists that page, pop-up choices and messages.
-- A screen is a table with optional enter, resume, update(dt), action(a), draw. overlay = true draws the screen under it first.
local gui = { TOP = 24, BOT = 216, stack = {} }
local floor, min, max = math.floor, math.min, math.max

-- Changing page sends the new one sliding in behind a streak of the club colours. dir is 1 going deeper, -1 coming back.
gui.age, gui.dir = 1, 1

local function turned(s, dir)
  if s and not s.overlay then gui.age, gui.dir = 0, dir end
end

function gui.push(s)
  gui.stack[#gui.stack + 1] = s
  turned(s, 1)
  if s.enter then s:enter() end
  return s
end

function gui.pop()
  local s = table.remove(gui.stack)
  turned(s, -1)
  local t = gui.stack[#gui.stack]
  if t and t.resume then t:resume(s) end
  return s
end

function gui.reset(s)
  gui.stack = {}
  if s then gui.push(s) end
end

function gui.top()
  return gui.stack[#gui.stack]
end

function gui.update(dt)
  gui.age = gui.age + dt
  local s = gui.top()
  if s and s.update then s:update(dt) end
end

function gui.action(a)
  local s = gui.top()
  if s and s.action then s:action(a) end
end

function gui.release(a)
  local s = gui.top()
  if s and s.release then s:release(a) end
end

function gui.draw()
  local first = #gui.stack
  while first > 1 and gui.stack[first].overlay do first = first - 1 end
  local k = 1 - math.exp(-gui.age * 16)
  love.graphics.push()
  love.graphics.translate(floor((1 - k) * 46 * gui.dir), 0)
  for i = first, #gui.stack do
    if gui.stack[i].draw then gui.stack[i]:draw() end
  end
  love.graphics.pop()
  -- The streak: three leaning bars cross the screen in a quarter of a second.
  local p = gui.age / 0.26
  if p < 1 then
    local x = gui.dir > 0 and (-90 + p * (retro.W + 180)) or (retro.W + 30 - p * (retro.W + 180))
    local a = 1 - p * p
    skin.plate(x, 0, 34, retro.H, skin.colors[1], 0.85 * a)
    skin.plate(x + 38 * gui.dir, 0, 9, retro.H, skin.colors[2], 0.9 * a)
    skin.plate(x + 52 * gui.dir, 0, 3, retro.H, "white", 0.7 * a)
  end
end

-- A pop-up box in the game's style. Everything drawn until gui.boxEnd() pops in with it. t is the box's age.
function gui.boxBegin(x, y, w, h, t)
  local k = max(0.01, 1 - math.exp(-t * 13) * math.cos(t * 15))
  love.graphics.push()
  love.graphics.translate(x + w / 2, y + h / 2)
  love.graphics.scale(k, k)
  love.graphics.translate(-(x + w / 2), -(y + h / 2))
  retro.rect(x + 3, y + 3, w, h, "black", 0.5)
  retro.rect(x, y, w, h, "night")
  retro.rect(x + 1, y + 1, w - 2, h - 2, retro.mix("steel", "night", 0.45))
  retro.rect(x, y, w, 3, skin.colors[1])
  retro.rect(x, y + h - 2, w, 2, "black", 0.45)
  skin.plate(x + w - 44, y, 26, 3, skin.colors[2])
  skin.plate(x + w - 14, y, 5, 3, skin.colors[2])
  for i = 0, 3 do skin.plate(x + w - 36 + i * 8, y + h - 7, 3, 4, "white", 0.1) end
end

function gui.boxEnd()
  love.graphics.pop()
end

-- The standard page: dark backdrop, a title bar and whatever the caller puts on the right of it.
function gui.frame(title, right, accent)
  accent = accent or skin.colors[1]
  local trim = skin.colors[2]
  local bar = gui.TOP - 2
  retro.gradient(0, 0, retro.W, retro.H, "night", "black")
  -- Faint leaning pinstripes, like the weave of a jersey.
  for i = 0, 6 do skin.plate(-70 + i * 62, gui.TOP, 20, gui.BOT - gui.TOP, "white", 0.014) end
  retro.rect(0, 0, retro.W, bar, retro.mix("steel", "night", 0.55))
  local tw = retro.displayWidth("gridiron_head", title)
  local k = 1 - math.exp(-gui.age * 12) * math.cos(gui.age * 13)
  local w = (tw + 26) * k
  skin.plate(-12, 0, w + 12, bar, accent)
  skin.plate(-12, 0, w + 12, 2, "white", 0.18)
  skin.plate(w + 3, 0, 4, bar, trim)
  skin.plate(w + 10, 0, 2, bar, trim)
  skin.head(title, 9 - (1 - min(1, k)) * 50, 1, { c = "white" })
  retro.rect(0, bar, retro.W, 2, accent)
  retro.rect(0, bar + 2, retro.W, 1, "black", 0.5)
  if right then retro.text(right, retro.W - 6, 8, { align = "right", c = "sun" }) end
  retro.rect(0, gui.BOT, retro.W, retro.H - gui.BOT, "black", 0.55)
  retro.rect(0, gui.BOT, retro.W, 1, accent, 0.8)
  skin.plate(retro.W - 40, gui.BOT, 14, 1, trim)
end

function gui.hints(list)
  ui.hints(list, retro.W / 2, gui.BOT + 9, "center")
end

function gui.list(items, rows)
  return { items = items, sel = 1, top = 1, rows = rows or 9 }
end

function gui.clampList(l)
  local n = #l.items
  l.sel = max(1, min(l.sel, max(1, n)))
  if l.sel < l.top then l.top = l.sel end
  if l.sel > l.top + l.rows - 1 then l.top = l.sel - l.rows + 1 end
  l.top = max(1, min(l.top, max(1, n - l.rows + 1)))
end

-- Up and down move one row and wrap; the shoulder buttons move a page. Returns true when the selection changed.
function gui.move(l, a)
  local n = #l.items
  if n == 0 then return false end
  local was = l.sel
  if a == "up" then
    l.sel = l.sel > 1 and l.sel - 1 or n
  elseif a == "down" then
    l.sel = l.sel < n and l.sel + 1 or 1
  elseif a == "l" then
    l.sel = max(1, l.sel - l.rows)
  elseif a == "r" then
    l.sel = min(n, l.sel + l.rows)
  else
    return false
  end
  gui.clampList(l)
  if l.sel ~= was then sfx.play("move") end
  return l.sel ~= was
end

function gui.selected(l)
  return l.items[l.sel]
end

-- fn(item, x, y, on, index) draws one row.
function gui.drawList(l, x, y, w, rowH, fn)
  gui.clampList(l)
  local n = #l.items
  for i = l.top, min(n, l.top + l.rows - 1) do
    local ry = y + (i - l.top) * rowH
    local on = i == l.sel
    if on then
      -- The lit row is a leaning plate that springs from row to row.
      l.bar = l.bar or juice.spring(ry, 420, 30)
      if math.abs(l.bar.x - ry) > rowH * 3 then l.bar:set(ry) end
      l.bar.target = ry
      l.bar:update(min(love.timer.getDelta(), 1 / 20))
      local by = l.bar.x
      skin.plate(x - 3, by - 2, w + 2, rowH - 1, skin.colors[1])
      skin.plate(x - 3, by - 2, w + 2, 1, "white", 0.25)
      skin.plate(x - 3, by - 2, 2, rowH - 1, skin.colors[2])
    elseif (i - l.top) % 2 == 1 then
      retro.rect(x, ry - 2, w, rowH - 1, "white", 0.03)
    end
    fn(l.items[i], x, ry, on, i)
  end
  if n > l.rows then
    local h = l.rows * rowH - 2
    local k = h / n
    retro.rect(x + w + 2, y - 2, 2, h, "steel")
    retro.rect(x + w + 2, y - 2 + (l.top - 1) * k, 2, max(4, l.rows * k), "silver")
  end
  if n == 0 then retro.text("NOTHING HERE", x + w / 2, y + 20, { align = "center", c = "slate" }) end
end

-- A row of tab names with the current one lit.
function gui.tabs(names, cur, y)
  local x = 8
  for i, name in ipairs(names) do
    local w = retro.width(name) + 10
    local on = i == cur
    skin.plate(x - 1, y, w, 11, on and skin.colors[1] or "steel")
    if on then skin.plate(x - 1, y + 10, w, 1, skin.colors[2]) end
    retro.text(name, x + 6, y + 2, { c = on and "white" or "silver" })
    x = x + w + 3
  end
end

-- A club's badge: 32 pixels square, or the 16 pixel one when small is set.
local logos
function gui.logo(tid, x, y, small)
  if not logos then
    local sprites = require("lib.sprites")
    local sheet = sprites.sheet("gridiron_logos")
    local m = sheet.meta
    logos = { sheet = sheet, big = {}, small = {}, draw = sprites.draw }
    for i = 1, m.n do
      logos.big[i] = sprites.quad(sheet, (i - 1) * m.big, 0, m.big, m.big)
      logos.small[i] = sprites.quad(sheet, (i - 1) * m.small, m.smallY, m.small, m.small)
    end
  end
  logos.draw(logos.sheet, small and logos.small[tid] or logos.big[tid], x, y)
end

-- A player's portrait, 28 pixels square, built from his id so he looks the same all career. Hair greys with age.
local faces
local HAIR = { { 0.16, 0.13, 0.13 }, { 0.35, 0.23, 0.16 }, { 0.54, 0.35, 0.23 }, { 0.9, 0.71, 0.13 }, { 0.75, 0.31, 0.16 }, { 0.16, 0.13, 0.13 } }
function gui.face(p, x, y, kit)
  if not faces then
    local sprites = require("lib.sprites")
    local sheet = sprites.sheet("gridiron_faces")
    faces = { sheet = sheet, q = {} }
    local n = sheet.meta.size
    for row = 0, 3 do
      faces.q[row] = {}
      for i = 0, 11 do faces.q[row][i] = sprites.quad(sheet, i * n, row * n, n, n) end
    end
  end
  local m = faces.sheet.meta
  local id = p.id or 1
  local function pick(salt, n)
    local v = math.sin(id * 12.9898 + salt * 78.233) * 43758.5453
    return floor((v - floor(v)) * n)
  end
  local function layer(row, i, c)
    love.graphics.setColor(c[1], c[2], c[3], 1)
    love.graphics.draw(faces.sheet.image, faces.q[row][i], floor(x), floor(y))
  end
  local hair = HAIR[1 + pick(3, #HAIR)]
  if p.age and p.age >= 34 then hair = { 0.62, 0.7, 0.76 } end
  layer(3, 0, retro.pal[kit or "steel"])
  layer(0, pick(1, m.jaws) * m.tones + pick(2, m.tones), { 1, 1, 1 })
  if pick(4, 100) < 45 then layer(2, pick(5, m.beards), hair) end
  layer(1, pick(6, m.hairs), hair)
  love.graphics.setColor(1, 1, 1, 1)
end

-- A rating as a number and a short bar.
function gui.rating(x, y, v, w)
  w = w or 40
  local c = v >= 85 and "lime" or (v >= 75 and "green" or (v >= 65 and "sun" or (v >= 55 and "coral" or "red")))
  retro.rect(x, y + 1, w, 5, "black", 0.5)
  retro.rect(x, y + 1, floor(w * v / 99), 5, c)
  retro.text(floor(v + 0.5), x + w + 4, y, { c = "white" })
end

function gui.ratingColor(v)
  return v >= 85 and "lime" or (v >= 75 and "green" or (v >= 65 and "sun" or (v >= 55 and "coral" or "red")))
end

-- Money is kept in tenths of a cap unit and in thousands of dollars; these print them.
function gui.cap(n)
  return string.format("%.1f", n / 10)
end

function gui.cash(n)
  if n >= 1000 or n <= -1000 then return string.format("$%.2fM", n / 1000) end
  return "$" .. (n == 0 and 0 or n) .. "K"
end

-- A pop-up list of choices. options: { { label, fn, note } }. B closes it.
function gui.choose(title, options, o)
  o = o or {}
  local s = { overlay = true, sel = 1, t = 0 }
  function s:update(dt) self.t = self.t + dt end
  function s:action(a)
    if a == "up" or a == "down" then
      self.sel = (self.sel - 1 + (a == "up" and -1 or 1)) % #options + 1
      sfx.play("move")
    elseif a == "a" then
      local opt = options[self.sel]
      sfx.play("select")
      if not o.keep then gui.pop() end
      if opt[2] then opt[2]() end
    elseif a == "b" and not o.must then
      sfx.play("back")
      gui.pop()
      if o.cancel then o.cancel() end
    end
  end
  function s:draw()
    local w = retro.width(title) + 24
    for _, opt in ipairs(options) do w = max(w, retro.width(opt[1]) + 34) end
    local lines = o.text and retro.wrap(o.text, max(w, o.width or 200) - 16) or {}
    if o.text then w = max(w, o.width or 200) end
    local note = options[self.sel][3]
    local noteLines = note and retro.wrap(note, w - 16) or {}
    local h = 24 + #lines * 9 + #options * 12 + (o.notes and 22 or #noteLines * 9) + 8
    local x, y = floor((retro.W - w) / 2), floor((retro.H - h) / 2)
    ui.dim(0.55 * min(1, self.t * 8))
    gui.boxBegin(x, y, w, h, self.t)
    retro.text(title, retro.W / 2, y + 7, { align = "center", c = "sun" })
    local cy = y + 20
    for _, line in ipairs(lines) do
      retro.text(line, x + 8, cy, { c = "cream" })
      cy = cy + 9
    end
    if #lines > 0 then cy = cy + 3 end
    for i, opt in ipairs(options) do
      local on = i == self.sel
      if on then
        skin.plate(x + 5, cy - 2, w - 13, 11, skin.colors[1])
        skin.plate(x + 5, cy - 2, 2, 11, skin.colors[2])
        retro.text(">", x + 10 + math.sin(love.timer.getTime() * 7) * 1.2, cy, { c = "sun" })
      end
      retro.text(opt[1], x + 19, cy, { c = on and "white" or "silver" })
      cy = cy + 12
    end
    cy = cy + 2
    for _, line in ipairs(noteLines) do
      retro.text(line, x + 8, cy, { c = "silver" })
      cy = cy + 9
    end
    gui.boxEnd()
  end
  return gui.push(s)
end

function gui.confirm(text, yes, yesLabel)
  return gui.choose("ARE YOU SURE?", { { yesLabel or "YES", yes }, { "NO" } }, { text = text })
end

-- A box of text that A or B closes.
function gui.message(title, text, done, color)
  local s = { overlay = true, t = 0 }
  local lines = type(text) == "table" and text or retro.wrap(text, 236)
  function s:update(dt) self.t = self.t + dt end
  function s:action(a)
    if (a == "a" or a == "b") and self.t > 0.25 then
      sfx.play("select")
      gui.pop()
      if done then done() end
    end
  end
  function s:draw()
    local h = 40 + #lines * 10
    local y = floor((retro.H - h) / 2)
    ui.dim(0.55 * min(1, self.t * 8))
    gui.boxBegin(30, y, 260, h, self.t)
    retro.text(title, retro.W / 2, y + 8, { align = "center", c = color or "sun" })
    for i, line in ipairs(lines) do
      retro.text(line, 42, y + 12 + i * 10, { c = "cream" })
    end
    ui.hints({ { "A", "OK" } }, retro.W / 2, y + h - 13, "center")
    gui.boxEnd()
  end
  return gui.push(s)
end

-- Pick letters to spell a name. done(text) is called with the result.
function gui.keyboard(title, start, maxLen, done)
  local rows = { "ABCDEFGHI", "JKLMNOPQR", "STUVWXYZ " }
  local s = { text = start or "", cx = 1, cy = 1 }
  function s:action(a)
    if a == "left" then
      self.cx = (self.cx - 2) % 9 + 1
    elseif a == "right" then
      self.cx = self.cx % 9 + 1
    elseif a == "up" then
      self.cy = (self.cy - 2) % 3 + 1
    elseif a == "down" then
      self.cy = self.cy % 3 + 1
    elseif a == "a" then
      if #self.text < maxLen then
        self.text = self.text .. rows[self.cy]:sub(self.cx, self.cx)
        sfx.play("select")
      else
        sfx.play("error")
      end
      return
    elseif a == "b" then
      self.text = self.text:sub(1, -2)
      sfx.play("back")
      return
    elseif a == "x" or a == "select" then
      local text = self.text:gsub("^%s+", ""):gsub("%s+$", "")
      if #text == 0 then return sfx.play("error") end
      sfx.play("select")
      gui.pop()
      return done(text)
    else
      return
    end
    sfx.play("move")
  end
  function s:draw()
    gui.frame(title)
    -- The name goes on a nameplate, as on the back of a jersey.
    skin.plate(64, 40, 186, 30, skin.colors[1])
    skin.plate(64, 40, 186, 2, "white", 0.2)
    skin.plate(254, 40, 4, 30, skin.colors[2])
    skin.plate(261, 40, 2, 30, skin.colors[2])
    local shown = self.text .. (floor(love.timer.getTime() * 3) % 2 == 0 and "-" or " ")
    retro.display("gridiron_big", shown, retro.W / 2, 41, { align = "center", c = "white" })
    for cy = 1, 3 do
      for cx = 1, 9 do
        local x, y = 52 + (cx - 1) * 24, 86 + (cy - 1) * 26
        local on = cx == self.cx and cy == self.cy
        local lift = on and (1 + math.sin(love.timer.getTime() * 9)) or 0
        skin.plate(x - 2, y + 1, 22, 22, "black", 0.45)
        skin.plate(x - 3, y - lift, 22, 22, on and skin.colors[1] or retro.mix("steel", "night", 0.35))
        if on then skin.plate(x - 3, y - lift + 20, 22, 2, skin.colors[2]) end
        local ch = rows[cy]:sub(cx, cx)
        if ch == " " then
          retro.rect(x + 5, y + 15 - lift, 12, 2, on and "white" or "silver")
        else
          skin.head(ch, x + 10, y + 1 - lift, { align = "center", c = on and "white" or "silver" })
        end
      end
    end
    gui.hints({ { "A", "LETTER" }, { "B", "ERASE" }, { "X", "DONE" } })
  end
  return gui.push(s)
end

return gui
