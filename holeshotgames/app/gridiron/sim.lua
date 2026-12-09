local retro = require("lib.retro")
local input = require("lib.input")
local fx = require("lib.fx")
local sfx = require("lib.sfx")
local sprites = require("lib.sprites")
local F = require("gridiron.field")
local P = require("gridiron.players")

-- One live play: 22 players, the ball, and everything between the snap and the whistle.
-- Positions and speeds are in yards and yards per second; the offence always attacks +x.
local sqrt, min, max, abs, floor = math.sqrt, math.min, math.max, math.abs, math.floor
local random = love.math.random
local MID, WID = F.MID, F.WID
local DT = 1 / 60
local ACCEL = 30
local TACKLE_R, CATCH_R, BLOCK_R = 1.05, 1.4, 1.2
local STAMINA = 2.2
local LABELS = { "a", "b", "x", "y", "l" }
local CHIP = { a = "red", b = "gold", x = "purple", y = "green", l = "sky" }

-- spd: ball speed. arc and lift set how high it climbs. err scales the miss distance.
local THROW = {
  touch = { spd = 25, arc = 0.10, lift = 0.6, err = 1 },
  bullet = { spd = 34, arc = 0.04, lift = 0.3, err = 0.9 },
  lob = { spd = 18, arc = 0.22, lift = 1.5, err = 1.25 },
}
-- t: how long the move protects the runner. brk: how much it lowers a tackler's chance. spd: speed while it lasts.
local MOVES = {
  stiff = { t = 0.45, cd = 1.6, brk = 0.16, spd = 0.9 },
  spin = { t = 0.40, cd = 2.0, brk = 0.2, spd = 0.82 },
  juke = { t = 0.30, cd = 1.4, brk = 0.16, spd = 0.95 },
}

local S = { phase = "idle", players = {}, off = {}, def = {}, ball = { state = "dead", x = 0, y = 0, z = 0 }, acc = 0, time = 0, t = 0 }
local sheet, quads
local order = {}
local record -- set further down: saves one frame of the play for the replay

function S.load()
  sheet = sprites.sheet("gridiron")
  local m = sheet.meta
  quads = { ball = {} }
  for row = 0, 3 do
    quads[row] = {}
    for f = 0, m.frames.cheer + m.frames.cheerN - 1 do
      quads[row][f] = sprites.quad(sheet, f * m.cw, row * m.ch, m.cw, m.ch)
    end
  end
  for i = 0, m.ball.n - 1 do
    quads.ball[i] = sprites.quad(sheet, i * m.ball.size, m.ball.y, m.ball.size, m.ball.size)
  end
end

local function clamp(v, a, b)
  return max(a, min(b, v))
end

local function dist(ax, ay, bx, by)
  local dx, dy = bx - ax, by - ay
  return sqrt(dx * dx + dy * dy)
end

local function speedOf(p)
  return sqrt(p.vx * p.vx + p.vy * p.vy)
end

local function steer(p, wx, wy)
  local ax, ay = wx - p.vx, wy - p.vy
  local a = sqrt(ax * ax + ay * ay)
  local m = (p.accel or ACCEL) * DT
  if a > m then ax, ay = ax / a * m, ay / a * m end
  p.vx, p.vy = p.vx + ax, p.vy + ay
end

-- k scales the player's top speed; arrive slows him as he reaches the spot.
local function seek(p, tx, ty, k, arrive)
  local dx, dy = tx - p.x, ty - p.y
  local d = sqrt(dx * dx + dy * dy)
  if d < 0.1 then return steer(p, 0, 0) end
  local sp = p.spd * (k or 1)
  if arrive then sp = sp * min(1, d / 0.9) end
  steer(p, dx / d * sp, dy / d * sp)
end

local function say(text, p, color, scale)
  fx.popup(text, clamp(F.sx(p.x), 30, retro.W - 30), clamp(F.sy(p.y) - 28, F.TOP + 12, F.TOP + F.VIEW - 20), color, scale)
end

-- pl is the roster player who fills the spot; his ratings become the numbers the play runs on.
local function make(team, pos, x, y, pl)
  local p = {
    team = team, pos = pos, x = x, y = y, vx = 0, vy = 0, hx = x, hy = y, face = team == "off" and 1 or -1,
    state = "ok", timer = 0, tcd = 0, noBlock = 0, poseT = 0, stride = random() * 6, skin = pl.id % 2 + 1, role = "block",
    pl = pl,
  }
  for k, v in pairs(P.field(pl, pos)) do p[k] = v end
  S.players[#S.players + 1] = p
  local side = team == "off" and S.off or S.def
  side[#side + 1] = p
  return p
end

local function pickCall(down, togo)
  local r = random()
  if togo <= 2 then return r < 0.45 and "blitz" or (r < 0.8 and "man2" or "zone3") end
  if down >= 3 and togo >= 7 then return r < 0.5 and "zone3" or (r < 0.8 and "man2" or "blitz") end
  return r < 0.4 and "man2" or (r < 0.75 and "zone3" or "blitz")
end

-- The defence lines up on what it can see (where the receivers stand), never on the play that was called.
local function defence(o)
  local los = S.los
  local function at(dx)
    return min(119, los + dx)
  end
  local dl, lb, cb, sf = {}, {}, {}, {}
  local lu = o.def
  for i = 1, 4 do
    dl[i] = make("def", "DL", at(0.9), MID + (i - 2.5) * 2.8, lu.DL[i])
    dl[i].assign = { type = "rush" }
  end
  for i = 1, 3 do lb[i] = make("def", "LB", at(4.5), MID + (i - 2) * 5.5, lu.LB[i]) end
  local far, near
  for _, p in ipairs(S.skill) do
    if p.y < MID - 8 and (not far or p.y < far.y) then far = p end
    if p.y > MID + 8 and (not near or p.y > near.y) then near = p end
  end
  cb[1] = make("def", "CB", at(5), far and far.y or MID - 14, lu.CB[1])
  cb[2] = make("def", "CB", at(5), near and near.y or MID + 14, lu.CB[2])
  sf[1] = make("def", "S", at(13), MID - 9, lu.S[1])
  sf[2] = make("def", "S", at(13), MID + 9, lu.S[2])
  for _, d in ipairs(S.def) do
    d.assign = d.assign or { type = "zone", x = d.x, y = d.y }
    d.rx, d.ry = d.x, d.y
  end

  local taken = {}
  local function man(d, p)
    if not p then return end
    d.assign = { type = "man", target = p }
    d.rx, d.ry = p.x, p.y
    taken[p] = true
  end
  local function zone(d, dx, y, deep)
    d.assign = { type = "zone", x = at(dx), y = y, deep = deep }
  end
  local function nextFree(y)
    local best, bd
    for _, p in ipairs(S.eligible) do
      local dd = abs(p.y - y)
      if not taken[p] and (not best or dd < bd) then best, bd = p, dd end
    end
    return best
  end

  S.call = pickCall(o.down, o.togo)
  if S.call == "zone3" then
    zone(cb[1], 14, 8, true)
    zone(cb[2], 14, WID - 8, true)
    zone(sf[1], 16, MID, true)
    zone(sf[2], 7, WID - 10)
    zone(lb[1], 6, 10)
    zone(lb[2], 5, MID - 3)
    zone(lb[3], 5, MID + 7)
  else
    man(cb[1], far)
    man(cb[2], near)
    if S.call == "blitz" then
      lb[2].assign = { type = "rush" }
      lb[3].assign = { type = "rush" }
      man(sf[2], nextFree(sf[2].y))
      man(lb[1], nextFree(lb[1].y))
      zone(sf[1], 15, MID, true)
    else
      for i = 1, 3 do man(lb[i], nextFree(lb[i].y)) end
      zone(sf[1], 15, MID - 12, true)
      zone(sf[2], 15, MID + 12, true)
    end
  end

  for _, d in ipairs(S.def) do
    if d.assign.type == "rush" then
      local best, bd
      for _, p in ipairs(S.off) do
        local dd = abs(p.y - d.y)
        if p.pos == "OL" and not p.target and (not best or dd < bd) then best, bd = p, dd end
      end
      if best then best.target, d.claimedBy = d, best end
    end
  end
end

-- Who fills a skill slot: the best man left at the position, then whoever is closest to it.
local FILL = {
  WR = { "WR1", "WR2", "WR3", "WR4", "TE2", "RB2", "TE1", "RB1" },
  TE = { "TE1", "TE2", "WR4", "RB2", "WR3", "WR2" },
  RB = { "RB1", "RB2", "WR4", "TE2", "WR3" },
  FB = { "RB2", "TE2", "TE1", "RB1", "WR4", "WR3" },
}
local function fill(lu, pos, used)
  local named = {
    WR1 = lu.WR[1], WR2 = lu.WR[2], WR3 = lu.WR[3], WR4 = lu.WR4, TE1 = lu.TE[1], TE2 = lu.TE2, RB1 = lu.RB[1], RB2 = lu.RB2,
  }
  for _, key in ipairs(FILL[pos]) do
    local pl = named[key]
    if pl and not used[pl] then
      used[pl] = true
      return pl
    end
  end
  for _, key in ipairs({ "WR1", "WR2", "WR3", "WR4", "TE1", "TE2", "RB1", "RB2" }) do
    local pl = named[key]
    if pl and not used[pl] then
      used[pl] = true
      return pl
    end
  end
  return lu.QB[1]
end

-- o: diff (difficulty row), kits = { off = team, def = team }, off and def (lineups from the league), down, togo,
-- preview (offence only, for the huddle).
local function reset(play, los, o)
  S.play, S.los, S.diff, S.kits = play, los, o.diff, o.kits
  S.players, S.off, S.def = {}, {}, {}
  S.phase, S.t, S.acc = "pre", 0, 0
  S.result, S.carrier, S.charge, S.runner, S.mesh, S.thrown, S.caught, S.pickedBy = nil, nil, nil, nil, nil, nil, false, nil
  S.intercepted, S.scramble, S.handed, S.downfield = false, false, false, false
  S.runBlock = play.kind == "run"
  S.readT = 99
  S.stamina = STAMINA
  S.cd = { stiff = 0, spin = 0, juke = 0 }
  S.byLabel, S.eligible, S.skill = {}, {}, {}
  S.returning, S.fumbler, S.fumbleBy, S.chaser = false, nil, nil, nil
  S.frames, S.rp, S.tail, S.ticks = {}, nil, 0, 0
end

function S.setup(play, los, o)
  reset(play, los, o)

  local used = {}
  for i = 1, 5 do make("off", "OL", los - 0.7, MID + (i - 3) * 1.5, o.off.OL[i]) end
  S.qb = make("off", "QB", los + play.qb[1], MID + play.qb[2], o.off.QB[1])
  S.qb.role = "qb"
  -- Starters are placed before the men who only fill in, whatever order the play lists its slots in.
  local who = {}
  for _, want in ipairs({ "RB", "TE", "WR", "FB" }) do
    for i, s in ipairs(play.slots) do
      if s.pos == want then who[i] = fill(o.off, want, used) end
    end
  end
  for i, s in ipairs(play.slots) do
    local p = make("off", s.pos, los + s.dx, clamp(MID + s.dy, 2, WID - 2), who[i])
    local side = s.dy < 0 and -1 or 1
    p.role = s.role
    S.skill[i] = p
    if s.route then
      local pts = {}
      for k, w in ipairs(s.route) do
        pts[k] = { clamp(p.x + w[1], 1, 118.5), clamp(p.y + w[2] * side, 1.5, WID - 1.5) }
      end
      local last, prev = pts[#pts], pts[#pts - 1] or { p.x, p.y }
      local d = max(0.01, dist(prev[1], prev[2], last[1], last[2]))
      p.route = { pts = pts, i = 1, after = s.after or "go", delay = s.delay or 0, gx = (last[1] - prev[1]) / d, gy = (last[2] - prev[2]) / d }
    end
    if s.role == "route" then
      local label = LABELS[#S.eligible + 1]
      p.label = label
      S.eligible[#S.eligible + 1] = p
      S.byLabel[label] = p
    end
  end
  if play.handoff then
    S.runner = S.skill[play.handoff.slot]
    S.mesh = { los + play.handoff.mesh[1], MID + play.handoff.mesh[2] }
  end
  S.ball = { state = "held", x = los - 0.4, y = MID, z = 0 }
  if not o.preview then defence(o) end
end

function S.snap()
  S.phase, S.t, S.acc = "live", 0, 0
  S.ball.holder, S.carrier = S.qb, S.qb
  if S.play.keeper then
    S.scramble, S.handed = true, true
    S.readT = (S.play.read or 0) + S.diff.react * 0.5
    S.qb.auto = true
    -- keeper may be a path of { dx, dy } spots from the ball; plain true is a sneak straight ahead.
    local path = type(S.play.keeper) == "table" and S.play.keeper or { { 3, 0 } }
    local pts = {}
    for i, w in ipairs(path) do pts[i] = { clamp(S.los + w[1], 1, 118), clamp(MID + w[2], 1.5, WID - 1.5) } end
    S.qb.route = { pts = pts, i = 1 }
  elseif S.play.handoff then
    S.readT = S.play.handoff.t + S.diff.react
  elseif S.play.drop then
    -- A quarterback under centre drops to his spot by himself until the player moves him.
    S.qb.auto = true
    S.qb.route = { pts = { { S.los + S.play.drop[1], MID + S.play.drop[2] } }, i = 1 }
  end
  sfx.play("drum")
end

-- A kickoff return. The kicking team lines up on its 35 (x 75) and the ball comes down near the returner's goal
-- line; the returner stands in as S.qb so the running controls work as they do for any ball carrier.
-- o: diff, kits, off (the returning lineup), def (the kicking lineup).
function S.setupReturn(o)
  reset({ name = "KICK RETURN", kind = "return", slots = {}, qb = { 0, 0 } }, 72, o)
  S.returning, S.runBlock = true, true
  local lu, dl = o.off, o.def
  local back
  for _, pl in ipairs({ lu.RB2, lu.WR[3], lu.WR4, lu.RB[1], lu.WR[2] }) do
    if pl and (not back or pl.r[P.SPD] > back.r[P.SPD]) then back = pl end
  end
  local lx, ly = 12 + random() * 8, MID + (random() * 2 - 1) * 13
  S.landing = { lx, ly }
  S.qb = make("off", "RB", lx + 1.5, MID, back or lu.QB[1])
  S.qb.role = "return"
  local used = { [S.qb.pl] = true }
  local function blocker(pl, x, y, set)
    if not pl or used[pl] then return end
    used[pl] = true
    local p = make("off", "TE", x, y, pl)
    p.setX = set
    return p
  end
  for i = 1, 5 do blocker(lu.OL[i], 56, MID + (i - 3) * 8, 42) end
  local wedge = { lu.TE[1], lu.TE2, lu.WR[1], lu.WR[2], lu.RB[1], lu.WR[3], lu.WR4, lu.RB2 }
  local spots = { { 40, MID - 13, 31 }, { 40, MID - 4, 30 }, { 40, MID + 4, 30 }, { 40, MID + 13, 31 }, { 26, MID, 22 } }
  local k = 1
  for _, pl in ipairs(wedge) do
    local sp = spots[k]
    if sp and blocker(pl, sp[1], sp[2], sp[3]) then k = k + 1 end
  end
  local cover = {}
  for _, pos in ipairs({ "LB", "CB", "S", "DL" }) do
    for _, pl in ipairs(dl[pos]) do cover[#cover + 1] = pl end
  end
  for i, pl in ipairs(cover) do
    if i > 11 then break end
    local last = i == 11
    local d = make("def", pl.pos, last and 82 or 74, last and MID or 3 + (i - 1) * (WID - 6) / 9, pl)
    d.assign = { type = "rush" }
    d.late = last
  end
  S.ball = { state = "held", x = 75, y = MID, z = 0 }
end

-- The kick itself: the ball hangs for a little under three seconds.
function S.kick()
  S.phase, S.t, S.acc = "live", 0, 0
  local lx, ly = S.landing[1], S.landing[2]
  S.ball = {
    state = "air", x = 75, y = MID, z = 1, fx = 75, fy = MID, tx = lx, ty = ly, t = 0,
    T = 2.3 + (75 - lx) * 0.008, peak = 9, target = S.qb, kind = "kick", tried = {},
  }
  S.carrier, S.scramble, S.handed, S.readT = nil, true, true, 0
  sfx.play("kick")
end

local function finish(kind, r)
  if S.phase ~= "live" then return end
  r = r or {}
  r.kind = kind
  r.spot = clamp(r.spot or S.los, 0, 120)
  if kind == "int" then
    r.defTD = r.spot <= 10
    r.touchback = r.spot >= 110
  elseif kind == "fumble" and r.lost and r.spot <= 10 then
    r.defTD = true
  elseif (kind == "tackle" or kind == "oob" or kind == "fumble") and r.spot <= 10 and not S.returning then
    r.kind = "safety"
  end
  local th = S.thrown
  if th then
    r.passer, r.target, r.caught = S.qb.pl, th.pl, S.caught
  end
  if S.carrier and S.carrier.team == "off" then r.carrier = S.carrier.pl end
  if S.fumbler then r.carrier = S.fumbler.pl end
  S.result = r
  S.phase = "done"
  S.charge = nil
  if S.ball.state == "air" then S.ball.state = "dead" end
end

local function protect()
  local c = S.carrier
  if c and c.team == "off" then return c.x, c.y end
  return S.qb.x, S.qb.y
end

local function goDownfield()
  S.downfield = true
  for _, p in ipairs(S.off) do
    if p.role == "route" then p.role, p.target = "block", nil end
  end
end

-- A defender the runner has already passed is chasing from behind; blocking him would be a block in the back.
local function beaten(d)
  local c = S.carrier
  return c and c.team == "off" and (c ~= S.qb or S.scramble) and c.x > d.x + 0.8
end

local function findThreat(p)
  local pass = not S.runBlock and not S.downfield
  local best, bd
  for _, d in ipairs(S.def) do
    if d.state == "ok" and d.noBlock <= 0 and (not d.claimedBy or d.claimedBy == p) and (not pass or d.assign.type == "rush")
      and not beaten(d) then
      local dd = dist(p.x, p.y, d.x, d.y)
      if dd < (pass and 8 or 10) and (not best or dd < bd) then best, bd = d, dd end
    end
  end
  return best
end

local function blockerTick(p)
  local d = p.target
  if d and (d.state ~= "ok" or d.claimedBy ~= p or d.noBlock > 0 or beaten(d)) then
    if d.claimedBy == p then d.claimedBy = nil end
    p.target, d = nil, nil
  end
  if not d then
    d = findThreat(p)
    if d then p.target, d.claimedBy = d, p end
  end
  if not d then
    local c = S.carrier
    if (S.runBlock or S.downfield) and c and c.team == "off" then
      seek(p, c.x + 4, c.y + clamp(p.y - c.y, -4, 4), 0.9)
    else
      seek(p, p.hx - 1, p.hy, 0.6, true)
    end
    return
  end
  local gx, gy = protect()
  seek(p, d.x + (gx - d.x) * 0.2, d.y + (gy - d.y) * 0.2, 1)
  if dist(p.x, p.y, d.x, d.y) < BLOCK_R then
    p.state, d.state = "engaged", "engaged"
    p.eng, d.eng = d, p
    d.shedT, d.shedN = 0.5, 0
  end
end

-- A blocked defender and his blocker move as a pair. The defender rolls to shed once every half second.
local function engagedTick(d)
  local b = d.eng
  local c = S.carrier
  local gx, gy = protect()
  local dx, dy = gx - d.x, gy - d.y
  local dd = max(0.01, sqrt(dx * dx + dy * dy))
  local drive = S.runBlock or S.downfield
  local vx, vy
  if drive then
    vx, vy = clamp(0.9 + (b.rblk - d.shed) * 0.02, 0.2, 1.6), dy / dd * 0.4
  else
    local push = clamp((0.6 + (d.rush - b.blk) * 0.02) * S.diff.rush, 0.15, 1.5)
    vx, vy = dx / dd * push, dy / dd * push
  end
  d.vx, d.vy, b.vx, b.vy = vx, vy, vx, vy
  b.x = b.x + (d.x + dx / dd * 0.9 - b.x) * 0.2
  b.y = b.y + (d.y + dy / dd * 0.9 - b.y) * 0.2
  d.face = b.x < d.x and -1 or 1
  b.face = -d.face
  d.shedT = d.shedT - DT
  if d.shedT > 0 then return end
  d.shedT, d.shedN = 0.5, d.shedN + 1
  local edge = drive and d.shed - b.rblk or d.rush - b.blk
  local p = (drive and 0.1 or 0.045 * S.diff.rush) + edge * 0.003 + d.shedN * 0.008
  -- Receivers and backs do not hold a block for long, and nobody holds one on a man the runner has passed.
  if drive and b.pos ~= "OL" then p = p + 0.1 end
  if c and c.team == "off" and (c ~= S.qb or S.scramble) and dist(d.x, d.y, c.x, c.y) < 4 then p = p * 2.5 + 0.1 end
  if beaten(d) then p = 1 end
  if random() < p then
    d.state, d.eng, d.claimedBy, d.noBlock = "ok", nil, nil, 1.2
    b.state, b.eng, b.target, b.timer = "stun", nil, nil, 0.8
  end
end

local function followPath(p)
  local r = p.route
  local wp = r.pts[r.i]
  if dist(p.x, p.y, wp[1], wp[2]) < 0.6 then
    r.i = r.i + 1
  else
    seek(p, wp[1], wp[2], 1)
  end
end

local function routeTick(p)
  local b, r = S.ball, p.route
  if b.state == "air" and b.target == p then return seek(p, b.tx, b.ty, 1, true) end
  if S.t < r.delay then return steer(p, 0, 0) end
  if r.i <= #r.pts then
    followPath(p)
  elseif r.after == "go" and p.x < 118 and p.y > 2 and p.y < WID - 2 then
    steer(p, r.gx * p.spd, r.gy * p.spd)
  else
    steer(p, 0, 0)
  end
end

-- Where a receiver will be after T seconds if he keeps running his route.
local function predict(p, T)
  local r = p.route
  if p.role ~= "route" or not r or S.t < r.delay then return p.x + p.vx * T, p.y + p.vy * T end
  local x, y, left, i = p.x, p.y, p.spd * T, r.i
  while left > 0 and i <= #r.pts do
    local wp = r.pts[i]
    local d = dist(x, y, wp[1], wp[2])
    if d <= left then
      x, y, left, i = wp[1], wp[2], left - d, i + 1
    else
      x, y, left = x + (wp[1] - x) / d * left, y + (wp[2] - y) / d * left, 0
    end
  end
  if left > 0 and r.after == "go" then x, y = x + r.gx * left, y + r.gy * left end
  return clamp(x, 1, 118.5), clamp(y, 1.5, WID - 1.5)
end

-- Runs to where the carrier will be, not to where he is. k scales the chaser's top speed.
local function pursue(d, c, k)
  k = k or 1
  local tx, ty = c.x, c.y
  for _ = 1, 3 do
    local tt = min(2.5, dist(d.x, d.y, tx, ty) / (d.spd * k)) * 0.9
    tx, ty = c.x + c.vx * tt, c.y + c.vy * tt
  end
  seek(d, clamp(tx, 0.5, 119.5), clamp(ty, 0.5, WID - 0.5), k)
end

local function intercept(d)
  local b = S.ball
  b.state, b.holder = "held", d
  S.carrier, S.intercepted, S.charge, S.pickedBy = d, true, nil, d.pl
  for _, p in ipairs(S.players) do
    if p.state == "engaged" then p.state, p.eng = "ok", nil end
    p.target, p.claimedBy = nil, nil
  end
  say("PICKED OFF!", d, "coral", 2)
  fx.shake(3)
  sfx.play("error")
end

local function catch(rec)
  local b = S.ball
  S.caught = true
  b.state, b.holder = "held", rec
  S.carrier = rec
  rec.pose, rec.poseT, rec.auto = "catch", 0.25, false
  -- Securing the ball costs the receiver a step before he can turn upfield.
  rec.vx, rec.vy, rec.stagger = rec.vx * 0.5, rec.vy * 0.5, 0.35
  goDownfield()
  S.readT = S.t + S.diff.react * 0.5
  say("CATCH!", rec, "lime")
  sfx.play("pop")
end

-- A kickoff comes down: the returner has it if he is under it, otherwise it is downed where it lands.
local function fieldKick()
  local b, r = S.ball, S.qb
  if r.state == "ok" and dist(r.x, r.y, b.tx, b.ty) <= 2.4 then
    b.state, b.holder = "held", r
    S.carrier = r
    r.pose, r.poseT, r.auto = "catch", 0.25, false
    S.downfield = true
    say("RUN IT BACK!", r, "lime")
    return sfx.play("pop")
  end
  finish("downed", { spot = b.tx })
end

local function arrive()
  local b = S.ball
  local rec = b.target
  b.x, b.y, b.z = b.tx, b.ty, 1
  if b.kind == "kick" then return fieldKick() end
  if not rec then return finish("incomplete", { note = "THROWN AWAY" }) end
  if b.ty < 0 or b.ty > WID then return finish("incomplete", { note = "OUT OF BOUNDS" }) end
  local near, nd
  for _, d in ipairs(S.def) do
    local dd = dist(d.x, d.y, b.tx, b.ty)
    if d.state == "ok" and (not near or dd < nd) then near, nd = d, dd end
  end
  nd = nd or 99
  local dr = rec.state == "ok" and dist(rec.x, rec.y, b.tx, b.ty) or 99
  if dr <= CATCH_R then
    local c = clamp(1 - nd / 2, 0, 1)
    local p = 0.94 - 0.6 * c * S.diff.cover * (0.7 + (near and near.cov or 60) / 230) - (dr / CATCH_R) ^ 2 * 0.25 + (rec.cat - 75) * 0.004
    if rec.deep and b.kind == "lob" then p = p + 0.08 end
    if b.kind == "bullet" then p = p + 0.06 * c elseif b.kind == "lob" then p = p - 0.1 * c end
    if random() < clamp(p, 0.05, 0.95) then return catch(rec) end
    if c > 0.3 and random() < (0.08 + 0.22 * c * near.int / 100) * (near.hawk and 1.4 or 1) then return intercept(near) end
    return finish("incomplete", { note = c > 0.3 and "BROKEN UP" or "DROPPED" })
  end
  if near and nd <= 1.2 and random() < 0.3 * near.int / 70 then return intercept(near) end
  finish("incomplete", { note = "OFF TARGET" })
end

local function flight()
  local b = S.ball
  b.t = b.t + DT
  local s = min(1, b.t / b.T)
  b.x, b.y = b.fx + (b.tx - b.fx) * s, b.fy + (b.ty - b.fy) * s
  b.z = 2 - 0.6 * s + 4 * b.peak * s * (1 - s)
  if s >= 1 then return arrive() end
  if b.kind == "kick" or not b.target or s < 0.12 or s > 0.9 or b.z > 2.7 then return end
  for _, d in ipairs(S.def) do
    if d.state == "ok" and not b.tried[d] and dist(d.x, d.y, b.x, b.y) < 0.85 then
      b.tried[d] = true
      local r = random()
      if r < 0.09 * d.int / 70 then return intercept(d) end
      if r < 0.5 then
        say("BATTED!", d, "sun")
        return finish("incomplete", { note = "BATTED DOWN" })
      end
    end
  end
end

local function launch(tx, ty, speed, peak, rec, kind)
  local q = S.qb
  S.ball = {
    state = "air", x = q.x, y = q.y, z = 2, fx = q.x, fy = q.y, tx = tx, ty = ty, t = 0,
    T = clamp(dist(q.x, q.y, tx, ty) / speed, 0.25, 2.5), peak = peak, target = rec, kind = kind, tried = {},
  }
  S.carrier, S.charge = nil, nil
  q.pose, q.poseT = "throw", 0.35
  q.face = tx >= q.x and 1 or -1
  sfx.play("drop")
end

local function throw(rec, kind)
  local q, th = S.qb, THROW[kind]
  local tx, ty = rec.x, rec.y
  local speed = th.spd * (0.86 + q.arm / 500)
  S.thrown = { pl = rec.pl, kind = kind }
  for _ = 1, 2 do
    tx, ty = predict(rec, clamp(dist(q.x, q.y, tx, ty) / speed, 0.25, 2.5))
  end
  local ax, ay = input.stick("right")
  tx, ty = tx + ax * 3, ty + ay * 3
  local hurry = speedOf(q) > 2 and 1.7 or 1
  for _, e in ipairs(S.def) do
    if e.state == "ok" and dist(e.x, e.y, q.x, q.y) < 2.2 then
      hurry = hurry + 0.9
      break
    end
  end
  local d = dist(q.x, q.y, tx, ty)
  local err = d * (0.03 + (100 - q.acc) * 0.0012) * hurry * th.err * S.diff.err
  local ang, mag = random() * math.pi * 2, err * (random() + random()) * 0.6
  tx = clamp(tx + math.cos(ang) * mag, 0.5, 119.5)
  ty = ty + math.sin(ang) * mag
  launch(tx, ty, speed, th.arc * dist(q.x, q.y, tx, ty) + th.lift, rec, kind)
  for _, e in ipairs(S.def) do
    e.react = nil
    if e.state == "ok" and e.assign.type ~= "rush" then
      if e.assign.type == "man" and e.assign.target == rec then
        e.react = S.t + S.diff.react * (0.6 + random() * 0.5)
      elseif dist(e.x, e.y, tx, ty) < 13 then
        e.react = S.t + S.diff.react * (0.9 + random() * 0.7)
      end
    end
  end
end

local function throwAway()
  local q = S.qb
  for _, e in ipairs(S.def) do e.react = nil end
  launch(clamp(q.x + 10, 1, 119), q.y < MID and -3 or WID + 3, 25, 2.5, nil, "touch")
end

local function handoff()
  local rb = S.runner
  S.ball.holder, S.carrier, S.handed = rb, rb, true
  rb.auto = true
  sfx.play("card")
end

-- The ball is knocked out of the carrier's hands. It skips away and either side may fall on it.
local function fumble(c, d)
  local b = S.ball
  local ang = random() * math.pi * 2
  local sp = 4 + random() * 4
  S.fumbler, S.fumbleBy = c, d.pl
  S.carrier, S.charge = nil, nil
  b.state, b.holder, b.t, b.z = "loose", nil, 0, 1
  b.x, b.y = c.x, c.y
  b.vx, b.vy = math.cos(ang) * sp + c.vx * 0.4, math.sin(ang) * sp * 0.8
  local near, nd
  for _, p in ipairs(S.players) do
    if p.state == "engaged" then p.state, p.eng = "ok", nil end
    p.target, p.claimedBy = nil, nil
    if p.team == "off" and p ~= c and p.state == "ok" then
      local dd = dist(p.x, p.y, b.x, b.y)
      if not near or dd < nd then near, nd = p, dd end
    end
  end
  -- The player steers the nearest man of his own side after it.
  S.chaser = near
  say("FUMBLE!", c, "coral", 2)
  fx.shake(4)
  sfx.play("error")
end

local function loose()
  local b = S.ball
  b.t = b.t + DT
  b.x = clamp(b.x + b.vx * DT, 0.5, 119.5)
  b.y = b.y + b.vy * DT
  local drag = 1 - 2.2 * DT
  b.vx, b.vy = b.vx * drag, b.vy * drag
  b.z = abs(math.sin(b.t * 7)) * max(0, 1.2 - b.t * 0.9)
  -- Out of bounds it stays with the side that lost it.
  if b.y < 0 or b.y > WID then return finish("fumble", { spot = b.x, lost = false, tackler = S.fumbleBy }) end
  if b.t < 0.3 then return end
  local best, bd
  for _, p in ipairs(S.players) do
    if p.state == "ok" and p ~= S.fumbler then
      local dd = dist(p.x, p.y, b.x, b.y)
      if (dd < 0.95 or b.t > 4) and (not best or dd < bd) then best, bd = p, dd end
    end
  end
  if not best then
    if b.t > 6 then finish("fumble", { spot = b.x, lost = false, tackler = S.fumbleBy }) end
    return
  end
  local mine = best.team == "off"
  b.state, b.holder = "held", best
  b.x, b.y = best.x, best.y
  best.state, best.vx, best.vy = "down", 0, 0
  say(mine and "RECOVERED!" or "TURNOVER!", best, mine and "lime" or "coral", 2)
  sfx.play(mine and "pop" or "lose")
  if mine and b.x >= 110 then return finish("td", { spot = 110 }) end
  finish("fumble", { spot = b.x, lost = not mine, tackler = S.fumbleBy, recover = best.pl })
end

-- Everyone close to a loose ball goes for it; the rest hold their ground.
local function chase(p)
  local b = S.ball
  if p == S.chaser then
    local mx, my = input.move()
    if mx * mx + my * my > 0.09 then return steer(p, mx * p.spd, my * p.spd) end
  end
  if dist(p.x, p.y, b.x, b.y) > 16 then return steer(p, 0, 0) end
  seek(p, clamp(b.x + b.vx * 0.25, 0.5, 119.5), clamp(b.y + b.vy * 0.25, 0.5, WID - 0.5), 1)
end

local function carrierTick(c)
  if c == S.qb and S.play.handoff and not S.handed then
    seek(c, S.mesh[1], S.mesh[2], 0.8, true)
    if S.t >= S.play.handoff.t then handoff() end
    return
  end
  if c.dive then return end
  local mx, my = input.move()
  if c.auto then
    if mx * mx + my * my > 0.09 or c.route.i > #c.route.pts then
      c.auto = false
    else
      return followPath(c)
    end
  end
  local k = 1
  if (c ~= S.qb or S.scramble) and input.down("r2") and S.stamina > 0 and (mx ~= 0 or my ~= 0) then
    k = 1.12
    S.stamina = S.stamina - DT
  else
    S.stamina = min(STAMINA, S.stamina + DT * 0.35)
  end
  if c.move then k = k * MOVES[c.move].spd end
  if c.stagger then
    c.stagger = c.stagger - DT
    k = k * 0.6
    if c.stagger <= 0 then c.stagger = nil end
  end
  steer(c, mx * c.spd * k, my * c.spd * k)
end

local function offTick(p)
  if p.state ~= "ok" then
    if p.state ~= "engaged" then steer(p, 0, 0) end
    return
  end
  local c = S.carrier
  if S.ball.state == "loose" then return chase(p) end
  if S.returning and S.ball.state == "air" then
    -- The returner gets under the kick by himself until the player takes him over; the rest drop back to block.
    if p ~= S.qb then return seek(p, p.setX or p.x, p.hy, 0.8, true) end
    local mx, my = input.move()
    if mx * mx + my * my > 0.09 then p.free = true end
    if p.free then return steer(p, mx * p.spd, my * p.spd) end
    return seek(p, S.ball.tx, S.ball.ty, 1, true)
  end
  if S.intercepted then
    if c then pursue(p, c) end
    return
  end
  if p == c then return carrierTick(p) end
  if p == S.qb then return steer(p, 0, 0) end
  if p.role == "route" then return routeTick(p) end
  if (p.role == "carry" or p.role == "lead") and p.route.i <= #p.route.pts then
    if S.t < p.route.delay then return steer(p, 0, 0) end
    if p.role == "lead" then
      local d = findThreat(p)
      if d and dist(p.x, p.y, d.x, d.y) < 2.5 then p.route.i = #p.route.pts + 1 end
    end
    if p.route.i <= #p.route.pts then return followPath(p) end
  end
  blockerTick(p)
end

local function coverage(d)
  local a = d.assign
  if S.play.fake and S.t < 0.85 and d.pos == "LB" then return seek(d, S.los + 1.5, d.hy, 0.9) end
  if a.type == "man" then
    local m = a.target
    local k = min(1, DT * 6 * S.diff.cover * (0.62 + d.cov / 190))
    d.rx = d.rx + (m.x + m.vx * 0.2 - d.rx) * k
    d.ry = d.ry + (m.y + m.vy * 0.2 - d.ry) * k
    return seek(d, min(119, max(d.rx + 1, min(d.hx, d.rx + 3))), d.ry, S.diff.cover, true)
  end
  local tx, ty = a.x, a.y
  local best, bd
  for _, p in ipairs(S.eligible) do
    local dd = dist(p.x, p.y, a.x, a.y)
    if dd < 10 and (not best or dd < bd) then best, bd = p, dd end
    if a.deep and abs(p.y - a.y) < 11 then tx = max(tx, p.x + 4) end
  end
  if best then
    ty = ty + (best.y - ty) * 0.6
    if not a.deep then tx = tx + (best.x - tx) * 0.6 end
  end
  -- A deep defender gives ground at full speed so nothing gets behind him.
  seek(d, min(tx, 119), ty, (a.deep and 1.02 or 0.9) * S.diff.cover, true)
end

local function defTick(d)
  if d.state == "engaged" then return engagedTick(d) end
  if d.state ~= "ok" then return steer(d, 0, 0) end
  local c = S.carrier
  if S.ball.state == "loose" then return chase(d) end
  -- Kick coverage runs down the field in lanes, closing on the spot the ball will land.
  if S.returning and S.ball.state == "air" then
    return seek(d, S.ball.tx + 7, d.hy + (S.ball.ty - d.hy) * 0.35, d.late and 0.55 or 0.92)
  end
  if S.intercepted then
    if d ~= c then return seek(d, max(1, c.x - 3), d.y, 0.8) end
    local ty = d.y
    for _, o in ipairs(S.off) do
      if o.state == "ok" and dist(o.x, o.y, d.x, d.y) < 6 then ty = d.y + (d.y > o.y and 4 or -4) end
    end
    return seek(d, d.x - 8, clamp(ty, 3, WID - 3), 1)
  end
  if S.ball.state == "air" then
    if d.react and S.t >= d.react then return seek(d, S.ball.tx, clamp(S.ball.ty, 1, WID - 1), 1) end
    if d.assign.type == "rush" then return seek(d, S.ball.tx, clamp(S.ball.ty, 1, WID - 1), 0.5) end
  elseif c then
    local running = (c ~= S.qb or S.scramble) and S.t >= S.readT + (d.pos == "CB" and 0.25 or 0)
    if running then return pursue(d, c, S.diff.pursuit) end
    if d.assign.type == "rush" then return pursue(d, c) end
  end
  coverage(d)
end

local function tryTackle(d, c)
  d.tcd = 0.7
  local p
  if c.dive then
    p = 1
  elseif c == S.qb and not S.scramble then
    p = 0.93
  elseif c.team == "def" then
    p = 0.72
  else
    p = 0.84 + S.diff.tackle + (d.tkl - c.brk) * 0.004
    if c.move then p = p - MOVES[c.move].brk end
    -- Help arriving makes the tackle surer.
    local help = 0
    for _, e in ipairs(S.def) do
      if e ~= d and e.state == "ok" and dist(e.x, e.y, c.x, c.y) < 3 then help = help + 1 end
    end
    p = p + min(2, help) * 0.07
    if speedOf(c) < 2.5 then p = p + 0.12 end
    if S.t - (c.lastBreak or -9) < 0.6 then p = p + 0.12 end
    p = clamp(p, 0.08, 0.97)
  end
  if random() >= p then
    d.state, d.timer = "stun", 0.7
    -- Breaking a tackle costs the runner his stride for a moment.
    c.lastBreak, c.stagger = S.t, 0.45
    c.vx, c.vy = c.vx * 0.5, c.vy * 0.5
    say(c.move == "spin" and "SPIN!" or (c.move == "stiff" and "STIFF ARM!" or "BROKEN!"), c, "sun")
    sfx.play("bump")
    return
  end
  c.state, c.vx, c.vy = "down", 0, 0
  fx.shake(2)
  sfx.play("hit")
  if c.team == "def" then return finish("int", { spot = c.x, intBy = S.pickedBy }) end
  if (c ~= S.qb or S.returning) and random() < 0.011 * (1 + (70 - c.sec) * 0.025) then return fumble(c, d) end
  finish("tackle", { spot = c.x, sack = c == S.qb and not S.scramble and c.x < S.los, tackler = d.pl })
end

local function separate()
  local ps = S.players
  for i = 1, #ps - 1 do
    local a = ps[i]
    if a.state == "ok" then
      for j = i + 1, #ps do
        local b = ps[j]
        local dx, dy = b.x - a.x, b.y - a.y
        local d2 = dx * dx + dy * dy
        if b.state == "ok" and d2 < 0.49 and d2 > 0.0001 then
          local d = sqrt(d2)
          local push = (0.7 - d) / 2 / d
          a.x, a.y, b.x, b.y = a.x - dx * push, a.y - dy * push, b.x + dx * push, b.y + dy * push
        end
      end
    end
  end
end

local function integrate()
  local c = S.carrier
  for _, p in ipairs(S.players) do
    if p.state ~= "down" then
      if p.move == "juke" and p.moveT > 0.15 then p.y = p.y + p.jukeV * DT end
      local edge = p == c and -0.7 or 0.5
      p.x = clamp(p.x + p.vx * DT, 0.4, 119.6)
      p.y = clamp(p.y + p.vy * DT, edge, WID - edge)
      p.stride = p.stride + speedOf(p) * DT
      if abs(p.vx) > 0.6 and p.state ~= "engaged" then p.face = p.vx > 0 and 1 or -1 end
    end
  end
end

local function carryBall()
  local b = S.ball
  if b.state == "held" and b.holder then
    b.x, b.y, b.z = b.holder.x, b.holder.y, 1
  elseif b.state == "dead" then
    b.z = max(0, b.z - 8 * DT)
  end
end

local function step()
  if S.phase == "done" then
    for _, p in ipairs(S.players) do
      if p.state ~= "down" then steer(p, 0, 0) end
    end
    integrate()
    return carryBall()
  end
  S.t = S.t + DT
  for _, p in ipairs(S.players) do
    p.tcd, p.noBlock, p.poseT = max(0, p.tcd - DT), max(0, p.noBlock - DT), max(0, p.poseT - DT)
    if p.state == "stun" then
      p.timer = p.timer - DT
      if p.timer <= 0 then p.state = "ok" end
    end
  end
  for k, v in pairs(S.cd) do S.cd[k] = max(0, v - DT) end

  local c = S.carrier
  if c and c.move then
    c.moveT = c.moveT - DT
    if c.moveT <= 0 then c.move = nil end
  end
  if c == S.qb and not S.scramble and S.play.kind == "pass" and c.x > S.los then
    S.scramble, S.charge = true, nil
    S.readT = S.t + S.diff.react * 0.5
    goDownfield()
  end
  if S.charge then
    S.charge.t = S.charge.t + DT
    if S.charge.t >= 0.22 then throw(S.charge.rec, "bullet") end
  end

  for _, p in ipairs(S.off) do offTick(p) end
  for _, d in ipairs(S.def) do defTick(d) end
  integrate()
  separate()
  if S.ball.state == "air" then
    flight()
  elseif S.ball.state == "loose" then
    loose()
  else
    carryBall()
  end
  if S.phase ~= "live" then return end

  c = S.carrier
  if not c then return end
  for _, d in ipairs(c.team == "off" and S.def or S.off) do
    if d.state == "ok" and d.tcd <= 0 and dist(d.x, d.y, c.x, c.y) < TACKLE_R then
      tryTackle(d, c)
      if S.phase ~= "live" then return end
    end
  end
  if c.team == "off" then
    if c.x >= 110 then
      c.pose = "cheer"
      return finish("td", { spot = 110 })
    end
    if c.y < 0 or c.y > WID then return finish("oob", { spot = c.x }) end
    if c.dive then
      c.dive = c.dive - DT
      if c.dive <= 0 then
        c.state, c.vx, c.vy = "down", 0, 0
        finish("tackle", { spot = c.x })
      end
    end
  elseif c.x <= 10 or c.y < 0 or c.y > WID then
    if c.x <= 10 then c.pose = "cheer" end
    finish("int", { spot = c.x, intBy = S.pickedBy })
  end
end

local function tick()
  step()
  -- Every other step is kept for the replay, and a little of what follows the whistle.
  S.ticks = S.ticks + 1
  if S.ticks % 2 == 0 then record() end
end

function S.update(dt)
  S.time = S.time + dt
  if S.rp then
    S.rp.i = S.rp.i + dt * 30 * S.rp.speed
    if S.rp.i >= S.rp.n then S.rp = nil end
    return
  end
  if S.phase ~= "live" and S.phase ~= "done" then return end
  S.acc = min(S.acc + dt, 0.1)
  while S.acc >= DT do
    S.acc = S.acc - DT
    tick()
  end
end

local function startMove(c, name)
  if S.cd[name] > 0 then return sfx.play("error") end
  c.move, c.moveT = name, MOVES[name].t
  -- One move at a time: the others stay locked until just after this one ends.
  for k in pairs(S.cd) do S.cd[k] = max(S.cd[k], MOVES[name].t + 0.45) end
  S.cd[name] = MOVES[name].cd
  sfx.play("move")
end

function S.action(a)
  local c = S.carrier
  if S.phase ~= "live" or not c or c.team ~= "off" then return end
  if c == S.qb and not S.scramble then
    if S.play.kind ~= "pass" or S.t < 0.15 then return end
    if a == "r" then return throwAway() end
    local rec = S.byLabel[a]
    if not rec then return end
    if input.down("l2") then
      throw(rec, "lob")
    else
      S.charge = { btn = a, rec = rec, t = 0 }
    end
    return
  end
  if c.dive then return end
  if a == "a" then
    startMove(c, "stiff")
  elseif a == "b" then
    startMove(c, "spin")
  elseif a == "x" then
    if S.cd.juke > 0 then return sfx.play("error") end
    local _, my = input.move()
    local dir = my > 0.2 and 1 or (my < -0.2 and -1 or 0)
    if dir == 0 then
      dir = c.y < MID and 1 or -1
      for _, d in ipairs(S.def) do
        if d.state == "ok" and dist(d.x, d.y, c.x, c.y) < 4 then dir = d.y > c.y and -1 or 1 end
      end
    end
    c.jukeV = dir * 7
    startMove(c, "juke")
  elseif a == "y" then
    local sp = speedOf(c)
    local dx, dy = 1, 0
    if sp > 1 then dx, dy = c.vx / sp, c.vy / sp end
    c.dive, c.move = 0.28, nil
    c.vx, c.vy = dx * c.spd * 1.3, dy * c.spd * 1.3
    sfx.play("drop")
  end
end

function S.release(a)
  local ch = S.charge
  if ch and ch.btn == a and S.phase == "live" then throw(ch.rec, "touch") end
end

-- Where the camera should look: field x, y and how far to lead the action.
function S.focus()
  local b = S.ball
  if S.rp then
    local f = S.frames[floor(S.rp.i)]
    return f[1], clamp(f[2], 0, WID), 3
  end
  if S.phase == "pre" or S.phase == "idle" then return S.los or 60, MID, 8 end
  if b.state == "air" then return b.x * 0.4 + b.tx * 0.6, clamp(b.ty, 0, WID), 4 end
  if S.intercepted then return b.x, b.y, -6 end
  return b.x, b.y, (S.carrier == S.qb and not S.scramble) and 8 or 6
end

local function frameOf(p)
  local fr = sheet.meta.frames
  if p.state == "down" then return fr.down end
  if p.dive then return fr.dive end
  if p.pose == "cheer" then return fr.cheer + floor(S.time * 6) % fr.cheerN end
  if p.poseT > 0 then return fr[p.pose] end
  if S.charge and p == S.qb then return fr.wind end
  if p.state == "engaged" then return fr.block end
  if speedOf(p) > 0.8 then return fr.run + floor(p.stride * 1.7) % fr.runN end
  if S.phase == "pre" and not S.returning and (p.pos == "OL" or p.pos == "DL") then return fr.set end
  return fr.stand
end

-- One man: shadow, body in his skin tone, then jersey and helmet tinted with the kit.
local function drawBody(p, sx, sy, f, face)
  local m, kit = sheet.meta, S.kits[p.team]
  local x, y = floor(sx * 2 + 0.5) / 2, floor(sy * 2 + 0.5) / 2
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(sheet.image, quads[m.rows.skin[p.skin]][f], x, y, 0, face, 1, m.ox, m.oy)
  retro.color(kit.jersey)
  love.graphics.draw(sheet.image, quads[m.rows.jersey][f], x, y, 0, face, 1, m.ox, m.oy)
  retro.color(kit.helmet)
  love.graphics.draw(sheet.image, quads[m.rows.helmet][f], x, y, 0, face, 1, m.ox, m.oy)
  return x, y
end

local function drawPlayer(p)
  local sx, sy = F.sx(p.x), F.sy(p.y)
  if sx < -16 or sx > retro.W + 16 then return end
  retro.color("black", 0.3)
  love.graphics.ellipse("fill", sx, sy, 6, 2.5)
  if S.phase == "live" and ((p == S.carrier and p.team == "off") or (p == S.chaser and S.ball.state == "loose")) then
    retro.color("sun", 0.9)
    love.graphics.ellipse("line", sx, sy, 8, 3.5)
  end
  local face = p.face
  if p.move == "spin" then face = floor(S.t * 16) % 2 == 0 and 1 or -1 end
  local x, y = drawBody(p, sx, sy, frameOf(p), face)
  if p.move == "stiff" then retro.rect(x + face * 7, y - 13, 2, 2, "white") end
end

-- A replay frame: the ball (x, y, height or -1 when held, the holder's facing, 1 when he is down), then x, y,
-- sprite frame and facing for every player in S.players order.
record = function()
  if S.phase == "done" then
    S.tail = S.tail + 1
    if S.tail > 24 then return end
  end
  local b = S.ball
  local h = b.holder
  local f = { b.x, b.y, (b.state == "air" or b.state == "loose") and b.z or -1, h and h.face or 1, h and h.state == "down" and 1 or 0 }
  local n = 5
  for _, p in ipairs(S.players) do
    local face = p.face
    if p.move == "spin" then face = floor(S.t * 16) % 2 == 0 and 1 or -1 end
    f[n + 1], f[n + 2], f[n + 3], f[n + 4] = p.x, p.y, frameOf(p), face
    n = n + 4
  end
  local fr = S.frames
  fr[#fr + 1] = f
  if #fr > 270 then table.remove(fr, 1) end
end

-- Plays the end of the last play again in slow motion. False when there is too little to show.
function S.startReplay()
  local n = #S.frames
  if n < 24 then return false end
  S.rp = { i = max(1, n - 150), n = n, speed = 0.55 }
  return true
end

function S.canReplay()
  return S.phase == "done" and #S.frames >= 24
end

function S.canReplay()
  return S.phase == "done" and #S.frames >= 24
end

function S.replaying()
  return S.rp ~= nil
end

function S.stopReplay()
  S.rp = nil
end

local ghosts = {}
local function drawReplay()
  local rp = S.rp
  local i = floor(rp.i)
  local a, b = S.frames[i], S.frames[min(rp.n, i + 1)]
  local k = rp.i - i
  local n = #S.players
  for j = 1, n do
    local o = 5 + (j - 1) * 4
    local e = ghosts[j] or {}
    ghosts[j] = e
    e.x, e.y = a[o + 1] + (b[o + 1] - a[o + 1]) * k, a[o + 2] + (b[o + 2] - a[o + 2]) * k
    e.f, e.face, e.p = a[o + 3], a[o + 4], S.players[j]
  end
  for j = n + 1, #ghosts do ghosts[j] = nil end
  table.sort(ghosts, function(p, q) return p.y < q.y end)
  for j = 1, n do
    local e = ghosts[j]
    local sx, sy = F.sx(e.x), F.sy(e.y)
    if sx > -16 and sx < retro.W + 16 then
      retro.color("black", 0.3)
      love.graphics.ellipse("fill", sx, sy, 6, 2.5)
      drawBody(e.p, sx, sy, e.f, e.face)
    end
  end
  local m = sheet.meta.ball
  local bx, by = F.sx(a[1] + (b[1] - a[1]) * k), F.sy(a[2] + (b[2] - a[2]) * k)
  local frame = 0
  if a[3] >= 0 then
    retro.color("black", 0.3)
    love.graphics.ellipse("fill", bx, by, 3, 1.5)
    frame = floor(rp.i * 0.5) % m.n
    by = by - a[3] * F.PZ
  elseif a[5] == 1 then
    by = by - 3
  else
    bx, by = bx + a[4] * 4, by - 9
  end
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(sheet.image, quads.ball[frame], floor(bx), floor(by), 0, 1, 1, m.size / 2, m.size / 2)
end

local function drawRoutes()
  love.graphics.setLineWidth(1)
  for _, p in ipairs(S.off) do
    local r = p.route
    if r and (p.label or p.role == "carry" or p.role == "lead") then
      local c = p.label and CHIP[p.label] or "white"
      local pts = { F.sx(p.hx), F.sy(p.hy) - 1 }
      for _, w in ipairs(r.pts) do
        pts[#pts + 1] = F.sx(w[1])
        pts[#pts + 1] = F.sy(w[2]) - 1
      end
      retro.color("black", 0.35)
      love.graphics.push()
      love.graphics.translate(1, 1)
      love.graphics.line(pts)
      love.graphics.pop()
      retro.color(c, 0.9)
      love.graphics.line(pts)
      local ex, ey = pts[#pts - 1], pts[#pts]
      if r.after == "sit" then
        retro.rect(ex - 2, ey - 2, 4, 4, c)
      else
        retro.rect(ex - 1, ey - 3, 2, 6, c)
        retro.rect(ex - 3, ey - 1, 6, 2, c)
      end
    end
  end
end

local function drawLabels()
  local passing = S.phase == "pre" or (S.phase == "live" and S.carrier == S.qb and not S.scramble and S.play.kind == "pass")
  if not passing or S.play.kind ~= "pass" then return end
  for _, p in ipairs(S.eligible) do
    local sx, sy = F.sx(p.x), F.sy(p.y) - 31
    local cx = clamp(sx, 8, retro.W - 8)
    local cy = clamp(sy, F.TOP + 2, F.TOP + F.VIEW - 12)
    local hot = S.charge and S.charge.rec == p
    if hot then retro.rect(cx - 6, cy - 2, 12, 13, "white") end
    retro.rect(cx - 5, cy - 1, 10, 11, "black", 0.6)
    retro.rect(cx - 4, cy, 9, 9, CHIP[p.label])
    retro.text(p.label, cx + 0.5, cy + 1, { align = "center", c = "white" })
    if cx ~= sx then retro.rect(sx < cx and cx - 8 or cx + 6, cy + 3, 2, 3, "white") end
  end
end

function S.draw(routes)
  if S.phase == "idle" then return end
  if S.rp then return drawReplay() end
  if routes then drawRoutes() end
  local b = S.ball
  if b.state == "air" then
    retro.color("sun", 0.5 + 0.4 * math.sin(S.time * 18))
    love.graphics.ellipse("line", F.sx(b.tx), F.sy(b.ty), 7, 3)
  end
  local n = #S.players
  for i = 1, n do order[i] = S.players[i] end
  for i = n + 1, #order do order[i] = nil end
  table.sort(order, function(p, q) return p.y < q.y end)
  for i = 1, n do drawPlayer(order[i]) end

  local m = sheet.meta.ball
  local bx, by = F.sx(b.x), F.sy(b.y)
  local frame = 0
  if b.state == "air" then
    retro.color("black", 0.3)
    love.graphics.ellipse("fill", bx, by, 3, 1.5)
    frame = floor(b.t * 14) % m.n
    by = by - b.z * F.PZ
  elseif b.holder then
    if b.holder.state == "down" then by = by - 3 else bx, by = bx + b.holder.face * 4, by - 9 end
  elseif b.state == "loose" then
    retro.color("black", 0.3)
    love.graphics.ellipse("fill", bx, by, 3, 1.5)
    frame = floor(b.t * 18) % m.n
    by = by - 2 - b.z * F.PZ
  else
    by = by - 2 - b.z * F.PZ
  end
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(sheet.image, quads.ball[frame], floor(bx), floor(by), 0, 1, 1, m.size / 2, m.size / 2)
  drawLabels()
end

return S
