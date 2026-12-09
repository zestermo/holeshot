local save = require("lib.save")
local P = require("gridiron.players")
local T = require("gridiron.teams")
local L = require("gridiron.league")
local D = require("gridiron.drive")

-- The franchise game above the matches: weeks, playoffs, awards, money, and the offseason.
-- Everything here works on the career table C and draws nothing.
local K = {}
local floor, min, max = math.floor, math.min, math.max

K.QUARTERS = { 60, 120, 180, 300 }
K.ROUNDS = { "WILD CARD", "DIVISION ROUND", "CONFERENCE FINAL", "THE GRAND FINAL" }
K.FOCUS = {
  { name = "OFFENCE DRILLS", note = "Your offence learns faster this week." },
  { name = "DEFENCE DRILLS", note = "Your defence learns faster this week." },
  { name = "REST AND RECOVER", note = "The hurt heal a week sooner. Fewer get hurt." },
  { name = "FILM STUDY", note = "Their offence loses a step against you this week." },
}
-- name, what a level buys. Every facility runs from level 1 to 5.
K.FACILITIES = {
  { id = "stadium", name = "STADIUM", note = "8,000 more seats a level, better turf and lights." },
  { id = "medical", name = "MEDICAL", note = "Injuries heal faster." },
  { id = "scouting", name = "SCOUTING", note = "Truer grades on draft prospects." },
  { id = "training", name = "TRAINING", note = "Young players develop faster." },
  { id = "locker", name = "LOCKER ROOM", note = "Morale holds up through bad weeks." },
  { id = "offices", name = "OFFICES", note = "Bigger sponsorship deals." },
  { id = "shop", name = "TEAM SHOP", note = "More income from shirts and hats." },
}
K.UPGRADE = { 4000, 9000, 18000, 32000 }

local function slotName(slot)
  return "gridiron_slot" .. slot
end

function K.matchKey(slot)
  return "gridiron_match" .. slot
end

-- o: seed, coach, team, qi, di, slot.
function K.new(o)
  local C = L.new(o)
  C.slot = o.slot
  C.dyn, C.dynOn, C.form = 0, true, {}
  C.focus, C.price, C.assist = 1, 60, true
  C.fav, C.evSeen = {}, {}
  for tid = 1, 32 do
    local t = C.teams[tid]
    t.fac = { stadium = min(4, 1 + floor(T[tid].market / 2)), medical = 1, scouting = 1, training = 1, locker = 1, offices = 1, shop = 1 }
    t.cash = 6000 + T[tid].market * 1500
  end
  C.ledger = { gate = 0, merch = 0, sponsor = 0, league = 0, staff = 0, ops = 0, upgrades = 0, events = 0 }
  C.hist.past = K.oldFinals(C.seed, C.year)
  return C
end

-- The league's story before the coach arrived: twelve Grand Finals, drawn from their own dice so the
-- career's own random stream is left alone. Bigger clubs have won a little more often.
function K.oldFinals(seed, year)
  local g = love.math.newRandomGenerator(seed + 7919)
  local list = {}
  local function club(conf, not_)
    while true do
      local tid = (conf - 1) * 16 + g:random(16)
      if tid ~= not_ and g:random() < 0.35 + T[tid].market * 0.13 then return tid end
    end
  end
  for y = year - 12, year - 1 do
    local a, b = club(1), club(2)
    if g:random() < 0.5 then a, b = b, a end
    local lose = g:random(1, 4) * 7 - g:random(0, 1) * 4 + g:random(0, 1) * 3
    local win = lose + ({ 1, 3, 3, 4, 7, 7, 10, 14, 17 })[g:random(9)]
    list[#list + 1] = { year = y, champ = a, runner = b, score = win .. "-" .. lose }
  end
  return list
end

-- Saves the career and a short description of it, so the slot list never has to read a whole career.
function K.save(C)
  L.detach(C)
  save.store(slotName(C.slot), C)
  local r = save.load("gridiron")
  local t = C.teams[C.team]
  r.last = C.slot
  r["s" .. C.slot] = {
    coach = C.coach, team = C.team, year = C.year, week = C.week, phase = C.phase, record = L.record(t),
    titles = #(C.hist.titles or {}), name = C.club and C.club.name, logo = C.club and C.club.logo,
  }
  save.store("gridiron", r)
end

-- Fills in whatever a career saved by an older build does not have yet.
function K.migrate(C)
  C.v = C.v or 1
  C.fav = C.fav or {}
  C.evSeen = C.evSeen or {}
  C.form = C.form or {}
  C.news = C.news or {}
  C.hist = C.hist or { seasons = {}, museum = {} }
  C.hist.seasons, C.hist.museum = C.hist.seasons or {}, C.hist.museum or {}
  C.hist.past = C.hist.past or K.oldFinals(C.seed or 1, (C.year or 2027) - #C.hist.seasons)
  if C.dynOn == nil then C.dynOn = true end
  C.dyn, C.focus, C.price = C.dyn or 0, C.focus or 1, C.price or 60
  C.ledger = C.ledger or { gate = 0, merch = 0, sponsor = 0, league = 0, staff = 0, ops = 0, upgrades = 0, events = 0 }
  return C
end

-- A career that cannot be read, or that points at things which are not there, is reported as nil.
function K.load(slot)
  if not save.exists(slotName(slot)) then return nil end
  local ok, C = pcall(save.load, slotName(slot))
  if not ok or type(C) ~= "table" or type(C.players) ~= "table" or type(C.teams) ~= "table" then return nil end
  if not C.teams[C.team or 0] or #C.teams ~= 32 or not C.phase then return nil end
  for _, p in ipairs(C.players) do
    if type(p) ~= "table" or (not p.gone and (not p.r or not p.pos)) then return nil end
  end
  K.migrate(C)
  L.attach(C)
  return C
end

function K.delete(slot)
  save.remove(slotName(slot))
  save.remove(K.matchKey(slot))
  local r = save.load("gridiron")
  r["s" .. slot] = nil
  if r.last == slot then r.last = nil end
  save.store("gridiron", r)
end

function K.peek(slot)
  if not save.exists(slotName(slot)) then return nil end
  return save.load("gridiron")["s" .. slot] or { coach = "COACH", team = 1, year = 0, week = 1, phase = "reg", record = "", titles = 0 }
end

function K.lastSlot()
  local r = save.load("gridiron")
  if r.last and save.exists(slotName(r.last)) then return r.last end
  return nil
end

-- Puts the coach in charge of a club. Called once, right after K.new.
function K.take(C, tid)
  C.team = tid
  C.news = {}
  L.news(C, "WELCOME TO " .. T[tid].city .. ", COACH " .. C.coach .. ".")
end

-- ---------------------------------------------------------------- the fantasy draft
-- An optional start: every rostered player goes into one pool and the 32 clubs pick in a snake order until each
-- has a full, legal roster (the same eleven position counts as always). Nothing else may run while C.fan is set.

local POOL = -9
local POSITION_VALUE = { QB = 5, WR = 1, OL = 1, DL = 1, CB = 1, RB = 0, LB = 0, S = 0, TE = -1, K = -14, P = -16 }

function K.fantasyStart(C)
  local g = L.g
  local pool = {}
  for _, p in ipairs(C.players) do
    if not p.gone and p.team > 0 then
      pool[#pool + 1] = p.id
      p.team = POOL
    end
  end
  table.sort(pool, function(a, b)
    local oa, ob = P.overall(C.players[a]), P.overall(C.players[b])
    if oa ~= ob then return oa > ob end
    return a < b
  end)
  local order, need = {}, {}
  for i = 1, 32 do order[i] = i end
  for i = 32, 2, -1 do
    local j = g:random(i)
    order[i], order[j] = order[j], order[i]
  end
  for tid = 1, 32 do
    need[tid] = {}
    for _, pos in ipairs(P.ORDER) do need[tid][pos] = P.ROSTER[pos] end
  end
  C.fan = { pool = pool, order = order, n = 1, need = need, total = #pool, log = {} }
end

-- Whose pick it is, the round, and the pick within the round. nil when the draft is over.
function K.fantasyTurn(C)
  local f = C.fan
  if f.n > f.total then return nil end
  local round, i = floor((f.n - 1) / 32), (f.n - 1) % 32 + 1
  if round % 2 == 1 then i = 33 - i end
  return f.order[i], round + 1, (f.n - 1) % 32 + 1
end

function K.fantasyNeeds(C, tid, pos)
  return C.fan.need[tid][pos] or 0
end

function K.fantasyTake(C, tid, id)
  local f, p = C.fan, C.players[id]
  if (f.need[tid][p.pos] or 0) <= 0 then return false end
  for i, v in ipairs(f.pool) do
    if v == id then
      table.remove(f.pool, i)
      break
    end
  end
  p.team = tid
  f.need[tid][p.pos] = f.need[tid][p.pos] - 1
  f.log[#f.log + 1] = { n = f.n, tid = tid, id = id }
  if #f.log > 40 then table.remove(f.log, 1) end
  f.n = f.n + 1
  return true
end

-- The club's own choice: the best man on the board at a position it still needs, starters before reserves.
function K.fantasyBest(C, tid)
  local f = C.fan
  local need = f.need[tid]
  local top, ts, seen = nil, -1e9, 0
  for _, id in ipairs(f.pool) do
    local p = C.players[id]
    local n = need[p.pos] or 0
    if n > 0 then
      local starter = n > P.ROSTER[p.pos] - P.START[p.pos]
      local s = P.overall(p) + (starter and 7 or 0) + POSITION_VALUE[p.pos] - max(0, p.age - 30) * 0.8
      if s > ts then top, ts = id, s end
      seen = seen + 1
      if seen >= 70 then break end
    end
  end
  return top
end

-- Lets the other clubs pick until it is the coach's turn (or, with all set, to the end). Returns picks made.
function K.fantasyRun(C, all)
  local n = 0
  while true do
    local tid = K.fantasyTurn(C)
    if not tid or (tid == C.team and not all) then break end
    K.fantasyTake(C, tid, K.fantasyBest(C, tid))
    n = n + 1
  end
  return n
end

-- Ends the draft: any club over the cap has its wages trimmed to fit, since nobody signed for these squads.
function K.fantasyFinish(C)
  assert(not K.fantasyTurn(C), "The fantasy draft is not finished")
  for tid = 1, 32 do
    local pay = L.payroll(C, tid)
    if pay > L.CAP * 0.97 then
      local k = L.CAP * 0.97 / pay
      for _, p in ipairs(L.roster(C, tid)) do p.sal = max(1, floor(p.sal * k)) end
    end
  end
  C.fan = nil
  L.news(C, "THE FANTASY DRAFT IS DONE. EVERY CLUB STARTS FROM SCRATCH.")
end

-- ---------------------------------------------------------------- games

local function merge(C, box)
  for id, b in pairs(box) do
    local p = C.players[id]
    if p and not p.gone then
      p.st = p.st or {}
      for k, v in pairs(b) do p.st[k] = (p.st[k] or 0) + v end
    end
  end
end

local function played(C, side)
  for _, pos in ipairs(P.ORDER) do
    for _, p in ipairs(side.lu[pos]) do
      p.st = p.st or {}
      p.st.gp = (p.st.gp or 0) + 1
      p.xp = min(100, (p.xp or 0) + 3.2)
    end
  end
end

local function hurt(C, side, g, mine)
  local t = C.teams[side.tid]
  local rate = 1
  if mine and C.focus == 3 then rate = 0.7 end
  for _, e in ipairs(D.injuries(side, g, rate)) do
    local p, weeks = e[1], e[2]
    weeks = max(1, weeks - floor((t.fac.medical - 1) / 2))
    p.inj, p.hurtYear = weeks, true
    if side.tid == C.team then
      L.news(C, P.short(p) .. " (" .. p.pos .. ") IS HURT. OUT " .. weeks .. (weeks == 1 and " WEEK." or " WEEKS."))
    end
  end
end

-- Books a result that the drive model or a played match produced. res: hs, as, box.
-- The old enemies. C.hist.rivals[k] goes with T.TROPHIES[k]: holder (the club that has the trophy), heat (how
-- much the game means, 10 to 100: close games, overtime and playoff meetings stoke it and a year lets it cool),
-- wa and wb (games each club has won in this career) and year (when the trophy last changed hands or was kept).
-- Returns the record, k and the T.TROPHIES row for a club's rivalry.
function K.rivalry(C, tid)
  local h = C.hist
  if not h.rivals then
    h.rivals = {}
    local g = love.math.newRandomGenerator((C.seed or 1) + 4273)
    for k, row in ipairs(T.TROPHIES) do
      h.rivals[k] = { holder = g:random(2) == 1 and row.a or row.b, heat = 30 + g:random(0, 30), wa = 0, wb = 0 }
    end
  end
  local k = T[tid].trophy
  return h.rivals[k], k, T.TROPHIES[k]
end

-- Books a game between old enemies: the winner takes the trophy home. gm.trophy says what happened to it.
local function rivalGame(C, gm, playoff)
  local k = T.trophyFor(gm.h, gm.a)
  if not k then return end
  local r, _, row = K.rivalry(C, gm.h)
  local margin = math.abs(gm.hs - gm.as)
  -- Close games stoke it, a rout lets the air out, and a season apart cools it (K.startSeason).
  r.heat = max(10, min(100, r.heat + (margin <= 7 and 7 or (margin >= 17 and -2 or 1)) + (gm.ot and 5 or 0) + (playoff and 18 or 0)))
  if gm.hs == gm.as then return end
  local won = gm.hs > gm.as and gm.h or gm.a
  if won == row.a then r.wa = r.wa + 1 else r.wb = r.wb + 1 end
  local moved = r.holder ~= won
  r.holder, r.year = won, C.year
  gm.trophy = { k = k, to = won, moved = moved }
  if gm.h == C.team or gm.a == C.team then
    -- It matters to the town and to the dressing room, and more the hotter the rivalry.
    local t = C.teams[C.team]
    local k2 = 1 + r.heat / 100
    local mine = won == C.team
    t.fans = max(10, min(100, t.fans + (mine and 1.5 or -1) * k2))
    for _, p in ipairs(L.roster(C, C.team)) do p.mor = max(5, min(99, p.mor + (mine and 3 or -2))) end
    local other = T[C.team].rival
    if mine then
      L.news(C, row.name .. (moved and " COMES HOME. " or " STAYS PUT. ") .. T[C.team].city .. " BEAT " .. T[other].city .. ".")
    else
      L.news(C, row.name .. (moved and " IS GONE. " or " STAYS AWAY. ") .. T[other].city .. " HAVE IT.")
    end
  elseif moved and r.heat >= 50 then
    L.news(C, row.name .. " GOES TO " .. T[won].city .. ".")
  end
end

function K.book(C, gm, res, home, away, g, playoff)
  merge(C, res.box)
  played(C, home)
  played(C, away)
  L.book(C, gm, res.hs, res.as, playoff)
  hurt(C, home, g, home.tid == C.team)
  hurt(C, away, g, away.tid == C.team)
  gm.ot = res.ot or nil
  rivalGame(C, gm, playoff)
end

function K.qlen(C)
  return K.QUARTERS[C.qi]
end

-- Simulates one game of the current week or playoff round.
function K.simGame(C, gm, index, playoff)
  local g = L.gameRng(C, C.week, index)
  local home, away = D.side(L, C, gm.h), D.side(L, C, gm.a)
  local res = D.game(home, away, g, { qlen = K.qlen(C), playoff = playoff })
  K.book(C, gm, res, home, away, g, playoff)
  return res
end

-- The games of the current week (regular season) or round (playoffs).
function K.games(C)
  if C.phase == "post" then return C.post.games end
  return C.sched[C.week] or {}
end

function K.myGame(C)
  for i, gm in ipairs(K.games(C)) do
    if gm.h == C.team or gm.a == C.team then return gm, gm.h == C.team, i end
  end
end

function K.simRest(C)
  for i, gm in ipairs(K.games(C)) do
    if not gm.hs then K.simGame(C, gm, i, C.phase == "post") end
  end
end

-- ---------------------------------------------------------------- money

function K.capacity(t)
  return 40000 + t.fac.stadium * 8000
end

-- What a home game brings in. Returns attendance and gate in thousands of dollars.
function K.gate(C, tid)
  local t = C.teams[tid]
  local price = tid == C.team and C.price or 60
  local fill = 0.5 + t.fans / 220 + (L.pct(t) - 0.5) * 0.35 - (price - 60) / 180
  if t.w + t.l + t.t == 0 then fill = fill + 0.05 end
  local att = floor(K.capacity(t) * max(0.25, min(1, fill)))
  return att, floor(att * price / 1000)
end

local function weeklyMoney(C, tid, homeGame)
  local t = C.teams[tid]
  local mine = tid == C.team
  local gate = 0
  if homeGame then
    local _, g = K.gate(C, tid)
    gate = g
  end
  -- Fan favourites sell shirts: up to three of them lift the shop's takings.
  local idols = 0
  for _, p in ipairs(L.roster(C, tid)) do
    if P.hasTrait(p, "fan") then idols = idols + 1 end
  end
  local merch = floor(t.fans * (6 + T[tid].market * 2) * (0.8 + t.fac.shop * 0.2) * (1 + min(3, idols) * 0.06))
  local sponsor = floor(220 + T[tid].market * 60 + t.fac.offices * 90)
  local league = 1100
  local levels = 0
  for _, f in ipairs(K.FACILITIES) do levels = levels + t.fac[f.id] end
  local staff = 700 + levels * 120
  local ops = homeGame and (700 + t.fac.stadium * 180) or 150
  t.cash = t.cash + gate + merch + sponsor + league - staff - ops
  if mine then
    local l = C.ledger
    l.gate, l.merch, l.sponsor, l.league = l.gate + gate, l.merch + merch, l.sponsor + sponsor, l.league + league
    l.staff, l.ops = l.staff + staff, l.ops + ops
  end
end

function K.upgradeCost(t, id)
  return K.UPGRADE[t.fac[id]]
end

function K.upgrade(C, id)
  local t = C.teams[C.team]
  local cost = K.upgradeCost(t, id)
  if not cost or t.cash < cost then return false end
  t.cash, t.fac[id] = t.cash - cost, t.fac[id] + 1
  C.ledger.upgrades = C.ledger.upgrades + cost
  return true
end

-- A club deep in the red is bailed out by the league so a career can never be stuck.
local function bailout(C)
  local t = C.teams[C.team]
  if t.cash < -8000 then
    t.cash = 2000
    t.fans = max(10, t.fans - 6)
    L.news(C, "THE LEAGUE COVERS THE CLUB'S DEBTS. THE FANS ARE NOT IMPRESSED.")
  end
end

-- ---------------------------------------------------------------- weeks

local function fansAfter(C, gm)
  for _, tid in ipairs({ gm.h, gm.a }) do
    local t = C.teams[tid]
    local won = (tid == gm.h) == (gm.hs > gm.as) and gm.hs ~= gm.as
    t.fans = max(10, min(100, t.fans + (won and 0.7 or -0.5)))
  end
end

-- Adjusts the hidden difficulty offset from the last five results. Never changes during a match.
local function tuneDifficulty(C, margin)
  table.insert(C.form, margin)
  while #C.form > 5 do table.remove(C.form, 1) end
  if not C.dynOn then
    C.dyn = 0
    return
  end
  if #C.form < 3 then return end
  local s = 0
  for _, v in ipairs(C.form) do s = s + max(-21, min(21, v)) end
  local avg = s / #C.form
  C.dyn = max(-0.1, min(0.1, C.dyn + (avg > 10 and 0.025 or (avg > 4 and 0.01 or (avg < -10 and -0.025 or (avg < -4 and -0.01 or 0))))))
end

local function train(C)
  local focus = C.focus
  local t = C.teams[C.team]
  for _, p in ipairs(L.roster(C, C.team)) do
    local off = p.pos == "QB" or p.pos == "RB" or p.pos == "WR" or p.pos == "TE" or p.pos == "OL"
    local gain = 0.6 + t.fac.training * 0.15
    if (focus == 1 and off) or (focus == 2 and not off and p.pos ~= "K" and p.pos ~= "P") then gain = gain + 1.6 end
    p.xp = min(100, (p.xp or 0) + gain)
    if focus == 3 and p.inj > 1 then p.inj = p.inj - 1 end
  end
end

local function heal(C)
  for _, p in ipairs(C.players) do
    if not p.gone and p.inj > 0 then
      p.inj = p.inj - 1
      if p.inj == 0 and p.team == C.team then L.news(C, P.short(p) .. " (" .. p.pos .. ") IS FIT AGAIN.") end
    end
  end
end

local function morale(C)
  local t = C.teams[C.team]
  local lu = L.lineup(C, C.team)
  local starting = {}
  for _, pos in ipairs(P.ORDER) do
    for _, p in ipairs(lu[pos]) do starting[p] = true end
  end
  local swing = t.strk > 0 and 1.5 or (t.strk < 0 and -1.5 + (t.fac.locker - 1) * 0.3 or 0)
  for _, p in ipairs(L.roster(C, C.team)) do
    local d = swing
    if not starting[p] and P.overall(p) >= 74 and p.inj == 0 then d = d - (P.hasTrait(p, "hothead") and 2.5 or 1) end
    if P.hasTrait(p, "leader") then d = d + 0.5 end
    p.mor = max(5, min(99, p.mor + d + (70 - p.mor) * 0.04))
  end
end

local startPlayoffs

-- Closes the week after every game in it is played: money, healing, training, then the next week or round.
function K.endWeek(C)
  local games = K.games(C)
  local home = {}
  for _, gm in ipairs(games) do
    home[gm.h] = true
    fansAfter(C, gm)
  end
  for tid = 1, 32 do weeklyMoney(C, tid, home[tid]) end
  local mine = K.myGame(C)
  if mine then
    local my, their = mine.h == C.team and mine.hs or mine.as, mine.h == C.team and mine.as or mine.hs
    tuneDifficulty(C, my - their)
  end
  heal(C)
  train(C)
  morale(C)
  bailout(C)
  if C.phase == "reg" then
    C.week = C.week + 1
    if C.week > L.WEEKS then startPlayoffs(C) end
  else
    K.advancePlayoffs(C)
  end
end

-- ---------------------------------------------------------------- playoffs

local function roundGames(C)
  local po = C.post
  local games = {}
  if po.round == 4 then
    local a, b = po.alive[1][1], po.alive[2][1]
    local ta, tb = po.seeds[1][a], po.seeds[2][b]
    if L.above(C, tb, ta) then ta, tb = tb, ta end
    games[1] = { h = ta, a = tb, final = true }
  else
    for conf = 1, 2 do
      local alive = po.alive[conf]
      local list = {}
      for i, s in ipairs(alive) do list[i] = s end
      if po.round == 1 then table.remove(list, 1) end
      while #list >= 2 do
        local hi, lo = table.remove(list, 1), table.remove(list)
        games[#games + 1] = { h = po.seeds[conf][hi], a = po.seeds[conf][lo], conf = conf, hs2 = hi, as2 = lo }
      end
    end
  end
  po.games = games
end

startPlayoffs = function(C)
  C.phase = "post"
  C.post = { round = 1, seeds = { L.seeds(C, 1), L.seeds(C, 2) }, alive = { { 1, 2, 3, 4, 5, 6, 7 }, { 1, 2, 3, 4, 5, 6, 7 } }, out = {} }
  for d = 1, 8 do
    local order = L.division(C, d)
    C.rank[d] = order
    C.teams[order[1]].div1 = (C.teams[order[1]].div1 or 0) + 1
  end
  roundGames(C)
  local seeded = false
  for conf = 1, 2 do
    for i, tid in ipairs(C.post.seeds[conf]) do
      if tid == C.team then
        seeded = true
        L.news(C, "PLAYOFFS! " .. T[tid].city .. " IS THE NUMBER " .. i .. " SEED.")
      end
    end
  end
  if not seeded then L.news(C, "THE SEASON ENDS WITHOUT A PLAYOFF PLACE.") end
end

function K.inPlayoffs(C, tid)
  if not C.post then return false end
  for conf = 1, 2 do
    for _, s in ipairs(C.post.alive[conf]) do
      if C.post.seeds[conf][s] == tid then return true end
    end
  end
  return false
end

function K.advancePlayoffs(C)
  local po = C.post
  if po.round == 4 then
    local gm = po.games[1]
    local champ, runner = gm.hs > gm.as and gm.h or gm.a, gm.hs > gm.as and gm.a or gm.h
    po.champ, po.runner, po.final = champ, runner, { h = gm.h, a = gm.a, hs = gm.hs, as = gm.as }
    po.out[runner] = 4
    K.endSeason(C)
    return
  end
  for conf = 1, 2 do
    local alive = {}
    if po.round == 1 then alive[1] = 1 end
    for _, gm in ipairs(po.games) do
      if gm.conf == conf then
        local homeWon = gm.hs > gm.as
        alive[#alive + 1] = homeWon and gm.hs2 or gm.as2
        po.out[homeWon and gm.a or gm.h] = po.round
      end
    end
    table.sort(alive)
    po.alive[conf] = alive
  end
  po.round = po.round + 1
  C.week = C.week + 1
  roundGames(C)
end

-- ---------------------------------------------------------------- awards and history

local function score(p, kind)
  local s = p.st or {}
  if kind == "off" then
    return (s.py or 0) * 0.04 + (s.pt or 0) * 4 - (s.pi or 0) * 2 + (s.ry or 0) * 0.1 + (s.rt or 0) * 6 + (s.cy or 0) * 0.1 + (s.ct or 0) * 6
  end
  return (s.tk or 0) + (s.sk or 0) * 4 + (s.it or 0) * 6
end

function K.leaders(C, key, n)
  local list = {}
  for _, p in ipairs(C.players) do
    if not p.gone and p.team > 0 and p.st and (p.st[key] or 0) > 0 then list[#list + 1] = p end
  end
  table.sort(list, function(a, b)
    if a.st[key] ~= b.st[key] then return a.st[key] > b.st[key] end
    return a.id < b.id
  end)
  for i = #list, (n or 10) + 1, -1 do list[i] = nil end
  return list
end

local function best(C, fn)
  local top, ts
  for _, p in ipairs(C.players) do
    if not p.gone and p.team > 0 then
      local s = fn(p)
      if s and (not ts or s > ts) then top, ts = p, s end
    end
  end
  return top
end

local function awards(C)
  local function wins(p)
    return 1 + L.pct(C.teams[p.team]) * 0.5
  end
  local a = {}
  local mvp = best(C, function(p) return score(p, "off") * wins(p) end)
  local dpoy = best(C, function(p) return score(p, "def") * wins(p) end)
  local roy = best(C, function(p) return p.exp == 0 and (score(p, "off") + score(p, "def") * 1.5) or nil end)
  local function tag(p, title)
    if not p then return end
    a[#a + 1] = { title = title, name = p.name, pos = p.pos, team = p.team, id = p.id }
    p.aw = (p.aw or 0) + 1
  end
  tag(mvp, "MOST VALUABLE PLAYER")
  tag(dpoy, "DEFENDER OF THE YEAR")
  tag(roy, "ROOKIE OF THE YEAR")
  return a
end

-- The season's best marks for the player's club, kept if they beat the club record.
local RECORDS = {
  { "py", "PASSING YARDS" }, { "pt", "PASSING TOUCHDOWNS" }, { "ry", "RUSHING YARDS" }, { "rt", "RUSHING TOUCHDOWNS" },
  { "rc", "CATCHES" }, { "cy", "RECEIVING YARDS" }, { "tk", "TACKLES" }, { "sk", "SACKS" }, { "it", "INTERCEPTIONS" },
}
K.RECORDS = RECORDS
local function clubRecords(C)
  local rec = C.hist.records or {}
  C.hist.records = rec
  for _, r in ipairs(RECORDS) do
    for _, p in ipairs(L.roster(C, C.team)) do
      local v = p.st and p.st[r[1]] or 0
      if v > 0 and (not rec[r[1]] or v > rec[r[1]].v) then rec[r[1]] = { v = v, name = p.name, year = C.year } end
    end
  end
end

-- Traits a player earns by what he did this season. Nobody carries more than two.
local function earn(C, p, id)
  if not p or p.gone or P.hasTrait(p, id) or (p.tr and #p.tr >= 2) then return end
  p.tr = p.tr or {}
  p.tr[#p.tr + 1] = id
  if p.team == C.team then L.news(C, p.name .. " HAS EARNED A NAME: " .. P.TRAITS[id].name .. ".") end
end

local function earnTraits(C, aw, champ)
  local g = L.g
  -- The league's top thief and its most dangerous long-ball receiver.
  earn(C, best(C, function(p)
    local n = p.st and p.st.it or 0
    return (p.pos == "CB" or p.pos == "S") and n >= 3 and n or nil
  end), "hawk")
  earn(C, best(C, function(p)
    local s = p.st or {}
    return p.pos == "WR" and (s.rc or 0) >= 20 and s.cy / s.rc >= 13 and s.cy / s.rc or nil
  end), "deep")
  -- Award winners become household names.
  for _, a in ipairs(aw) do earn(C, C.players[a.id], "fan") end
  -- The champions' passer and kicker have shown they can handle the moment.
  local lu = L.lineup(C, champ)
  earn(C, lu.QB[1], "clutch")
  if g:random() < 0.5 then earn(C, lu.K[1], "clutch") end
  -- Good old heads start teaching, and men who never miss a week get known for it.
  for _, p in ipairs(C.players) do
    if not p.gone and p.team > 0 then
      if p.age >= 31 and P.overall(p) >= 78 and g:random() < 0.12 then earn(C, p, "mentor") end
      if p.inj == 0 and not p.hurtYear and p.exp >= 4 and P.overall(p) >= 72 and g:random() < 0.02 then earn(C, p, "ironman") end
      p.hurtYear = nil
    end
  end
end

-- Closes the season: awards, the history book, next year's division order, then the offseason.
function K.endSeason(C)
  local po = C.post
  local h = C.hist
  local t = C.teams[C.team]
  local aw = awards(C)
  h.titles = h.titles or {}
  local mine = "MISSED THE PLAYOFFS"
  if po.champ == C.team then
    mine = "CHAMPIONS"
    h.titles[#h.titles + 1] = C.year
    t.fans = min(100, t.fans + 10)
    -- The team photograph for the museum: who stood in the front row that day.
    local lu = L.lineup(C, C.team)
    local men = {}
    for _, p in ipairs({ lu.QB[1], lu.RB[1], lu.WR[1], lu.OL[1], lu.DL[1], lu.LB[1], lu.CB[1], lu.K[1] }) do
      men[#men + 1] = { id = p.id, age = p.age, name = P.short(p), pos = p.pos }
    end
    h.photos = h.photos or {}
    h.photos[#h.photos + 1] = {
      year = C.year, opp = po.runner, score = max(po.final.hs, po.final.as) .. "-" .. min(po.final.hs, po.final.as),
      record = t.w .. "-" .. t.l .. (t.t > 0 and "-" .. t.t or ""), men = men,
    }
  elseif po.out[C.team] then
    mine = "LOST IN THE " .. K.ROUNDS[po.out[C.team]]
  end
  h.seasons[#h.seasons + 1] = {
    year = C.year, champ = po.champ, runner = po.runner, score = max(po.final.hs, po.final.as) .. "-" .. min(po.final.hs, po.final.as), w = t.w, l = t.l, t = t.t,
    mine = mine, awards = aw, pf = t.pf, pa = t.pa,
  }
  clubRecords(C)
  earnTraits(C, aw, po.champ)
  L.news(C, T[po.champ].city .. " " .. T[po.champ].name .. " WIN THE " .. C.year .. " GRAND FINAL.")
  for _, p in ipairs(C.players) do
    if not p.gone and p.st then
      p.ca = p.ca or {}
      for k, v in pairs(p.st) do p.ca[k] = (p.ca[k] or 0) + v end
    end
  end
  C.phase = "off"
  K.startOffseason(C)
end

-- ---------------------------------------------------------------- the offseason

local function freeSlot(C, p)
  local id = p.id
  C.players[id] = { id = id, gone = true, team = -1, inj = 0 }
  C.free = C.free or {}
  C.free[#C.free + 1] = id
end

-- Adds a new player, reusing the place of one who has left the game.
function K.addPlayer(C, p, tid)
  C.free = C.free or {}
  local id = table.remove(C.free)
  if id then
    p.id = id
    C.players[id] = p
    p.team = tid
    return p
  end
  return L.add(C, p, tid)
end

function K.count(C, tid)
  local n, by = 0, {}
  for _, p in ipairs(C.players) do
    if p.team == tid then
      n = n + 1
      by[p.pos] = (by[p.pos] or 0) + 1
    end
  end
  return n, by
end

function K.freeAgents(C, pos)
  local out = {}
  for _, p in ipairs(C.players) do
    if p.team == 0 and not p.gone and (not pos or p.pos == pos) then out[#out + 1] = p end
  end
  table.sort(out, L.byOverall)
  return out
end

function K.capRoom(C, tid)
  return L.CAP - L.payroll(C, tid)
end

-- What a free agent asks of the player's club, in tenths of a cap unit per season.
function K.asking(C, p)
  local t = C.teams[C.team]
  local k = 1 + (0.5 - L.pct(t)) * 0.2
  if p.was == C.team then k = k - 0.06 end
  return max(4, floor(P.worth(p) * k + 0.5))
end

function K.sign(C, p, tid, sal, yrs)
  p.team, p.sal, p.yrs, p.was = tid, sal, yrs, nil
  p.mor = 75
end

function K.release(C, p)
  p.was, p.team = p.team, 0
  local t = C.teams[C.team]
  if t.depth then
    for _, list in pairs(t.depth) do
      for i = #list, 1, -1 do
        if list[i] == p.id then table.remove(list, i) end
      end
    end
  end
end

-- What is wrong with a roster before a season can start. Returns a list of sentences; empty means ready.
function K.problems(C, tid)
  local n, by = K.count(C, tid)
  local out = {}
  if n > 32 then out[#out + 1] = "CUT " .. (n - 32) .. " TO REACH 32 PLAYERS." end
  for _, pos in ipairs(P.ORDER) do
    local have = by[pos] or 0
    if have < P.START[pos] then out[#out + 1] = "SIGN " .. (P.START[pos] - have) .. " MORE AT " .. pos .. "." end
  end
  local over = L.payroll(C, tid) - L.CAP
  if over > 0 then out[#out + 1] = "YOU ARE " .. string.format("%.1f", over / 10) .. " OVER THE CAP." end
  return out
end

-- Trade value of a player to a club, in arbitrary points.
function K.value(p)
  local o = P.overall(p)
  local def = P.DEF[p.pos]
  local v = max(0, o - 55) ^ 2 * (0.6 + def.value * 0.35)
  local years = max(0, def.peak + 2 - p.age)
  v = v * (0.45 + min(6, years) * 0.11) + max(0, p.pot - o) * (p.age <= 25 and 14 or 3)
  return floor(v - p.sal * 0.55)
end

-- Would the other club swap theirs for mine? Returns true or false and a reason.
function K.tradeOK(C, tid, mine, theirs)
  local give, get = 0, 0
  local salOut, salIn = 0, 0
  for _, p in ipairs(mine) do
    give = give + K.value(p)
    salOut = salOut + p.sal
  end
  for _, p in ipairs(theirs) do
    get = get + K.value(p)
    salIn = salIn + p.sal
  end
  if L.payroll(C, C.team) - salOut + salIn > L.CAP then return false, "THAT PUTS YOU OVER THE CAP." end
  if L.payroll(C, tid) - salIn + salOut > L.CAP then return false, "THEY CANNOT FIT THE SALARY." end
  local _, by = K.count(C, tid)
  for _, p in ipairs(theirs) do by[p.pos] = (by[p.pos] or 0) - 1 end
  for _, p in ipairs(mine) do by[p.pos] = (by[p.pos] or 0) + 1 end
  for _, pos in ipairs(P.ORDER) do
    if (by[pos] or 0) < P.START[pos] then return false, "IT LEAVES THEM SHORT AT " .. pos .. "." end
  end
  if give < get * 1.08 + 20 then return false, "THEY WANT MORE FOR THAT." end
  return true, "THEY SAY YES."
end

function K.trade(C, tid, mine, theirs)
  for _, p in ipairs(mine) do
    K.release(C, p)
    p.team, p.was, p.mor = tid, nil, 65
  end
  for _, p in ipairs(theirs) do p.team, p.mor = C.team, 70 end
  local a, b = {}, {}
  for _, p in ipairs(mine) do a[#a + 1] = P.short(p) end
  for _, p in ipairs(theirs) do b[#b + 1] = P.short(p) end
  L.news(C, "TRADE: " .. table.concat(a, ", ") .. " TO " .. T[tid].abbr .. " FOR " .. table.concat(b, ", ") .. ".")
end

local function seasonXp(p)
  local gp = p.st and p.st.gp or 0
  return min(100, (p.xp or 0) + gp * 0.5)
end

-- Draft order: the worst record picks first; playoff clubs pick in the order they went out.
local function draftOrder(C)
  local ids = {}
  for t = 1, 32 do ids[t] = t end
  local po = C.post
  local function rank(t)
    if t == po.champ then return 6 end
    return po.out[t] and po.out[t] + 1 or 0
  end
  local sorted = L.sort(C, ids)
  local order = {}
  for r = 0, 6 do
    for i = #sorted, 1, -1 do
      if rank(sorted[i]) == r then order[#order + 1] = sorted[i] end
    end
  end
  return order
end

local CLASS = { QB = 14, RB = 18, WR = 34, TE = 14, OL = 44, DL = 34, LB = 28, CB = 18, S = 16, K = 4, P = 4 }
local function draftClass(C)
  local g = L.g
  local pool = {}
  local scout = C.teams[C.team].fac.scouting
  for _, pos in ipairs(P.ORDER) do
    for _ = 1, CLASS[pos] do
      local grade = 52 + g:random() ^ 2.2 * 25
      local p = K.addPlayer(C, P.rookie(g, pos, grade), -2)
      local err = max(1, 5 - scout * 0.8)
      p.sc = { max(40, min(99, floor(P.overall(p) + g:randomNormal(err, 0) + 0.5))), max(40, min(99, floor(p.pot + g:randomNormal(err * 1.4, 0) + 0.5))) }
      if p.sc[2] < p.sc[1] then p.sc[2] = p.sc[1] end
      pool[#pool + 1] = p.id
    end
  end
  return pool
end

function K.rookiePay(pick)
  return max(4, floor(30 - (pick - 1) * 0.125 + 0.5))
end

-- How likely a club is to re-sign one of its own men when his contract runs out.
function K.keepChance(p)
  local o = P.overall(p)
  if p.age >= 33 then return o >= 80 and 0.5 or 0.15 end
  if o >= 80 or (p.age <= 25 and p.pot >= 82) then return 0.96 end
  if o >= 72 then return 0.86 end
  if o >= 66 or p.age <= 25 then return 0.66 end
  return 0.2
end

-- Begins the offseason: everyone ages and develops, some retire, contracts run down, and a draft class appears.
-- How big a career was, for the Hall of Fame: awards count most, then what he piled up in this career's seasons.
local function fame(p)
  local c = p.ca or {}
  return (p.aw or 0) * 25 + (p.pg or 0) * 3 + (c.py or 0) / 400 + (c.pt or 0) * 0.5 + (c.ry or 0) / 120 + (c.rt or 0) * 0.8
    + (c.cy or 0) / 120 + (c.ct or 0) * 0.8 + (c.tk or 0) / 12 + (c.sk or 0) * 1.2 + (c.it or 0) * 2
end

function K.startOffseason(C)
  local g = L.g
  local leaving = {}
  local t = C.teams[C.team]
  local off = { stage = 1, retired = {}, changes = {}, expiring = {}, left = {} }
  C.off = off
  local order = draftOrder(C)

  local mentors = {}
  for _, p in ipairs(L.roster(C, C.team)) do
    if P.hasTrait(p, "mentor") then mentors[p.pos] = true end
  end
  for _, p in ipairs(C.players) do
    if not p.gone and p.team >= 0 then
      local mine = p.team == C.team
      if P.retires(p, g) then
        leaving[#leaving + 1] = { p = p, f = fame(p), team = p.team }
        if mine then off.retired[#off.retired + 1] = { name = p.name, pos = p.pos, age = p.age, ovr = P.overall(p), ca = p.ca, aw = p.aw } end
        if mine and ((p.aw or 0) > 0 or P.overall(p) >= 84) then
          C.hist.museum[#C.hist.museum + 1] = { kind = "jersey", name = p.name, pos = p.pos, year = C.year, ca = p.ca, id = p.id, age = p.age }
        end
        freeSlot(C, p)
      else
        local boost = 0
        if mine then
          boost = (t.fac.training - 1) * 0.35 + (mentors[p.pos] and p.age <= 25 and 0.8 or 0)
        elseif p.team > 0 then
          boost = (C.teams[p.team].fac.training - 1) * 0.35
        end
        local before = P.overall(p)
        local d = P.develop(p, g, seasonXp(p), boost)
        if mine and d ~= 0 then off.changes[#off.changes + 1] = { name = p.name, pos = p.pos, from = before, to = before + d } end
        p.xp, p.inj = 0, 0
        if p.team > 0 then
          p.yrs = p.yrs - 1
          if p.yrs <= 0 then
            if mine then
              off.expiring[#off.expiring + 1] = p.id
            elseif g:random() < K.keepChance(p) then
              p.sal, p.yrs = P.worth(p), g:random(1, 4)
            else
              p.was, p.team = p.team, 0
            end
          end
        end
      end
    end
  end
  table.sort(off.changes, function(a, b) return (a.to - a.from) > (b.to - b.from) end)
  -- The Hall of Fame takes the one or two biggest careers that ended this year, from any club.
  table.sort(leaving, function(a, b) return a.f > b.f end)
  local hall = C.hist.hall or {}
  C.hist.hall = hall
  for i = 1, min(2, #leaving) do
    local e = leaving[i]
    if e.f >= 70 then
      local p = e.p
      hall[#hall + 1] = { name = p.name, pos = p.pos, team = e.team > 0 and e.team or (p.was or 0), year = C.year, aw = p.aw or 0, ca = p.ca, id = p.id, age = p.age }
      L.news(C, p.name .. " RETIRES AND GOES INTO THE HALL OF FAME.")
    end
  end
  while #hall > 40 do table.remove(hall, 1) end

  C.year = C.year + 1
  C.draft = { pool = draftClass(C), order = order, pick = 1, mine = {} }
  C.ledger = { gate = 0, merch = 0, sponsor = 0, league = 0, staff = 0, ops = 0, upgrades = 0, events = 0 }
  C.form = C.form or {}
end

-- Stage 2: the player's own expiring contracts. Whoever is left unsigned walks.
function K.letGo(C)
  for _, id in ipairs(C.off.expiring) do
    local p = C.players[id]
    if p.team == C.team and p.yrs <= 0 then
      K.release(C, p)
      C.off.left[#C.off.left + 1] = p.name
    end
  end
  C.off.expiring = {}
end

function K.onTheClock(C)
  local d = C.draft
  local n = d.pick
  if n > #d.order * 7 then return nil end
  return d.order[(n - 1) % #d.order + 1], floor((n - 1) / #d.order) + 1, n
end

function K.prospects(C)
  local out = {}
  for _, id in ipairs(C.draft.pool) do
    local p = C.players[id]
    if p.team == -2 then out[#out + 1] = p end
  end
  table.sort(out, function(a, b)
    local ga, gb = a.sc[1] * 0.5 + a.sc[2] * 0.5, b.sc[1] * 0.5 + b.sc[2] * 0.5
    if ga ~= gb then return ga > gb end
    return a.id < b.id
  end)
  return out
end

-- What a draft pick at each position is worth extra to a club of each identity.
local FITS = {
  ground = { RB = 4, OL = 3, TE = 2 }, deep = { QB = 3, WR = 4 }, quick = { QB = 3, TE = 3, WR = 2 }, mobile = { QB = 3, RB = 3 },
  rush = { DL = 4, LB = 2 }, hawks = { CB = 4, S = 4 }, wall = { DL = 3, LB = 4 }, balanced = {},
}

local function need(by, pos)
  local have = by[pos] or 0
  return have < P.START[pos] and 9 or (have < P.ROSTER[pos] and 4 or (have > P.ROSTER[pos] and -8 or 0))
end

function K.draftPick(C, p)
  local tid, round, n = K.onTheClock(C)
  p.team, p.sal, p.yrs, p.sc = tid, K.rookiePay(n), 4, nil
  p.dr = { C.year, round, n }
  C.draft.pick = n + 1
  if tid == C.team then
    C.draft.mine[#C.draft.mine + 1] = p.id
    L.news(C, "DRAFTED: " .. p.name .. " (" .. p.pos .. ") WITH PICK " .. n .. ".")
  end
  return p
end

-- A club's choice: the best prospect it can see, leaning toward what the roster lacks.
function K.autoPick(C)
  local tid = K.onTheClock(C)
  local _, by = K.count(C, tid)
  local bestP, bs
  for _, id in ipairs(C.draft.pool) do
    local p = C.players[id]
    if p.team == -2 then
      -- A club drafts for what it is known for.
      local s = P.overall(p) * 0.55 + p.pot * 0.45 + need(by, p.pos) + ((p.id * 31 + C.draft.pick * 17) % 7) + (FITS[T[tid].off][p.pos] or 0) + (FITS[T[tid].def][p.pos] or 0)
      if not bs or s > bs then bestP, bs = p, s end
    end
  end
  return K.draftPick(C, bestP)
end

-- Runs picks until the player's club is on the clock (or the draft ends). Returns the picks made.
function K.draftUntilMine(C, all)
  local made = {}
  while true do
    local tid = K.onTheClock(C)
    if not tid or (tid == C.team and not all) then break end
    made[#made + 1] = K.autoPick(C)
  end
  return made
end

function K.endDraft(C)
  for _, id in ipairs(C.draft.pool) do
    local p = C.players[id]
    if p.team == -2 then
      p.sc = nil
      if P.overall(p) >= 60 then
        p.team, p.sal, p.yrs = 0, 4, 1
      else
        freeSlot(C, p)
      end
    end
  end
  C.draft.done = true
end

-- Every other club fills its gaps from the free agents, trims to its limits and squares its cap.
function K.aiRosters(C)
  local g = L.g
  local order = {}
  for t = 1, 32 do order[t] = t end
  for i = 32, 2, -1 do
    local j = g:random(i)
    order[i], order[j] = order[j], order[i]
  end
  for _, tid in ipairs(order) do
    if tid ~= C.team then
      local _, by = K.count(C, tid)
      for _, pos in ipairs(P.ORDER) do
        local list = {}
        for _, p in ipairs(C.players) do
          if p.team == tid and p.pos == pos then list[#list + 1] = p end
        end
        -- A club keeps its best men, and gives a young one credit for what he may become.
        local function keep(p)
          return P.overall(p) + (p.age <= 24 and max(0, p.pot - P.overall(p)) * 0.45 or 0)
        end
        table.sort(list, function(a, b)
          local ka, kb = keep(a), keep(b)
          if ka ~= kb then return ka > kb end
          return a.id < b.id
        end)
        for i = #list, P.ROSTER[pos] + 1, -1 do
          list[i].was, list[i].team = tid, 0
        end
        local have = min(#list, P.ROSTER[pos])
        if have < P.ROSTER[pos] then
          local fa = K.freeAgents(C, pos)
          local room = K.capRoom(C, tid)
          for _, p in ipairs(fa) do
            if have >= P.ROSTER[pos] then break end
            local ask = P.worth(p)
            if ask <= room or ask <= 6 then
              K.sign(C, p, tid, ask, g:random(1, 3))
              room, have = room - ask, have + 1
            end
          end
          while have < P.ROSTER[pos] do
            K.addPlayer(C, P.filler(g, pos), tid)
            have = have + 1
          end
        end
        by[pos] = have
      end
      -- Over the cap: the dearest contracts are reworked until the roster fits.
      local guard = 0
      while L.payroll(C, tid) > L.CAP and guard < 200 do
        guard = guard + 1
        local top
        for _, p in ipairs(C.players) do
          if p.team == tid and (not top or p.sal > top.sal) then top = p end
        end
        top.sal = max(4, floor(top.sal * 0.9))
      end
      C.teams[tid].depth = nil
    end
  end
  -- The free-agent pool is thinned so the league never fills with men nobody will sign.
  local fa = K.freeAgents(C)
  for i, p in ipairs(fa) do
    if i > 90 or p.age >= 33 or P.overall(p) < 58 then freeSlot(C, p) end
  end
end

-- Other clubs improve their buildings a little as the years pass.
local function aiFacilities(C)
  for tid = 1, 32 do
    if tid ~= C.team then
      local t = C.teams[tid]
      for _, f in ipairs(K.FACILITIES) do
        local cost = K.UPGRADE[t.fac[f.id]]
        if cost and t.cash > cost * 1.6 and L.g:random() < 0.35 then
          t.cash, t.fac[f.id] = t.cash - cost, t.fac[f.id] + 1
        end
      end
    end
  end
end

-- The last step: a new schedule and a clean slate. The player's roster must already be legal.
function K.startSeason(C)
  K.aiRosters(C)
  aiFacilities(C)
  C.off, C.draft = nil, nil
  C.teams[C.team].depth = C.teams[C.team].depth
  L.newSeason(C)
  -- A year takes some of the heat out of every rivalry.
  K.rivalry(C, C.team)
  for _, r in ipairs(C.hist.rivals) do r.heat = max(10, floor(r.heat * 0.82)) end
  L.news(C, "THE " .. C.year .. " SEASON BEGINS.")
end

-- Makes the player's roster legal without asking: cuts the weakest extras and signs the cheapest fill-ins.
-- Returns a list of what it did. Never trades.
function K.autoRoster(C, dry)
  local did = {}
  local _, by = K.count(C, C.team)
  for _, pos in ipairs(P.ORDER) do
    local fa = K.freeAgents(C, pos)
    local i = 1
    while (by[pos] or 0) < P.START[pos] do
      local p = fa[i]
      i = i + 1
      if not p then
        p = K.addPlayer(C, P.filler(L.g, pos), 0)
      end
      local ask = min(K.asking(C, p), max(4, K.capRoom(C, C.team)))
      did[#did + 1] = "SIGN " .. P.short(p) .. " " .. pos .. " FOR " .. string.format("%.1f", ask / 10)
      if not dry then K.sign(C, p, C.team, ask, 1) end
      by[pos] = (by[pos] or 0) + 1
    end
  end
  -- Over the cap: the worst value for money goes first, as long as the position can spare him.
  local pay = L.payroll(C, C.team)
  local cut = {}
  local guard = 0
  while pay > L.CAP and guard < 20 do
    guard = guard + 1
    local worst, ws
    for _, p in ipairs(L.roster(C, C.team)) do
      if (by[p.pos] or 0) > P.START[p.pos] and not cut[p] then
        local s = p.sal / max(4, P.overall(p) - 50)
        if not ws or s > ws then worst, ws = p, s end
      end
    end
    if not worst then break end
    did[#did + 1] = "CUT " .. P.short(worst) .. " " .. worst.pos .. " TO SAVE " .. string.format("%.1f", worst.sal / 10)
    pay, by[worst.pos] = pay - worst.sal, by[worst.pos] - 1
    cut[worst] = true
    if not dry then K.release(C, worst) end
  end
  local roster = {}
  for _, p in ipairs(L.roster(C, C.team)) do
    if not cut[p] then roster[#roster + 1] = p end
  end
  table.sort(roster, function(a, b) return L.byOverall(b, a) end)
  local n = #roster
  for _, p in ipairs(roster) do
    if n <= 32 then break end
    local pos = p.pos
    if (by[pos] or 0) > P.START[pos] then
      did[#did + 1] = "CUT " .. P.short(p) .. " " .. pos
      if not dry then K.release(C, p) end
      by[pos], n = by[pos] - 1, n - 1
    end
  end
  return did
end

return K
