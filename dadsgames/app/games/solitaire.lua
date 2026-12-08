local retro = require("lib.retro")
local fx = require("lib.fx")
local sfx = require("lib.sfx")
local save = require("lib.save")
local app = require("lib.app")
local sprites = require("lib.sprites")
local juice = require("lib.juice")

local G = {
  title = "PATIENCE",
  subtitle = "KLONDIKE SOLITAIRE",
  music = "calm",
  help = {
    "Build four piles from ace to king, one per suit, in the top right.",
    "In the seven columns, stack cards down in alternating colours: red on black, black on red. Only a king can go in an empty column.",
    "D-pad moves. Up and down pick how deep in a column you grab. A picks up and puts down, B cancels. A on the deck deals more cards.",
    "Y sends a card home. L undoes. R finishes for you once every card is face up. X switches draw 1 / draw 3 before your first move.",
  },
}

local W, H = retro.W, retro.H
local CW, CH = 38, 52
local TOP_Y, TAB_Y = 14, 74
local FELT = retro.mix("green", "night", 0.5)

local S, cur, held, stats, anim
local deck, faces, back

local function colX(i) return 6 + (i - 1) * 45 end
local function isRed(c) return c.s <= 2 end

local function fmtTime(t)
  t = math.floor(t)
  return string.format("%d:%02d", math.floor(t / 60), t % 60)
end

local function copyPile(p)
  local out = {}
  for i, c in ipairs(p) do out[i] = { s = c.s, r = c.r, up = c.up } end
  return out
end

local function snapshot()
  local tab, found = {}, {}
  for i = 1, 7 do tab[i] = copyPile(S.tab[i]) end
  for i = 1, 4 do found[i] = copyPile(S.found[i]) end
  return { stock = copyPile(S.stock), waste = copyPile(S.waste), tab = tab, found = found, moves = S.moves, score = S.score }
end

local function pushUndo()
  S.undo[#S.undo + 1] = snapshot()
end

local function firstUp(col)
  for i, c in ipairs(col) do
    if c.up then return i end
  end
  return #col + 1
end

local function clampCursor()
  if cur.row == "top" then
    if cur.col == 3 then cur.col = 2 end
    return
  end
  local col = S.tab[cur.col]
  if #col == 0 then cur.depth = 0 else cur.depth = math.max(firstUp(col), math.min(cur.depth, #col)) end
end

local function pileAt(row, col)
  if row == "tab" then return S.tab[col], "tab" end
  if col == 1 then return S.stock, "stock" end
  if col == 2 then return S.waste, "waste" end
  if col >= 4 then return S.found[col - 3], "found" end
end

local function canFound(card, f)
  local top = f[#f]
  if not top then return card.r == 1 end
  return top.s == card.s and card.r == top.r + 1
end

local function canTab(card, col)
  local top = col[#col]
  if not top then return card.r == 13 end
  return top.up and isRed(top) ~= isRed(card) and card.r == top.r - 1
end

local function deal()
  local deck = {}
  for s = 1, 4 do
    for r = 1, 13 do deck[#deck + 1] = { s = s, r = r, up = false } end
  end
  for i = #deck, 2, -1 do
    local j = love.math.random(i)
    deck[i], deck[j] = deck[j], deck[i]
  end
  S.tab = {}
  for i = 1, 7 do
    S.tab[i] = {}
    for k = 1, i do
      local c = table.remove(deck)
      c.up = k == i
      S.tab[i][k] = c
    end
  end
  S.stock = deck
end

local function revealTops()
  for _, col in ipairs(S.tab) do
    local top = col[#col]
    if top and not top.up then
      top.up = true
      S.score = S.score + 5
    end
  end
end

local function checkWin()
  for _, f in ipairs(S.found) do
    if #f < 13 then return end
  end
  S.won = true
  stats.wins = stats.wins + 1
  if not stats.best or S.time < stats.best then stats.best = S.time end
  save.store("solitaire", stats)
  S.cascade = { t = 0, next = 0, k = 0, flying = {} }
  held = nil
end

function G:load()
  deck = sprites.sheet("cards")
  local m = deck.meta
  assert(m.w == CW and m.h == CH, "cards.png is " .. m.w .. "x" .. m.h .. ", game expects " .. CW .. "x" .. CH)
  faces = {}
  for s = 1, 4 do
    faces[s] = {}
    for r = 1, 13 do faces[s][r] = sprites.quad(deck, (r - 1) * CW, (s - 1) * CH, CW, CH) end
  end
  back = sprites.quad(deck, m.back.x, m.back.y, CW, CH)
  stats = save.load("solitaire")
  if stats.games == nil then stats = { games = 0, wins = 0, draw = 1 } end
end

function G:best()
  if stats.wins > 0 then return "WINS " .. stats.wins .. "  BEST " .. fmtTime(stats.best) end
  if stats.games > 0 then return "GAMES " .. stats.games end
  return nil
end

function G:start()
  anim = {
    hx = juice.spring(colX(1), 240, 16), hy = juice.spring(TAB_Y, 240, 16),
    cx = juice.spring(colX(1), 320, 20), cy = juice.spring(TOP_Y, 320, 20), ch = juice.spring(CH, 320, 20),
    score = juice.counter(0),
  }
  S = { stock = {}, waste = {}, found = { {}, {}, {}, {} }, tab = {}, moves = 0, score = 0, time = 0, undo = {}, won = false }
  deal()
  cur = { row = "tab", col = 1, depth = 1 }
  held = nil
  stats.games = stats.games + 1
  save.store("solitaire", stats)
end

local function drawFromStock()
  pushUndo()
  if #S.stock == 0 then
    for i = #S.waste, 1, -1 do
      local c = S.waste[i]
      c.up = false
      S.stock[#S.stock + 1] = c
    end
    S.waste = {}
    S.score = math.max(0, S.score - 20)
  else
    for _ = 1, math.min(stats.draw, #S.stock) do
      local c = table.remove(S.stock)
      c.up = true
      S.waste[#S.waste + 1] = c
    end
  end
  S.moves = S.moves + 1
  sfx.play("card")
end

local function moveCards(src, start, dst, dstKind, srcKind)
  pushUndo()
  for i = start, #src do dst[#dst + 1] = src[i] end
  for i = #src, start, -1 do src[i] = nil end
  S.moves = S.moves + 1
  if dstKind == "found" then
    S.score = S.score + 10
    sfx.play("place")
  else
    if srcKind == "waste" then S.score = S.score + 5 end
    if srcKind == "found" then S.score = math.max(0, S.score - 15) end
    sfx.play("card")
  end
  revealTops()
  checkWin()
end

local function tryDrop()
  local dst, kind = pileAt(cur.row, cur.col)
  local src = held.pile
  if dst == src then
    held = nil
    sfx.play("back")
    return
  end
  local card = src[held.start]
  local n = #src - held.start + 1
  local ok = (kind == "found" and n == 1 and canFound(card, dst)) or (kind == "tab" and canTab(card, dst))
  if not ok then
    sfx.play("error")
    return
  end
  local srcKind = held.kind
  held = nil
  moveCards(src, #src - n + 1, dst, kind, srcKind)
  if kind == "found" then
    local f = dst[#dst]
    fx.burst(colX(cur.col) + CW / 2, TOP_Y + CH / 2, isRed(f) and "red" or "sun", 10, 60, 120)
  end
  clampCursor()
end

local function pickUp()
  local pile, kind = pileAt(cur.row, cur.col)
  if kind == "stock" then return drawFromStock() end
  if not pile or #pile == 0 then return sfx.play("error") end
  local start = #pile
  if kind == "tab" then start = cur.depth end
  if not pile[start].up then return sfx.play("error") end
  held = { pile = pile, kind = kind, start = start }
  sfx.play("move")
end

local function sendHome()
  local pile, kind = pileAt(cur.row, cur.col)
  if not pile or (kind ~= "waste" and kind ~= "tab") or #pile == 0 then return sfx.play("error") end
  local card = pile[#pile]
  for i, f in ipairs(S.found) do
    if canFound(card, f) then
      moveCards(pile, #pile, f, "found", kind)
      fx.burst(colX(i + 3) + CW / 2, TOP_Y + CH / 2, isRed(card) and "red" or "sun", 10, 60, 120)
      clampCursor()
      return
    end
  end
  sfx.play("error")
end

local function canAuto()
  if #S.stock > 0 or #S.waste > 0 then return false end
  for _, col in ipairs(S.tab) do
    for _, c in ipairs(col) do
      if not c.up then return false end
    end
  end
  return true
end

local function autoStep()
  local best, bestCol
  for i, col in ipairs(S.tab) do
    local top = col[#col]
    if top and (not best or top.r < best.r) then best, bestCol = top, i end
  end
  if not best then return false end
  for i, f in ipairs(S.found) do
    if canFound(best, f) then
      local col = S.tab[bestCol]
      col[#col] = nil
      f[#f + 1] = best
      S.moves = S.moves + 1
      S.score = S.score + 10
      sfx.play("place", 1 + best.r * 0.03)
      fx.burst(colX(i + 3) + CW / 2, TOP_Y + CH / 2, isRed(best) and "red" or "sun", 6, 50, 120)
      checkWin()
      return true
    end
  end
  error("Auto-finish found a column top that fits no foundation")
end

function G:action(a)
  if S.won or S.auto then return end
  if a == "left" or a == "right" then
    local d = a == "left" and -1 or 1
    cur.col = (cur.col - 1 + d) % 7 + 1
    if cur.row == "top" and cur.col == 3 then cur.col = cur.col + d end
    if cur.row == "tab" then cur.depth = #S.tab[cur.col] end
    clampCursor()
    sfx.play("move")
  elseif a == "up" then
    if cur.row == "tab" and not held and #S.tab[cur.col] > 0 and cur.depth > firstUp(S.tab[cur.col]) then
      cur.depth = cur.depth - 1
    else
      cur.row = "top"
    end
    clampCursor()
    sfx.play("move")
  elseif a == "down" then
    if cur.row == "top" then
      cur.row = "tab"
      cur.depth = #S.tab[cur.col]
    elseif not held and cur.depth < #S.tab[cur.col] then
      cur.depth = cur.depth + 1
    end
    clampCursor()
    sfx.play("move")
  elseif a == "a" then
    if held then tryDrop() else pickUp() end
  elseif a == "b" then
    if held then
      held = nil
      sfx.play("back")
    end
  elseif a == "y" then
    held = nil
    sendHome()
  elseif a == "x" then
    if S.moves > 0 then
      fx.popup("NEW GAME TO CHANGE", W / 2, 120, "sun")
      return sfx.play("error")
    end
    stats.draw = stats.draw == 1 and 3 or 1
    save.store("solitaire", stats)
    fx.popup("DRAW " .. stats.draw, W / 2, 120, "sun", 2)
    sfx.play("select")
  elseif a == "l" then
    local snap = table.remove(S.undo)
    if not snap then return sfx.play("error") end
    held = nil
    S.stock, S.waste, S.tab, S.found, S.moves, S.score = snap.stock, snap.waste, snap.tab, snap.found, snap.moves, snap.score
    clampCursor()
    sfx.play("back")
  elseif a == "r" then
    if not canAuto() then
      fx.popup("NOT YET", W / 2, 120, "sun", 2)
      return sfx.play("error")
    end
    held = nil
    pushUndo()
    S.auto, S.autoT = true, 0
  end
end

function G:update(dt)
  if S.cascade then
    local c = S.cascade
    c.t = c.t + dt
    c.next = c.next - dt
    if c.next <= 0 then
      c.next = 0.09
      c.k = c.k % 4 + 1
      local f = S.found[c.k]
      local card = table.remove(f)
      if card then
        c.flying[#c.flying + 1] = {
          card = card, x = colX(c.k + 3), y = TOP_Y, vx = -(30 + love.math.random() * 70), vy = -love.math.random() * 60,
          r = 0, spin = (love.math.random() - 0.5) * 8,
        }
        sfx.play("card", 0.8 + love.math.random() * 0.4)
      end
    end
    for _, f in ipairs(c.flying) do
      f.vy = f.vy + 420 * dt
      f.x, f.y = f.x + f.vx * dt, f.y + f.vy * dt
      f.r = f.r + f.spin * dt
      if f.y > H - CH then
        f.y = H - CH
        f.vy = -f.vy * 0.7
        f.spin = -f.spin * 0.8
      end
    end
    if c.t > 6 then
      S.cascade = nil
      app.gameOver({ title = "YOU WIN!", win = true, lines = { "MOVES " .. S.moves, "TIME " .. fmtTime(S.time), "WINS " .. stats.wins } })
    end
    return
  end
  if S.won then return end
  if S.moves > 0 then S.time = S.time + dt end
  if S.auto then
    S.autoT = S.autoT - dt
    if S.autoT <= 0 then
      S.autoT = 0.08
      if not autoStep() then S.auto = false end
    end
  end
end

local function drawCard(c, x, y)
  sprites.draw(deck, c.up and faces[c.s][c.r] or back, x, y)
end

local function slot(x, y, label)
  retro.frame(x, y, CW, CH, "lime", 0.35)
  if label then retro.text(label, x + CW / 2, y + CH / 2 - 3, { align = "center", c = "lime", a = 0.4 }) end
end

local function fan(col)
  local down, up = 0, 0
  for _, c in ipairs(col) do
    if c.up then up = up + 1 else down = down + 1 end
  end
  if up <= 1 then return 12 end
  return math.min(12, math.floor((H - 2 - TAB_Y - CH - down * 4) / (up - 1)))
end

local function cardY(col, i)
  local f = fan(col)
  local y = TAB_Y
  for k = 1, i - 1 do y = y + (col[k].up and f or 4) end
  return y
end

local function wasteX(i, n)
  local shown = stats.draw == 3 and math.min(3, n) or 1
  return colX(2) + math.max(0, i - (n - shown + 1)) * 9
end

local function isHeld(pile, i)
  return held and held.pile == pile and i >= held.start
end

local function targetPos()
  if cur.row == "top" then
    local x = cur.col == 2 and wasteX(#S.waste, #S.waste) or colX(cur.col)
    return x, TOP_Y
  end
  local col = S.tab[cur.col]
  if #col == 0 then return colX(cur.col), TAB_Y end
  return colX(cur.col), cardY(col, #col) + (held and 12 or 0)
end

function G:draw()
  retro.rect(0, 0, W, H, FELT)
  retro.dither(0, 0, W, H, "green", 0.18)
  retro.rect(0, 0, W, 11, "black", 0.5)
  retro.text("MOVES " .. S.moves, 4, 2, { c = "cream" })
  local dt = math.min(love.timer.getDelta(), 1 / 20)
  anim.score:update(dt, S.score)
  juice.text("SCORE " .. anim.score:text() .. "  DRAW " .. stats.draw, W / 2, 5, { c = "cream", s = anim.score:scale() })
  retro.text(fmtTime(S.time), W - 4, 2, { c = "cream", align = "right" })

  if #S.stock > 0 then
    drawCard(S.stock[#S.stock], colX(1), TOP_Y)
  else
    slot(colX(1), TOP_Y)
    retro.color("lime", 0.4)
    love.graphics.circle("line", colX(1) + CW / 2, TOP_Y + CH / 2, 9, 16)
  end
  if #S.waste == 0 then slot(colX(2), TOP_Y) end
  local first = stats.draw == 3 and math.max(1, #S.waste - 2) or #S.waste
  for i = math.max(1, first), #S.waste do
    if not isHeld(S.waste, i) then drawCard(S.waste[i], wasteX(i, #S.waste), TOP_Y) end
  end
  for i, f in ipairs(S.found) do
    local x = colX(i + 3)
    slot(x, TOP_Y, "A")
    local n = #f
    if n > 0 and isHeld(f, n) then n = n - 1 end
    if n > 0 then drawCard(f[n], x, TOP_Y) end
  end
  for i, col in ipairs(S.tab) do
    if #col == 0 then slot(colX(i), TAB_Y, "K") end
    for k, c in ipairs(col) do
      if not isHeld(col, k) then drawCard(c, colX(i), cardY(col, k)) end
    end
  end

  if S.cascade then
    for i, f in ipairs(S.cascade.flying) do
      juice.card(deck.image, faces[f.card.s][f.card.r], f.x + CW / 2, f.y + CH / 2, { r = f.r, seed = i, glint = true, sway = false })
    end
    return
  end

  local blink = math.floor(love.timer.getTime() * 4) % 2 == 0
  if held then
    local x, y = targetPos()
    anim.hx.target, anim.hy.target = x, y - 6
    anim.hx:update(dt)
    anim.hy:update(dt)
    local hx, hy, vx = anim.hx.x, anim.hy.x, anim.hx.v
    local lean = math.max(-0.3, math.min(0.3, vx * 0.0025))
    for i = held.start, #held.pile do
      local k = i - held.start
      local c = held.pile[i]
      juice.card(deck.image, faces[c.s][c.r], hx + CW / 2 - k * lean * 6, hy + k * 10 + CH / 2, {
        r = lean * (1 + k * 0.15), tx = math.max(-1, math.min(1, vx * 0.01)), lift = 4, seed = i,
      })
    end
    retro.frame(hx - 1, hy - 5, CW + 2, CH + 2, "sun", 0.7)
  elseif not S.auto then
    local x, y, h = colX(cur.col), TOP_Y, CH
    if cur.row == "top" and cur.col == 2 and #S.waste > 0 then x = wasteX(#S.waste, #S.waste) end
    if cur.row == "tab" then
      local col = S.tab[cur.col]
      if #col == 0 then
        y = TAB_Y
      else
        y = cardY(col, cur.depth)
        h = cardY(col, #col) + CH - y
      end
    end
    anim.cx.target, anim.cy.target, anim.ch.target = x, y, h
    anim.cx:update(dt)
    anim.cy:update(dt)
    anim.ch:update(dt)
    anim.hx:set(x)
    anim.hy:set(y)
    x, y, h = anim.cx.x, anim.cy.x, anim.ch.x
    local c = blink and "sun" or "gold"
    local pulse = math.sin(love.timer.getTime() * 5) * 0.8
    retro.frame(x - 1 - pulse, y - 1 - pulse, CW + 2 + pulse * 2, h + 2 + pulse * 2, c)
    retro.frame(x - 2 - pulse, y - 2 - pulse, CW + 4 + pulse * 2, h + 4 + pulse * 2, c)
  end
end

return G
