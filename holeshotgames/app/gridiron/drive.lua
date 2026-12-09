local P = require("gridiron.players")
local T = require("gridiron.teams")

-- The drive model: football played out one play per step from unit ratings instead of on the field.
-- It runs the opponent's possessions in a played match, and whole games (D.game) for the rest of the league.
-- yl is yards from the goal line of the team with the ball (0..100). Numbers here are tuning values.
local D = {}
local floor, min, max = math.floor, math.min, math.max

-- How the defence's call bends the odds: 1 balanced, 2 blitz, 3 run stop, 4 deep.
local CALL = {
  { run = 0, comp = 0, yds = 1, sack = 1, int = 1, big = 1 },
  { run = 0.5, comp = -0.05, yds = 1.18, sack = 1.9, int = 1.25, big = 1.6 },
  { run = -1.4, comp = 0.05, yds = 1.12, sack = 0.8, int = 0.9, big = 1.2 },
  { run = 1.0, comp = 0.04, yds = 0.75, sack = 0.7, int = 1.2, big = 0.3 },
}
D.calls = { "BALANCED", "BLITZ", "RUN STOP", "DEEP" }
-- Seconds a play takes off the clock, matched to the pace of a played match.
local TIME = { run = 11, complete = 11, incomplete = 5, sack = 10, kick = 5, oob = 6 }

function D.fgChance(dist)
  if dist <= 25 then return 0.98 end
  if dist <= 35 then return 0.93 end
  if dist <= 42 then return 0.84 end
  if dist <= 48 then return 0.72 end
  if dist <= 53 then return 0.55 end
  if dist <= 58 then return 0.32 end
  if dist <= 63 then return 0.12 end
  return 0.02
end

-- A kicker's own odds: accuracy moves the curve about four yards either way.
function D.kickChance(dist, acc)
  return D.fgChance(dist - (acc - 70) * 0.2)
end

function D.patChance(acc)
  return min(0.995, 0.9 + acc * 0.001)
end

-- Net punt from yl by a punter of rating r. Returns the receiving team's yard line, the text and the net yards.
function D.punt(yl, g, r)
  local net = floor(27 + (r or 70) * 0.12) + g:random(0, 12)
  if yl + net >= 100 then return 20, "PUNT. TOUCHBACK", 80 - yl end
  return 100 - (yl + net), "PUNT " .. net .. " YARDS", net
end

-- Where a drive starts after a kickoff.
function D.kickoff(g)
  if g:random() < 0.6 then return 25 end
  return 14 + g:random(0, 22)
end

-- A team as the model sees it: lineup and unit ratings. L is the league module (passed in to avoid a require loop).
function D.side(L, C, tid)
  local lu = L.lineup(C, tid)
  return { tid = tid, lu = lu, u = L.units(C, tid, lu), abbr = T[tid].abbr, city = T[tid].city }
end

local function add(box, p, k, n)
  if not p or not box then return end
  local b = box[p.id]
  if not b then
    b = {}
    box[p.id] = b
  end
  b[k] = (b[k] or 0) + (n or 1)
end
D.add = add

local function last(p)
  return p and p.name:match("(%S+)$") or "NOBODY"
end
D.last = last

local function yards(n)
  return n .. (n == 1 and " YARD" or " YARDS")
end

local function weighted(g, list)
  local total = 0
  for _, e in ipairs(list) do total = total + e[2] end
  local r = g:random() * total
  for _, e in ipairs(list) do
    r = r - e[2]
    if r <= 0 then return e[1] end
  end
  return list[#list][1]
end

local function target(g, lu)
  local c = { { lu.WR[1], 30 }, { lu.WR[2], 24 }, { lu.WR[3], 16 }, { lu.TE[1], 16 }, { lu.RB[1], 12 } }
  if lu.WR4 then c[#c + 1] = { lu.WR4, 4 } end
  if lu.TE2 then c[#c + 1] = { lu.TE2, 3 } end
  return weighted(g, c)
end

local function runner(g, lu)
  local c = { { lu.RB[1], 78 }, { lu.QB[1], 6 } }
  if lu.RB2 then c[#c + 1] = { lu.RB2, 16 } end
  return weighted(g, c)
end

local WHO = {
  sack = { { "DL", 5 }, { "LB", 2 }, { "CB", 0.2 }, { "S", 0.4 } },
  int = { { "DL", 0.1 }, { "LB", 1 }, { "CB", 4 }, { "S", 3.5 } },
  pass = { { "DL", 0.3 }, { "LB", 2 }, { "CB", 3.5 }, { "S", 3 } },
  run = { { "DL", 2.5 }, { "LB", 4.5 }, { "CB", 1 }, { "S", 2 } },
}
local function defender(g, lu, kind)
  local c = {}
  for _, e in ipairs(WHO[kind]) do
    for _, p in ipairs(lu[e[1]]) do
      local skill = kind == "sack" and p.r[9] or (kind == "int" and p.r[11] or 70)
      c[#c + 1] = { p, e[2] * (0.4 + skill / 100) }
    end
  end
  return weighted(g, c)
end
D.defender = defender

-- A possession. box collects player statistics by id; stat collects the offence's team totals.
function D.new(off, def, yl, box, stat)
  return { off = off, def = def, yl = yl, down = 1, togo = min(10, 100 - yl), plays = 0, box = box, stat = stat or {} }
end

local function bump(d, k, n)
  d.stat[k] = (d.stat[k] or 0) + n
end

-- ctx: q, clock, qlen, lead (the offence's score minus the defence's), playoff. call: the defence's call (1..4);
-- nil lets the defence choose. edge: a bonus for the offence, from the difficulty level.
-- Returns { text, time, gain, kind, done, yl2, pts, defPts, from }.
-- done is nil while the drive goes on, else "td", "fg", "missfg", "punt", "downs", "int", "fumble" or "safety".
-- yl2 is where the other team takes over, measured from its own goal line.
-- Fourth down: punt, kick at goal or go for it. Returns the kick's event, or nil when the offence goes for it
-- (and on any other down).
local function fourth(d, ctx, g, edge, ev)
  if d.down ~= 4 then return nil end
  local off = d.off
  local ou = off.u
  local late = ctx.q >= 4 and ctx.clock < ctx.qlen * 0.4
  -- ctx.air: how far a kick carries at this ground today (1 on an ordinary day).
  local air = ctx.air or 1
  local dist = 100 - d.yl + 17
  local range = (33 + ou.kpow * 0.25) * air
  local behind = ctx.lead < 0 and late
  local go = (d.togo <= 1 and d.yl >= 55) or (d.togo <= 3 and d.yl >= 62 and dist > range)
  if behind and (ctx.lead < -3 or dist > range) and (d.yl > 35 or ctx.clock < ctx.qlen * 0.15) then go = true end
  if behind and ctx.lead >= -3 and dist <= range then go = false end
  if go then return nil end
  ev.time, ev.kind = TIME.kick, "kick"
  local k = off.lu.K[1]
  if dist <= range then
    add(d.box, k, "fa")
    if g:random() < D.kickChance(dist / air, ou.k) + edge then
      add(d.box, k, "fm")
      ev.done, ev.pts, ev.text = "fg", 3, last(k) .. " " .. dist .. " YARD FIELD GOAL IS GOOD"
    else
      ev.done, ev.text, ev.yl2 = "missfg", last(k) .. " MISSES FROM " .. dist, max(20, 100 - (d.yl - 7))
    end
  else
    local net
    ev.done = "punt"
    ev.yl2, ev.text, net = D.punt(d.yl, g, ou.p)
    add(d.box, off.lu.P[1], "pn")
    add(d.box, off.lu.P[1], "pd", net)
  end
  return ev
end

-- Flags: a few plays in a hundred are wiped out or helped along. Returns the flag's event or nil.
local function flagged(d, g, ev)
  local flag = g:random()
  if flag < 0.014 then
    local n = min(10, floor(d.yl / 2))
    d.yl, d.togo = d.yl - n, d.togo + n
    ev.text, ev.time, ev.kind, ev.gain = "HOLDING ON THE OFFENCE. " .. n .. " YARDS", 0, "flag", -n
    return ev
  elseif flag < 0.028 then
    local n = min(5, floor((100 - d.yl) / 2))
    d.yl = d.yl + n
    ev.text, ev.time, ev.kind, ev.gain = "OFFSIDE ON THE DEFENCE. " .. n .. " YARDS", 0, "flag", n
    if n >= d.togo then d.down, d.togo = 1, min(10, 100 - d.yl) else d.togo = d.togo - n end
    return ev
  end
end

-- How likely the offence is to throw on this down.
function D.passChance(d, ctx)
  local late = ctx.q >= 4 and ctx.clock < ctx.qlen * 0.4
  local passP = 0.56
  if d.togo >= 7 then passP = 0.68 elseif d.togo <= 2 then passP = 0.36 end
  if d.down == 3 and d.togo >= 4 then passP = 0.8 end
  if late and ctx.lead < 0 then passP = 0.86 elseif late and ctx.lead > 0 then passP = passP - 0.25 end
  local style = T[d.off.tid] and T.OFF[T[d.off.tid].off]
  return passP + (d.off.u.pass - d.off.u.run) * 0.004 + (style and style.pass or 0)
end

-- Moves the chains after a gain: safety, touchdown, first down or the next down.
local function settle(d, ev, gain)
  if d.yl + gain <= 0 then
    ev.gain, ev.done, ev.defPts, ev.yl2 = -d.yl, "safety", 2, 40
    ev.text = ev.text .. ". SAFETY"
    d.yl = 0
    return ev
  end
  if d.yl + gain >= 100 then
    ev.gain, ev.done, ev.pts = 100 - d.yl, "td", 6
    ev.text = ev.text .. ". TOUCHDOWN"
    d.yl = 100
    return ev
  end
  d.yl = d.yl + gain
  ev.gain = gain
  if gain >= d.togo then
    d.down, d.togo = 1, min(10, 100 - d.yl)
    bump(d, "fd", 1)
    ev.text = ev.text .. ". FIRST DOWN"
  else
    d.down, d.togo = d.down + 1, d.togo - gain
    if d.down > 4 then
      ev.done, ev.yl2 = "downs", 100 - d.yl
      ev.text = ev.text .. ". TURNOVER ON DOWNS"
    end
  end
  return ev
end

-- When the opponent's plays are run on the field, this settles what the field does not show before each one:
-- a fourth-down kick or a flag. Returns that event, or nil when a play should be run.
function D.before(d, ctx, g, edge)
  local ev = { time = TIME.run, gain = 0, from = d.yl }
  local out = fourth(d, ctx, g, edge or 0, ev) or flagged(d, g, ev)
  if out then d.plays = d.plays + 1 end
  return out
end

-- Books a play that was run on the field: r is its result from gridiron.sim (kind, spot in field yards from
-- the offence's own goal line plus 10, and who threw, caught, carried, tackled or took it away).
function D.live(d, r)
  local off = d.off
  local ev = { time = TIME.run, gain = 0, from = d.yl }
  d.plays = d.plays + 1
  local qb = r.passer or off.lu.QB[1]
  local gain = max(0, min(100, floor(r.spot - 10 + 0.5))) - d.yl
  local back = max(1, min(99, floor(110 - r.spot + 0.5)))
  if r.kind == "int" then
    add(d.box, qb, "pa")
    add(d.box, qb, "pi")
    add(d.box, r.intBy, "it")
    bump(d, "to", 1)
    ev.done, ev.time, ev.kind = "int", TIME.oob, "int"
    local who = r.intBy and last(r.intBy) or "THE DEFENCE"
    if r.defTD then
      ev.defPts, ev.yl2, ev.text = 6, 25, who .. " PICKS IT OFF AND SCORES!"
    else
      ev.yl2, ev.text = r.touchback and 20 or back, "INTERCEPTED BY " .. who .. "!"
    end
    return ev
  end
  if r.kind == "incomplete" then
    add(d.box, qb, "pa")
    ev.text, ev.time, ev.kind = last(qb) .. " THROWS INCOMPLETE", TIME.incomplete, "inc"
    if r.note then ev.text = ev.text .. ". " .. r.note end
    return settle(d, ev, 0)
  end
  if r.kind == "fumble" and r.lost then
    add(d.box, r.carrier, "fl")
    bump(d, "to", 1)
    ev.done, ev.kind = "fumble", "fumble"
    ev.text = (r.carrier and last(r.carrier) or "THE BALL CARRIER") .. " FUMBLES! " .. (r.recover and last(r.recover) .. " HAS IT" or "THE DEFENCE HAS IT")
    if r.defTD then ev.defPts, ev.yl2 = 6, 25 else ev.yl2 = back end
    return ev
  end
  if r.kind == "td" then gain = 100 - d.yl elseif r.kind == "safety" then gain = -d.yl end
  if r.sack then
    ev.time, ev.kind = TIME.sack, "sack"
    ev.text = last(qb) .. " SACKED" .. (r.tackler and " BY " .. last(r.tackler) or "") .. ". LOSS OF " .. -gain
    add(d.box, r.tackler, "sk")
    add(d.box, r.tackler, "tk")
    bump(d, "pyd", gain)
    return settle(d, ev, gain)
  end
  if r.passer and r.caught then
    local rec = r.target
    ev.kind, ev.time = "pass", r.kind == "oob" and TIME.oob or TIME.complete
    ev.text = last(qb) .. " TO " .. last(rec) .. " FOR " .. yards(gain)
    add(d.box, qb, "pa")
    add(d.box, qb, "pc")
    add(d.box, qb, "py", gain)
    add(d.box, rec, "rc")
    add(d.box, rec, "cy", gain)
    bump(d, "pyd", gain)
    if r.kind == "td" then
      add(d.box, qb, "pt")
      add(d.box, rec, "ct")
    end
  else
    local rb = r.carrier or qb
    ev.kind, ev.time = "run", r.kind == "oob" and TIME.oob or TIME.run
    if gain > 0 then
      ev.text = last(rb) .. " RUNS FOR " .. yards(gain)
    elseif gain == 0 then
      ev.text = last(rb) .. " STUFFED FOR NO GAIN"
    else
      ev.text = last(rb) .. " STOPPED. LOSS OF " .. -gain
    end
    add(d.box, rb, "ra")
    add(d.box, rb, "ry", gain)
    bump(d, "ryd", gain)
    if r.kind == "td" then add(d.box, rb, "rt") end
  end
  add(d.box, r.tackler, "tk")
  return settle(d, ev, gain)
end

function D.step(d, ctx, g, call, edge)
  edge = edge or 0
  local off, def = d.off, d.def
  local ou, du = off.u, def.u
  local late = ctx.q >= 4 and ctx.clock < ctx.qlen * 0.4
  local ev = { time = TIME.run, gain = 0, from = d.yl }
  d.plays = d.plays + 1

  if not call then
    -- A club with an identity on defence makes its favourite call more often: 2 blitz, 3 run stop, 4 deep.
    local lean = def.tid and T[def.tid] and ({ rush = 2, wall = 3, hawks = 4 })[T[def.tid].def]
    if lean and g:random() < 0.28 and not (lean == 4 and d.togo <= 3) and not (lean == 3 and d.togo >= 8) then call = lean end
  end
  if not call then
    local r = g:random()
    if d.togo <= 2 then
      call = r < 0.5 and 3 or (r < 0.75 and 2 or 1)
    elseif d.down == 3 and d.togo >= 7 then
      call = r < 0.45 and 4 or (r < 0.75 and 2 or 1)
    else
      call = r < 0.55 and 1 or (r < 0.7 and 2 or (r < 0.85 and 3 or 4))
    end
  end
  local c = CALL[call]

  local kick = fourth(d, ctx, g, edge, ev)
  if kick then return kick end

  local passP = D.passChance(d, ctx)
  local dp, dr = (ou.pass - du.pdef) / 10, (ou.run - du.rdef) / 10
  local qb = off.lu.QB[1]
  local gain = 0

  if flagged(d, g, ev) then return ev end

  if g:random() < passP then
    ev.kind = "pass"
    local r = g:random()
    local sackP = 0.05 * c.sack * (1 + (du.rush - ou.pblk) * 0.02)
    local intP = 0.02 * c.int * (1 - dp * 0.25) * (1 - edge * 2)
    -- Ball hawks in the secondary take more away; a clutch passer is steadier late in a one-score game.
    local hawks = 0
    for _, pos in ipairs({ "CB", "S" }) do
      for _, p in ipairs(def.lu[pos] or {}) do
        if P.hasTrait(p, "hawk") then hawks = hawks + 1 end
      end
    end
    intP = intP * (1 + min(3, hawks) * 0.12)
    local nerve = (late and math.abs(ctx.lead) <= 8 and P.hasTrait(qb, "clutch")) and 0.05 or 0
    if r < sackP then
      local who = defender(g, def.lu, "sack")
      gain = -g:random(3, 9)
      ev.time, ev.kind = TIME.sack, "sack"
      ev.text = last(qb) .. " SACKED BY " .. last(who) .. ". LOSS OF " .. -gain
      add(d.box, who, "sk")
      add(d.box, who, "tk")
    elseif r < sackP + intP then
      local who = defender(g, def.lu, "int")
      add(d.box, qb, "pa")
      add(d.box, qb, "pi")
      add(d.box, who, "it")
      bump(d, "to", 1)
      ev.done, ev.time, ev.kind = "int", TIME.oob, "int"
      if g:random() < 0.07 then
        ev.defPts, ev.yl2 = 6, 25
        ev.text = last(who) .. " PICKS IT OFF AND SCORES!"
      else
        ev.yl2 = max(1, 100 - min(99, d.yl + g:random(4, 18)))
        ev.text = "INTERCEPTED BY " .. last(who) .. "!"
      end
      return ev
    elseif g:random() < 0.64 + dp * 0.04 + c.comp + edge + nerve then
      local rec = target(g, off.lu)
      gain = 3 + floor(-math.log(1 - g:random() * 0.999) * 7.4 * c.yds * (1 + dp * 0.07))
      if g:random() < 0.055 * c.big * (1 + dp * 0.2) * (P.hasTrait(rec, "deep") and 1.6 or 1) then gain = gain + g:random(15, 40) end
      gain = min(gain, 100 - d.yl)
      ev.time = g:random() < 0.18 and TIME.oob or TIME.complete
      ev.text = last(qb) .. " TO " .. last(rec) .. " FOR " .. yards(gain)
      add(d.box, qb, "pa")
      add(d.box, qb, "pc")
      add(d.box, qb, "py", gain)
      add(d.box, rec, "rc")
      add(d.box, rec, "cy", gain)
      add(d.box, defender(g, def.lu, "pass"), "tk")
      bump(d, "pyd", gain)
      if d.yl + gain >= 100 then
        add(d.box, qb, "pt")
        add(d.box, rec, "ct")
      end
    else
      add(d.box, qb, "pa")
      ev.text, ev.time, ev.kind = last(qb) .. " THROWS INCOMPLETE", TIME.incomplete, "inc"
    end
  else
    ev.kind = "run"
    local rb = runner(g, off.lu)
    gain = floor((g:random() + g:random() + g:random()) / 3 * 13.5 - 2.5 + c.run + dr * 0.75 + edge * 10 + 0.5)
    if g:random() < 0.04 * min(1, c.big) * (1 + dr * 0.2) then gain = gain + g:random(10, 35) end
    gain = max(min(gain, 100 - d.yl), -d.yl)
    add(d.box, rb, "ra")
    add(d.box, rb, "ry", gain)
    add(d.box, defender(g, def.lu, "run"), "tk")
    bump(d, "ryd", gain)
    local grip = rb.pos == "RB" and rb.r[10] or 60
    if g:random() < 0.009 * (1 + (70 - grip) * 0.02) * (P.hasTrait(rb, "butter") and 2 or 1) then
      add(d.box, rb, "fl")
      bump(d, "to", 1)
      ev.done, ev.text, ev.kind = "fumble", last(rb) .. " FUMBLES! THE DEFENCE HAS IT", "fumble"
      ev.yl2 = max(1, min(99, 100 - (d.yl + max(0, gain))))
      return ev
    end
    if gain > 0 then
      ev.text = last(rb) .. " RUNS FOR " .. yards(gain)
    elseif gain == 0 then
      ev.text = last(rb) .. " STUFFED FOR NO GAIN"
    else
      ev.text = last(rb) .. " STOPPED. LOSS OF " .. -gain
    end
    if d.yl + gain >= 100 then add(d.box, rb, "rt") end
  end
  return settle(d, ev, gain)
end

-- The try after a touchdown. lead is the scoring team's lead before the touchdown. Returns points and text.
function D.convert(d, ctx, g)
  local k = d.off.lu.K[1]
  local lead = ctx.lead + 6
  if ctx.q >= 4 and (lead == -2 or lead == -5 or lead == 1 or lead == -10) then
    local ok = g:random() < 0.47 + (d.off.u.off - d.def.u.def) * 0.005
    return ok and 2 or 0, ok and "TWO-POINT TRY IS GOOD" or "TWO-POINT TRY FAILS"
  end
  add(d.box, k, "xa")
  if g:random() < D.patChance(d.off.u.k) then
    add(d.box, k, "xm")
    return 1, "EXTRA POINT IS GOOD"
  end
  return 0, "EXTRA POINT IS NO GOOD"
end

-- Who gets hurt in a game. Returns { { p, weeks } }.
function D.injuries(side, g, rate)
  local out = {}
  for _, pos in ipairs(P.ORDER) do
    for _, p in ipairs(side.lu[pos]) do
      local risk = 0.011 * (rate or 1) * (1 + (70 - p.r[P.DUR]) * 0.02)
      if pos == "K" or pos == "P" then risk = risk * 0.1 end
      if P.hasTrait(p, "ironman") then risk = risk * 0.4 elseif P.hasTrait(p, "glass") then risk = risk * 2 end
      if p.inj == 0 and g:random() < risk then
        local weeks = 1 + floor(-math.log(1 - g:random() * 0.98) * 2.2)
        if P.hasTrait(p, "ironman") then weeks = max(1, floor(weeks / 2)) end
        out[#out + 1] = { p, min(weeks, 14) }
      end
    end
  end
  return out
end

-- Plays a whole game between two sides. o: qlen (seconds per quarter), playoff.
-- Returns { hs, as, box, stat = { home, away }, ot, plays, scoring }.
function D.game(home, away, g, o)
  local qlen = o.qlen or 120
  local sides = { home, away }
  local score = { 0, 0 }
  local box, stat = {}, { {}, {} }
  local ctx = { q = 1, clock = qlen, qlen = qlen, playoff = o.playoff }
  local scoring = {}
  local first = g:random(2)
  local poss, yl = first, D.kickoff(g)
  local plays, ot, otDrives = 0, false, 0
  local over = false

  local function points(side, n, text)
    score[side] = score[side] + n
    scoring[#scoring + 1] = { q = ctx.q, side = side, text = text, h = score[1], a = score[2] }
  end

  while not over do
    local d = D.new(sides[poss], sides[3 - poss], yl, box, stat[poss])
    local nextPoss, nextYl = 3 - poss, 25
    local expired = false
    while true do
      ctx.lead = score[poss] - score[3 - poss]
      local ev = D.step(d, ctx, g)
      plays = plays + 1
      ctx.clock = ctx.clock - ev.time
      if ev.kind ~= "flag" and ev.kind ~= "kick" then stat[poss].plays = (stat[poss].plays or 0) + 1 end
      if ev.done then
        if ev.done == "td" then
          points(poss, 6 + D.convert(d, ctx, g), ev.text)
          nextYl = D.kickoff(g)
        elseif ev.done == "fg" then
          points(poss, 3, ev.text)
          nextYl = D.kickoff(g)
        elseif ev.defPts == 6 then
          points(3 - poss, 6 + (g:random() < 0.94 and 1 or 0), ev.text)
          nextPoss, nextYl = poss, D.kickoff(g)
        elseif ev.defPts == 2 then
          points(3 - poss, 2, ev.text)
          nextYl = ev.yl2
        else
          nextYl = ev.yl2
        end
        break
      end
      if ctx.clock <= 0 then
        if ctx.q == 2 or ctx.q >= 4 then
          expired = true
          break
        end
        ctx.q, ctx.clock = ctx.q + 1, qlen
      end
      if plays > 2000 then break end
    end

    if ot then
      otDrives = otDrives + 1
      if score[1] ~= score[2] and (otDrives >= 2 or expired) then over = true end
    end
    if not over and (expired or ctx.clock <= 0) then
      if ctx.q == 2 then
        ctx.q, ctx.clock = 3, qlen
        nextPoss, nextYl = 3 - first, D.kickoff(g)
      elseif ctx.q >= 4 then
        if score[1] ~= score[2] then
          over = true
        elseif ctx.q == 4 or o.playoff then
          ot, otDrives = true, 0
          ctx.q, ctx.clock = ctx.q + 1, qlen
          nextPoss, nextYl = g:random(2), D.kickoff(g)
        else
          over = true
        end
      else
        ctx.q, ctx.clock = ctx.q + 1, qlen
      end
    end
    if plays > 2000 then over = true end
    poss, yl = nextPoss, nextYl
  end

  for i = 1, 2 do
    stat[i].yds = (stat[i].pyd or 0) + (stat[i].ryd or 0)
  end
  return { hs = score[1], as = score[2], box = box, stat = stat, ot = ot, plays = plays, scoring = scoring }
end

return D
