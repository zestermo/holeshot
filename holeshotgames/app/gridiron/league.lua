local P = require("gridiron.players")
local T = require("gridiron.teams")
local Sch = require("gridiron.schedule")

-- The career: every team's roster and record, the schedule, the standings and the playoff seeds.
-- A career is one plain table (C) so it can be saved as it is. The random generator lives beside it:
-- call L.attach(C) after loading and L.detach(C) before saving.
local L = { CAP = 1000, WEEKS = 17 }
local floor, min, max = math.floor, math.min, math.max

function L.attach(C)
  L.g = love.math.newRandomGenerator(C.seed)
  if C.rs then L.g:setState(C.rs) end
  return L.g
end

function L.detach(C)
  C.rs = L.g:getState()
end

-- A generator of its own for one game, so a result never depends on the order games are simulated in.
function L.gameRng(C, week, index)
  return love.math.newRandomGenerator(C.seed + C.year * 7919 + week * 131 + index * 17, C.year * 31 + week)
end

function L.add(C, p, tid)
  p.id = #C.players + 1
  C.players[p.id] = p
  p.team = tid
  return p
end

function L.roster(C, tid)
  local out = {}
  for _, p in ipairs(C.players) do
    if p.team == tid then out[#out + 1] = p end
  end
  return out
end

function L.payroll(C, tid)
  local s = 0
  for _, p in ipairs(C.players) do
    if p.team == tid then s = s + p.sal end
  end
  return s
end

function L.byOverall(a, b)
  local oa, ob = P.overall(a), P.overall(b)
  if oa ~= ob then return oa > ob end
  return a.id < b.id
end

-- Players of a team by position, best first, or in the order the depth chart sets. Hurt players go last.
function L.depth(C, tid)
  local t = C.teams[tid]
  local d = {}
  for _, pos in ipairs(P.ORDER) do d[pos] = {} end
  for _, p in ipairs(C.players) do
    if p.team == tid then
      local list = d[p.pos]
      list[#list + 1] = p
    end
  end
  for _, pos in ipairs(P.ORDER) do
    local want = t.depth and t.depth[pos]
    local rank = {}
    if want then
      for i, id in ipairs(want) do rank[id] = i end
    end
    table.sort(d[pos], function(a, b)
      local ha, hb = a.inj > 0, b.inj > 0
      if ha ~= hb then return hb end
      local ra, rb = rank[a.id], rank[b.id]
      if ra and rb then return ra < rb end
      if ra or rb then return ra ~= nil end
      return L.byOverall(a, b)
    end)
  end
  return d
end

-- The 24 men who take the field: lineup[pos] is a list as long as P.START[pos]. Gaps are filled from other
-- positions so a lineup is never short. RB2, TE2 and WR4 are the next men up, when there are any.
local COVER = {
  QB = { "WR", "RB" }, RB = { "WR", "TE" }, WR = { "RB", "TE" }, TE = { "OL", "WR" }, OL = { "TE", "DL" },
  DL = { "LB", "OL" }, LB = { "S", "DL" }, CB = { "S", "WR" }, S = { "CB", "LB" }, K = { "P", "QB" }, P = { "K", "QB" },
}
function L.lineup(C, tid)
  local d = L.depth(C, tid)
  local used, out = {}, {}
  for _, pos in ipairs(P.ORDER) do
    out[pos] = {}
    for _, p in ipairs(d[pos]) do
      if #out[pos] < P.START[pos] and p.inj == 0 then
        out[pos][#out[pos] + 1] = p
        used[p] = true
      end
    end
  end
  for _, pos in ipairs(P.ORDER) do
    local need = P.START[pos] - #out[pos]
    if need > 0 then
      for pass, from in ipairs({ pos, COVER[pos][1], COVER[pos][2], pos }) do
        for _, p in ipairs(d[from]) do
          if need > 0 and not used[p] and (p.inj == 0 or pass == 4) then
            out[pos][#out[pos] + 1] = p
            used[p] = true
            need = need - 1
          end
        end
      end
    end
  end
  local function nextUp(pos)
    for _, p in ipairs(d[pos]) do
      if not used[p] and p.inj == 0 then
        used[p] = true
        return p
      end
    end
  end
  out.RB2, out.TE2, out.WR4 = nextUp("RB"), nextUp("TE"), nextUp("WR")
  return out
end

local function avg(list, fn)
  local s = 0
  for _, p in ipairs(list) do s = s + fn(p) end
  return #list > 0 and s / #list or 45
end

-- Unit strengths for the drive model, each near 72 for an average team. A man out of position plays far worse.
function L.units(C, tid, lineup)
  local u = lineup or L.lineup(C, tid)
  local function own(pos, fn)
    return avg(u[pos], function(p) return p.pos == pos and fn(p) or 45 end)
  end
  local qb = own("QB", function(p) return p.r[9] * 0.5 + p.r[10] * 0.2 + p.r[11] * 0.3 end)
  local wr = own("WR", function(p) return (p.r[9] + p.r[10] + p.r[11]) / 3 end)
  local te = own("TE", function(p) return p.r[9] end)
  local teBlk = own("TE", function(p) return p.r[10] end)
  local pblk = own("OL", function(p) return p.r[9] * 0.8 + p.r[11] * 0.2 end)
  local rblk = own("OL", function(p) return p.r[10] * 0.8 + p.r[11] * 0.2 end)
  local rb = own("RB", function(p) return p.r[9] * 0.35 + p.r[11] * 0.35 + p.r[P.SPD] * 0.3 end)
  local rush = own("DL", function(p) return p.r[9] end)
  local dlRun = own("DL", function(p) return p.r[10] * 0.7 + p.r[P.STR] * 0.3 end)
  local lbRun = own("LB", function(p) return p.r[11] * 0.6 + p.r[9] * 0.4 end)
  local lbCov = own("LB", function(p) return p.r[10] end)
  local cb = own("CB", function(p) return p.r[9] * 0.7 + p.r[10] * 0.3 end)
  local sf = own("S", function(p) return p.r[9] * 0.6 + p.r[10] * 0.4 end)
  local k, pt = u.K[1], u.P[1]
  local r = {
    pass = qb * 0.5 + (wr * 0.8 + te * 0.2) * 0.32 + pblk * 0.18,
    run = rb * 0.5 + (rblk * 0.85 + teBlk * 0.15) * 0.5,
    pdef = (cb * 0.5 + sf * 0.35 + lbCov * 0.15) * 0.65 + rush * 0.35,
    rdef = dlRun * 0.5 + lbRun * 0.4 + sf * 0.1,
    rush = rush, pblk = pblk,
    k = k and k.pos == "K" and k.r[10] or 40,
    kpow = k and k.pos == "K" and k.r[9] or 40,
    p = pt and pt.pos == "P" and (pt.r[9] + pt.r[10]) / 2 or 40,
  }
  r.off = r.pass * 0.6 + r.run * 0.4
  r.def = r.pdef * 0.6 + r.rdef * 0.4
  r.ovr = floor((r.off + r.def) / 2 + 0.5)
  return r
end

local function blankRecord(t)
  t.w, t.l, t.t, t.pf, t.pa, t.dw, t.dl, t.dt, t.cw, t.cl, t.ct, t.strk = 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
end

function L.newSeason(C)
  for _, t in ipairs(C.teams) do blankRecord(t) end
  for _, p in ipairs(C.players) do p.st = nil end
  C.sched = Sch.build(C.rank, C.year, L.g)
  local bad = Sch.check(C.sched)
  assert(not bad, bad)
  C.week, C.phase, C.post = 1, "reg", nil
end

-- o: seed, coach, team, year, qi, di.
-- How a club's identity bends the squad a new league gives it. For each position: t is added to the overall
-- every man there is made to, and the other entries are added to one rating each afterwards (P.SPD and the
-- like, or 9 to 11 for the position's own skills). What one group gains another gives up, so no identity is a
-- better club than another, only a different one.
local SHAPE = {
  ground = { RB = { t = 5 }, OL = { t = 2, [9] = -4, [10] = 4 }, TE = { t = 0, [9] = -3, [10] = 5 }, QB = { t = -3 }, WR = { t = -2 } },
  deep = { QB = { t = 1, [9] = -3, [10] = 7 }, WR = { t = 3, [P.SPD] = 3 }, RB = { t = -3 }, TE = { t = -2 }, OL = { t = 0, [9] = 2, [10] = -2 } },
  quick = { QB = { t = 2, [9] = 4, [10] = -6 }, TE = { t = 3 }, WR = { t = 0, [P.SPD] = -2, [10] = 4 }, OL = { t = 0, [9] = 3, [10] = -3 }, RB = { t = -3 } },
  mobile = { QB = { t = 0, [P.SPD] = 17, [P.ACC] = 13, [P.AGI] = 12, [9] = -3 }, RB = { t = 2 }, WR = { t = -2 } },
  rush = { DL = { t = 4, [9] = 4, [10] = -3 }, LB = { t = 0, [9] = 3 }, CB = { t = -2 }, S = { t = -3 } },
  hawks = { CB = { t = 6, [11] = 5 }, S = { t = 5, [11] = 5 }, DL = { t = -3 }, LB = { t = -1 } },
  wall = { DL = { t = 2, [9] = -4, [10] = 5 }, LB = { t = 3, [11] = 3 }, CB = { t = -2 }, S = { t = -2 } },
}

local function shaped(tid, pos)
  return SHAPE[T[tid].off] and SHAPE[T[tid].off][pos] or (SHAPE[T[tid].def] and SHAPE[T[tid].def][pos])
end

function L.new(o)
  local C = {
    v = 1, seed = o.seed, coach = o.coach or "COACH", team = o.team or 1, year = o.year or 2027, qi = o.qi or 2, di = o.di or 2,
    players = {}, teams = {}, rank = {}, news = {}, hist = { seasons = {}, museum = {} },
  }
  local g = L.attach(C)
  for tid = 1, 32 do
    local quality = g:randomNormal(2.6, 0)
    C.teams[tid] = { cash = 300 + T[tid].market * 40, fans = 40 + T[tid].market * 8 + g:random(0, 10) }
    for _, pos in ipairs(P.ORDER) do
      for n = 1, P.ROSTER[pos] do
        local starter = n <= P.START[pos]
        local target = starter and g:randomNormal(5.5, 73.5 + quality) or g:randomNormal(4.5, 62 + quality)
        local sh = shaped(tid, pos)
        local p = P.new(g, pos, floor(max(45, min(95, target + (sh and sh.t or 0))) + 0.5))
        if sh then
          for i, d in pairs(sh) do
            if i ~= "t" then p.r[i] = max(20, min(99, p.r[i] + d)) end
          end
          p.pot, p.sal = max(p.pot, P.overall(p)), P.worth(p)
        end
        -- The club's best receiver or safety has the knack its identity is built on.
        if n == 1 and not p.tr and ((pos == "WR" and T[tid].off == "deep") or (pos == "S" and T[tid].def == "hawks")) then
          p.tr = { pos == "WR" and "deep" or "hawk" }
        end
        L.add(C, p, tid)
      end
    end
    -- Bring an over-cap roster under it by trimming every salary a little.
    local pay = L.payroll(C, tid)
    if pay > L.CAP * 0.97 then
      local k = L.CAP * 0.97 / pay
      for _, p in ipairs(L.roster(C, tid)) do p.sal = max(4, floor(p.sal * k)) end
    end
  end
  -- A pool of unsigned veterans, three or so at every position.
  for _, pos in ipairs(P.ORDER) do
    for _ = 1, pos == "K" and 2 or (pos == "P" and 2 or (pos == "OL" and 6 or 4)) do
      local p = P.new(g, pos, floor(max(45, min(80, g:randomNormal(5, 61))) + 0.5))
      L.add(C, p, 0)
    end
  end
  for d = 1, 8 do
    C.rank[d] = {}
    for i = 1, 4 do C.rank[d][i] = (d - 1) * 4 + i end
  end
  L.newSeason(C)
  return C
end

function L.pct(t)
  local n = t.w + t.l + t.t
  return n > 0 and (t.w + t.t * 0.5) / n or 0
end

function L.record(t)
  return t.w .. "-" .. t.l .. (t.t > 0 and "-" .. t.t or "")
end

-- Books a finished game. Playoff games change no records.
function L.book(C, gm, hs, as, playoff)
  gm.hs, gm.as = hs, as
  if playoff then return end
  local h, a = C.teams[gm.h], C.teams[gm.a]
  h.pf, h.pa, a.pf, a.pa = h.pf + hs, h.pa + as, a.pf + as, a.pa + hs
  local sameDiv, sameConf = T[gm.h].div == T[gm.a].div, T[gm.h].conf == T[gm.a].conf
  local function note(t, res)
    t[res] = t[res] + 1
    if sameDiv then t["d" .. res] = t["d" .. res] + 1 end
    if sameConf then t["c" .. res] = t["c" .. res] + 1 end
    if res == "w" then t.strk = max(1, t.strk + 1) elseif res == "l" then t.strk = min(-1, t.strk - 1) else t.strk = 0 end
  end
  if hs > as then
    note(h, "w")
    note(a, "l")
  elseif as > hs then
    note(a, "w")
    note(h, "l")
  else
    note(h, "t")
    note(a, "t")
  end
end

-- Wins minus losses of team x against team y this season.
local function headToHead(C, x, y)
  local n = 0
  for _, w in ipairs(C.sched) do
    for _, gm in ipairs(w) do
      if gm.hs and ((gm.h == x and gm.a == y) or (gm.h == y and gm.a == x)) then
        local mine, theirs = gm.h == x and gm.hs or gm.as, gm.h == x and gm.as or gm.hs
        n = n + (mine > theirs and 1 or (mine < theirs and -1 or 0))
      end
    end
  end
  return n
end

local function sub(w, l, t)
  local n = w + l + t
  return n > 0 and (w + t * 0.5) / n or 0
end

-- True when x ranks above y: record, head to head, division record, conference record, points, then a fixed draw.
function L.above(C, x, y)
  local a, b = C.teams[x], C.teams[y]
  local pa, pb = L.pct(a), L.pct(b)
  if pa ~= pb then return pa > pb end
  local h = headToHead(C, x, y)
  if h ~= 0 then return h > 0 end
  if T[x].div == T[y].div then
    local da, db = sub(a.dw, a.dl, a.dt), sub(b.dw, b.dl, b.dt)
    if da ~= db then return da > db end
  end
  local ca, cb = sub(a.cw, a.cl, a.ct), sub(b.cw, b.cl, b.ct)
  if ca ~= cb then return ca > cb end
  local diffA, diffB = a.pf - a.pa, b.pf - b.pa
  if diffA ~= diffB then return diffA > diffB end
  local ka, kb = (x * 7919 + C.seed + C.year * 13) % 97, (y * 7919 + C.seed + C.year * 13) % 97
  if ka ~= kb then return ka > kb end
  return x < y
end

-- Insertion sort: L.above is not guaranteed to be transitive, which table.sort does not allow.
function L.sort(C, ids)
  for i = 2, #ids do
    local v = ids[i]
    local j = i - 1
    while j >= 1 and L.above(C, v, ids[j]) do
      ids[j + 1] = ids[j]
      j = j - 1
    end
    ids[j + 1] = v
  end
  return ids
end

function L.division(C, div)
  local ids = {}
  for i = 1, 4 do ids[i] = (div - 1) * 4 + i end
  return L.sort(C, ids)
end

-- The seven playoff seeds of a conference: four division winners, then three wild cards.
function L.seeds(C, conf)
  local winners, rest = {}, {}
  for d = (conf - 1) * 4 + 1, conf * 4 do
    local order = L.division(C, d)
    winners[#winners + 1] = order[1]
    for i = 2, 4 do rest[#rest + 1] = order[i] end
  end
  L.sort(C, winners)
  L.sort(C, rest)
  for i = 1, 3 do winners[#winners + 1] = rest[i] end
  return winners
end

function L.conference(C, conf)
  local ids = {}
  for t = (conf - 1) * 16 + 1, conf * 16 do ids[#ids + 1] = t end
  return L.sort(C, ids)
end

-- The game a team plays in a week, whether it is at home, and the game's place in the week.
function L.gameOf(C, tid, week)
  local w = C.sched[week or C.week]
  if not w then return nil end
  for i, gm in ipairs(w) do
    if gm.h == tid or gm.a == tid then return gm, gm.h == tid, i end
  end
end

function L.news(C, text)
  table.insert(C.news, 1, { y = C.year, w = C.week, text = text })
  while #C.news > 40 do table.remove(C.news) end
end

return L
