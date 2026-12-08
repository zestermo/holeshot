local retro = require("lib.retro")
local fx = require("lib.fx")
local sfx = require("lib.sfx")
local save = require("lib.save")
local ui = require("lib.ui")
local app = require("lib.app")
local sprites = require("lib.sprites")
local ambient = require("lib.ambient")
local settings = require("settings")
local juice = require("lib.juice")

local G = {
  title = "SHOWDOWN",
  subtitle = "FIVE CARDS, ONE FOX, NO RULES",
  music = "smoke",
  help = {
    "Five-card draw against Red Fox, a card sharp. Ante 1, bet, swap cards once, bet again, then show. Best hand takes the pot.",
    "Up, down and A bet: check or call, raise 2 (two raises a round) or fold. One random rank is wild every hand.",
    "On the draw, left and right pick, A tosses, X draws. Once a match, Y pulls a card from your sleeve to swap in.",
    "The fox cheats. Watch for tells. At the showdown X accuses him: right wins the pot and 5 more, wrong costs you 5.",
    "Win a pot of 10+ to flip for double or nothing. Break the fox to win.",
  },
}

local W, H = retro.W, retro.H
local CW, CH, GAP = 38, 52, 4
local X0 = math.floor((W - (5 * CW + 4 * GAP)) / 2)
local FOX_Y, MY_Y, TAG_Y, LOG_Y, HINT_Y = 31, 136, 192, 206, 228
local FOX_X = W / 2 - 12
local START = 30
local BANNER = 1.6
local WALL = retro.mix("bark", "black", 0.45)
local PLANK = retro.mix("bark", "black", 0.7)
local RIM = retro.mix("bark", "black", 0.15)
local FELT = retro.mix("green", "night", 0.5)
local FELT_HI = retro.mix("green", "night", 0.35)
local POT_COLORS = { "red", "sky", "sun" }

local LABEL = { "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" }
local NAME = { "ACE", "TWO", "THREE", "FOUR", "FIVE", "SIX", "SEVEN", "EIGHT", "NINE", "TEN", "JACK", "QUEEN", "KING" }
local PLURAL = { "ACES", "TWOS", "THREES", "FOURS", "FIVES", "SIXES", "SEVENS", "EIGHTS", "NINES", "TENS", "JACKS", "QUEENS", "KINGS" }
local HAND_NAMES = { [2] = "TWO PAIR", [4] = "STRAIGHT", [5] = "FLUSH", [6] = "FULL HOUSE", [8] = "STRAIGHT FLUSH" }
local STRENGTH = { 0.1, 0.35, 0.55, 0.68, 0.76, 0.8, 0.88, 0.94, 0.98, 1 }

local LINES = {
  check = { "THE FOX CHECKS. HE YAWNS.", "THE FOX TAPS THE FELT. CHECK.", "\"CHECK,\" PURRS THE FOX." },
  call = { "THE FOX CALLS. \"SURE, WHY NOT.\"", "THE FOX CALLS, TAIL SWISHING.", "THE FOX MATCHES YOU WITHOUT BLINKING." },
  raise = { "THE FOX RAISES 2. HE GRINS.", "\"TWO MORE,\" SAYS THE FOX, TOO SMOOTHLY.", "THE FOX SHOVES IN 2 MORE. TEETH SHOW." },
  fold = { "THE FOX FOLDS AND MUTTERS RUDELY.", "THE FOX TOSSES HIS CARDS. \"BAH.\"", "THE FOX FOLDS. HIS TAIL DROOPS." },
  quiet = { "THE FOX SQUARES HIS CARDS.", "THE FOX STRAIGHTENS HIS CARDS. CALM." },
  sleeve = { "A FLICK OF THE WRIST. NOBODY SAW. PROBABLY.", "THE FOX SNIFFS. \"SMELLS LIKE CHEATING.\"" },
}

local TELLS = {
  "THE FOX'S EAR TWITCHES...",
  "A CARD FLUTTERS UNDER THE TABLE.",
  "THE FOX'S SLEEVE LOOKS A LITTLE LUMPY.",
  "THE FOX WHISTLES A LITTLE TOO CASUALLY.",
  "SOMETHING RUSTLES UNDER HIS CHAIR.",
}

local S, stats
local cardSheet, faces, back, gen, foxQ, monkey, monkeyQ

local function pick(t) return t[love.math.random(#t)] end
local function hi(r) return r == 1 and 14 or r end
local function lo(r) return r == 14 and 1 or r end
local function cardX(i) return X0 + (i - 1) * (CW + GAP) end

local function straightTop(ranks)
  for top = 14, 5, -1 do
    local fits = true
    for _, r in ipairs(ranks) do
      local v = (top == 5 and r == 14) and 1 or r
      if v > top or v < top - 4 then
        fits = false
        break
      end
    end
    if fits then return top end
  end
end

local function evaluate(hand, wild)
  local ranks, cnt, suit, flush, w = {}, {}, nil, true, 0
  for _, c in ipairs(hand) do
    if c.r == wild then
      w = w + 1
    else
      local r = hi(c.r)
      ranks[#ranks + 1] = r
      cnt[r] = (cnt[r] or 0) + 1
      if suit and suit ~= c.s then flush = false end
      suit = c.s
    end
  end
  local groups = {}
  for r, n in pairs(cnt) do groups[#groups + 1] = { n = n, r = r } end
  table.sort(groups, function(a, b)
    if a.n ~= b.n then return a.n > b.n end
    return a.r > b.r
  end)
  local top = #groups == #ranks and straightTop(ranks) or nil
  local g1, g2 = groups[1], groups[2]
  local n1 = g1.n + w
  local cat, ks = nil, {}
  for i, g in ipairs(groups) do ks[i] = g.r end
  if n1 >= 5 then
    cat, ks = 9, { g1.r }
  elseif flush and top then
    cat, ks = 8, { top }
  elseif n1 == 4 then
    cat = 7
  elseif n1 == 3 and g2 and g2.n == 2 then
    cat = 6
  elseif flush then
    cat = 5
    for _ = 1, w do table.insert(ks, 1, 14) end
  elseif top then
    cat, ks = 4, { top }
  elseif n1 == 3 then
    cat = 3
  elseif n1 == 2 and g2 and g2.n == 2 then
    cat = 2
  elseif n1 == 2 then
    cat = 1
  else
    cat = 0
  end
  local v = cat
  for i = 1, 5 do v = v * 15 + (ks[i] or 0) end
  return v, cat, ks
end

local function handName(cat, ks)
  local r = lo(ks[1])
  if cat == 0 then return NAME[r] .. " HIGH" end
  if cat == 1 then return "PAIR OF " .. PLURAL[r] end
  if cat == 3 then return "THREE " .. PLURAL[r] end
  if cat == 7 then return "FOUR " .. PLURAL[r] end
  if cat == 9 then return "FIVE " .. PLURAL[r] end
  return HAND_NAMES[cat]
end

local function newDeck()
  local d = {}
  for s = 1, 4 do
    for r = 1, 13 do d[#d + 1] = { s = s, r = r } end
  end
  for i = #d, 2, -1 do
    local j = love.math.random(i)
    d[i], d[j] = d[j], d[i]
  end
  return d
end

local function wait(s)
  coroutine.yield(s)
end

local function ask(phase)
  S.phase = phase
  local r = coroutine.yield("input")
  S.phase = "busy"
  return r
end

local function step(v)
  local co = S.co
  local ok, r = coroutine.resume(co, v)
  if not ok then error(debug.traceback(co, r)) end
  if coroutine.status(co) == "dead" then
    S.co = nil
  else
    S.wait = r ~= "input" and r or nil
  end
end

local function say(s)
  S.log = s
end

local function banner(text, c)
  S.banner = { text = text, c = c, t = 0 }
end

local function pay(p, n)
  assert(S.chips[p] >= n, "Not enough chips to pay " .. n)
  S.chips[p] = S.chips[p] - n
  S.pot = S.pot + n
end

local function canRaise(p)
  return S.bet.raises < 2 and S.chips[p] >= S.bet.owe[p] + 2 and S.chips[3 - p] >= 2
end

local function betItems()
  local owe = S.bet.owe[1]
  return {
    { id = "call", label = owe > 0 and ("CALL " .. owe) or "CHECK", ok = true },
    { id = "raise", label = "RAISE 2", ok = canRaise(1) },
    { id = "fold", label = "FOLD", ok = owe > 0 },
  }
end

local function foxBet()
  local _, cat, ks = evaluate(S.his, S.wild)
  local s = STRENGTH[cat + 1] + (ks[1] - 2) / 12 * 0.08
  if S.bluff then s = math.max(s, 0.7) end
  local r = love.math.random()
  local raise = canRaise(2)
  if S.bet.owe[2] > 0 then
    if s >= 0.75 and raise and r < 0.7 then return "raise" end
    if s >= 0.4 then return "call" end
    if s >= 0.25 then return r < 0.75 and "call" or "fold" end
    return r < 0.4 and "call" or "fold"
  end
  if raise and ((s >= 0.6 and r < 0.8) or r < 0.1) then return "raise" end
  return "call"
end

local function bettingRound(stage)
  S.stage = stage
  S.bet = { owe = { 0, 0 }, raises = 0 }
  local acted = { false, false }
  local p = S.first
  while true do
    local owe = S.bet.owe[p]
    local choice
    if p == 1 then
      S.betSel = 1
      choice = ask("bet")
    else
      wait(0.7)
      choice = foxBet()
    end
    if choice == "fold" then
      say(p == 1 and "YOU FOLD." or pick(LINES.fold))
      sfx.play(p == 1 and "back" or "card")
      S.bet = nil
      wait(0.8)
      return p
    end
    if choice == "raise" then
      pay(p, owe + 2)
      S.bet.owe[3 - p] = 2
      S.bet.raises = S.bet.raises + 1
      acted[3 - p] = false
      say(p == 1 and "YOU RAISE 2." or pick(LINES.raise))
      sfx.play("dice")
    else
      pay(p, owe)
      if p == 1 then
        say(owe > 0 and ("YOU CALL " .. owe .. ".") or "YOU CHECK.")
      else
        say(pick(owe > 0 and LINES.call or LINES.check))
      end
      sfx.play(owe > 0 and "dice" or "select")
    end
    S.bet.owe[p] = 0
    acted[p] = true
    wait(p == 1 and 0.4 or 0.8)
    if acted[3 - p] then
      S.bet = nil
      return nil
    end
    p = 3 - p
  end
end

local function foxDiscards(hand)
  local _, cat = evaluate(hand, S.wild)
  if cat >= 4 then return {} end
  local cnt, suits, w = {}, {}, 0
  for _, c in ipairs(hand) do
    if c.r == S.wild then
      w = w + 1
    else
      cnt[c.r] = (cnt[c.r] or 0) + 1
      suits[c.s] = (suits[c.s] or 0) + 1
    end
  end
  local toss = {}
  if cat <= 1 then
    for s, n in pairs(suits) do
      if n + w == 4 then
        for i, c in ipairs(hand) do
          if c.r ~= S.wild and c.s ~= s then toss[#toss + 1] = i end
        end
        return toss
      end
    end
  end
  local grouped = false
  for _, n in pairs(cnt) do
    if n >= 2 then grouped = true end
  end
  if grouped then
    for i, c in ipairs(hand) do
      if c.r ~= S.wild and cnt[c.r] == 1 then toss[#toss + 1] = i end
    end
    return toss
  end
  local singles = {}
  for i, c in ipairs(hand) do
    if c.r ~= S.wild then singles[#singles + 1] = i end
  end
  table.sort(singles, function(a, b) return hi(hand[a].r) > hi(hand[b].r) end)
  for k = (w == 0 and 3 or 2), #singles do toss[#toss + 1] = singles[k] end
  return toss
end

local function foxCheat()
  local best = evaluate(S.his, S.wild)
  local bi, bj
  for i = 1, 5 do
    local old = S.his[i]
    for j, c in ipairs(S.deck) do
      S.his[i] = c
      local v = evaluate(S.his, S.wild)
      if v > best then best, bi, bj = v, i, j end
    end
    S.his[i] = old
  end
  if not bi then return false end
  S.his[bi] = table.remove(S.deck, bj)
  return true
end

local function playerDraw()
  S.toss = { false, false, false, false, false }
  S.cur = 1
  say("MARK CARDS TO TOSS, THEN DRAW.")
  ask("draw")
  local n = 0
  for i = 1, 5 do
    if S.toss[i] then
      S.mine[i] = table.remove(S.deck)
      n = n + 1
      sfx.play("card")
      wait(0.12)
    end
  end
  S.toss = nil
  say(n == 0 and "YOU STAND PAT." or ("YOU DRAW " .. n .. "."))
  wait(0.6)
end

local function foxDraw()
  local toss = (S.bluff and love.math.random() < 0.5) and {} or foxDiscards(S.his)
  say("THE FOX STUDIES HIS CARDS...")
  wait(0.8)
  if #toss == 0 then
    say("THE FOX STANDS PAT. HE SMILES.")
    sfx.play("select")
  else
    S.foxToss = {}
    for _, i in ipairs(toss) do S.foxToss[i] = true end
    say("THE FOX DRAWS " .. #toss .. ".")
    sfx.play("card")
    wait(0.5)
    for _, i in ipairs(toss) do
      S.his[i] = table.remove(S.deck)
      S.foxToss[i] = nil
      sfx.play("card", 0.9)
      wait(0.15)
    end
    S.foxToss = nil
  end
  wait(0.8)
  if S.foxCheats then S.cheated = foxCheat() end
  local r = love.math.random()
  if (S.cheated and r < 0.6) or (not S.cheated and r < 0.2) then
    S.tell = pick(TELLS)
    say(S.tell)
    S.twitch = 0.7
    sfx.play("bump")
  else
    say(pick(LINES.quiet))
  end
  wait(1.4)
end

local function doubleOrNothing(won)
  S.offer = won
  banner("DOUBLE OR NOTHING?", "sun")
  say("THE FOX FLASHES A COIN. \"DOUBLE OR NOTHING?\"")
  local flip = ask("double")
  S.offer = nil
  if not flip then
    say("YOU POCKET " .. won .. ". THE FOX SNEERS.")
    wait(0.8)
    return won
  end
  S.coin = { t = 0 }
  say("HEADS YOU DOUBLE. TAILS IT'S HIS.")
  for i = 1, 7 do
    sfx.play("move", 0.8 + i * 0.08)
    wait(0.16)
  end
  local heads = love.math.random() < 0.5
  S.coin.res = heads
  sfx.play("drop")
  wait(0.8)
  S.coin = nil
  if heads then
    local n = math.min(won, S.chips[2])
    S.chips[2] = S.chips[2] - n
    S.chips[1] = S.chips[1] + n
    banner("HEADS! +" .. n, "lime")
    sfx.play("win")
    fx.burst(W / 2, 108, "sun", 20, 90, 160)
    fx.popup("+" .. n, 28, 165, "lime")
    say("THE FOX PAYS UP, WHISKERS DROOPING.")
    wait(1.6)
    return won + n
  end
  S.chips[1] = S.chips[1] - won
  S.chips[2] = S.chips[2] + won
  banner("TAILS! -" .. won, "red")
  sfx.play("lose")
  fx.shake(4)
  fx.popup("-" .. won, 28, 165, "red")
  say("THE FOX SCOOPS IT BACK. \"EASY COME.\"")
  wait(1.6)
  return 0
end

local function award(p)
  local won = S.pot
  S.pot = 0
  S.chips[p] = S.chips[p] + won
  if p == 2 then
    banner("THE FOX TAKES " .. won, "coral")
    sfx.play("drop")
    fx.popup("+" .. won, FOX_X + 40, 12, "coral")
    wait(1.4)
    return
  end
  banner("YOU WIN " .. won, "lime")
  sfx.play("clear")
  fx.burst(W / 2, 108, "sun", 16, 80, 160)
  fx.popup("+" .. won, 28, 165, "lime")
  wait(1.4)
  if won >= 10 and S.chips[2] > 0 then won = doubleOrNothing(won) end
  S.biggest = math.max(S.biggest, won)
  if won > stats.biggest then
    stats.biggest = won
    save.store("showdown", stats)
  end
end

local function accuse()
  say(S.tell and ("YOU RECALL: " .. S.tell) or "THE FOX FANS HIS CARDS. \"READY?\"")
  if not ask("accuse") then return false end
  fx.shake(6)
  sfx.play("hit")
  say("\"CHEAT!\" YOU SHOUT. THE SALOON GOES QUIET.")
  wait(1.0)
  for i = 1, 5 do S.shown[i] = true end
  sfx.play("card")
  if S.cheated then
    local fine = math.min(5, S.chips[2])
    S.chips[2] = S.chips[2] - fine
    S.pot = S.pot + fine
    S.caught = S.caught + 1
    stats.caught = stats.caught + 1
    save.store("showdown", stats)
    fx.shake(8)
    sfx.play("win")
    fx.burst(W / 2, FOX_Y + CH / 2, "sun", 24, 110, 200)
    say("A CARD FALLS OUT OF HIS SLEEVE. BUSTED!")
    banner("CAUGHT RED-PAWED!", "lime")
    wait(1.8)
    award(1)
    return true
  end
  local fine = math.min(5, S.chips[1])
  S.chips[1] = S.chips[1] - fine
  S.chips[2] = S.chips[2] + fine
  sfx.play("error")
  fx.popup("-" .. fine, 28, 165, "red")
  say("CLEAN PAWS. THE FOX IS OFFENDED. PAY " .. fine .. ".")
  banner("FALSE ACCUSATION!", "red")
  wait(1.8)
  return false
end

local function showdown()
  S.stage = "SHOWDOWN"
  if accuse() then return end
  say("THE FOX SHOWS HIS HAND...")
  for i = 1, 5 do
    if not S.shown[i] then
      S.shown[i] = true
      sfx.play("card")
      wait(0.15)
    end
  end
  local mv, mc, mk = evaluate(S.mine, S.wild)
  local fv, fc, fk = evaluate(S.his, S.wild)
  local mine = handName(mc, mk)
  S.foxLabel = handName(fc, fk)
  wait(0.6)
  if mv > fv then
    say("YOUR " .. mine .. " BEATS HIS " .. S.foxLabel .. ".")
    return award(1)
  end
  if fv > mv then
    say("HIS " .. S.foxLabel .. " BEATS YOUR " .. mine .. ".")
    return award(2)
  end
  local half = math.floor(S.pot / 2)
  S.chips[1] = S.chips[1] + half
  S.chips[2] = S.chips[2] + S.pot - half
  say(S.pot % 2 == 1 and "A TIE. THE FOX POCKETS THE ODD CHIP." or "A DEAD TIE. YOU SPLIT THE POT.")
  S.pot = 0
  banner("SPLIT POT", "sun")
  sfx.play("place")
  wait(1.4)
end

local function playHand()
  S.hand = S.hand + 1
  S.first = S.hand % 2 == 1 and 1 or 2
  S.deck = newDeck()
  S.wild = love.math.random(1, 13)
  S.mine, S.his, S.shown = {}, {}, {}
  S.toss, S.foxToss, S.foxLabel, S.tell = nil, nil, nil, nil
  S.cheated = false
  S.foxCheats = love.math.random() < 0.25
  S.bluff = love.math.random() < 0.15
  S.stage = "ANTE"
  pay(1, 1)
  pay(2, 1)
  say("HAND " .. S.hand .. ". ANTE UP, ONE CHIP EACH.")
  sfx.play("dice")
  wait(0.6)
  S.stage = "DEALING"
  for i = 1, 5 do
    S.mine[i] = table.remove(S.deck)
    sfx.play("card")
    wait(0.07)
    S.his[i] = table.remove(S.deck)
    sfx.play("card", 0.9)
    wait(0.07)
  end
  banner(PLURAL[S.wild] .. " ARE WILD", "pink")
  say("ANY " .. NAME[S.wild] .. " PLAYS AS ANY CARD.")
  sfx.play("merge")
  wait(1.4)
  local folder = bettingRound("BETTING")
  if folder then return award(3 - folder) end
  S.stage = "THE DRAW"
  playerDraw()
  foxDraw()
  folder = bettingRound("LAST BETS")
  if folder then return award(3 - folder) end
  showdown()
end

local function finish()
  local win = S.chips[2] == 0
  S.stage = "GAME OVER"
  say(win and "THE FOX TURNS OUT HIS EMPTY POCKETS." or "THE FOX STACKS YOUR CHIPS. \"AGAIN?\"")
  if win then fx.burst(W / 2, FOX_Y, "sun", 30, 120, 200) end
  wait(1.8)
  if win then stats.wins = stats.wins + 1 end
  save.store("showdown", stats)
  app.gameOver({
    title = win and "FOX IS BROKE" or "CLEANED OUT",
    win = win,
    lines = { "HANDS " .. S.hand, "BIGGEST POT " .. S.biggest, "FOXES CAUGHT " .. S.caught },
  })
end

local function match()
  say("THE FOX SHUFFLES. \"PLAY NICE NOW.\"")
  wait(1.0)
  while true do
    playHand()
    if S.chips[1] == 0 or S.chips[2] == 0 then break end
    ask("next")
  end
  finish()
end

function G:load()
  cardSheet = sprites.sheet("cards")
  local m = cardSheet.meta
  assert(m.w == CW and m.h == CH, "cards.png is " .. m.w .. "x" .. m.h .. ", game expects " .. CW .. "x" .. CH)
  faces = {}
  for s = 1, 4 do
    faces[s] = {}
    for r = 1, 13 do faces[s][r] = sprites.quad(cardSheet, (r - 1) * CW, (s - 1) * CH, CW, CH) end
  end
  back = sprites.quad(cardSheet, m.back.x, m.back.y, CW, CH)
  gen = sprites.sheet("generals")
  assert(gen.meta.size == 24, "generals portraits must be 24px")
  foxQ = sprites.quad(gen, gen.meta.size, 0, gen.meta.size, gen.meta.size)
  monkey = sprites.sheet("monkey")
  local sm = monkey.meta.small
  assert(sm.size == 24, "monkey small sprite must be 24px")
  monkeyQ = sprites.quad(monkey, sm.x, sm.y, sm.size, sm.size)
  stats = save.load("showdown")
  if stats.matches == nil then stats = { matches = 0, wins = 0, biggest = 0, caught = 0 } end
end

function G:best()
  if stats.matches == 0 then return nil end
  return "WINS " .. stats.wins .. " OF " .. stats.matches .. "   CAUGHT " .. stats.caught
end

function G:start()
  S = {
    chips = { START, START }, pot = 0, hand = 0, first = 1, phase = "busy", stage = "", log = "",
    mine = {}, his = {}, shown = {}, wild = love.math.random(1, 13), cur = 1,
    sleeveUsed = false, twitch = 0, biggest = 0, caught = 0,
    ctMe = juice.counter(START), ctFox = juice.counter(START), ctPot = juice.counter(0), lifts = {},
  }
  for i = 1, 5 do S.lifts[i] = juice.spring(0, 260, 13) end
  stats.matches = stats.matches + 1
  save.store("showdown", stats)
  S.co = coroutine.create(match)
  S.wait = 0.4
end

function G:update(dt)
  if S.banner then
    S.banner.t = S.banner.t + dt
    if S.banner.t > BANNER then S.banner = nil end
  end
  S.twitch = math.max(0, S.twitch - dt)
  if S.coin then S.coin.t = S.coin.t + dt end
  S.ctMe:update(dt, S.chips[1])
  S.ctFox:update(dt, S.chips[2])
  S.ctPot:update(dt, S.pot)
  local picking = S.phase == "draw" or S.phase == "sleeve"
  for i, sp in ipairs(S.lifts) do
    sp.target = picking and i == S.cur and 7 or 0
    sp:update(dt)
  end
  if S.co and S.wait then
    S.wait = S.wait - dt
    if S.wait <= 0 then step() end
  end
end

local function drawAction(a)
  if a == "left" or a == "right" then
    S.cur = (S.cur - 1 + (a == "left" and -1 or 1)) % 5 + 1
    sfx.play("move")
  elseif a == "a" then
    S.toss[S.cur] = not S.toss[S.cur]
    sfx.play("card")
  elseif a == "x" then
    sfx.play("select")
    step()
  elseif a == "y" then
    if S.sleeveUsed then return sfx.play("error") end
    S.sleeveUsed = true
    S.sleeveCard = table.remove(S.deck)
    S.phase = "sleeve"
    sfx.play("card")
    say("YOU SLIP A HAND UP YOUR SLEEVE...")
  end
end

local function sleeveAction(a)
  if a == "a" then
    S.mine[S.cur] = S.sleeveCard
    S.toss[S.cur] = false
    S.sleeveCard = nil
    S.phase = "draw"
    sfx.play("pop")
    fx.burst(cardX(S.cur) + CW / 2, MY_Y + CH / 2, "sun", 10, 50, 100)
    say(pick(LINES.sleeve))
  elseif a == "b" then
    S.sleeveCard = nil
    S.phase = "draw"
    sfx.play("back")
    say("YOU LEAVE IT UP THERE. NERVES?")
  end
end

function G:action(a)
  local ph = S.phase
  if ph == "bet" then
    if a == "up" then
      S.betSel = (S.betSel - 2) % 3 + 1
      sfx.play("move")
    elseif a == "down" then
      S.betSel = S.betSel % 3 + 1
      sfx.play("move")
    elseif a == "a" then
      local it = betItems()[S.betSel]
      if not it.ok then return sfx.play("error") end
      sfx.play("select")
      step(it.id)
    end
  elseif ph == "draw" then
    drawAction(a)
  elseif ph == "sleeve" then
    sleeveAction(a)
  elseif ph == "accuse" then
    if a == "a" then
      sfx.play("select")
      step(false)
    elseif a == "x" then
      step(true)
    end
  elseif ph == "double" then
    if a == "a" then
      sfx.play("select")
      step(true)
    elseif a == "b" then
      sfx.play("back")
      step(false)
    end
  elseif ph == "next" and a == "a" then
    sfx.play("select")
    step()
  end
end

local function chipStack(x, y, n, c)
  for i = 0, n - 1 do
    local cy = y - i * 3
    retro.rect(x, cy, 10, 3, "black", 0.6)
    retro.rect(x, cy - 1, 10, 3, c)
    retro.rect(x + 4, cy - 1, 2, 3, "white", 0.8)
  end
end

local function portrait(sheet, q, x, y, color, dark)
  retro.rect(x - 1, y - 1, 26, 26, "black")
  retro.rect(x, y, 24, 24, color)
  retro.rect(x, y + 18, 24, 6, dark)
  sprites.draw(sheet, q, x, y)
end

-- o: lift, tx, ty, r passed through to juice.card.
local function card(c, x, y, up, wild, o)
  o = o or {}
  c.seed = c.seed or love.math.random() * 10
  local t = love.timer.getTime()
  juice.card(cardSheet.image, up and faces[c.s][c.r] or back, x + CW / 2, y + CH / 2, {
    seed = c.seed, lift = o.lift, tx = o.tx, ty = o.ty, r = o.r, glint = up and wild,
    decorate = up and wild and function()
      retro.frame(-1, -1, CW + 2, CH + 2, "purple")
      retro.rect(CW - 10, 1, 9, 9, "purple")
      juice.text("W", CW - 5.5, 5.5, { c = "sun", r = math.sin(t * 4 + c.seed) * 0.25 })
    end or nil,
  })
end

local function lamp(x, t)
  local f = 0.85 + 0.15 * math.sin(t * 11 + x) * math.sin(t * 2.3)
  retro.circle(x, 18, 36, "sun", 0.05 * f)
  retro.circle(x, 18, 20, "sun", 0.07 * f)
  retro.dither(x - 26, 12, 52, 30, "sun", 0.1 * f)
  retro.rect(x, 0, 1, 9, "black")
  retro.rect(x - 5, 9, 11, 3, "wine")
  retro.rect(x - 8, 12, 17, 3, "wine")
  retro.rect(x - 8, 14, 17, 1, "plum")
  retro.rect(x - 2, 15, 5, 2, "sun")
  retro.rect(x - 1, 17, 3, 1, "white", f)
end

local function backdrop()
  local t = love.timer.getTime()
  retro.rect(0, 0, W, H, WALL)
  for x = 0, W, 18 do retro.rect(x, 0, 1, 60, PLANK) end
  for i = 0, 17 do
    retro.rect(i * 18 + 4 + (i * 7) % 9, 6 + (i * 23) % 50, 5 + i % 4, 1, "brown", 0.35)
  end
  retro.rect(0, 60, W, 4, "bark")
  retro.rect(0, 60, W, 1, "brown")
  retro.rect(0, 64, W, 1, "black", 0.6)
  for x = 9, W, 18 do retro.rect(x, 65, 1, H - 65, PLANK) end
  lamp(70, t)
  lamp(250, t)
  retro.color(RIM)
  love.graphics.ellipse("fill", W / 2, 156, 190, 108, 72)
  retro.color(FELT)
  love.graphics.ellipse("fill", W / 2, 158, 182, 100, 72)
  retro.color(FELT_HI)
  love.graphics.ellipse("fill", W / 2, 150, 120, 60, 64)
  ambient.clouds(3, 14, 70, 3, "silver", "slate", 0.07, 5)
end

local function drawFox()
  local jx = (S.twitch > 0 and math.floor(love.timer.getTime() * 30) % 2 == 0) and 1 or 0
  portrait(gen, foxQ, FOX_X + jx, 3, "sky", "blue")
  if S.tell then
    retro.rect(FOX_X + 22, 0, 7, 9, "white")
    retro.text("!", FOX_X + 23, 1, { c = "red" })
  end
  retro.text("RED FOX", FOX_X - 6, 6, { align = "right", c = "coral", shadow = true })
  retro.text("CARD SHARP", FOX_X - 6, 16, { align = "right", c = "silver", shadow = true })
  local fc = S.ctFox:text()
  juice.text(fc, FOX_X + 34 + retro.width(fc, 2) / 2, 11, { s = 2 * S.ctFox:scale(), r = (S.ctFox:scale() - 1) * 0.5, c = "sun", shadow = true })
  retro.text("CHIPS", FOX_X + 34, 19, { c = "silver", shadow = true })
  for i, c in ipairs(S.his) do
    local y = FOX_Y + ((S.foxToss and S.foxToss[i]) and 6 or 0)
    card(c, cardX(i), y, S.shown[i], c.r == S.wild)
    if S.foxToss and S.foxToss[i] then retro.rect(cardX(i), y, CW, CH, "black", 0.45) end
  end
  if S.foxLabel then
    retro.rect(X0, FOX_Y + CH - 11, cardX(5) + CW - X0, 11, "black", 0.75)
    retro.text(S.foxLabel, W / 2, FOX_Y + CH - 9, { align = "center", c = "sun" })
  end
end

local function drawPanel()
  local x, y, w = 244, 89, 70
  retro.panel(x, y, w, 40, "night")
  if S.phase == "bet" then
    local blink = math.floor(love.timer.getTime() * 3) % 2 == 0
    for i, it in ipairs(betItems()) do
      local ry = y + 5 + (i - 1) * 11
      local on = i == S.betSel
      if on then retro.rect(x + 2, ry - 2, w - 4, 11, "wine") end
      if on and blink then retro.text(">", x + 4, ry, { c = "sun" }) end
      retro.text(it.label, x + 12, ry, { c = not it.ok and "slate" or on and "white" or "silver" })
    end
    return
  end
  local lines
  if S.phase == "double" then
    lines = { "DOUBLE", "OR NOTHING", "ON " .. S.offer }
  elseif S.phase == "accuse" then
    lines = { "SHOWDOWN", "X: ACCUSE", "A: SHOW" }
  else
    lines = { "HAND " .. S.hand, S.stage, S.bet and ("RAISES " .. S.bet.raises .. "/2") or "" }
  end
  for i, l in ipairs(lines) do
    retro.text(l, x + w / 2, y + 6 + (i - 1) * 11, { align = "center", c = i == 1 and "sun" or "cream" })
  end
end

local function drawMiddle()
  retro.panel(8, 89, 66, 40, "wood")
  retro.rect(12, 92, 2, 2, "bark")
  retro.rect(68, 92, 2, 2, "bark")
  retro.text("WILD", 41, 94, { align = "center", c = "sun", shadow = "bark" })
  retro.text(LABEL[S.wild], 41, 105, { s = 3, align = "center", c = "cream", shadow = "bark" })
  local n = math.min(S.pot, 24)
  local t = love.timer.getTime()
  for k = 1, 3 do
    local hop = math.floor(math.max(0, (S.ctPot:scale() - 1) * 12) * math.abs(math.sin(t * 9 + k)))
    chipStack(W / 2 - 17 + (k - 1) * 12, 112 - hop, math.max(0, math.min(8, n - (k - 1) * 8)), POT_COLORS[k])
  end
  juice.text("POT " .. S.ctPot:text(), W / 2, 122, { s = S.ctPot:scale(), c = "cream", shadow = true, glint = S.pot >= 10 and 4 or nil })
  drawPanel()
end

local function drawPlayer()
  portrait(monkey, monkeyQ, 16, 140, "red", "wine")
  retro.text(settings.player:sub(1, 9), 28, 168, { align = "center", c = "cream", shadow = true })
  juice.text(S.ctMe:text(), 28, 185, { s = 2 * S.ctMe:scale(), r = (S.ctMe:scale() - 1) * 0.5, c = "sun", shadow = true })
  retro.text("CHIPS", 28, 194, { align = "center", c = "silver", shadow = true })

  local sx = 284
  retro.rect(sx, 142, 14, 19, S.sleeveUsed and "steel" or "cream")
  retro.frame(sx, 142, 14, 19, "bark")
  retro.text(S.sleeveUsed and "-" or "?", sx + 7, 148, { align = "center", c = S.sleeveUsed and "slate" or "red" })
  retro.text("SLEEVE", sx + 7, 166, { align = "center", c = S.sleeveUsed and "slate" or "cream", shadow = true })
  retro.text(S.sleeveUsed and "USED" or "READY", sx + 7, 176, { align = "center", c = S.sleeveUsed and "slate" or "lime", shadow = true })

  local picking = S.phase == "draw" or S.phase == "sleeve"
  local blink = math.floor(love.timer.getTime() * 4) % 2 == 0
  for i, c in ipairs(S.mine) do
    local x, y = cardX(i), MY_Y
    local sel = picking and i == S.cur
    local lift = S.lifts[i].x
    local tossed = S.toss and S.toss[i]
    card(c, x, y + (tossed and 5 or 0), true, c.r == S.wild, {
      lift = lift, ty = tossed and 1 or (sel and -0.6 or 0), tx = sel and math.sin(love.timer.getTime() * 3) * 0.8 or 0,
    })
    if tossed then retro.rect(x, y + 5 - lift, CW, CH, "black", 0.45) end
    if sel then
      local fc = blink and "sun" or "gold"
      retro.frame(x - 2, y - 2 - lift, CW + 4, CH + 4, fc)
    end
  end
  if S.toss then
    for i = 1, 5 do
      local t = S.toss[i]
      retro.text(t and "DISCARD" or "HOLD", cardX(i) + CW / 2, TAG_Y, { align = "center", c = t and "coral" or "lime", shadow = true })
    end
  elseif #S.mine == 5 then
    local _, cat, ks = evaluate(S.mine, S.wild)
    retro.text("YOU HOLD " .. handName(cat, ks), W / 2, TAG_Y, { align = "center", c = "cream", shadow = true })
  end
end

local function hints()
  local ph = S.phase
  if ph == "bet" then return { { "^~", "CHOOSE" }, { "A", "OK" } } end
  if ph == "draw" then
    local h = { { "<>", "PICK" }, { "A", S.toss[S.cur] and "HOLD" or "DISCARD" }, { "X", "DRAW" } }
    if not S.sleeveUsed then h[4] = { "Y", "SLEEVE" } end
    return h
  end
  if ph == "sleeve" then return { { "A", "SWAP IT IN" }, { "B", "LEAVE IT" } } end
  if ph == "accuse" then return { { "A", "SHOWDOWN" }, { "X", "ACCUSE!" } } end
  if ph == "double" then return { { "A", "FLIP" }, { "B", "TAKE IT" } } end
  if ph == "next" then return { { "A", "NEXT HAND" } } end
end

local function drawCoin()
  local c = S.coin
  if c.res == nil then
    local cy = 104 - math.abs(math.sin(c.t * 5)) * 10
    local w = math.max(1, math.abs(math.cos(c.t * 14)) * 12)
    retro.color("bark")
    love.graphics.ellipse("fill", W / 2, cy + 1, w + 1, 13, 24)
    retro.color("gold")
    love.graphics.ellipse("fill", W / 2, cy, w, 12, 24)
    retro.color("sun")
    love.graphics.ellipse("fill", W / 2, cy, w * 0.6, 8, 24)
    return
  end
  retro.circle(W / 2, 105, 13, "bark")
  retro.circle(W / 2, 104, 12, "gold")
  retro.circle(W / 2, 104, 9, "sun")
  retro.text(c.res and "H" or "T", W / 2 + 1, 97, { s = 2, align = "center", c = "bark" })
end

local function drawSleeve()
  local x, y = 92, 82
  retro.panel(x, y, 136, 60, "paper")
  retro.text("UP YOUR", x + 8, y + 8, { c = "bark" })
  retro.text("SLEEVE...", x + 8, y + 18, { c = "bark" })
  retro.text("SWAP IT FOR", x + 8, y + 34, { c = "night" })
  retro.text("CARD " .. S.cur .. "?", x + 8, y + 44, { c = "night" })
  card(S.sleeveCard, x + 136 - CW - 6, y + 4, true, S.sleeveCard.r == S.wild)
end

function G:draw()
  backdrop()
  drawFox()
  drawMiddle()
  drawPlayer()
  retro.rect(0, LOG_Y - 2, W, 11, "black", 0.55)
  retro.text(S.log, W / 2, LOG_Y, { align = "center", c = "cream" })
  local h = hints()
  if h then ui.hints(h, W / 2, HINT_Y, "center") end
  if S.phase == "sleeve" then drawSleeve() end
  if S.coin then drawCoin() end
  if S.banner then
    local a = math.min(1, (BANNER - S.banner.t) * 4)
    local slide = (1 - math.min(1, S.banner.t * 6)) * -W
    retro.rect(slide, 96, W, 26, "black", 0.65 * a)
    retro.rect(slide, 96, W, 1, S.banner.c, 0.6 * a)
    retro.rect(slide, 121, W, 1, S.banner.c, 0.6 * a)
    juice.wave(S.banner.text, W / 2 + slide, 101, { s = 2 * (1 + juice.punch(S.banner.t, 0.25, 18, 7)), c = S.banner.c, shadow = true, a = a, amp = 2, rot = 0.07, glint = 5 })
  end
end

function G:drawTitle()
  backdrop()
  retro.panel(10, 8, 34, 44, "paper")
  portrait(gen, foxQ, 15, 13, "sky", "blue")
  retro.rect(15, 41, 24, 1, "bark")
  retro.rect(18, 45, 18, 1, "bark")
  for i, r in ipairs({ 10, 11, 12, 13, 1 }) do
    local x, y = 2 + (i - 1) * 5, 174 + math.abs(i - 3) * 3
    retro.rect(x + 2, y + 2, CW, CH, "black", 0.35)
    sprites.draw(cardSheet, faces[4][r], x, y)
  end
  retro.rect(275, 155, CW, CH, "black", 0.35)
  sprites.draw(cardSheet, back, 272, 152)
  chipStack(266, 226, 7, "red")
  chipStack(279, 226, 10, "sky")
  chipStack(292, 226, 5, "sun")
  chipStack(305, 226, 3, "red")
end

return G
