local retro = require("lib.retro")
local fx = require("lib.fx")
local sfx = require("lib.sfx")
local save = require("lib.save")
local ui = require("lib.ui")
local app = require("lib.app")
local ambient = require("lib.ambient")
local sprites = require("lib.sprites")

local N, CELL = 8, 22
local GX, GY = 14, 32
local RX, RW = 202, 112
local MINI = 8
local COLORS = { "coral", "sun", "lime", "sky", "pink", "purple", "ice", "gold" }

local DEFS = {
  { 3, "#" },
  { 1.5, "##" }, { 1.5, "#", "#" },
  { 1.5, "###" }, { 1.5, "#", "#", "#" },
  { 1, "####" }, { 1, "#", "#", "#", "#" },
  { 0.6, "#####" }, { 0.6, "#", "#", "#", "#", "#" },
  { 2, "##", "##" },
  { 0.8, "###", "###", "###" },
  { 0.75, "#.", "##" }, { 0.75, ".#", "##" }, { 0.75, "##", "#." }, { 0.75, "##", ".#" },
  { 0.4, "#.", "#.", "##" }, { 0.4, ".#", ".#", "##" }, { 0.4, "##", "#.", "#." }, { 0.4, "##", ".#", ".#" },
  { 0.4, "###", "#.." }, { 0.4, "###", "..#" }, { 0.4, "#..", "###" }, { 0.4, "..#", "###" },
  { 0.5, "###", ".#." }, { 0.5, ".#.", "###" }, { 0.5, "#.", "##", "#." }, { 0.5, ".#", "##", ".#" },
  { 0.5, ".##", "##." }, { 0.5, "##.", ".##" }, { 0.5, "#.", "##", ".#" }, { 0.5, ".#", "##", "#." },
}

local SHAPES, TOTAL = {}, 0
for _, d in ipairs(DEFS) do
  local s = { weight = d[1], cells = {}, w = 0, h = #d - 1 }
  for r = 2, #d do
    local row = d[r]
    s.w = math.max(s.w, #row)
    for c = 1, #row do
      if row:sub(c, c) == "#" then s.cells[#s.cells + 1] = { c - 1, r - 2 } end
    end
  end
  assert(#s.cells > 0, "Empty piece shape")
  SHAPES[#SHAPES + 1] = s
  TOTAL = TOTAL + s.weight
end

local G = {
  title = "CRATE PACKER",
  subtitle = "FILL THE ROWS, CLEAR THE DOCK",
  music = "orchard",
  help = {
    "Three crates wait on the tray. Pick one with L or R, steer it over the dock with the D-pad and press A to set it down.",
    "Fill a whole row or column and it ships out, freeing the space. Clear lines on back-to-back moves for a combo bonus.",
    "Crates can't be turned. When none of the crates on the tray will fit, the dock is full and the game ends.",
  },
}

local data

local function randomShape()
  local r = love.math.random() * TOTAL
  for _, s in ipairs(SHAPES) do
    r = r - s.weight
    if r <= 0 then return s end
  end
  return SHAPES[#SHAPES]
end

local sheet, bigQ, miniQ, slotQ

local function loadSprites()
  sheet = sprites.sheet("crates")
  local m = sheet.meta
  assert(m.cell == CELL and m.mini == MINI, "crates.png cell sizes do not match the game")
  bigQ, miniQ = {}, {}
  for i, name in ipairs(m.order) do
    bigQ[name] = sprites.quad(sheet, (i - 1) * CELL, 0, CELL, CELL)
    miniQ[name] = sprites.quad(sheet, (i - 1) * MINI, m.miniY, MINI, MINI)
  end
  for _, c in ipairs(COLORS) do assert(bigQ[c], "crates.png has no " .. c .. " crate") end
  slotQ = sprites.quad(sheet, 0, m.slotY, CELL - 2, CELL - 2)
end

local function crate(x, y, color, a)
  sprites.draw(sheet, bigQ[color], x, y, a)
end

local function mini(x, y, color)
  sprites.draw(sheet, miniQ[color], x, y)
end

local function drawDock()
  retro.gradient(0, 0, retro.W, retro.H, "navy", "teal", 0.45)
  ambient.clouds(3, 20, 90, 4, "silver", "slate", 0.5, 5)
  for i = 0, 7 do retro.dither(0, 120 + i * 14, retro.W, 1, "ice", 0.25) end
  ambient.shimmer(0, 120, retro.W, 96, "ice", 450)
  retro.rect(0, 218, retro.W, 22, "brown")
  for x = 0, retro.W, 24 do retro.rect(x, 218, 1, 22, "bark") end
  retro.rect(0, 218, retro.W, 1, "coral")
end

function G:load()
  loadSprites()
  data = save.load("blocks")
end

function G:best()
  if data.best and data.best > 0 then return "BEST " .. data.best end
end

function G:fits(shape, col, row)
  for _, c in ipairs(shape.cells) do
    local x, y = col + c[1], row + c[2]
    if x < 0 or y < 0 or x >= N or y >= N or self.grid[y][x] then return false end
  end
  return true
end

function G:fitsAnywhere(shape)
  for row = 0, N - shape.h do
    for col = 0, N - shape.w do
      if self:fits(shape, col, row) then return true end
    end
  end
  return false
end

function G:deal()
  local set
  for _ = 1, 12 do
    set = {}
    for i = 1, 3 do set[i] = { shape = randomShape(), color = COLORS[love.math.random(#COLORS)] } end
    local ok = false
    for _, p in ipairs(set) do
      if self:fitsAnywhere(p.shape) then ok = true end
    end
    if ok then break end
  end
  self.tray = set
  self.sel = 1
end

function G:selected()
  return self.tray[self.sel]
end

function G:clampGhost()
  local s = self:selected().shape
  self.col = math.max(0, math.min(N - s.w, self.col))
  self.row = math.max(0, math.min(N - s.h, self.row))
end

function G:cycle(d)
  for _ = 1, 3 do
    self.sel = (self.sel - 1 + d) % 3 + 1
    if not self.tray[self.sel].used then break end
  end
  self:clampGhost()
end

function G:findFull()
  local rows, cols = {}, {}
  for r = 0, N - 1 do
    local full = true
    for c = 0, N - 1 do
      if not self.grid[r][c] then full = false break end
    end
    if full then rows[#rows + 1] = r end
  end
  for c = 0, N - 1 do
    local full = true
    for r = 0, N - 1 do
      if not self.grid[r][c] then full = false break end
    end
    if full then cols[#cols + 1] = c end
  end
  return rows, cols
end

function G:preview()
  local p = self:selected()
  if not self:fits(p.shape, self.col, self.row) then return {}, {} end
  for _, c in ipairs(p.shape.cells) do self.grid[self.row + c[2]][self.col + c[1]] = p.color end
  local rows, cols = self:findFull()
  for _, c in ipairs(p.shape.cells) do self.grid[self.row + c[2]][self.col + c[1]] = nil end
  return rows, cols
end

function G:start()
  self.grid = {}
  for r = 0, N - 1 do self.grid[r] = {} end
  self.score, self.lines, self.combo = 0, 0, 0
  self.flash = {}
  self.col, self.row = 2, 2
  self.endT = nil
  self:deal()
  self:clampGhost()
end

function G:place()
  local p = self:selected()
  if not self:fits(p.shape, self.col, self.row) then
    sfx.play("error")
    fx.shake(1)
    return
  end
  for _, c in ipairs(p.shape.cells) do self.grid[self.row + c[2]][self.col + c[1]] = p.color end
  p.used = true
  sfx.play("place")

  local gained = #p.shape.cells
  local rows, cols = self:findFull()
  local n = #rows + #cols
  if n > 0 then
    self.combo = self.combo + 1
    local cleared = {}
    for _, r in ipairs(rows) do
      for c = 0, N - 1 do cleared[r * N + c] = true end
    end
    for _, c in ipairs(cols) do
      for r = 0, N - 1 do cleared[r * N + c] = true end
    end
    for key in pairs(cleared) do
      local r, c = math.floor(key / N), key % N
      fx.burst(GX + c * CELL + CELL / 2, GY + r * CELL + CELL / 2, self.grid[r][c], 4, 70, 200)
      self.flash[#self.flash + 1] = { c = c, r = r, t = 0.3 }
      self.grid[r][c] = nil
    end
    gained = gained + math.floor(10 * n * (1 + (n - 1) * 0.5)) * self.combo
    self.lines = self.lines + n
    sfx.play("clear")
    if n >= 2 then fx.shake(2) end
    fx.popup("+" .. gained, GX + (self.col + p.shape.w / 2) * CELL, GY + (self.row + p.shape.h / 2) * CELL - 6, "sun", 2)
    if self.combo >= 2 then
      fx.popup("COMBO X" .. self.combo, GX + N * CELL / 2, GY + N * CELL / 2 - 20, "lime", 2)
    end
  else
    self.combo = 0
  end
  self.score = self.score + gained

  if self.tray[1].used and self.tray[2].used and self.tray[3].used then
    self:deal()
  else
    self:cycle(1)
  end
  self:clampGhost()

  local any = false
  for _, q in ipairs(self.tray) do
    if not q.used and self:fitsAnywhere(q.shape) then any = true end
  end
  if not any then self.endT = 1.0 end
end

function G:update(dt)
  for i = #self.flash, 1, -1 do
    local f = self.flash[i]
    f.t = f.t - dt
    if f.t <= 0 then table.remove(self.flash, i) end
  end
  if self.endT then
    self.endT = self.endT - dt
    if self.endT <= 0 then
      self.endT = nil
      data.best = math.max(data.best or 0, self.score)
      save.store("blocks", data)
      app.gameOver({ title = "DOCK FULL", lines = { "SCORE " .. self.score, "BEST " .. data.best, "LINES " .. self.lines } })
    end
  end
end

function G:action(a)
  if self.endT then return end
  local col, row = self.col, self.row
  if a == "left" then
    self.col = self.col - 1
  elseif a == "right" then
    self.col = self.col + 1
  elseif a == "up" then
    self.row = self.row - 1
  elseif a == "down" then
    self.row = self.row + 1
  elseif a == "a" then
    self:place()
    return
  elseif a == "r" or a == "x" then
    self:cycle(1)
    sfx.play("select")
    return
  elseif a == "l" or a == "b" then
    self:cycle(-1)
    sfx.play("select")
    return
  end
  self:clampGhost()
  if self.col ~= col or self.row ~= row then sfx.play("move") end
end

function G:drawBoard()
  retro.panel(GX - 6, GY - 6, N * CELL + 12, N * CELL + 12, "wood")
  retro.rect(GX, GY, N * CELL, N * CELL, "bark")
  for r = 0, N - 1 do
    for c = 0, N - 1 do
      local x, y = GX + c * CELL, GY + r * CELL
      local color = self.grid[r][c]
      if color then crate(x, y, color) else sprites.draw(sheet, slotQ, x + 1, y + 1) end
    end
  end
  for _, f in ipairs(self.flash) do
    retro.rect(GX + f.c * CELL, GY + f.r * CELL, CELL, CELL, "white", f.t / 0.3)
  end
  if self.endT then return end

  local blink = 0.5 + 0.5 * math.abs(math.sin(love.timer.getTime() * 5))
  local rows, cols = self:preview()
  for _, r in ipairs(rows) do retro.frame(GX, GY + r * CELL, N * CELL, CELL, "sun", blink) end
  for _, c in ipairs(cols) do retro.frame(GX + c * CELL, GY, CELL, N * CELL, "sun", blink) end

  local p = self:selected()
  local ok = self:fits(p.shape, self.col, self.row)
  for _, c in ipairs(p.shape.cells) do
    local x, y = GX + (self.col + c[1]) * CELL, GY + (self.row + c[2]) * CELL
    if ok then
      crate(x, y, p.color, 0.6)
      retro.frame(x, y, CELL, CELL, "lime")
    else
      retro.rect(x + 1, y + 1, CELL - 2, CELL - 2, "red", 0.45)
      retro.frame(x, y, CELL, CELL, "red")
    end
  end
end

function G:drawSide()
  retro.panel(RX, 6, RW, 52, "dark")
  retro.text("SCORE", RX + 6, 11, { c = "silver" })
  retro.text(self.score, RX + 6, 20, { s = 2, c = "sun", shadow = true })
  retro.text("BEST", RX + 6, 38, { c = "silver" })
  retro.text(math.max(data.best or 0, self.score), RX + RW - 6, 38, { c = "white", align = "right" })
  if self.combo >= 2 then
    retro.text("COMBO X" .. self.combo, RX + 6, 47, { c = "lime" })
  else
    retro.text("COMBO -", RX + 6, 47, { c = "slate" })
  end

  local blink = math.floor(love.timer.getTime() * 3) % 2 == 0
  for i, p in ipairs(self.tray) do
    local sy = 62 + (i - 1) * 50
    local on = i == self.sel and not p.used
    retro.panel(RX, sy, RW, 48, on and "dark" or "night")
    if on then
      retro.frame(RX + 2, sy + 2, RW - 4, 44, "sun", blink and 1 or 0.4)
      retro.text(">", RX + 6, sy + 20, { c = "sun" })
    end
    if p.used then
      retro.text("SHIPPED", RX + RW / 2, sy + 20, { c = "slate", align = "center" })
    else
      local s = p.shape
      local color = self:fitsAnywhere(s) and p.color or "slate"
      local x0 = math.floor(RX + (RW - s.w * MINI) / 2)
      local y0 = math.floor(sy + (48 - s.h * MINI) / 2)
      for _, c in ipairs(s.cells) do mini(x0 + c[1] * MINI, y0 + c[2] * MINI, color) end
    end
  end
  ui.hints({ { "A", "PLACE" }, { "R", "NEXT" } }, RX + RW / 2, 226, "center")
end

function G:draw()
  drawDock()
  self:drawBoard()
  self:drawSide()
end

function G:drawTitle()
  drawDock()
  local stack = {
    { 8, 196, "coral" }, { 30, 196, "sky" }, { 8, 174, "lime" },
    { 270, 196, "sun" }, { 292, 196, "pink" }, { 292, 174, "purple" }, { 281, 152, "gold" },
  }
  for _, s in ipairs(stack) do crate(s[1], s[2], s[3]) end
end

return G
