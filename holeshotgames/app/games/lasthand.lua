local retro = require("lib.retro")
local fx = require("lib.fx")
local sfx = require("lib.sfx")
local save = require("lib.save")
local app = require("lib.app")
local sprites = require("lib.sprites")
local ui = require("lib.ui")
local juice = require("lib.juice")

local G = {
  title = "LAST HAND",
  subtitle = "A CANDLELIT DUEL WITH THE HOUSE",
  music = "smoke",
  help = {
    "Beat THE HOUSE at twenty-one: closest without going over wins. Jokers are wild. A tie rolls out the keg.",
    "Lose a hand and you snuff candles. Run out and it's over. Snuff all of the House's candles to reach the next night. Survive three nights.",
    "A hit, B stand, Y raises the stake once a hand. L and R pick a charm, X burns it. You get a new charm every hand.",
    "The keg: take turns tapping it. One token is a spark and costs two candles. Fold to lose just one.",
    "Every hand has a table rule. Read the placard.",
  },
}

local W, H = retro.W, retro.H
local CW, CH = 38, 52
local HOUSE_Y, ME_Y = 60, 148
local SHOE_X, SHOE_Y = 276, 4
local MY_MAX, MAX_CHARMS = 6, 4
local FELT = retro.mix("wine", "night", 0.62)
local WALL = retro.mix("plum", "night", 0.55)

local CHARM_INFO = {
  lantern = "SEE THE NEXT CARD",
  match = "BURN THE NEXT CARD",
  mirror = "COPY HOUSE'S BEST",
  swap = "TRADE LAST CARDS",
  hex = "HOUSE MUST DRAW",
  wax = "RELIGHT A CANDLE",
  chalk = "ERASE YOUR LAST",
  coin = "FLIP: LOSER SNUFFS",
}

local RULES = {
  { name = "HOUSE RULES", desc = "PLAIN 21", w = 4 },
  { name = "HIGH TIDE", desc = "BUST OVER 25", target = 25, w = 1 },
  { name = "LOW TIDE", desc = "BUST OVER 17", target = 17, w = 1 },
  { name = "BLINDFOLD", desc = "1ST CARD HIDDEN", blind = true, w = 2 },
  { name = "BLOOD MONEY", desc = "STAKE STARTS 2", stake = 2, w = 1 },
  { name = "CHARLIE", desc = "5 CARDS WINS", charlie = true, w = 1 },
  { name = "SHORT FUSE", desc = "3-TOKEN KEG", fuse = 3, w = 1 },
  { name = "NO CHARMS", desc = "CHARMS SLEEP", nocharm = true, w = 1 },
}

local S, stats
local cards, faces, backQ, jokerQ
local art, charmQ, houseQ, candleQ, blackQ, flameQ, kegQ
local emblem, emblemQ

local function shuffle(t)
  for i = #t, 2, -1 do
    local j = love.math.random(i)
    t[i], t[j] = t[j], t[i]
  end
end

local function newShoe()
  S.shoe = { { joker = true }, { joker = true } }
  for s = 1, 4 do
    for r = 1, 13 do S.shoe[#S.shoe + 1] = { r = r, s = s } end
  end
  shuffle(S.shoe)
end

local function copyCard(c)
  return { r = c.r, s = c.s, joker = c.joker }
end

local function total(hand, visibleOnly)
  local sum, aces, jokers = 0, 0, 0
  for _, c in ipairs(hand) do
    if visibleOnly and (c.down or c.blind) then
    elseif c.joker then jokers = jokers + 1
    elseif c.r == 1 then sum, aces = sum + 1, aces + 1
    else sum = sum + math.min(10, c.r) end
  end
  for _ = 1, jokers do sum = sum + math.max(1, math.min(11, S.target - sum)) end
  for _ = 1, aces do
    if sum + 10 <= S.target then sum = sum + 10 end
  end
  return sum
end

local function worth(c)
  if c.joker then return 12 end
  if c.r == 1 then return 11 end
  return math.min(10, c.r)
end

local function hidden(hand)
  for _, c in ipairs(hand) do
    if c.down or c.blind then return true end
  end
  return false
end

local function handOf(who) return who == "me" and S.me or S.dealer end
local function foeOf(who) return who == "me" and "house" or "me" end
local function charmsOf(who) return who == "me" and S.myCharms or S.hisCharms end

local function say(a, b)
  S.msg1, S.msg2, S.msgT = a, b or "", 0
end

local function animate(c, x, y)
  c.x, c.y, c.vx = x, y, 0
  c.seed = love.math.random() * 10
  c.rs = juice.spring((love.math.random() - 0.5) * 1.4, 200, 11)
  c.rs.target = 0
  c.ps = juice.spring(1.25, 260, 10)
  c.ps.target = 1
end

local function wait(t) coroutine.yield("wait", t) end
local function ask() return coroutine.yield("input") end

local function candleX(who, i)
  if who == "me" then return 34 + (i - 1) * 11, 215 end
  return 6 + (i - 1) * 11, 21
end

local function snuff(who, n)
  for _ = 1, n do
    local key = who == "me" and "you" or "house"
    if S[key] <= 0 then return end
    local x, y = candleX(who, S[key])
    S[key] = S[key] - 1
    fx.burst(x + 4, y - 4, "silver", 10, 40, -40)
    fx.popup("-1", x + 4, y - 14, "red")
    sfx.play("back")
    wait(0.3)
  end
end

local function relight(who)
  local key = who == "me" and "you" or "house"
  local max = who == "me" and MY_MAX or S.houseMax
  if S[key] >= max then return false end
  S[key] = S[key] + 1
  local x, y = candleX(who, S[key])
  fx.burst(x + 4, y - 4, "sun", 10, 50)
  sfx.play("pop")
  return true
end

local function draw(who, blind)
  if #S.shoe == 0 then newShoe() end
  local c = table.remove(S.shoe)
  animate(c, SHOE_X, SHOE_Y)
  c.blind = blind
  local hand = handOf(who)
  hand[#hand + 1] = c
  sfx.play("card")
  wait(0.28)
  return c
end

local function busted(who) return total(handOf(who)) > S.target end

local function pickRule()
  if S.hands == 1 then return RULES[1] end
  local sum = 0
  for _, r in ipairs(RULES) do sum = sum + r.w end
  local roll = love.math.random() * sum
  for _, r in ipairs(RULES) do
    roll = roll - r.w
    if roll <= 0 then return r end
  end
  return RULES[#RULES]
end

local function giveCharm(who)
  local list = charmsOf(who)
  if #list >= MAX_CHARMS then return end
  local names = art.meta.charms
  list[#list + 1] = names[love.math.random(#names)]
end

local function useCharm(who, i)
  local list = charmsOf(who)
  local name = table.remove(list, i)
  local foe = foeOf(who)
  local mine, theirs = handOf(who), handOf(foe)
  local actor = (who == "me" and "YOU: " or "THE HOUSE: ") .. name:upper()
  if who == "me" then S.sel = math.max(1, math.min(S.sel, #list)) end
  sfx.play("select")
  if name == "lantern" then
    S.peek = S.shoe[#S.shoe]
    S.peekBy = who
    say(actor, who == "me" and "THE NEXT CARD SHOWS" or "IT SEES WHAT'S NEXT")
  elseif name == "match" then
    table.remove(S.shoe)
    if #S.shoe == 0 then newShoe() end
    S.peek = nil
    fx.burst(SHOE_X + 19, SHOE_Y + 26, "coral", 18, 70)
    sfx.play("hit")
    say(actor, "THE TOP CARD BURNS")
  elseif name == "mirror" then
    local best
    for _, c in ipairs(theirs) do
      if not c.down and not c.blind and (not best or worth(c) > worth(best)) then best = c end
    end
    local c = copyCard(best)
    animate(c, best.x, best.y)
    fx.burst(best.x + CW / 2, best.y + CH / 2, "ice", 16, 70)
    mine[#mine + 1] = c
    sfx.play("merge")
    say(actor, "A CARD IS COPIED")
  elseif name == "swap" then
    local a, b = mine[#mine], theirs[#theirs]
    mine[#mine], theirs[#theirs] = b, a
    a.down, a.blind, b.down, b.blind = false, false, false, false
    a.rs:kick(9)
    b.rs:kick(-9)
    sfx.play("pop")
    say(actor, "LAST CARDS TRADED")
  elseif name == "hex" then
    say(actor, foe == "me" and "YOU MUST DRAW" or "THE HOUSE MUST DRAW")
    fx.shake(3)
    sfx.play("error")
    wait(0.4)
    draw(foe)
  elseif name == "wax" then
    relight(who)
    say(actor, "A CANDLE RELIGHTS")
  elseif name == "chalk" then
    local c = table.remove(mine)
    fx.burst(c.x + CW / 2, c.y + CH / 2, "white", 14, 50)
    sfx.play("bump")
    say(actor, "LAST CARD ERASED")
  elseif name == "coin" then
    say(actor, "...")
    sfx.play("dice")
    wait(0.8)
    local loser = love.math.random(2) == 1 and foe or who
    say(loser == "me" and "IT LANDS AGAINST YOU" or "AGAINST THE HOUSE", "A CANDLE GOES OUT")
    fx.shake(4)
    snuff(loser, 1)
  end
  if who == "house" then
    S.houseRock:kick(5)
    fx.popup(name:upper(), 160, 40, "purple", 2)
    wait(0.9)
  else
    wait(0.35)
  end
end

local function hasCharm(who, name)
  for i, n in ipairs(charmsOf(who)) do
    if n == name then return i end
  end
end

local function houseUse(name)
  local i = hasCharm("house", name)
  if not i or S.rule.nocharm then return false end
  useCharm("house", i)
  return true
end

local function anyDead() return S.you <= 0 or S.house <= 0 end

local function playerTurn()
  S.turn = "me"
  say("YOUR MOVE", "")
  while true do
    if anyDead() then return end
    local t = total(S.me)
    local blind = hidden(S.me)
    if not blind and t >= S.target then
      say(t > S.target and "YOU BUST" or "THAT'S " .. S.target, "")
      wait(0.6)
      return
    end
    if S.rule.charlie and #S.me >= 5 then return end
    S.prompt = "play"
    local a = ask()
    S.prompt = nil
    if a == "a" then
      draw("me")
    elseif a == "b" then
      say("YOU STAND", "")
      sfx.play("place")
      wait(0.4)
      return
    elseif a == "y" then
      if S.raised or S.stake >= 3 then
        sfx.play("error")
      else
        S.raised = true
        S.stake = S.stake + 1
        say("YOU RAISE", "STAKE IS NOW " .. S.stake)
        fx.popup("RAISE!", 268, 110, "sun")
        sfx.play("drum")
        wait(0.3)
      end
    elseif a == "left" or a == "right" then
      if #S.myCharms > 0 then
        S.sel = (S.sel - 1 + (a == "left" and -1 or 1)) % #S.myCharms + 1
        S.charmPop:kick(7)
        local n = S.myCharms[S.sel]
        say(n:upper(), CHARM_INFO[n])
        sfx.play("move")
      end
    elseif a == "x" then
      if #S.myCharms == 0 or S.rule.nocharm then
        say(S.rule.nocharm and "CHARMS SLEEP" or "NO CHARMS LEFT", "")
        sfx.play("error")
      else
        local n = S.myCharms[S.sel]
        if n == "chalk" and #S.me < 2 then
          sfx.play("error")
        else
          useCharm("me", S.sel)
        end
      end
    end
  end
end

local function houseTurn()
  S.turn = "house"
  S.dealer[2].down = false
  sfx.play("card")
  say("THE HOUSE REVEALS", "")
  wait(0.7)
  local T = S.target
  local mine = total(S.me)
  if mine <= T and mine >= T - 3 and #S.me < 5 and houseUse("hex") then
    if busted("me") then return end
    mine = total(S.me)
  end
  if S.house <= 2 then houseUse("wax") end
  local peeked = false
  while true do
    if anyDead() then return end
    local t = total(S.dealer)
    if t > T then
      if not houseUse("chalk") then return end
    else
      if S.rule.charlie and #S.dealer >= 5 then return end
      local losing = t < mine
      local want = t < T - 4 or (losing and love.math.random() < 0.75)
      if not want then break end
      if not peeked and t >= 12 and houseUse("lantern") then peeked = true end
      if peeked and S.peek then
        local after = { unpack(S.dealer) }
        after[#after + 1] = S.peek
        if total(after) > T and not losing then
          if not houseUse("match") then break end
          peeked = false
        else
          draw("house")
          peeked = false
        end
      else
        say("THE HOUSE DRAWS", "")
        draw("house")
      end
    end
  end
  local t = total(S.dealer)
  if t < mine and hasCharm("house", "swap") then
    local a, b = { unpack(S.dealer) }, { unpack(S.me) }
    a[#a], b[#b] = b[#b], a[#a]
    local ha, hb = total(a), total(b)
    if ha <= T and (hb > T or ha > hb) then houseUse("swap") end
  end
  if total(S.dealer) <= T and hasCharm("house", "mirror") then
    local best
    for _, c in ipairs(S.me) do
      if not c.blind and (not best or worth(c) > worth(best)) then best = c end
    end
    local a = { unpack(S.dealer) }
    a[#a + 1] = best
    if total(a) <= T and total(a) > total(S.dealer) and total(a) >= mine then houseUse("mirror") end
  end
  if S.house > S.you and love.math.random() < 0.3 then houseUse("coin") end
  t = total(S.dealer)
  if t <= T and (t > mine or mine > T) and t >= T - 3 and S.stake < 3 and love.math.random() < 0.5 then
    S.stake = S.stake + 1
    say("THE HOUSE RAISES", "STAKE IS NOW " .. S.stake)
    fx.popup("RAISE!", 268, 110, "red")
    sfx.play("drum")
    wait(0.9)
  end
end

local function tap(who)
  S.keg.shaking = 0.6
  S.kegRock:kick(love.math.random() < 0.5 and -7 or 7)
  sfx.play("dice")
  wait(0.7)
  if love.math.random(S.keg.left) == 1 then
    S.keg.boom = 1
    fx.shake(9)
    fx.flash("sun", 0.7)
    fx.burst(244, 130, "coral", 30, 120)
    fx.burst(244, 130, "sun", 20, 90)
    sfx.play("hit")
    say("BOOM!", who == "me" and "YOU TAKE THE BLAST" or "THE HOUSE TAKES IT")
    wait(0.6)
    snuff(who, 2)
    return true
  end
  S.keg.left = S.keg.left - 1
  sfx.play("drop")
  say(who == "me" and "YOU TAP... DUD" or "THE HOUSE TAPS... DUD", "1 SPARK IN " .. S.keg.left)
  wait(0.7)
  return false
end

local function standoff()
  local tokens = S.rule.fuse or 6
  S.keg = { left = tokens, shaking = 0 }
  say("A TIE. ROLL THE KEG", "1 SPARK IN " .. tokens)
  sfx.play("drum")
  wait(1.2)
  local turn = "me"
  while true do
    if turn == "me" then
      S.prompt = "keg"
      local a
      repeat a = ask() until a == "a" or a == "b"
      S.prompt = nil
      if a == "b" then
        say("YOU FOLD", "")
        snuff("me", 1)
        break
      end
      if tap("me") then break end
      turn = "house"
    else
      wait(0.6)
      local odds = 1 / S.keg.left
      if odds >= 1 or (odds >= 0.5 and S.house > 1 and love.math.random() < 0.4) then
        say("THE HOUSE FOLDS", "")
        snuff("house", 1)
        break
      end
      if tap("house") then break end
      turn = "me"
    end
  end
  wait(0.5)
  S.keg = nil
end

local function resolve()
  for _, c in ipairs(S.me) do c.blind = false end
  for _, c in ipairs(S.dealer) do c.down = false end
  wait(0.6)
  local T = S.target
  local mine, theirs = total(S.me), total(S.dealer)
  local meBust, himBust = mine > T, theirs > T
  local winner
  if S.rule.charlie and not meBust and #S.me >= 5 then winner = "me"
  elseif S.rule.charlie and not himBust and #S.dealer >= 5 then winner = "house"
  elseif meBust and himBust then winner = nil
  elseif meBust then winner = "house"
  elseif himBust then winner = "me"
  elseif mine > theirs then winner = "me"
  elseif theirs > mine then winner = "house" end
  if not winner then
    standoff()
    return
  end
  if winner == "me" then
    stats.handsWon = stats.handsWon + 1
    say("YOU TAKE THE HAND", "THE HOUSE SNUFFS " .. S.stake)
    sfx.play("merge")
    fx.flash("sun", 0.25)
    for _, c in ipairs(S.me) do
      c.ps:kick(4)
      fx.burst(c.x + CW / 2, c.y + 10, "sun", 6, 70)
    end
    S.houseRock:kick(-8)
  else
    say("THE HOUSE TAKES IT", "YOU SNUFF " .. S.stake)
    fx.shake(4)
    fx.flash("red", 0.25)
    S.houseRock:kick(10)
    sfx.play("lose")
  end
  wait(0.8)
  snuff(foeOf(winner), S.stake)
end

local function playHand()
  S.hands = S.hands + 1
  S.rule = pickRule()
  S.ruleT = 0
  S.target = S.rule.target or 21
  S.stake = S.rule.stake or 1
  S.raised = false
  S.peek, S.peekBy, S.burnt = nil, nil, nil
  S.me, S.dealer = {}, {}
  if #S.shoe < 14 then
    newShoe()
    say("A FRESH SHOE", "")
    sfx.play("dice")
    wait(0.6)
  end
  giveCharm("me")
  giveCharm("house")
  S.sel = math.max(1, math.min(S.sel, #S.myCharms))
  say("HAND " .. S.hands, S.rule.desc)
  wait(0.9)
  draw("me", S.rule.blind)
  draw("house")
  draw("me")
  draw("house").down = true
  playerTurn()
  if not anyDead() and not busted("me") then houseTurn() end
  if not anyDead() then resolve() end
  wait(0.4)
end

local function run()
  while true do
    S.houseMax = 2 + S.night
    S.house = S.houseMax
    S.me, S.dealer = {}, {}
    S.banner = 2.2
    say("NIGHT " .. S.night, S.house .. " CANDLES BURN")
    sfx.play("drum")
    wait(2.2)
    if S.night > stats.bestNight then stats.bestNight = S.night end
    save.store("lasthand", stats)
    while S.house > 0 do
      playHand()
      if S.you <= 0 then
        save.store("lasthand", stats)
        wait(0.8)
        app.gameOver({ title = "SNUFFED OUT", lines = { "NIGHT " .. S.night .. " OF 3", "HANDS " .. S.hands } })
        return
      end
    end
    if S.night == 3 then
      stats.wins = stats.wins + 1
      save.store("lasthand", stats)
      fx.burst(W / 2, 30, "sun", 40, 140)
      wait(1)
      app.gameOver({ title = "DAWN BREAKS", win = true, lines = { "THE HOUSE IS DARK", "CANDLES LEFT " .. S.you } })
      return
    end
    say("THE HOUSE GOES DARK", "ONE CANDLE RELIGHTS")
    wait(1)
    relight("me")
    wait(1)
    S.night = S.night + 1
  end
end

local function resume(...)
  local ok, kind, v = coroutine.resume(S.co, ...)
  assert(ok, kind)
  if coroutine.status(S.co) == "dead" then return end
  if kind == "wait" then
    S.waitT, S.asking = v, false
  else
    S.waitT, S.asking = nil, true
  end
end

function G:load()
  cards = sprites.sheet("cards")
  local m = cards.meta
  assert(m.w == CW and m.h == CH, "cards.png must be 38x52 cards")
  faces = {}
  for s = 1, 4 do
    faces[s] = {}
    for r = 1, 13 do faces[s][r] = sprites.quad(cards, (r - 1) * CW, (s - 1) * CH, CW, CH) end
  end
  backQ = sprites.quad(cards, m.back.x, m.back.y, CW, CH)
  jokerQ = sprites.quad(cards, m.joker.x, m.joker.y, CW, CH)
  art = sprites.sheet("lasthand")
  local a = art.meta
  charmQ = {}
  for i, name in ipairs(a.charms) do charmQ[name] = sprites.quad(art, (i - 1) * a.icon, 0, a.icon, a.icon) end
  local function q(r) return sprites.quad(art, r.x, r.y, r.w, r.h) end
  houseQ, candleQ, blackQ, kegQ = q(a.house), q(a.candle), q(a.blackCandle), q(a.keg)
  flameQ = { q(a.flame1), q(a.flame2) }
  emblem = sprites.sheet("monkey")
  emblemQ = sprites.quad(emblem, emblem.meta.small.x, emblem.meta.small.y, emblem.meta.small.size, emblem.meta.small.size)
  stats = save.load("lasthand")
  if stats.games == nil then stats = { games = 0, wins = 0, bestNight = 0, handsWon = 0 } end
end

function G:best()
  if stats.games == 0 then return nil end
  return "WINS " .. stats.wins .. "   FURTHEST NIGHT " .. stats.bestNight
end

function G:start()
  stats.games = stats.games + 1
  save.store("lasthand", stats)
  S = {
    night = 1, you = 4, house = 3, houseMax = 3, hands = 0,
    me = {}, dealer = {}, myCharms = {}, hisCharms = {}, sel = 1,
    target = 21, stake = 1, rule = RULES[1], msg1 = "", msg2 = "", time = 0, banner = 0, msgT = 0, ruleT = 0,
    cam = juice.spring(0, 50, 9), houseRock = juice.spring(0, 120, 5), kegRock = juice.spring(0, 150, 5),
    charmPop = juice.spring(1, 300, 10),
    ctMe = juice.counter(0), ctHouse = juice.counter(0), ctStake = juice.counter(1),
  }
  newShoe()
  giveCharm("me")
  giveCharm("house")
  S.co = coroutine.create(run)
  resume()
end

local function handX(n, i)
  local step = n > 1 and math.min(42, (270 - CW) / (n - 1)) or 0
  local width = CW + step * (n - 1)
  return math.floor(44 + (270 - width) / 2 + (i - 1) * step)
end

function G:update(dt)
  S.time = S.time + dt
  S.msgT = S.msgT + dt
  S.ruleT = S.ruleT + dt
  S.banner = math.max(0, S.banner - dt)
  local k = math.min(1, dt * 12)
  for _, pair in ipairs({ { S.me, ME_Y }, { S.dealer, HOUSE_Y } }) do
    local hand, y = pair[1], pair[2]
    for i, c in ipairs(hand) do
      local tx = handX(#hand, i)
      c.vx = tx - c.x
      c.x = c.x + (tx - c.x) * k
      c.y = c.y + (y - c.y) * k
      c.rs:update(dt)
      c.ps:update(dt)
      local up = not (c.down or c.blind)
      if c.face == nil then c.face = up end
      if c.flipT then
        c.flipT = c.flipT + dt * 3.2
        if c.flipT >= 1 then c.flipT, c.face = nil, up end
      elseif c.face ~= up then
        c.flipT = 0
        c.ps:kick(3)
      end
    end
  end
  local focus = S.turn == "house" and S.dealer or S.me
  local last = focus[#focus]
  S.cam.target = last and (last.x + CW / 2 - W / 2) * 0.1 or 0
  S.cam:update(dt)
  S.houseRock:update(dt)
  S.kegRock:update(dt)
  S.charmPop:update(dt)
  S.ctMe:update(dt, #S.me > 0 and total(S.me, true) or 0)
  S.ctHouse:update(dt, #S.dealer > 0 and total(S.dealer, true) or 0)
  S.ctStake:update(dt, S.stake)
  if S.keg then
    S.keg.shaking = math.max(0, S.keg.shaking - dt)
    if S.keg.boom then S.keg.boom = math.max(0, S.keg.boom - dt * 2) end
  end
  if S.waitT then
    S.waitT = S.waitT - dt
    if S.waitT <= 0 then
      S.waitT = nil
      resume()
    end
  end
end

function G:action(a)
  if not S.asking then return end
  S.asking = false
  resume(a)
end

local function drawCard(c)
  local up = not (c.down or c.blind)
  local sx, showUp, lift = 1, c.face, 0
  if c.flipT then
    sx = math.max(0.04, math.abs(math.cos(c.flipT * math.pi)))
    showUp = c.flipT >= 0.5 and up or c.face
    lift = math.sin(c.flipT * math.pi) * 7
  end
  local q = not showUp and backQ or (c.joker and jokerQ or faces[c.s][c.r])
  local tilt = math.max(-1, math.min(1, c.vx * 0.05))
  juice.card(cards.image, q, c.x + CW / 2, c.y + CH / 2, {
    r = c.rs.x, s = c.ps.x, sx = sx, tx = tilt, seed = c.seed, lift = lift, glint = showUp and c.joker,
  })
  if c.blind and not showUp then
    juice.text("?", c.x + CW / 2, c.y + CH / 2 + math.sin(S.time * 4 + c.seed) * 2, { s = 2, c = "sun", shadow = true, r = math.sin(S.time * 3) * 0.2 })
  end
end

local function drawFlames(x, y, i, t)
  local fl = math.sin(t * 9 + i * 2.1) * 0.5 + math.sin(t * 23 + i) * 0.3
  retro.circle(x + 4.5, y - 4, 9 + fl * 2, "coral", 0.05)
  retro.circle(x + 4.5, y - 3, 5 + fl, "sun", 0.12)
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(art.image, flameQ[math.floor(t * 6 + i) % 2 + 1], x + 4.5, y, fl * 0.12, 1 - fl * 0.05, 1 + fl * 0.1, 3.5, 9)
end

local function drawCandles(who, lit, max)
  for i = 1, max do
    local x, y = candleX(who, i)
    sprites.draw(art, i <= lit and candleQ or blackQ, x, y)
    if i <= lit then drawFlames(x, y, i + (who == "me" and 7 or 0), S.time) end
  end
end

local function drawTotal(hand, counter, x, y)
  if #hand == 0 then return end
  local t = total(hand, true)
  local c = "cream"
  if not hidden(hand) then
    if t > S.target then c = "red" elseif t == S.target then c = "lime" end
  end
  local label = counter:text() .. (hidden(hand) and "+" or "")
  juice.text(label, x, y + 7, { s = 2 * counter:scale(), c = c, shadow = true, r = (counter:scale() - 1) * 0.6, glint = c == "lime" and 4 or nil })
end

local function drawRoom(cam, t, houseX)
  juice.swirl(0, 0, W, H, { "night", "plum", "wine" }, cam * 0.3, 0)
  local hx = houseX + cam * 0.5
  local breathe = math.sin(t * 1.4) * 0.02
  local rock = (S and S.houseRock.x or 0) * 0.05 + math.sin(t * 0.8) * 0.02
  retro.circle(hx, 30, 34, "wine", 0.18)
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(art.image, houseQ, hx, 58, rock, 1 - breathe * 0.5, 1 + breathe, 32, 56)
  juice.table(62, 204, 30, FELT, "bark", "wine")
end

function G:draw()
  drawRoom(S.cam.x, S.time, W / 2)
  juice.text("NIGHT " .. S.night, 28, 6, { c = "sun", shadow = true, r = math.sin(S.time * 1.5) * 0.04 })
  drawCandles("house", S.house, S.houseMax)
  for i, n in ipairs(S.hisCharms) do
    juice.sprite(art, charmQ[n], 14 + (i - 1) * 17, 48 + math.sin(S.time * 2 + i) * 1, math.sin(S.time * 1.6 + i) * 0.08, 1, 0.85)
  end

  for i = 2, 1, -1 do sprites.draw(cards, backQ, SHOE_X + i, SHOE_Y + i) end
  local peekFace = S.peek and S.peek == S.shoe[#S.shoe] and S.peekBy == "me"
  local top = peekFace and (S.peek.joker and jokerQ or faces[S.peek.s][S.peek.r]) or backQ
  juice.card(cards.image, top, SHOE_X + CW / 2, SHOE_Y + CH / 2, { seed = 3, glint = peekFace, shadow = false })
  if peekFace then retro.frame(SHOE_X - 1, SHOE_Y - 1, CW + 2, CH + 2, "sun", 0.6 + 0.4 * math.sin(S.time * 6)) end
  if S.peek and S.peek == S.shoe[#S.shoe] and S.peekBy == "house" then
    juice.text("SEEN", SHOE_X + CW / 2, SHOE_Y + 26, { c = "red", shadow = true, s = 1 + math.sin(S.time * 5) * 0.1 })
  end

  for _, c in ipairs(S.dealer) do drawCard(c) end
  for _, c in ipairs(S.me) do drawCard(c) end
  drawTotal(S.dealer, S.ctHouse, 22, HOUSE_Y + 20)
  drawTotal(S.me, S.ctMe, 22, ME_Y + 20)

  local swing = 0.4 * math.exp(-S.ruleT * 2.6) * math.sin(S.ruleT * 9) + math.sin(S.time * 1.1) * 0.015
  love.graphics.push()
  love.graphics.translate(50, 113)
  love.graphics.rotate(swing)
  love.graphics.translate(-50, -113)
  retro.rect(49, 109, 2, 6, "bark")
  retro.panel(4, 115, 92, 30, "paper")
  retro.text(S.rule.name, 50, 120, { align = "center", c = "wine" })
  retro.text(S.rule.desc, 50, 132, { align = "center", c = "bark" })
  love.graphics.pop()

  local mk = math.min(1, S.msgT * 12)
  juice.text(S.msg1, 162, 123, { c = "cream", shadow = true, s = math.max(0.01, mk * (1 + juice.punch(S.msgT, 0.35, 20, 8))), r = juice.punch(S.msgT, 0.08, 14, 6) })
  juice.text(S.msg2, 162, 135, { c = "silver", shadow = true, a = math.min(1, math.max(0, S.msgT - 0.08) * 8) })

  local kx, ky = 242, 130
  local kr = S.kegRock.x * 0.06 + (S.keg and S.keg.shaking > 0 and math.sin(S.time * 60) * 0.06 or 0)
  juice.sprite(art, kegQ, kx, ky, kr, 1 + (S.keg and math.sin(S.time * 3) * 0.03 or 0), S.keg and 1 or 0.55, S.keg and 6 or nil)
  if S.keg and S.keg.boom and S.keg.boom > 0 then retro.circle(kx, ky, 22 * (1 - S.keg.boom) + 6, "sun", S.keg.boom) end
  if S.keg then
    juice.text("1 IN", 286, 122, { c = "coral", shadow = true })
    juice.text(S.keg.left, 286, 135, { s = 2 + math.sin(S.time * 8) * 0.15, c = "sun", shadow = true })
  else
    juice.text("STAKE", 286, 122, { c = "silver", shadow = true })
    local hot = S.stake > 1
    juice.text("X" .. S.ctStake:text(), 286, 135, { s = 2 * S.ctStake:scale() + (hot and math.sin(S.time * 7) * 0.12 or 0), c = hot and "red" or "sun", shadow = true, r = hot and math.sin(S.time * 5) * 0.08 or 0 })
  end

  retro.rect(0, 204, W, 36, "night", 0.86)
  retro.rect(0, 204, W, 1, "bark")
  juice.sprite(emblem, emblemQ, 18, 222 + math.sin(S.time * 2) * 1, math.sin(S.time * 1.3) * 0.1, 1, 1, 5)
  drawCandles("me", S.you, math.max(S.you, 4))
  for i = 1, MAX_CHARMS do
    local x = 108 + (i - 1) * 18
    retro.rect(x - 1, 209, 18, 18, "steel", 0.6)
    local n = S.myCharms[i]
    if n then
      local on = i == S.sel
      local sc = on and S.charmPop.x or 1
      local r = on and (math.sin(S.time * 4) * 0.12 + (S.charmPop.x - 1) * 0.5) or math.sin(S.time * 1.7 + i) * 0.05
      juice.sprite(art, charmQ[n], x + 8, 218 + (on and -2 + math.sin(S.time * 5) or 0), r, sc, S.rule.nocharm and 0.35 or 1, on and i or nil)
    end
  end
  local n = S.myCharms[S.sel]
  if n then
    local x = 108 + (S.sel - 1) * 18
    retro.frame(x - 2, 207, 20, 20, "sun", 0.6 + 0.4 * math.sin(S.time * 6))
    juice.text(n, 108 + retro.width(n) / 2, 234, { c = "sun", r = math.sin(S.time * 2) * 0.03 })
  end

  if S.prompt == "play" then
    ui.hints({ { "A", "HIT" }, { "B", "STAND" } }, 316, 210, "right")
    ui.hints({ { "Y", "RAISE" }, { "X", "CHARM" } }, 316, 225, "right")
  elseif S.prompt == "keg" then
    ui.hints({ { "A", "TAP" }, { "B", "FOLD" } }, 316, 218, "right")
  end

  if S.you <= 1 then retro.rect(0, 0, W, H, "red", 0.06 + 0.05 * math.sin(S.time * 4)) end
  if S.banner > 0 then
    local a = math.min(1, S.banner * 2)
    local slide = (1 - math.min(1, (2.2 - S.banner) * 5)) * W
    retro.rect(slide, 84, W, 34, "black", 0.75 * a)
    retro.rect(slide, 84, W, 1, "sun", 0.5 * a)
    retro.rect(slide, 117, W, 1, "sun", 0.5 * a)
    juice.wave("NIGHT " .. S.night, W / 2 + slide, 89, { s = 3, c = "sun", shadow = "bark", a = a, amp = 2.5, rot = 0.08, glint = 2 })
  end
end

function G:drawTitle()
  local t = love.timer.getTime()
  drawRoom(math.sin(t * 0.4) * 8, t, 282)
  juice.card(cards.image, jokerQ, 30, 44, { r = -0.22, seed = 1, glint = true, tx = math.sin(t) })
  juice.card(cards.image, faces[4][1], 54, 54, { r = 0.15, seed = 2, glint = true, tx = math.cos(t) })
  for i = 1, 4 do
    local x = 254 + (i - 1) * 14
    sprites.draw(art, candleQ, x, 204)
    drawFlames(x, 204, i, t)
  end
end

return G
