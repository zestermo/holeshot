local retro = require("lib.retro")
local fx = require("lib.fx")
local sfx = require("lib.sfx")
local save = require("lib.save")
local ui = require("lib.ui")
local app = require("lib.app")
local ambient = require("lib.ambient")
local sprites = require("lib.sprites")

local N = 4
local CELL, GAP = 42, 4
local BW = N * CELL + (N + 1) * GAP
local BX, BY = 18, math.floor((240 - BW) / 2)
local PX, PY, PW, PH = 216, BY - 6, 96, BW + 12
local SLIDE, POP, BORN = 0.1, 0.15, 0.12

local STYLE = {
  [2] = { "cream", "bark" }, [4] = { "sun", "bark" }, [8] = { "coral", "white" }, [16] = { "red", "white" },
  [32] = { "wine", "white" }, [64] = { "pink", "plum" }, [128] = { "lime", "teal" }, [256] = { "green", "white" },
  [512] = { "sky", "navy" }, [1024] = { "blue", "white" }, [2048] = { "gold", "bark" },
}

local function style(v)
  local s = STYLE[v]
  if s then return s[1], s[2] end
  assert(v > 2048, "No style for tile " .. tostring(v))
  return "purple", "white"
end

local function log2(v)
  return math.floor(math.log(v) / math.log(2) + 0.5)
end

local function grid(v)
  local o = {}
  for r = 1, N do
    o[r] = {}
    for c = 1, N do o[r][c] = v end
  end
  return o
end

local function copy(g)
  local o = {}
  for r = 1, N do
    o[r] = {}
    for c = 1, N do o[r][c] = g[r][c] end
  end
  return o
end

local function cellXY(r, c)
  return BX + GAP + (c - 1) * (CELL + GAP), BY + GAP + (r - 1) * (CELL + GAP)
end

-- Cells of row/column i, ordered from the edge the tiles slide towards.
local function line(dir, i)
  local P = {}
  for k = 1, N do
    if dir == "left" then P[k] = { i, k }
    elseif dir == "right" then P[k] = { i, N + 1 - k }
    elseif dir == "up" then P[k] = { k, i }
    elseif dir == "down" then P[k] = { N + 1 - k, i }
    else error("Bad direction " .. dir) end
  end
  return P
end

local digits, digitQ

-- Chunky digits are white and tinted with the tile's ink; s forces the small font instead.
local function drawTile(v, cx, cy, sz, s)
  sz = math.floor(sz)
  if sz < 4 then return end
  local fill, ink = style(v)
  local x, y = math.floor(cx - sz / 2), math.floor(cy - sz / 2)
  retro.rect(x, y + 2, sz, sz, "black", 0.35)
  retro.rect(x, y, sz, sz, retro.mix(fill, "black", 0.45))
  retro.rect(x + 1, y + 1, sz - 2, sz - 2, fill)
  retro.rect(x + 1, y + 1, sz - 2, 2, retro.mix(fill, "white", 0.45))
  retro.rect(x + 1, y + 1, 2, sz - 2, retro.mix(fill, "white", 0.3))
  retro.rect(x + 1, y + sz - 4, sz - 2, 3, retro.mix(fill, "black", 0.25))
  retro.rect(x + sz - 3, y + 1, 2, sz - 2, retro.mix(fill, "black", 0.2))
  local str = tostring(v)
  local m = digits.meta
  local w = #str * m.cell - 1
  if s or w > sz - 6 or m.h > sz - 8 then
    s = s or (v < 1000 and 2 or 1)
    retro.text(v, cx + 1, cy - 7 * s / 2, { s = s, align = "center", c = ink })
    return
  end
  retro.color(ink)
  local dx, dy = math.floor(cx - w / 2), math.floor(cy - m.h / 2) - 1
  for i = 1, #str do
    love.graphics.draw(digits.image, digitQ[tonumber(str:sub(i, i))], dx + (i - 1) * m.cell, dy)
  end
end

local G = {
  title = "DOUBLES",
  subtitle = "SLIDE, MATCH, DOUBLE",
  music = "calm",
  help = {
    "Slide every tile at once with the D-pad. Two tiles with the same number that bump together join into one tile worth double.",
    "Each slide brings a new 2 or 4 onto the board. Plan ahead and keep your biggest tile tucked into a corner.",
    "Press L to take back your last slide. The game ends when the board is full and nothing can join. Can you reach the gold tile?",
  },
}

local rec

function G:load()
  digits = sprites.sheet("digits")
  digitQ = {}
  for d = 0, 9 do
    digitQ[d] = sprites.quad(digits, d * digits.meta.cell, 0, digits.meta.cell, digits.meta.h + 1)
  end
  rec = save.load("tiles")
  if not rec.best then rec = { best = 0, top = 0 } end
end

function G:best()
  if rec.best > 0 then return "BEST " .. rec.best end
end

function G:suspend()
  save.store("tiles", rec)
end

function G:maxTile()
  local m = 0
  for r = 1, N do
    for c = 1, N do m = math.max(m, self.grid[r][c]) end
  end
  return m
end

function G:spawn()
  local free = {}
  for r = 1, N do
    for c = 1, N do
      if self.grid[r][c] == 0 then free[#free + 1] = { r, c } end
    end
  end
  assert(#free > 0, "Spawned a tile on a full board")
  local p = free[love.math.random(#free)]
  self.grid[p[1]][p[2]] = love.math.random() < 0.9 and 2 or 4
  self.born[p[1]][p[2]] = BORN
end

function G:canMove()
  for r = 1, N do
    for c = 1, N do
      local v = self.grid[r][c]
      if v == 0 then return true end
      if c < N and self.grid[r][c + 1] == v then return true end
      if r < N and self.grid[r + 1][c] == v then return true end
    end
  end
  return false
end

function G:start()
  self.grid, self.pop, self.born = grid(0), grid(0), grid(0)
  self.score, self.shown = 0, 0
  self.undo, self.slides, self.anim, self.overT = nil, nil, nil, nil
  self.gold = false
  self:spawn()
  self:spawn()
end

function G:slide(dir)
  local new = grid(0)
  local slides, merges = {}, {}
  local moved = false
  for i = 1, N do
    local P = line(dir, i)
    local tiles = {}
    for _, p in ipairs(P) do
      local v = self.grid[p[1]][p[2]]
      if v > 0 then tiles[#tiles + 1] = { v = v, r = p[1], c = p[2] } end
    end
    local k, j = 1, 1
    while j <= #tiles do
      local t, u = tiles[j], tiles[j + 1]
      local to = P[k]
      slides[#slides + 1] = { v = t.v, fr = t.r, fc = t.c, tr = to[1], tc = to[2] }
      if t.r ~= to[1] or t.c ~= to[2] then moved = true end
      if u and u.v == t.v then
        slides[#slides + 1] = { v = u.v, fr = u.r, fc = u.c, tr = to[1], tc = to[2] }
        moved = true
        new[to[1]][to[2]] = t.v * 2
        merges[#merges + 1] = { v = t.v * 2, r = to[1], c = to[2] }
        j = j + 2
      else
        new[to[1]][to[2]] = t.v
        j = j + 1
      end
      k = k + 1
    end
  end

  if not moved then
    sfx.play("error")
    return
  end

  self.undo = { grid = copy(self.grid), score = self.score }
  self.grid = new
  self.slides, self.anim = slides, 0
  self.pop, self.born = grid(0), grid(0)

  local top = 0
  for _, m in ipairs(merges) do
    self.score = self.score + m.v
    self.pop[m.r][m.c] = POP
    top = math.max(top, m.v)
    local x, y = cellXY(m.r, m.c)
    fx.burst(x + CELL / 2, y + CELL / 2, (style(m.v)), 10, 60, 120)
    fx.popup("+" .. m.v, x + CELL / 2, y + 4, "white")
    if m.v == 2048 and not self.gold then
      self.gold = true
      fx.popup("GOLD TILE!", BX + BW / 2, BY + BW / 2 - 7, "gold", 2)
      fx.burst(x + CELL / 2, y + CELL / 2, "gold", 30, 110, 150)
      fx.shake(3)
      sfx.play("win")
    end
  end
  if top > 0 then sfx.play("merge", 0.8 + 0.07 * log2(top)) else sfx.play("move") end

  rec.best = math.max(rec.best, self.score)
  rec.top = math.max(rec.top, self:maxTile())

  self:spawn()
  if not self:canMove() then self.overT = 0.7 end
end

function G:action(a)
  if self.overT then return end
  if a == "up" or a == "down" or a == "left" or a == "right" then
    self.anim, self.slides = nil, nil
    self:slide(a)
  elseif a == "l" then
    if not self.undo then
      sfx.play("error")
      return
    end
    self.grid, self.score = self.undo.grid, self.undo.score
    self.undo, self.anim, self.slides = nil, nil, nil
    self.pop, self.born = grid(0), grid(0)
    sfx.play("back")
  end
end

function G:update(dt)
  if self.anim then
    self.anim = self.anim + dt
    if self.anim >= SLIDE then self.anim, self.slides = nil, nil end
  else
    for r = 1, N do
      for c = 1, N do
        self.pop[r][c] = math.max(0, self.pop[r][c] - dt)
        self.born[r][c] = math.max(0, self.born[r][c] - dt)
      end
    end
  end

  if self.shown < self.score then
    self.shown = math.min(self.score, self.shown + math.max(1, math.ceil((self.score - self.shown) * dt * 10)))
  elseif self.shown > self.score then
    self.shown = self.score
  end

  if self.overT then
    self.overT = self.overT - dt
    if self.overT <= 0 then
      self.overT = nil
      save.store("tiles", rec)
      app.gameOver({
        title = "NO MOVES",
        lines = { "SCORE " .. self.score, "BEST " .. rec.best, "TOP TILE " .. self:maxTile() },
      })
    end
  end
end

local function drawBackdrop()
  retro.gradient(0, 0, retro.W, retro.H, "teal", "navy", 0.55)
  ambient.clouds(4, 30, 220, 5, "ice", "teal", 0.3, 4)
  ambient.sparkles(10, 0, 0, retro.W, retro.H, "sun")
  retro.dither(0, retro.H - 16, retro.W, 16, "night")
end

function G:drawBoard()
  retro.panel(BX - 6, BY - 6, BW + 12, BW + 12, "wood")
  retro.rect(BX, BY, BW, BW, "bark")
  local hole = retro.mix("bark", "black", 0.3)
  for r = 1, N do
    for c = 1, N do
      local x, y = cellXY(r, c)
      retro.rect(x, y, CELL, CELL, hole)
      retro.rect(x, y + CELL - 1, CELL, 1, "brown")
    end
  end

  if self.slides then
    local t = self.anim / SLIDE
    t = 1 - (1 - t) * (1 - t)
    for _, s in ipairs(self.slides) do
      local fx0, fy0 = cellXY(s.fr, s.fc)
      local tx, ty = cellXY(s.tr, s.tc)
      drawTile(s.v, fx0 + (tx - fx0) * t + CELL / 2, fy0 + (ty - fy0) * t + CELL / 2, CELL)
    end
    return
  end

  local popping = {}
  for r = 1, N do
    for c = 1, N do
      local v = self.grid[r][c]
      if v > 0 then
        local x, y = cellXY(r, c)
        if self.pop[r][c] > 0 then
          popping[#popping + 1] = { v, x, y, 1 + 0.2 * math.sin((1 - self.pop[r][c] / POP) * math.pi) }
        else
          local scale = 1
          if self.born[r][c] > 0 then scale = 0.3 + 0.7 * (1 - self.born[r][c] / BORN) end
          drawTile(v, x + CELL / 2, y + CELL / 2, CELL * scale)
        end
      end
    end
  end
  for _, p in ipairs(popping) do drawTile(p[1], p[2] + CELL / 2, p[3] + CELL / 2, CELL * p[4]) end
end

function G:drawPanel()
  retro.panel(PX, PY, PW, PH, "dark")
  retro.text("SCORE", PX + 8, PY + 10, { c = "silver" })
  retro.text(self.shown, PX + 8, PY + 22, { s = 2, c = "white", shadow = true })
  retro.text("BEST", PX + 8, PY + 46, { c = "silver" })
  retro.text(math.max(rec.best, self.score), PX + 8, PY + 58, { s = 2, c = "sun", shadow = true })
  retro.text("NEXT GOAL", PX + 8, PY + 84, { c = "silver" })
  drawTile(math.max(4, self:maxTile() * 2), PX + 23, PY + 111, 30, 1)
  retro.text("UNDO LEFT: " .. (self.undo and 1 or 0), PX + 8, PY + 136, { c = self.undo and "lime" or "slate" })
  ui.hints({ { "L", "UNDO" } }, PX + 8, PY + 158)
  ui.hints({ { "D-PAD", "SLIDE" } }, PX + 8, PY + 174)
end

function G:draw()
  drawBackdrop()
  self:drawBoard()
  self:drawPanel()
end

local DECO = { { 2, 28, 82 }, { 4, 22, 140 }, { 8, 40, 196 }, { 16, 292, 86 }, { 32, 280, 146 }, { 64, 296, 200 } }

function G:drawTitle()
  drawBackdrop()
  local t = love.timer.getTime()
  for i, d in ipairs(DECO) do
    drawTile(d[1], d[2], d[3] + math.sin(t * 1.5 + i) * 3, 30, 1)
  end
end

return G
