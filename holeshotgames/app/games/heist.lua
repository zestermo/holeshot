local retro = require("lib.retro")
local fx = require("lib.fx")
local sfx = require("lib.sfx")
local save = require("lib.save")
local ui = require("lib.ui")
local app = require("lib.app")
local ambient = require("lib.ambient")
local sprites = require("lib.sprites")
local juice = require("lib.juice")

local G = {
  title = "HI-LO HEIST",
  subtitle = "CRACK THE VAULT, ONE CARD AT A TIME",
  music = "smoke",
  help = {
    "Press ^ if the next card is higher, ~ if lower. Aces are high. A tie is a push.",
    "Right guesses climb the loot ladder. A banks the pot into your stash. The top rung cracks the vault for +50.",
    "A wrong guess loses the pot and snaps a lockpick. Lose all three and you're caught.",
    "Jokers trip the alarm: pot and a pick, gone. Heat events twist the next guess, so read the banner.",
    "Rungs 3 and 6 give kit. A smoke bomb saves you once, Y x-rays the next card, X swaps yours.",
  },
}

local W, H = retro.W, retro.H
local CW, CH, SC = 38, 52, 2
local DW, DH = CW * SC, CH * SC
local SHOE_X, SHOE_Y = 16, 58
local FACE_X, FACE_Y = 104, 58
local DCX, DCY = FACE_X + DW / 2, FACE_Y + DH / 2
local IX, IY, IW, IH = 186, 58, 64, 104
local LX = 285
local VX, VY, VR = 285, 43, 24
local POP_X = 278
local GROUND = 227
local MOON_X, MOON_Y = 232, 48
local FLIP = 0.32
local LOW_SHOE = 10
local START_PICKS = 3
local MAX_ITEMS = 3
local VAULT_BONUS = 50
local LADDER = { 1, 2, 3, 5, 8, 13, 21, 34, 55, 89 }
local MILESTONES = { 3, 6 }
local ITEMS = { "SMOKE", "XRAY", "SWAP" }
local ITEM_NAME = { SMOKE = "SMOKE BOMB", XRAY = "X-RAY", SWAP = "SWAP" }

local HEAT = {
  { name = "HOT STREAK", w = 3, c = "coral", desc = "NEXT RIGHT GUESS CLIMBS TWO RUNGS" },
  { name = "GUARD PATROL", w = 3, c = "red", desc = "A WRONG GUESS SNAPS TWO PICKS" },
  { name = "INSIDE MAN", w = 3, c = "lime" },
  { name = "SILENT ALARM", w = 2, c = "pink", desc = "A TIE COUNTS AS A WRONG GUESS" },
}
local HEAT_BY, HEAT_TOTAL = {}, 0
for _, h in ipairs(HEAT) do
  HEAT_BY[h.name] = h
  HEAT_TOTAL = HEAT_TOTAL + h.w
end

local BUILDINGS = {
  { 0, 22, 46 }, { 20, 16, 62 }, { 34, 26, 38 }, { 58, 14, 70 }, { 70, 24, 50 }, { 92, 18, 58 },
  { 108, 30, 34 }, { 136, 16, 66 }, { 150, 22, 44 }, { 170, 26, 56 }, { 194, 14, 40 }, { 206, 22, 64 },
  { 226, 30, 48 }, { 254, 20, 60 }, { 272, 24, 42 }, { 294, 26, 54 },
}

local FAR = {}
for i = 0, 21 do
  FAR[#FAR + 1] = { i * 15 - 6, 12 + math.floor((math.sin(i * 12.9898) * 43758.5453 % 1) * 14), 70 + math.floor((math.sin(i * 78.233) * 12543.11 % 1) * 50) }
end

local DRIFT = { { s = 1, r = 1 }, { s = 4, r = 13 }, { joker = true }, { s = 2, r = 12 }, { s = 3, r = 11 }, { s = 4, r = 1 } }

local S, T, stats
local sheet, faces, back, jokerQ

local function hash(i)
  local x = math.sin(i * 127.1) * 43758.5453
  return x - math.floor(x)
end

local function rank(c) return c.r == 1 and 14 or c.r end
local function pot() return S.rung > 0 and LADDER[S.rung] or 0 end
local function rungY(i) return 208 - (i - 1) * 15 end
local function pickX(i) return 134 + (i - 1) * 11 end

local function isRed(c)
  if c.joker then return c.red end
  return c.s <= 2
end

local function quadFor(c)
  if c.joker then return jokerQ end
  return faces[c.s][c.r]
end

local function setMsg(text, c)
  S.msg, S.msgC = text, c
end

local function newShoe()
  local shoe = {}
  for s = 1, 4 do
    for r = 1, 13 do shoe[#shoe + 1] = { s = s, r = r } end
  end
  shoe[#shoe + 1] = { joker = true, red = true }
  shoe[#shoe + 1] = { joker = true, red = false }
  for i = #shoe, 2, -1 do
    local j = love.math.random(i)
    shoe[i], shoe[j] = shoe[j], shoe[i]
  end
  return shoe
end

local function pull()
  local c = table.remove(S.shoe)
  S.peek = false
  if #S.shoe < LOW_SHOE then
    S.shoe = newShoe()
    T.shoeT = 1.4
    sfx.play("dice")
  end
  return c
end

local function pullFace()
  local c = pull()
  while c.joker do c = pull() end
  return c
end

local function flipIn(card, done, guess)
  T.anim = { card = card, t = 0, done = done, guess = guess }
  sfx.play("card")
end

local function dealFace()
  local c = pullFace()
  flipIn(c, function() S.face = c end)
end

local function busy()
  return T.anim or T.alarm > 0 or T.endT or S.over
end

local function caught()
  S.over = true
  stats.best = math.max(stats.best, S.stash)
  save.store("heist", stats)
  save.remove("heist_run")
end

local function finish()
  app.gameOver({ title = "CAUGHT", lines = { "STASH " .. S.stash, "BEST " .. stats.best } })
end

local function breakPicks(n)
  for i = S.picks, math.max(1, S.picks - n + 1), -1 do fx.burst(pickX(i) + 4, 7, "silver", 8, 50, 200) end
  S.picks = math.max(0, S.picks - n)
  if S.picks == 0 then caught() end
end

local function hasItem(k)
  for i, v in ipairs(S.items) do
    if v == k then return i end
  end
end

local function useItem(k)
  local i = hasItem(k)
  if not i then return false end
  table.remove(S.items, i)
  return true
end

local function smoke(x, y)
  fx.burst(x, y, "silver", 26, 60, -30)
  fx.burst(x, y, "slate", 18, 40, -20)
  fx.popup("SMOKE BOMB!", x, y - 30, "silver", 2)
  sfx.play("pop")
end

local function giveItem(m)
  local y = rungY(m)
  if #S.items >= MAX_ITEMS then
    fx.popup("POCKETS FULL", POP_X, y - 4, "silver")
    return
  end
  local k = ITEMS[love.math.random(#ITEMS)]
  S.items[#S.items + 1] = k
  fx.popup(ITEM_NAME[k] .. "!", POP_X, y - 4, "ice")
  fx.burst(LX, y + 5, "ice", 10, 60, 80)
  sfx.play("pop", 1.2)
end

local function crackVault()
  local take = LADDER[#LADDER] + VAULT_BONUS
  S.stash = S.stash + take
  S.vaults = S.vaults + 1
  stats.vaults = stats.vaults + 1
  save.store("heist", stats)
  T.vaultT = 1.6
  T.bankT, T.bankRung = 0.8, #LADDER
  S.rung = 0
  sfx.play("win")
  fx.shake(3)
  fx.burst(VX, VY, "gold", 30, 120, 120)
  fx.burst(VX, VY, "sun", 20, 90, 80)
  fx.popup("VAULT CRACKED!", 128, 96, "sun", 2)
  fx.popup("+" .. take, 52, 16, "gold", 2)
  setMsg("VAULT CRACKED! +" .. take, "gold")
  dealFace()
end

local function correct(c, heat)
  local old = S.rung
  S.rung = math.min(#LADDER, old + (heat == "HOT STREAK" and 2 or 1))
  S.face = c
  local gain = LADDER[S.rung] - (old > 0 and LADDER[old] or 0)
  sfx.play("select", 1 + S.rung * 0.06)
  fx.burst(DCX, DCY, "sun", 14, 80, 160)
  fx.burst(LX, rungY(S.rung) + 5, "gold", 8, 50, 100)
  fx.popup("+" .. gain, DCX, FACE_Y - 8, "sun", 2)
  setMsg(heat == "HOT STREAK" and "HOT STREAK! UP TWO RUNGS" or "CLEAN. UP A RUNG", "lime")
  for _, m in ipairs(MILESTONES) do
    if old < m and S.rung >= m then giveItem(m) end
  end
  if S.rung == #LADDER then crackVault() end
end

local function push(c)
  S.face = c
  sfx.play("bump")
  fx.popup("PUSH", DCX, FACE_Y - 8, "silver", 2)
  setMsg("PUSH. SAME RANK, NO HARM", "silver")
end

local function wrong(c, heat)
  S.face = c
  if useItem("SMOKE") then
    smoke(DCX, DCY)
    setMsg("SMOKE BOMB! YOU SLIP AWAY", "silver")
    return
  end
  local lost = pot()
  local n = heat == "GUARD PATROL" and 2 or 1
  S.rung = 0
  breakPicks(n)
  sfx.play("hit")
  sfx.play("error")
  fx.shake(4)
  fx.popup(lost > 0 and "-" .. lost or "MISS", DCX, FACE_Y - 8, "red", 2)
  setMsg(n == 2 and "PATROL! TWO PICKS SNAPPED" or "WRONG! A PICK SNAPS", "red")
  if S.over then T.endT = 1.2 end
end

local function alarm(c)
  T.alarm, T.alarmCard, T.blare = 1.4, c, 0
  fx.shake(5)
  sfx.play("hit")
  if useItem("SMOKE") then
    smoke(DCX, DCY)
    T.alarmText = "SMOKE BOMB! CLEAN GETAWAY"
    setMsg("SMOKE COVERED THE ALARM", "silver")
    return
  end
  local lost = pot()
  S.rung = 0
  breakPicks(1)
  T.alarmText = lost > 0 and "POT OF " .. lost .. " LOST, PICK SNAPPED" or "A PICK SNAPS IN THE PANIC"
  setMsg("ALARM! THEY'RE ONTO YOU", "red")
end

local function rollHeat()
  local r = love.math.random() * HEAT_TOTAL
  for _, h in ipairs(HEAT) do
    r = r - h.w
    if r <= 0 then return h.name end
  end
  error("Heat roll fell through")
end

local function tickHeat()
  S.heatIn = S.heatIn - 1
  if S.heatIn > 0 then return end
  S.heatIn = love.math.random(3, 5)
  S.heat = rollHeat()
  sfx.play("drum")
end

local function resolve(dir, c)
  local heat = S.heat
  S.heat = nil
  if c.joker then
    alarm(c)
  else
    local a, b = rank(c), rank(S.face)
    if a == b and heat ~= "SILENT ALARM" then
      push(c)
    elseif a ~= b and (dir == "up") == (a > b) then
      correct(c, heat)
    else
      wrong(c, heat)
    end
  end
  tickHeat()
end

local function guess(dir)
  local c = pull()
  flipIn(c, function() resolve(dir, c) end, true)
end

local function bank()
  if S.rung == 0 then
    sfx.play("error")
    fx.popup("NOTHING TO BANK", DCX, FACE_Y - 8, "silver")
    return
  end
  local take = pot()
  S.stash = S.stash + take
  T.bankT, T.bankRung = 0.8, S.rung
  fx.burst(LX, rungY(S.rung) + 5, "gold", 16, 70, 120)
  S.rung = 0
  sfx.play("clear")
  fx.popup("+" .. take, 52, 16, "sun", 2)
  setMsg("BANKED " .. take .. ". NEW CLIMB", "gold")
  dealFace()
end

local function xray()
  if S.peek then
    sfx.play("error")
    fx.popup("ALREADY PEEKING", DCX, FACE_Y - 8, "silver")
    return
  end
  if not useItem("XRAY") then
    sfx.play("error")
    fx.popup("NO X-RAY", DCX, FACE_Y - 8, "silver")
    return
  end
  S.peek = true
  sfx.play("pop")
  setMsg("X-RAY: THE NEXT CARD", "lime")
end

local function swap()
  if not useItem("SWAP") then
    sfx.play("error")
    fx.popup("NO SWAP", DCX, FACE_Y - 8, "silver")
    return
  end
  setMsg("SWAPPED FOR A FRESH CARD", "sky")
  dealFace()
end

local function odds()
  local top = S.shoe[#S.shoe]
  local v = rank(S.face)
  local n, up, down, tie, alarms = 0, 0, 0, 0, 0
  for _, c in ipairs(S.shoe) do
    local counted = not S.peek or c == top
    if counted and S.heat == "INSIDE MAN" then counted = isRed(c) == isRed(top) end
    if counted then
      n = n + 1
      if c.joker then
        alarms = alarms + 1
      elseif rank(c) > v then
        up = up + 1
      elseif rank(c) < v then
        down = down + 1
      else
        tie = tie + 1
      end
    end
  end
  local function pct(k) return math.floor(k / n * 100 + 0.5) end
  return { up = pct(up), down = pct(down), tie = pct(tie), alarm = pct(alarms) }
end

function G:load()
  sheet = sprites.sheet("cards")
  local m = sheet.meta
  assert(m.w == CW and m.h == CH, "cards.png is " .. m.w .. "x" .. m.h .. ", game expects " .. CW .. "x" .. CH)
  assert(m.joker, "cards.lua has no joker")
  faces = {}
  for s = 1, 4 do
    faces[s] = {}
    for r = 1, 13 do faces[s][r] = sprites.quad(sheet, (r - 1) * CW, (s - 1) * CH, CW, CH) end
  end
  back = sprites.quad(sheet, m.back.x, m.back.y, CW, CH)
  jokerQ = sprites.quad(sheet, m.joker.x, m.joker.y, CW, CH)
  stats = save.load("heist")
  if stats.games == nil then stats = { games = 0, best = 0, vaults = 0 } end
end

function G:best()
  if stats.games == 0 then return nil end
  return "BEST " .. stats.best .. "   VAULTS " .. stats.vaults
end

function G:canContinue()
  return save.load("heist_run").face ~= nil
end

function G:suspend()
  if S and not S.over then save.store("heist_run", S) end
end

function G:start(resume)
  T = {
    alarm = 0, blare = 0, shoeT = 0, bankT = 0, bankRung = 0, vaultT = 0,
    rise = juice.spring(0, 40, 9), stash = juice.counter(0), pot = juice.counter(0),
  }
  if resume then
    S = save.load("heist_run")
    assert(S.face, "Saved heist run has no face card")
    setMsg("BACK ON THE JOB", "cream")
    return
  end
  save.remove("heist_run")
  S = {
    stash = 0, rung = 0, picks = START_PICKS, items = {}, shoe = newShoe(), heatIn = love.math.random(3, 5),
    vaults = 0, peek = false,
  }
  S.face = pullFace()
  setMsg("PICK ^ HIGHER OR ~ LOWER", "cream")
  stats.games = stats.games + 1
  save.store("heist", stats)
  sfx.play("card")
end

function G:update(dt)
  T.rise.target = S.rung * 4
  T.rise:update(dt)
  T.stash:update(dt, S.stash)
  T.pot:update(dt, pot())
  T.shoeT = math.max(0, T.shoeT - dt)
  T.bankT = math.max(0, T.bankT - dt)
  T.vaultT = math.max(0, T.vaultT - dt)
  if T.anim then
    T.anim.t = T.anim.t + dt
    if T.anim.t >= FLIP then
      local a = T.anim
      T.anim = nil
      a.done()
    end
  end
  if T.alarm > 0 then
    T.alarm = T.alarm - dt
    T.blare = T.blare - dt
    if T.blare <= 0 then
      T.blare = 0.22
      T.hi = not T.hi
      sfx.play("error", T.hi and 1.5 or 1)
    end
    if T.alarm <= 0 then
      T.alarm, T.alarmCard = 0, nil
      if S.over then finish() else dealFace() end
    end
  end
  if T.endT then
    T.endT = T.endT - dt
    if T.endT <= 0 then
      T.endT = nil
      finish()
    end
  end
end

function G:action(a)
  if busy() then return end
  if a == "up" or a == "down" then
    guess(a)
  elseif a == "a" then
    bank()
  elseif a == "y" then
    xray()
  elseif a == "x" then
    swap()
  end
end

-- Draws a 2x card centred on its slot, with an optional tilt and glint seed.
local function drawCard(q, x, y, sx, a, r, shine)
  sx = sx or 1
  a = a or 1
  local cx, cy = x + DW / 2, y + DH / 2
  love.graphics.setColor(0, 0, 0, 0.4 * a)
  love.graphics.draw(sheet.image, q, cx + 3, cy + 4, r or 0, SC * sx, SC, CW / 2, CH / 2)
  love.graphics.setColor(1, 1, 1, a)
  love.graphics.draw(sheet.image, q, cx, cy, r or 0, SC * sx, SC, CW / 2, CH / 2)
  if shine then juice.shine(shine, sheet.image, q, cx, cy, r or 0, SC * sx, SC, CW / 2, CH / 2) end
end

-- rise: how far the camera has climbed; nearer layers move further.
local function drawBackdrop(patrol, rise)
  local t = love.timer.getTime()
  retro.gradient(0, 0, W, H, "night", "navy", 0.6)
  for i = 1, 36 do retro.rect(hash(i) * W, 14 + hash(i * 3.3) * 130 + rise * 0.15, 1, 1, "silver", 0.3 + 0.5 * hash(i * 5.1)) end
  ambient.sparkles(10, 0, 14, W, 120, "white")
  retro.circle(MOON_X, MOON_Y + rise * 0.25, 9, "cream")
  retro.circle(MOON_X + 4, MOON_Y - 3 + rise * 0.25, 8, "night")
  for _, b in ipairs(FAR) do
    retro.rect(b[1], GROUND - b[3] + rise * 0.5, b[2], b[3] + 40, "navy")
    retro.rect(b[1], GROUND - b[3] + rise * 0.5, b[2], 1, "blue", 0.5)
  end
  local a = -math.pi / 2 + math.sin(t * 0.35) * 0.75
  local bx, by = 65, GROUND - 70 + rise
  retro.color(patrol and "red" or "sun", patrol and 0.12 or 0.07)
  love.graphics.polygon("fill", bx, by,
    bx + math.cos(a - 0.07) * 260, by + math.sin(a - 0.07) * 260,
    bx + math.cos(a + 0.07) * 260, by + math.sin(a + 0.07) * 260)
  love.graphics.push()
  love.graphics.translate(0, rise)
  for _, b in ipairs(BUILDINGS) do
    local top = GROUND - b[3]
    retro.rect(b[1], top, b[2], b[3] + 60, "black")
    for wx = b[1] + 2, b[1] + b[2] - 3, 4 do
      for wy = top + 4, GROUND - 6, 5 do
        local k = hash(wx * 1.31 + wy * 7.17)
        if k > 0.74 then
          local flick = (k > 0.97 and math.sin(t * 3 + wx) < 0) and 0.2 or 1
          retro.rect(wx, wy, 2, 2, "sun", 0.5 * flick)
        end
      end
    end
  end
  retro.rect(64, GROUND - 78, 1, 8, "black")
  retro.rect(64, GROUND - 79, 1, 1, "red", math.floor(t * 1.5) % 2 == 0 and 1 or 0.25)
  love.graphics.pop()
end

local function drawVault()
  local spin = love.timer.getTime() * 0.25 + S.rung * 0.5 + T.vaultT * T.vaultT * 6
  if T.vaultT > 0 then retro.circle(VX, VY, VR + 6, "gold", T.vaultT / 1.6 * 0.6) end
  retro.rect(VX - VR - 4, VY - 12, 3, 6, "silver")
  retro.rect(VX - VR - 4, VY + 6, 3, 6, "silver")
  retro.circle(VX, VY, VR + 3, "black")
  retro.circle(VX, VY, VR + 2, "slate")
  retro.circle(VX, VY, VR, "steel")
  for i = 0, 7 do
    local a = i * math.pi / 4
    retro.rect(VX + math.cos(a) * (VR - 3) - 1, VY + math.sin(a) * (VR - 3) - 1, 2, 2, "silver")
  end
  retro.circle(VX, VY, VR - 7, "slate")
  retro.circle(VX, VY, VR - 8, "steel")
  for i = 0, 2 do
    local a = spin + i * math.pi * 2 / 3
    local ex, ey = VX + math.cos(a) * (VR - 10), VY + math.sin(a) * (VR - 10)
    retro.color("silver")
    love.graphics.line(VX + 0.5, VY + 0.5, ex + 0.5, ey + 0.5)
    retro.circle(ex, ey, 2, "silver")
  end
  retro.circle(VX, VY, 6, "silver")
  retro.circle(VX, VY, 4, "slate")
  for i = 0, 11 do
    local a = -spin * 2 + i * math.pi / 6
    retro.rect(VX + math.cos(a) * 5, VY + math.sin(a) * 5, 1, 1, "white")
  end
  retro.rect(VX - 1, VY - VR - 3, 2, 3, "sun")
end

local function drawLadder()
  retro.panel(254, 14, 62, 212, "dark")
  retro.rect(257, 70, 2, 152, "brown")
  retro.rect(311, 70, 2, 152, "brown")
  local blink = math.floor(love.timer.getTime() * 4) % 2 == 0
  for i, v in ipairs(LADDER) do
    local y = rungY(i)
    local fill, tc = "night", "slate"
    if i <= S.rung then
      fill, tc = "gold", "bark"
    elseif i == S.rung + 1 then
      fill, tc = "steel", "white"
    end
    retro.rect(261, y, 48, 11, fill)
    retro.rect(261, y + 10, 48, 1, "black", 0.4)
    if i <= S.rung then
      local sx = (love.timer.getTime() * 70 + i * 11) % 90 - 20
      if sx > 0 and sx < 44 then retro.rect(261 + sx, y, 3, 10, "white", 0.35) end
    end
    retro.text(i == #LADDER and v .. "+" .. VAULT_BONUS or v, LX, y + 2, { align = "center", c = tc })
    for _, m in ipairs(MILESTONES) do
      if i == m and i > S.rung then retro.text("*", 263, y + 2, { c = "ice" }) end
    end
    if T.bankT > 0 and i <= T.bankRung then retro.rect(261, y, 48, 11, "white", T.bankT / 0.8) end
    if i == S.rung then retro.frame(259, y - 2, 52, 15, blink and "white" or "sun") end
  end
  drawVault()
end

local function drawInfo()
  retro.panel(IX, IY, IW, IH, "night")
  retro.text("POT", IX + 5, IY + 5, { c = "silver" })
  local pt = T.pot:text()
  juice.text(pt, IX + 5 + retro.width(pt, 2) / 2, IY + 21, { s = 2 * T.pot:scale(), r = (T.pot:scale() - 1) * 0.5, c = S.rung > 0 and "sun" or "slate", shadow = true, glint = S.rung > 0 and 3 or nil })
  local label = S.peek and "X-RAYED" or (S.heat == "INSIDE MAN" and "INSIDE") or "ODDS"
  retro.text(label, IX + 5, IY + 33, { c = S.peek and "lime" or "silver" })
  local o = odds()
  local rows = {
    { "^", o.up, "lime" }, { "~", o.down, "coral" },
    { "=", o.tie, S.heat == "SILENT ALARM" and "red" or "silver" }, { "!", o.alarm, "red" },
  }
  for i, r in ipairs(rows) do
    local y = IY + 44 + (i - 1) * 10
    retro.text(r[1], IX + 6, y, { c = r[3] })
    retro.text(r[2] .. "%", IX + IW - 6, y, { c = r[3], align = "right" })
  end
  retro.text("SHOE", IX + 5, IY + IH - 12, { c = "slate" })
  retro.text(#S.shoe, IX + IW - 6, IY + IH - 12, { c = "slate", align = "right" })
end

local function drawHeat()
  if not S.heat or (T.anim and T.anim.guess) then return end
  local h = HEAT_BY[S.heat]
  local pulse = 0.5 + 0.5 * math.sin(love.timer.getTime() * 6)
  retro.panel(8, 17, 240, 24, "night")
  retro.frame(9, 18, 238, 22, h.c, 0.4 + 0.6 * pulse)
  retro.text("HEAT: " .. h.name, 14, 21, { c = h.c })
  local desc = h.desc
  if h.name == "INSIDE MAN" then desc = "TIP-OFF: NEXT CARD IS " .. (isRed(S.shoe[#S.shoe]) and "RED" or "BLACK") end
  retro.text(desc, 14, 31, { c = "cream" })
end

local function drawShoe()
  local depth = math.min(4, math.ceil(#S.shoe / 14))
  for i = depth - 1, 0, -1 do drawCard(back, SHOE_X + i * 2, SHOE_Y + i * 2) end
  local top = S.shoe[#S.shoe]
  if S.peek then
    drawCard(quadFor(top), SHOE_X, SHOE_Y, 1, 0.9)
    retro.dither(SHOE_X, SHOE_Y, DW, DH, "lime", 0.18)
    retro.frame(SHOE_X - 2, SHOE_Y - 2, DW + 4, DH + 4, "lime", math.floor(love.timer.getTime() * 4) % 2 == 0 and 1 or 0.4)
    retro.text("X-RAY", SHOE_X + DW / 2, SHOE_Y - 10, { align = "center", c = "lime", shadow = true })
  elseif S.heat == "INSIDE MAN" and not (T.anim and T.anim.guess) then
    local red = isRed(top)
    retro.rect(SHOE_X + 10, SHOE_Y + DH / 2 - 7, DW - 20, 14, "black", 0.75)
    retro.text(red and "RED" or "BLACK", SHOE_X + DW / 2, SHOE_Y + DH / 2 - 3, { align = "center", c = red and "red" or "white" })
  end
end

local function drawFace()
  local t = love.timer.getTime()
  if T.alarmCard then
    drawCard(jokerQ, FACE_X, FACE_Y, 1, 1, math.sin(t * 30) * 0.08, 7)
    local on = math.floor(t * 8) % 2 == 0
    retro.frame(FACE_X - 2, FACE_Y - 2, DW + 4, DH + 4, on and "red" or "white")
  else
    drawCard(quadFor(S.face), FACE_X, FACE_Y + math.sin(t * 1.9) * 1.5, 1, 1, math.sin(t * 1.3) * 0.03, S.rung > 0 and 2 or nil)
  end
  if T.anim then
    local p = math.min(1, T.anim.t / FLIP)
    local e = 1 - (1 - p) * (1 - p)
    local x = SHOE_X + (FACE_X - SHOE_X) * e
    local y = FACE_Y - math.sin(p * math.pi) * 18
    drawCard(p < 0.5 and back or quadFor(T.anim.card), x, y, math.max(0.06, math.abs(math.cos(p * math.pi))), 1, (1 - p) * -0.35)
  end
end

local function drawItem(k, x, y)
  if k == "SMOKE" then
    retro.circle(x + 4, y + 5, 3.5, "slate")
    retro.rect(x + 3, y + 3, 1, 1, "silver")
    retro.rect(x + 5, y + 1, 1, 1, "brown")
    retro.rect(x + 6, y, 1, 1, "coral")
  elseif k == "XRAY" then
    retro.frame(x, y + 1, 9, 7, "lime")
    retro.rect(x + 3, y + 3, 3, 3, "lime")
  elseif k == "SWAP" then
    retro.rect(x + 2, y + 1, 1, 7, "sky")
    retro.rect(x + 1, y + 2, 3, 1, "sky")
    retro.rect(x, y + 3, 5, 1, "sky")
    retro.rect(x + 6, y + 1, 1, 7, "sky")
    retro.rect(x + 5, y + 6, 3, 1, "sky")
    retro.rect(x + 4, y + 5, 5, 1, "sky")
  else
    error("Unknown item " .. k)
  end
end

local function drawPick(x, y, ok)
  local c = ok and "silver" or "steel"
  retro.rect(x, y + 3, 3, 3, ok and "gold" or "steel")
  retro.rect(x + 3, y + 4, ok and 5 or 2, 1, c)
  if ok then retro.rect(x + 7, y + 2, 1, 2, c) end
end

local function drawTop()
  retro.rect(0, 0, W, 13, "black", 0.65)
  retro.text("STASH", 4, 3, { c = "silver" })
  local st = T.stash:text()
  juice.text(st, 40 + retro.width(st) / 2, 6, { s = T.stash:scale(), c = "sun", shadow = true })
  retro.text("PICKS", 100, 3, { c = "silver" })
  for i = 1, START_PICKS do drawPick(pickX(i), 2, i <= S.picks) end
  retro.text("KIT", 276, 3, { c = "silver", align = "right" })
  for i = 1, MAX_ITEMS do
    local x = W - 40 + (i - 1) * 12
    retro.frame(x - 1, 1, 11, 11, "steel")
    if S.items[i] then drawItem(S.items[i], x, 2) end
  end
end

function G:draw()
  drawBackdrop(S.heat == "GUARD PATROL", T.rise.x)
  drawLadder()
  drawInfo()
  drawHeat()
  drawShoe()
  drawFace()
  retro.text(S.msg, (SHOE_X + FACE_X + DW) / 2, 170, { align = "center", c = S.msgC, shadow = true })
  if T.shoeT > 0 then
    retro.panel(20, 102, 156, 18, "night")
    retro.text("FRESH SHOE SHUFFLED IN", 98, 108, { align = "center", c = "sun" })
  end
  drawTop()
  retro.rect(0, GROUND, W, H - GROUND, "black", 0.65)
  local hints = { { "^", "HIGHER" }, { "~", "LOWER" }, { "A", "BANK" } }
  if hasItem("XRAY") then hints[#hints + 1] = { "Y", "X-RAY" } end
  if hasItem("SWAP") then hints[#hints + 1] = { "X", "SWAP" } end
  ui.hints(hints, W / 2, 230, "center")
  if T.alarm > 0 then
    local on = math.floor(T.alarm * 8) % 2 == 0
    retro.rect(0, 0, W, H, "red", on and 0.32 or 0.1)
    juice.wave("ALARM!", W / 2, 94, { s = 3 + math.sin(T.alarm * 20) * 0.2, c = on and "white" or "red", shadow = "black", amp = 3, rot = 0.15, speed = 9 })
    retro.text(T.alarmText, W / 2, 124, { align = "center", c = "cream", shadow = true })
  end
end

function G:drawTitle()
  local t = love.timer.getTime()
  drawBackdrop(false, math.sin(t * 0.3) * 10)
  local span = W + 80
  for i, c in ipairs(DRIFT) do
    local x = (hash(i) * span + t * (8 + i * 3)) % span - 40
    local y = 70 + hash(i * 2.7) * 130 + math.sin(t * 0.8 + i) * 6
    juice.card(sheet.image, quadFor(c), x, y, { r = math.sin(t * 0.5 + i * 1.7) * 0.35, seed = i, glint = true, a = 0.9 })
  end
end

return G
