local retro = require("lib.retro")
local fx = require("lib.fx")
local sfx = require("lib.sfx")
local save = require("lib.save")
local input = require("lib.input")
local ui = require("lib.ui")
local app = require("lib.app")
local ambient = require("lib.ambient")
local sprites = require("lib.sprites")

local G = {
  title = "ORCHARD DROP",
  subtitle = "A HARVEST PUZZLE",
  music = "orchard",
  help = {
    "Move the picker with the D-pad or stick and press A to drop the fruit into the crate.",
    "Two of the same fruit touching merge into the next one up. Merge two pumpkins for a big harvest bonus.",
    "Merges in quick succession build a chain that multiplies your points.",
    "Y holds the current fruit for later (once per drop). X shakes the crate loose: you start with one shake and earn another every 1000 points.",
    "If fruit stays above the dashed line too long, the crate is full and the game ends.",
  },
}

local FRUITS = {
  { name = "BLUEBERRY", r = 6, c = "blue", pts = 1 },
  { name = "CHERRY", r = 8, c = "wine", pts = 3 },
  { name = "STRAWBERRY", r = 10, c = "red", pts = 6 },
  { name = "LIME", r = 13, c = "lime", pts = 10 },
  { name = "PLUM", r = 16, c = "purple", pts = 15 },
  { name = "APPLE", r = 19, c = "red", pts = 21 },
  { name = "LEMON", r = 23, c = "sun", pts = 28 },
  { name = "PEACH", r = 27, c = "coral", pts = 36 },
  { name = "COCONUT", r = 32, c = "brown", pts = 45 },
  { name = "CANTALOUPE", r = 37, c = "cream", pts = 55 },
  { name = "PUMPKIN", r = 43, c = "coral", pts = 66 },
}
local HARVEST_PTS = 150
local DROP_WEIGHTS = { 30, 25, 20, 15, 10 }

local BX, BY, BW, BB = 22, 46, 156, 226
local DANGER_Y = BY + 6
local PICK_Y = 30
local STEP = 1 / 60

local stats
local world, fruits, merges
local sheet, frames, icons

local function loadSprites()
  sheet = sprites.sheet("fruit")
  local m = sheet.meta
  assert(#m.fruit == #FRUITS, "fruit.png has " .. #m.fruit .. " fruit, game has " .. #FRUITS)
  frames, icons = {}, {}
  for tier, row in ipairs(m.fruit) do
    frames[tier] = { size = row.size }
    for k = 1, m.frames do
      frames[tier][k] = sprites.quad(sheet, (k - 1) * row.size, row.y, row.size, row.size)
    end
    icons[tier] = sprites.quad(sheet, (tier - 1) * m.icons.size, m.icons.y, m.icons.size, m.icons.size)
  end
end

-- Each fruit is pre-drawn at 16 roll angles with the light fixed top-left, so it never rotates as a bitmap.
local function drawFruit(tier, x, y, angle)
  local f = frames[tier]
  local n = #f
  local k = math.floor((angle or 0) / (2 * math.pi) * n + 0.5) % n
  local c = (f.size - 1) / 2
  sprites.draw(sheet, f[k + 1], x, y, 1, c, c)
end

local function drawIcon(tier, x, y)
  local c = (sheet.meta.icons.size - 1) / 2
  sprites.draw(sheet, icons[tier], x, y, 1, c, c)
end

local function randomTier()
  local total = 0
  for _, w in ipairs(DROP_WEIGHTS) do total = total + w end
  local roll = love.math.random() * total
  for i, w in ipairs(DROP_WEIGHTS) do
    roll = roll - w
    if roll <= 0 then return i end
  end
  return #DROP_WEIGHTS
end

local function spawn(tier, x, y)
  local f = FRUITS[tier]
  local body = love.physics.newBody(world, x, y, "dynamic")
  local fix = love.physics.newFixture(body, love.physics.newCircleShape(f.r), 1)
  fix:setRestitution(0.12)
  fix:setFriction(0.5)
  body:setAngularDamping(1.5)
  body:setLinearDamping(0.1)
  local fruit = { tier = tier, body = body, born = G.t, landed = false }
  fix:setUserData(fruit)
  fruits[#fruits + 1] = fruit
  return fruit
end

local function beginContact(a, b)
  local fa, fb = a:getUserData(), b:getUserData()
  for _, f in ipairs({ fa, fb }) do
    if f and not f.landed then
      f.landed = true
      sfx.play("bump", 0.8 + love.math.random() * 0.4)
    end
  end
  if fa and fb and fa.tier == fb.tier then merges[#merges + 1] = { fa, fb } end
end

local function discover(tier)
  if not stats.found[tier] then
    stats.found[tier] = true
    fx.popup("NEW: " .. FRUITS[tier].name, BX + BW / 2, BY + 30, "sun", 1)
  end
  if tier > stats.biggest then stats.biggest = tier end
  if tier > G.biggest then G.biggest = tier end
end

local function award(points, x, y)
  if G.t - G.lastMerge < 1.1 then G.chain = G.chain + 1 else G.chain = 1 end
  G.lastMerge = G.t
  local mult = math.min(G.chain, 5)
  local gained = points * mult
  G.score = G.score + gained
  fx.popup("+" .. gained, x, y - 6, "white")
  if mult > 1 then fx.popup("CHAIN X" .. mult, x, y + 6, "sun") end
  while G.score >= G.nextShakeAt do
    G.nextShakeAt = G.nextShakeAt + 1000
    if G.shakes < 3 then
      G.shakes = G.shakes + 1
      fx.popup("SHAKE READY", 248, 128, "lime")
    end
  end
end

local function processMerges()
  for _, m in ipairs(merges) do
    local a, b = m[1], m[2]
    if not a.dead and not b.dead then
      a.dead, b.dead = true, true
      local ax, ay = a.body:getPosition()
      local bx, by = b.body:getPosition()
      local avx, avy = a.body:getLinearVelocity()
      local bvx, bvy = b.body:getLinearVelocity()
      local x, y = (ax + bx) / 2, (ay + by) / 2
      a.body:destroy()
      b.body:destroy()
      local f = FRUITS[a.tier]
      fx.burst(x, y, f.c, 10 + a.tier * 2, 60 + a.tier * 6)
      if a.tier == #FRUITS then
        G.harvests = G.harvests + 1
        stats.pumpkins = stats.pumpkins + 1
        fx.burst(x, y, "sun", 40, 140)
        fx.burst(x, y, "lime", 30, 120)
        fx.shake(5)
        sfx.play("clear")
        fx.popup("HARVEST!", x, y - 18, "sun", 2)
        award(HARVEST_PTS, x, y)
      else
        local n = spawn(a.tier + 1, x, y)
        n.landed = true
        n.body:setLinearVelocity((avx + bvx) * 0.25, (avy + bvy) * 0.25)
        sfx.play("merge", 0.75 + a.tier * 0.07)
        if a.tier >= 7 then fx.shake(2) end
        discover(a.tier + 1)
        award(FRUITS[a.tier + 1].pts, x, y)
      end
    end
  end
  merges = {}
  for i = #fruits, 1, -1 do
    if fruits[i].dead then table.remove(fruits, i) end
  end
end

local function clampPicker()
  local r = FRUITS[G.cur].r
  G.x = math.max(BX + r, math.min(BX + BW - r, G.x))
end

function G:load()
  loadSprites()
  stats = save.load("merge")
  if not stats.found then stats = { best = 0, games = 0, pumpkins = 0, biggest = 1, found = { true } } end
  self.titleFruits = {}
  for i = 1, 9 do
    self.titleFruits[i] = { tier = love.math.random(1, 8), x = love.math.random(10, 310), y = love.math.random(-240, 240), v = 14 + love.math.random() * 20, a = love.math.random() * 6 }
  end
end

function G:start()
  if world then world:destroy() end
  love.physics.setMeter(32)
  world = love.physics.newWorld(0, 520, true)
  world:setCallbacks(beginContact)
  local walls = love.physics.newBody(world, 0, 0, "static")
  for _, e in ipairs({ { BX, -60, BX, BB }, { BX + BW, -60, BX + BW, BB }, { BX, BB, BX + BW, BB } }) do
    love.physics.newFixture(walls, love.physics.newEdgeShape(e[1], e[2], e[3], e[4])):setFriction(0.6)
  end
  fruits, merges = {}, {}
  self.t, self.acc = 0, 0
  self.score, self.chain, self.lastMerge = 0, 0, -10
  self.cur, self.next, self.hold = randomTier(), randomTier(), nil
  self.canHold, self.cool = true, 0
  self.x = BX + BW / 2
  self.shakes, self.nextShakeAt = 1, 1000
  self.danger, self.ending = 0, nil
  self.harvests, self.biggest = 0, 1
  stats.games = stats.games + 1
  save.store("merge", stats)
end

local function finish()
  local newBest = G.score > stats.best
  if newBest then stats.best = G.score end
  save.store("merge", stats)
  app.gameOver({
    title = "CRATE FULL",
    lines = {
      "SCORE " .. G.score,
      newBest and "NEW BEST!" or ("BEST " .. stats.best),
      "BIGGEST: " .. FRUITS[G.biggest].name,
    },
    win = newBest,
  })
end

local function beginEnding()
  local list = {}
  for _, f in ipairs(fruits) do list[#list + 1] = f end
  table.sort(list, function(a, b) return a.body:getY() < b.body:getY() end)
  G.ending = { list = list, i = 0, t = 0 }
  sfx.play("error")
end

local function updateEnding(dt)
  local e = G.ending
  e.t = e.t + dt
  while e.t > 0.07 and e.i < #e.list do
    e.t = e.t - 0.07
    e.i = e.i + 1
    local f = e.list[e.i]
    local x, y = f.body:getPosition()
    f.dead = true
    fx.burst(x, y, FRUITS[f.tier].c, 8, 50)
    sfx.play("pop", 0.8 + f.tier * 0.05)
  end
  if e.i >= #e.list and e.t > 0.8 then
    G.ending = nil
    finish()
  end
end

function G:update(dt)
  self.t = self.t + dt
  if self.ending then return updateEnding(dt) end

  self.x = self.x + input.axisX() * 150 * dt
  clampPicker()
  self.cool = math.max(0, self.cool - dt)

  self.acc = self.acc + dt
  while self.acc >= STEP do
    world:update(STEP)
    processMerges()
    self.acc = self.acc - STEP
  end

  local over = false
  for _, f in ipairs(fruits) do
    if f.landed and self.t - f.born > 1 and f.body:getY() - FRUITS[f.tier].r < DANGER_Y then over = true end
  end
  if over then
    self.danger = self.danger + dt
    if self.danger > 2.5 then beginEnding() end
  else
    self.danger = math.max(0, self.danger - dt * 2)
  end
end

function G:action(a)
  if self.ending then return end
  if a == "a" then
    if self.cool > 0 then return end
    spawn(self.cur, self.x, PICK_Y)
    sfx.play("drop")
    self.cur, self.next = self.next, randomTier()
    self.canHold, self.cool = true, 0.5
    clampPicker()
  elseif a == "y" then
    if not self.canHold then return sfx.play("error") end
    if self.hold then
      self.cur, self.hold = self.hold, self.cur
    else
      self.cur, self.hold, self.next = self.next, self.cur, randomTier()
    end
    self.canHold = false
    sfx.play("select")
    clampPicker()
  elseif a == "x" then
    if self.shakes <= 0 then return sfx.play("error") end
    self.shakes = self.shakes - 1
    for _, f in ipairs(fruits) do
      local m = f.body:getMass()
      f.body:applyLinearImpulse((love.math.random() * 2 - 1) * m * 90, -m * 160)
    end
    fx.shake(4)
    sfx.play("hit")
  end
end

local SKIES = {
  day = { top = "sky", bottom = "ice", orb = "sun", cloud = "white", cloudShade = "silver" },
  dusk = { top = "plum", bottom = "coral", orb = "sun", cloud = "pink", cloudShade = "wine" },
  night = { top = "night", bottom = "navy", orb = "cream", cloud = "steel", cloudShade = "night", stars = true },
}

local function sky()
  local h = os.date("*t").hour
  if h >= 7 and h < 17 then return SKIES.day end
  if (h >= 17 and h < 20) or (h >= 5 and h < 7) then return SKIES.dusk end
  return SKIES.night
end

local function drawScene()
  local s = sky()
  retro.gradient(0, 0, retro.W, retro.H, s.top, s.bottom, 0.45)
  if s.stars then ambient.sparkles(24, 0, 0, retro.W, 120, "white") end
  retro.circle(268, 34, 15, "white", 0.25)
  retro.circle(268, 34, 13, s.orb)
  ambient.clouds(4, 30, 110, 6, s.cloud, s.cloudShade, 0.9, 1)
  retro.circle(60, 300, 150, "teal")
  retro.circle(270, 310, 160, "teal")
  retro.circle(150, 330, 170, "green")
  retro.dither(0, 200, retro.W, 40, "teal", 0.6)
  for _, t in ipairs({ { 200, 170 }, { 300, 160 }, { 12, 176 } }) do
    retro.rect(t[1] - 2, t[2], 4, 22, "bark")
    retro.circle(t[1], t[2] - 4, 13, "green")
    retro.circle(t[1] - 4, t[2] - 8, 6, "lime")
    retro.rect(t[1] + 5, t[2] - 2, 2, 2, "red")
    retro.rect(t[1] - 7, t[2] + 1, 2, 2, "red")
  end
  if s.stars then
    ambient.fireflies(14, 0, 150, retro.W, 80, "lime")
  else
    ambient.leaves(8, { "green", "lime", "coral" }, 14)
  end
end

local function drawCrate()
  retro.rect(BX, BY, BW, BB - BY, "night", 0.55)
  for x = BX + 26, BX + BW - 1, 26 do retro.rect(x, BY, 1, BB - BY, "black", 0.25) end
  for _, wx in ipairs({ BX - 6, BX + BW }) do
    retro.rect(wx, BY - 6, 6, BB - BY + 14, "brown")
    retro.rect(wx, BY - 6, 1, BB - BY + 14, "coral")
    retro.rect(wx + 5, BY - 6, 1, BB - BY + 14, "bark")
    for y = BY + 10, BB, 40 do retro.rect(wx + 2, y, 2, 2, "silver") end
  end
  retro.rect(BX - 6, BB, BW + 12, 8, "brown")
  retro.rect(BX - 6, BB, BW + 12, 1, "coral")
  retro.rect(BX - 6, BB + 7, BW + 12, 1, "bark")
  local danger = G.danger > 0 and math.floor(G.t * 8) % 2 == 0
  for x = BX + 2, BX + BW - 4, 7 do
    retro.rect(x, DANGER_Y, 4, 1, danger and "red" or "cream", danger and 1 or 0.4)
  end
  if G.danger > 0 then
    retro.rect(BX, DANGER_Y - 5, BW * math.min(1, G.danger / 2.5), 2, "red")
  end
end

local function drawPicker()
  local x = math.floor(G.x)
  retro.rect(x, 0, 1, PICK_Y - FRUITS[G.cur].r - 3, "bark")
  retro.rect(x - 4, PICK_Y - FRUITS[G.cur].r - 4, 9, 2, "bark")
  if G.cool > 0 then return end
  local hitY = BB
  world:rayCast(G.x, PICK_Y, G.x, BB - 1, function(_, _, hy, _, _, frac)
    hitY = math.min(hitY, hy)
    return frac
  end)
  for y = PICK_Y + FRUITS[G.cur].r + 2, hitY - 2, 4 do retro.rect(x, y, 1, 2, "white", 0.45) end
  drawFruit(G.cur, G.x, PICK_Y, 0)
end

local function slot(x, y, label, tier)
  retro.panel(x, y, 56, 50, "night")
  retro.text(label, x + 28, y + 4, { align = "center", c = "silver" })
  if tier then drawFruit(tier, x + 28, y + 31, 0) end
end

local function drawPanel()
  retro.panel(184, 6, 132, 228, "dark")
  retro.text("SCORE", 192, 13, { c = "silver" })
  retro.text(G.score, 192, 23, { s = 2, c = "sun", shadow = true })
  retro.text("BEST " .. math.max(stats.best, G.score), 192, 43, { c = "cream" })
  slot(190, 56, "NEXT", G.next)
  slot(252, 56, "HOLD", G.hold)
  retro.text("SHAKES", 192, 113, { c = "silver" })
  for i = 1, 3 do retro.rect(236 + i * 10, 113, 7, 7, i <= G.shakes and "lime" or "night") end
  retro.text("HARVEST", 192, 127, { c = "silver" })
  for i = 1, #FRUITS do
    local row = i <= 6 and 0 or 1
    local col = row == 0 and i - 1 or i - 7
    local cx, cy = 200 + col * 20 + row * 10, 146 + row * 20
    if stats.found[i] then
      drawIcon(i, cx, cy)
    else
      retro.circle(cx, cy, 7, "night")
      retro.text("?", cx + 1, cy - 3, { align = "center", c = "slate" })
    end
  end
  retro.text("PUMPKINS " .. stats.pumpkins, 192, 182, { c = "coral" })
  ui.hints({ { "A", "DROP" }, { "Y", "HOLD" } }, 192, 200)
  ui.hints({ { "X", "SHAKE" } }, 192, 214)
end

function G:draw()
  drawScene()
  drawCrate()
  for _, f in ipairs(fruits) do
    if not f.dead then
      local x, y = f.body:getPosition()
      drawFruit(f.tier, x, y, f.body:getAngle())
    end
  end
  if not self.ending then drawPicker() end
  drawPanel()
end

function G:updateTitle(dt)
  for _, f in ipairs(self.titleFruits) do
    f.y = f.y + f.v * dt
    f.a = f.a + dt * 0.8
    if f.y > 260 then
      f.y, f.x, f.tier = -30, love.math.random(10, 310), love.math.random(1, 8)
    end
  end
end

function G:drawTitle()
  drawScene()
  for _, f in ipairs(self.titleFruits) do drawFruit(f.tier, f.x, f.y, f.a) end
end

function G:best()
  if stats.best > 0 then return "BEST " .. stats.best .. "   PUMPKINS " .. stats.pumpkins end
end

return G
