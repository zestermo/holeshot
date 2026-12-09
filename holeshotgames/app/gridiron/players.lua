local names = require("gridiron.names")

-- Players: generation, ratings, overall, on-field numbers, ageing and development.
-- A player is plain data: { id, name, pos, age, team, r = { 11 ratings }, pot, sal, yrs, exp, inj, mor, tr, st, ca }.
-- Ratings run 1 to 99. r[1..8] are the same for everybody; r[9..11] mean something different at each position.
local P = {}
local floor, min, max = math.floor, math.min, math.max

P.SPD, P.ACC, P.AGI, P.STR, P.STA, P.DUR, P.AWR, P.DIS = 1, 2, 3, 4, 5, 6, 7, 8
P.COMMON = { "SPEED", "BURST", "AGILITY", "STRENGTH", "STAMINA", "DURABILITY", "AWARENESS", "DISCIPLINE" }
P.ORDER = { "QB", "RB", "WR", "TE", "OL", "DL", "LB", "CB", "S", "K", "P" }
P.ROSTER = { QB = 2, RB = 2, WR = 4, TE = 2, OL = 7, DL = 5, LB = 4, CB = 2, S = 2, K = 1, P = 1 }
P.START = { QB = 1, RB = 1, WR = 3, TE = 1, OL = 5, DL = 4, LB = 3, CB = 2, S = 2, K = 1, P = 1 }
P.FULL = {
  QB = "QUARTERBACK", RB = "RUNNING BACK", WR = "RECEIVER", TE = "TIGHT END", OL = "LINEMAN", DL = "DEFENSIVE LINE",
  LB = "LINEBACKER", CB = "CORNERBACK", S = "SAFETY", K = "KICKER", P = "PUNTER",
}
-- skills: names of r[9..11]. base: typical r[1..8] for a 70-overall player. w: weights of all 11 ratings in the
-- overall (they sum to 1). value: how much the market pays the position. peak: the age decline starts.
P.DEF = {
  QB = { skills = { "ACCURACY", "ARM", "READS" }, base = { 62, 64, 62, 60, 72, 72, 74, 72 },
    w = { 0.03, 0.02, 0.03, 0, 0, 0, 0.17, 0.03, 0.34, 0.2, 0.18 }, value = 2.6, peak = 31 },
  RB = { skills = { "VISION", "SECURITY", "ELUSIVE" }, base = { 86, 87, 84, 66, 80, 70, 62, 66 },
    w = { 0.17, 0.11, 0.12, 0.08, 0.03, 0, 0.04, 0, 0.17, 0.1, 0.18 }, value = 0.9, peak = 27 },
  WR = { skills = { "CATCHING", "ROUTES", "SEPARATION" }, base = { 88, 87, 84, 52, 78, 70, 64, 64 },
    w = { 0.17, 0.08, 0.08, 0, 0.02, 0, 0.05, 0, 0.25, 0.17, 0.18 }, value = 1.4, peak = 28 },
  TE = { skills = { "RECEIVING", "BLOCKING", "ROUTES" }, base = { 74, 74, 70, 74, 76, 74, 64, 66 },
    w = { 0.1, 0.04, 0.04, 0.12, 0.02, 0, 0.05, 0, 0.26, 0.24, 0.13 }, value = 0.9, peak = 29 },
  OL = { skills = { "PASS BLOCK", "RUN BLOCK", "FOOTWORK" }, base = { 38, 46, 44, 86, 72, 78, 66, 68 },
    w = { 0, 0.02, 0.03, 0.2, 0.02, 0, 0.08, 0.03, 0.26, 0.24, 0.12 }, value = 1.2, peak = 30 },
  DL = { skills = { "PASS RUSH", "SHEDDING", "PURSUIT" }, base = { 50, 60, 54, 86, 72, 76, 62, 64 },
    w = { 0.05, 0.06, 0.03, 0.18, 0.02, 0, 0.06, 0, 0.26, 0.22, 0.12 }, value = 1.4, peak = 29 },
  LB = { skills = { "PURSUIT", "COVERAGE", "TACKLING" }, base = { 72, 74, 70, 76, 78, 76, 68, 66 },
    w = { 0.1, 0.05, 0.05, 0.1, 0.02, 0, 0.1, 0, 0.2, 0.14, 0.24 }, value = 1.0, peak = 28 },
  CB = { skills = { "COVERAGE", "REACTION", "HANDS" }, base = { 88, 88, 86, 54, 78, 70, 64, 62 },
    w = { 0.17, 0.08, 0.1, 0, 0.02, 0, 0.07, 0, 0.3, 0.17, 0.09 }, value = 1.2, peak = 28 },
  S = { skills = { "COVERAGE", "REACTION", "HANDS" }, base = { 84, 84, 80, 64, 78, 72, 70, 64 },
    w = { 0.13, 0.06, 0.06, 0.07, 0.02, 0, 0.12, 0, 0.26, 0.18, 0.1 }, value = 1.0, peak = 29 },
  K = { skills = { "POWER", "ACCURACY", "NERVE" }, base = { 44, 46, 46, 50, 60, 80, 66, 74 },
    w = { 0, 0, 0, 0, 0, 0, 0.04, 0, 0.36, 0.44, 0.16 }, value = 0.35, peak = 34 },
  P = { skills = { "POWER", "ACCURACY", "NERVE" }, base = { 44, 46, 46, 50, 60, 80, 66, 74 },
    w = { 0, 0, 0, 0, 0, 0, 0.04, 0, 0.44, 0.36, 0.16 }, value = 0.3, peak = 34 },
}

P.TRAITS = {
  clutch = { name = "CLUTCH", note = "Better in the fourth quarter of close games." },
  mentor = { name = "MENTOR", note = "Young players at his position grow faster." },
  ironman = { name = "IRONMAN", note = "Rarely hurt and heals quickly." },
  deep = { name = "DEEP THREAT", note = "Wins more long balls." },
  hawk = { name = "BALL HAWK", note = "Turns more tipped balls into takeaways." },
  fan = { name = "FAN FAVORITE", note = "Sells shirts and fills seats." },
  workhorse = { name = "WORKHORSE", note = "Tires slowly over a long game." },
  leader = { name = "LEADER", note = "Keeps the locker room steady." },
  hothead = { name = "HOTHEAD", note = "Draws flags and sours when benched.", bad = true },
  glass = { name = "BRITTLE", note = "Hurt more often than most.", bad = true },
  butter = { name = "LOOSE GRIP", note = "Puts the ball on the ground.", bad = true },
}
P.TRAIT_IDS = { "clutch", "mentor", "ironman", "deep", "hawk", "fan", "workhorse", "leader", "hothead", "glass", "butter" }

local function clamp(v, a, b)
  return max(a, min(b, v))
end

function P.overall(p)
  local w, s = P.DEF[p.pos].w, 0
  for i = 1, 11 do s = s + p.r[i] * w[i] end
  return clamp(floor(s + 0.5), 1, 99)
end

function P.hasTrait(p, id)
  if not p.tr then return false end
  for _, t in ipairs(p.tr) do
    if t == id then return true end
  end
  return false
end

function P.name(g)
  return names.first[g:random(#names.first)] .. " " .. names.last[g:random(#names.last)]
end

-- First initial and last name, for tight columns.
function P.short(p)
  local f, l = p.name:match("^(%S+) (.+)$")
  return f:sub(1, 1) .. "." .. l
end

-- Sets every weighted rating so the player's overall lands near target.
local function shape(p, target, g)
  local def = P.DEF[p.pos]
  for i = 1, 8 do
    local lean = def.w[i] > 0 and 1 or 0.35
    p.r[i] = clamp(floor(def.base[i] + (target - 70) * lean + g:randomNormal(4.5, 0) + 0.5), 20, 99)
  end
  for i = 9, 11 do
    p.r[i] = clamp(floor(target + g:randomNormal(5, 0) + 0.5), 20, 99)
  end
  for _ = 1, 6 do
    local d = target - P.overall(p)
    if d == 0 then break end
    for i = 9, 11 do p.r[i] = clamp(p.r[i] + d, 20, 99) end
  end
end

-- What a team would pay per season, in cap units (the cap is 100).
function P.worth(p)
  local o = P.overall(p)
  local v = P.DEF[p.pos].value * (max(0, o - 52) / 30) ^ 2.2 * 5.8
  if p.age >= 31 and p.pos ~= "K" and p.pos ~= "P" then v = v * (1 - (p.age - 30) * 0.07) end
  return max(4, floor(v * 10 + 0.5))
end

-- target: overall to aim for. age: optional.
function P.new(g, pos, target, age)
  local p = { name = P.name(g), pos = pos, age = age or g:random(22, 33), r = {}, team = 0, exp = 0, inj = 0, mor = 70 }
  shape(p, target, g)
  local o = P.overall(p)
  local room = max(0, 27 - p.age)
  p.pot = clamp(o + floor(g:random() ^ 1.6 * (4 + room * 3.2)), o, 99)
  p.exp = max(0, p.age - 22)
  if g:random() < 0.14 then
    local id = P.TRAIT_IDS[g:random(#P.TRAIT_IDS)]
    if not (id == "deep" and pos ~= "WR") and not (id == "hawk" and pos ~= "CB" and pos ~= "S") then p.tr = { id } end
  end
  p.sal = P.worth(p)
  p.yrs = g:random(1, 4)
  return p
end

-- A draft prospect: young, unpolished, with a wide spread of potential.
function P.rookie(g, pos, grade)
  local age = g:random(21, 23)
  local p = P.new(g, pos, clamp(floor(grade + g:randomNormal(3, 0)), 40, 84), age)
  local o = P.overall(p)
  p.pot = clamp(o + floor(2 + g:random() ^ 1.7 * 20), o, 99)
  p.exp, p.rookie = 0, true
  return p
end

-- One offseason of ageing and development. xp is what the season earned (0..100). Returns the change in overall.
function P.develop(p, g, xp, boost)
  local def = P.DEF[p.pos]
  local before = P.overall(p)
  local gap = p.pot - before
  local gain = 0
  if p.age <= 26 and gap > 0 then
    gain = min(gap, floor(gap * (0.15 + g:random() * 0.25) + (xp or 0) / 70 + (boost or 0) + g:random()))
  elseif p.age < def.peak then
    gain = g:random(-1, 1) + ((xp or 0) > 60 and gap > 0 and 1 or 0)
  end
  if gain ~= 0 then
    for i = 9, 11 do p.r[i] = clamp(p.r[i] + gain + g:random(-1, 1), 20, 99) end
    p.r[P.AWR] = clamp(p.r[P.AWR] + max(0, gain) + g:random(0, 1), 20, 99)
  end
  if p.age >= def.peak then
    local years = p.age - def.peak + 1
    for _, i in ipairs({ P.SPD, P.ACC, P.AGI }) do p.r[i] = clamp(p.r[i] - g:random(0, 1 + floor(years / 2)), 20, 99) end
    p.r[P.STA] = clamp(p.r[P.STA] - g:random(0, 2), 20, 99)
    p.r[P.DUR] = clamp(p.r[P.DUR] - g:random(0, 2), 20, 99)
    if g:random() < 0.2 + years * 0.12 then
      for i = 9, 11 do p.r[i] = clamp(p.r[i] - g:random(0, 2), 20, 99) end
    end
    p.r[P.AWR] = clamp(p.r[P.AWR] + g:random(0, 1), 20, 99)
  end
  p.age, p.exp = p.age + 1, p.exp + 1
  p.rookie = nil
  local after = P.overall(p)
  p.pot = max(p.pot, after)
  if p.age >= def.peak + 2 then p.pot = after end
  return after - before
end

function P.retires(p, g)
  local def = P.DEF[p.pos]
  if p.age < def.peak + 2 then return false end
  local o = P.overall(p)
  local chance = (p.age - def.peak - 1) * 0.16 + (o < 66 and 0.3 or 0) + (p.team == 0 and 0.25 or 0)
  return g:random() < chance
end

-- The numbers the on-field simulation uses, built from a player's ratings.
-- slot is the position he lines up at, which may not be his own.
function P.field(p, slot)
  local r = p.r
  local pos = p.pos
  local f = { pid = p.id, spd = 3.4 + 0.058 * r[P.SPD], accel = 22 + r[P.ACC] * 0.12 }
  local s1, s2, s3 = r[9], r[10], r[11]
  local off = slot == "QB" or slot == "RB" or slot == "FB" or slot == "WR" or slot == "TE" or slot == "OL"
  if off then
    f.acc = pos == "QB" and s1 or 30
    f.arm = pos == "QB" and s2 or 40
    f.brk = pos == "RB" and (s3 * 0.6 + r[P.STR] * 0.2 + r[P.AGI] * 0.2) or (r[P.STR] * 0.45 + r[P.AGI] * 0.35 + 10)
    f.sec = pos == "RB" and s2 or 62
    if pos == "WR" or pos == "TE" then
      f.cat = s1
    elseif pos == "RB" then
      f.cat = 50 + r[P.AGI] * 0.2
    else
      f.cat = 40
    end
    if pos == "OL" then
      f.blk, f.rblk = s1, s2
    elseif pos == "TE" then
      f.blk, f.rblk = s2, s2
    else
      f.blk = 26 + r[P.STR] * 0.34
      f.rblk = f.blk
    end
    f.tkl = 30 + r[P.STR] * 0.2
    if pos == "WR" then f.route = s2 elseif pos == "TE" then f.route = s3 else f.route = 55 end
    f.deep = P.hasTrait(p, "deep")
  else
    if pos == "DL" then
      f.tkl, f.shed, f.rush, f.int, f.cov = 58 + r[P.STR] * 0.2, s2, s1, 25, 30
    elseif pos == "LB" then
      f.tkl, f.shed, f.rush, f.int, f.cov = s3, 40 + r[P.STR] * 0.34, 50 + s1 * 0.25, 30 + s2 * 0.25, s2
    else
      f.tkl = 40 + r[P.STR] * 0.25 + r[P.AWR] * 0.15
      f.shed, f.rush, f.int, f.cov = 40, 40, s3, s1
      f.react = s2
    end
    f.hawk = P.hasTrait(p, "hawk")
  end
  return f
end

-- A stand-in for a missing starter: never used unless a roster is short.
function P.filler(g, pos)
  local p = P.new(g, pos, 52, 24)
  p.sal, p.yrs, p.pot = 4, 1, 58
  return p
end

return P
