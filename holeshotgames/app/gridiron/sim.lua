local retro = require("lib.retro")
local input = require("lib.input")
local fx = require("lib.fx")
local sfx = require("lib.sfx")
local sprites = require("lib.sprites")
local F = require("gridiron.field")
local P = require("gridiron.players")
local Pad = require("gridiron.pad")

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

-- A throw is shaped by how long its button is held: power 0 is a soft touch pass, 1 a bullet, and L2 makes it a
-- lob whatever the hold. spd: ball speed. arc and lift set how high it climbs. err scales the miss distance.
-- far is the distance to the receiver: a lob only floats on a long throw. Inside 8 yards it is a soft toss, a
-- little slower than a touch pass, because a ball hung up over a short route is knocked away every time.
local spec = {}
local function throwSpec(power, lob, far)
  if lob then
    local k = max(0, min(1, ((far or 20) - 8) / 10))
    spec.spd, spec.arc, spec.lift, spec.err = 23 - 5 * k, 0.10 + 0.12 * k, 0.7 + 0.8 * k, 1 + 0.25 * k
    spec.kind = k > 0.35 and "lob" or "touch"
    return spec
  end
  spec.spd, spec.arc, spec.lift, spec.err = 25 + 9 * power, 0.10 - 0.06 * power, 0.6 - 0.3 * power, 1 - 0.1 * power
  spec.kind = power >= 0.6 and "bullet" or "touch"
  return spec
end
-- LEAD: how far, in yards, a throw can be placed away from the receiver. HOLD: seconds of holding for full power.
-- SET: seconds the quarterback must stand still before his feet are set.
local LEAD, HOLD, SET = 4, 0.45, 0.4
-- What a press of A as the ball arrives does to the catch: on time, a little early, not pressed, far too early.
local HANDS = { [2] = 0.12, [1] = 0.05, [0] = 0, [-1] = -0.06 }
-- t: how long the move protects the runner. brk: how much it lowers a tackler's chance. spd: speed while it lasts.
local MOVES = {
  stiff = { t = 0.45, cd = 1.6, brk = 0.16, spd = 0.9 },
  spin = { t = 0.40, cd = 2.0, brk = 0.2, spd = 0.82 },
  juke = { t = 0.30, cd = 1.4, brk = 0.16, spd = 0.95 },
}

local S = { STAMINA = STAMINA, phase = "idle", players = {}, off = {}, def = {}, ball = { state = "dead", x = 0, y = 0, z = 0 }, acc = 0, time = 0, t = 0 }
local sheet, quads, closeSheet, closeQuads
local order = {}
local record -- set further down: saves one frame of the play for the replay
local throwAway, startMove -- set further down

local function quadsOf(sh)
  local m, q = sh.meta, { ball = {} }
  for row = 0, m.rows.n - 1 do
    q[row] = {}
    for f = 0, m.frames.cheer + m.frames.cheerN - 1 do
      q[row][f] = sprites.quad(sh, f * m.cw, row * m.ch, m.cw, m.ch)
    end
  end
  for i = 0, m.ball.n - 1 do
    q.ball[i] = sprites.quad(sh, i * m.ball.size, m.ball.y, m.ball.size, m.ball.size)
  end
  return q
end

-- Two sets of the same players and ball: one drawn for the wide camera, one half as big again for the close one.
function S.load()
  sheet = sprites.sheet("gridiron")
  quads = quadsOf(sheet)
  closeSheet = sprites.sheet("gridiron_close")
  closeQuads = quadsOf(closeSheet)
end

-- The set to draw from and the scale to draw it at. The wide camera uses the small set as it is; anything closer
-- uses the large set, shrunk while the camera is still moving, so nothing is ever drawn enlarged.
local function art()
  if F.zoom > 1 then return closeSheet, closeQuads, F.zoom / F.CLOSE end
  return sheet, quads, 1
end

-- Screen x of a field x. Every play is run with the offence attacking +x; when the opponent has the ball
-- (S.flip) it is drawn mirrored, so he attacks the player's goal line on the left.
local function SX(x)
  return F.sx(S.flip and F.LEN - x or x)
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
  fx.popup(text, clamp(SX(p.x), 30, retro.W - 30), clamp(F.sy(p.y) - 28 * F.zoom, F.TOP + 12, F.TOP + F.VIEW - 20), color, scale)
end

-- pl is the roster player who fills the spot; his ratings become the numbers the play runs on.
local function make(team, pos, x, y, pl)
  local p = {
    team = team, pos = pos, x = x, y = y, vx = 0, vy = 0, hx = x, hy = y, face = team == "off" and 1 or -1,
    state = "ok", timer = 0, tcd = 0, noBlock = 0, poseT = 0, stride = random() * 6, skin = pl.id % 2 + 1, role = "block",
    pl = pl,
  }
  for k, v in pairs(P.field(pl, pos)) do p[k] = v end
  if S.pace then p.spd = p.spd * (S.pace[team] or 1) end
  if S.grip ~= 0 then
    if p.sec then p.sec = p.sec - S.grip end
    if p.cat then p.cat = p.cat - S.grip end
  end
  if S.hot[pl.id] then
    -- Redlining: a step quicker and better at whatever he does.
    p.hot = true
    p.spd, p.accel = p.spd * 1.05, p.accel * 1.08
    for _, k in ipairs({ "acc", "brk", "sec", "cat", "route", "tkl", "shed", "rush", "int", "cov" }) do
      if p[k] then p[k] = min(99, p[k] + 8) end
    end
  end
  S.players[#S.players + 1] = p
  local side = team == "off" and S.off or S.def
  side[#side + 1] = p
  return p
end

local function pickCall(down, togo)
  -- A defence with an identity makes its favourite call more often: a pass rush blitzes, a run wall crowds the
  -- line when a run is likely, and ball hawks sit deep when a long throw is.
  local st, lean = S.dstyle, random()
  if st == "rush" and lean < 0.3 then return "blitz" end
  if st == "wall" and lean < 0.32 and togo <= 6 and down <= 2 then return "run" end
  if st == "hawks" and lean < 0.32 and togo >= 6 then return "deep" end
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
  -- The nearest receiver nobody has yet. For the coach's defence a back is the last to be picked up, so when a
  -- call runs out of men it is the back who is left alone, not a receiver already downfield.
  local function nextFree(y)
    local best, bd
    for _, p in ipairs(S.eligible) do
      local dd = abs(p.y - y) + (S.ai and p.pos == "RB" and 100 or 0)
      if not taken[p] and (not best or dd < bd) then best, bd = p, dd end
    end
    return best
  end

  -- o.call is the player's own choice when his side defends: "man2", "blitz", "run" or "deep".
  S.call = o.call or pickCall(o.down, o.togo)
  local function move(d, dx, y)
    d.x, d.y = at(dx), y or d.y
    d.hx, d.hy = d.x, d.y
  end
  if S.call == "deep" then
    -- Three men deep behind man coverage: both safeties and the middle linebacker drop to the thirds, so
    -- nothing gets over the top. It leaves one receiver free underneath and nobody in the middle against a run.
    move(sf[1], 14, MID - 15)
    move(sf[2], 14, MID + 15)
    move(lb[2], 9, MID)
    man(cb[1], far)
    man(cb[2], near)
    man(lb[1], nextFree(lb[1].y))
    man(lb[3], nextFree(lb[3].y))
    zone(sf[1], 14, MID - 15, true)
    zone(sf[2], 14, MID + 15, true)
    zone(lb[2], 14, MID, true)
  elseif S.call == "zone3" then
    zone(cb[1], 14, 8, true)
    zone(cb[2], 14, WID - 8, true)
    zone(sf[1], 16, MID, true)
    zone(sf[2], 7, WID - 10)
    zone(lb[1], 6, 10)
    zone(lb[2], 5, MID - 3)
    zone(lb[3], 5, MID + 7)
  elseif S.call == "run" then
    -- Eight near the line: the linebackers crowd it and a safety walks down. One man is left deep.
    for i = 1, 3 do move(lb[i], 2.6) end
    move(sf[2], 6)
    man(cb[1], far)
    man(cb[2], near)
    man(sf[2], nextFree(sf[2].y))
    man(lb[1], nextFree(lb[1].y))
    zone(lb[2], 2.6, MID)
    man(lb[3], nextFree(lb[3].y))
    zone(sf[1], 15, MID, true)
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
    d.assign = d.assign or { type = "zone", x = d.x, y = d.y }
    if d.assign.type ~= "man" then d.rx, d.ry = d.x, d.y end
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
  -- ai: the computer runs the offence and the player's side defends. flip: draw the play mirrored.
  S.ai, S.flip = o.ai or false, o.flip or false
  -- What the computer's side is known for: its offence when it has the ball, its defence when the coach has.
  S.ostyle, S.dstyle = o.ostyle, o.dstyle
  -- hot: ids of the players who are redlining. pace: how fast each side moves today, { off =, def = } (1 is the
  -- usual). grip: points off every ball carrier's hold on the ball and every receiver's hands (mud, frost).
  S.hot, S.pace, S.grip = o.hot or {}, o.pace, o.grip or 0
  S.aiT, S.aiRead, S.aiPanic, S.aiLook, S.aiHurry = 0, 0, nil, nil, false
  S.breaks = 0
  -- The defender the player steers when his side defends (nil when he only watches), his own wind, and the
  -- jump he made at the ball in the air.
  S.user, S.ustam, S.uplay = nil, STAMINA, nil
  S.players, S.off, S.def = {}, {}, {}
  S.phase, S.t, S.acc = "pre", 0, 0
  S.result, S.carrier, S.charge, S.runner, S.mesh, S.thrown, S.caught, S.pickedBy = nil, nil, nil, nil, nil, nil, false, nil
  S.intercepted, S.scramble, S.handed, S.downfield = false, false, false, false
  S.runBlock = play.kind == "run"
  S.readT = 99
  S.still, S.pumpT, S.pumps, S.ran = 0, 0, 0, false
  S.stamina = STAMINA
  S.cd = { stiff = 0, spin = 0, juke = 0 }
  S.byLabel, S.eligible, S.skill = {}, {}, {}
  S.returning, S.fumbler, S.fumbleBy, S.chaser = false, nil, nil, nil
  S.frames, S.rp, S.tail, S.ticks = {}, nil, 0, 0
  S.partyT = 0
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
  -- o.user names the defender the player takes: an index into S.USERS.
  local u = o.user and S.USERS[o.user]
  if u and S.ai then S.user = S.def[u.at] end
end

-- The defenders a player can take before the snap. at is the man's place in S.def (four linemen, three
-- linebackers, two corners, two safeties).
S.USERS = {
  { name = "LINEBACKER", at = 6, note = "The middle of the field: fill against the run, sit under the short pass." },
  { name = "SAFETY", at = 10, note = "The last man back. Keep everything in front of you." },
  { name = "CORNER", at = 8, note = "Stay with your receiver and go up for the ball." },
  { name = "PASS RUSHER", at = 1, note = "Press A to fight off the block, then run the passer down." },
}

function S.snap()
  S.phase, S.t, S.acc = "live", 0, 0
  S.ball.holder, S.carrier = S.qb, S.qb
  -- The computer's quarterback takes his first look after his drop, a little later behind a run fake.
  S.aiRead = 1.2 + random() * 0.6 + (S.play.fake and 0.3 or 0)
  S.aiClock = 2.3 + random() * 1.1 + (S.play.fake and 0.3 or 0)
  -- A quick-passing side has it out sooner; a deep-ball side waits for its routes to get downfield.
  if S.ostyle == "quick" then
    S.aiRead, S.aiClock = S.aiRead - 0.35, S.aiClock - 0.3
  elseif S.ostyle == "deep" then
    S.aiRead, S.aiClock = S.aiRead + 0.3, S.aiClock + 0.45
  elseif S.ostyle == "mobile" then
    -- A running passer gives up on the pocket early, while there is still room to run.
    S.aiClock = S.aiClock - 0.3
  end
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
-- o.punt = { from, land } makes it a punt instead: kicked from the line at x = from and coming down at x = land,
-- with both sides starting at that line.
function S.setupReturn(o)
  local pt = o.punt
  local kx = pt and pt.from or 75
  reset({ name = pt and "PUNT RETURN" or "KICK RETURN", kind = "return", slots = {}, qb = { 0, 0 } }, pt and kx or 72, o)
  S.returning, S.runBlock = true, true
  S.kickFrom, S.punted = pt and min(118, kx + 13) or 75, pt ~= nil
  local lu, dl = o.off, o.def
  local back
  for _, pl in ipairs({ lu.RB2, lu.WR[3], lu.WR4, lu.RB[1], lu.WR[2] }) do
    if pl and (not back or pl.r[P.SPD] > back.r[P.SPD]) then back = pl end
  end
  local lx, ly = 12 + random() * 8, MID + (random() * 2 - 1) * 13
  if pt then lx, ly = pt.land, MID + (random() * 2 - 1) * 10 end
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
  local wedge = { lu.TE[1], lu.TE2, lu.WR[1], lu.WR[2], lu.RB[1], lu.WR[3], lu.WR4, lu.RB2 }
  local spots = { { 40, MID - 13, 31 }, { 40, MID - 4, 30 }, { 40, MID + 4, 30 }, { 40, MID + 13, 31 }, { 26, MID, 22 } }
  if pt then
    -- The return team rushes nobody: it lines up across from the punt and drops back to set a wall.
    local wall = lx + (kx - lx) * 0.5
    for i = 1, 5 do blocker(lu.OL[i], kx - 1.2, MID + (i - 3) * 2.6, wall) end
    spots = { { kx - 1.2, MID - 15, wall - 5 }, { kx - 1.2, MID - 8, wall - 3 }, { kx - 1.2, MID + 8, wall - 3 }, { kx - 1.2, MID + 15, wall - 5 },
      { lx + 9, MID, lx + 6 } }
  else
    for i = 1, 5 do blocker(lu.OL[i], 56, MID + (i - 3) * 8, 42) end
  end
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
    local d
    if pt then
      d = make("def", pl.pos, last and S.kickFrom or kx + 0.9, last and MID or MID + (i - 5.5) * 3.6, pl)
    else
      d = make("def", pl.pos, last and 82 or 74, last and MID or 3 + (i - 1) * (WID - 6) / 9, pl)
    end
    d.assign = { type = "rush" }
    d.late = last
  end
  S.ball = { state = "held", x = S.kickFrom, y = MID, z = 0 }
end

-- The kick itself: the ball hangs for a little under three seconds.
function S.kick()
  S.phase, S.t, S.acc = "live", 0, 0
  local lx, ly = S.landing[1], S.landing[2]
  local kx = S.kickFrom
  -- A punt hangs longer for its length than a kickoff, so the coverage is nearer when it comes down.
  S.ball = {
    state = "air", x = kx, y = MID, z = 1, fx = kx, fy = MID, tx = lx, ty = ly, t = 0,
    T = S.punted and 3.0 + (kx - lx) * 0.014 or 2.3 + (kx - lx) * 0.008, peak = S.punted and 11 or 9, target = S.qb, kind = "kick", tried = {},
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
  -- S.diff.shed is extra for the player's own defenders, so a receiver's block downfield does not decide a play.
  if drive and b.pos ~= "OL" then p = p + 0.1 + (S.diff.shed or 0) end
  if c and c.team == "off" and (c ~= S.qb or S.scramble) and dist(d.x, d.y, c.x, c.y) < 4 then p = p * 2.5 + 0.1 end
  if beaten(d) then p = 1 end
  -- The player's own man fights off a block faster the harder A is pressed.
  if d.mash then p, d.mash = p + d.mash, nil end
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
  if b.state == "air" and b.target == p then
    -- Diving for it, he covers the last of the ground faster and does not pull up.
    if p.lay then return seek(p, b.tx, b.ty, 1.25) end
    return seek(p, b.tx, b.ty, 1, true)
  end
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

-- Runs to where the carrier will be, not to where he is. k scales the chaser's top speed. The coach's own men
-- take a deeper angle on a runner (LEAD): aiming a little short, as the computer's defence does, a man as fast
-- as the runner arrives a step late and can only follow him home.
local LEAD = 1.05
local function pursue(d, c, k)
  k = k or 1
  local tx, ty = c.x, c.y
  local deep = S.ai and c.team == "off"
  for _ = 1, 3 do
    local tt = min(deep and 3.5 or 2.5, dist(d.x, d.y, tx, ty) / (d.spd * k)) * (deep and LEAD or 0.9)
    tx, ty = c.x + c.vx * tt, c.y + c.vy * tt
  end
  seek(d, clamp(tx, 0.5, 119.5), clamp(ty, 0.5, WID - 0.5), k)
end

-- How much likelier a pass by the computer's quarterback is to be intercepted than one of the coach's own.
local PICKS = 2

local function intercept(d)
  local b = S.ball
  b.state, b.holder = "held", d
  S.carrier, S.intercepted, S.charge, S.pickedBy = d, true, nil, d.pl
  if S.user then S.user = d end
  for _, p in ipairs(S.players) do
    if p.state == "engaged" then p.state, p.eng = "ok", nil end
    p.target, p.claimedBy = nil, nil
  end
  say("PICKED OFF!", d, S.ai and "lime" or "coral", 2)
  fx.shake(3)
  sfx.play(S.ai and "clear" or "error")
end

local function catch(rec, great, lay)
  local b = S.ball
  S.caught = true
  b.state, b.holder = "held", rec
  S.carrier = rec
  rec.pose, rec.poseT, rec.auto = "catch", 0.25, false
  if lay then
    -- Laid out for it: he has the ball and is on the ground where he lands.
    local sp = max(1, speedOf(rec))
    rec.dive, rec.lay = 0.2, nil
    rec.vx, rec.vy = rec.vx / sp * rec.spd * 0.8, rec.vy / sp * rec.spd * 0.8
    say("DIVING CATCH!", rec, "sun")
  elseif great then
    -- Plucked on the run: he keeps his stride.
    rec.vx, rec.vy = rec.vx * 0.9, rec.vy * 0.9
    say("GREAT HANDS!", rec, "sun")
  else
    -- Securing the ball costs the receiver a step before he can turn upfield.
    rec.vx, rec.vy, rec.stagger = rec.vx * 0.5, rec.vy * 0.5, 0.35
    say("CATCH!", rec, S.ai and "coral" or "lime")
  end
  goDownfield()
  S.readT = S.t + S.diff.react * 0.5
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
  -- The player's defender went up for it: in time and within reach, he is the man on the ball.
  local jump
  local u, up = S.user, S.uplay
  if u and up and (u.state == "ok" or up.kind == "dive") and S.t - up.t <= (up.kind == "dive" and 0.42 or 0.5)
    and dist(u.x, u.y, b.tx, b.ty) <= (up.kind == "dive" and 3 or 2.6) then
    jump, near, nd = up.kind, u, min(nd, 0.6)
  end
  local dr = rec.state == "ok" and dist(rec.x, rec.y, b.tx, b.ty) or 99
  local hands = 0
  if b.press then hands = b.press <= 0.16 and 2 or (b.press <= 0.32 and 1 or -1) end
  -- A well-timed catch reaches a little further, and a dive a good deal further.
  local lay = b.layout
  local reach = CATCH_R + (hands == 2 and 0.3 or 0) + (lay and 1.1 or 0)
  if dr <= reach then
    local c = clamp(1 - nd / 2, 0, 1)
    if near and b.kind ~= "lob" then
      -- A defender on the far side of the receiver from the throw has the receiver's body in his way, as when
      -- he trails a man into the flat. A lob drops in from above, so nobody is shielded from it.
      local ux, uy, vx, vy = b.fx - rec.x, b.fy - rec.y, near.x - rec.x, near.y - rec.y
      local dot = (ux * vx + uy * vy) / (max(0.1, sqrt(ux * ux + uy * uy)) * max(0.1, sqrt(vx * vx + vy * vy)))
      if dot < -0.2 then c = c * 0.55 end
    end
    if jump then c = max(c, 0.7) end
    local p = 0.94 - 0.6 * c * S.diff.cover * (0.7 + (near and near.cov or 60) / 230) - (dr / (lay and reach or CATCH_R)) ^ 2 * 0.25 + (rec.cat - 75) * 0.004
    if rec.deep and b.kind == "lob" then p = p + 0.08 end
    if b.kind == "bullet" then p = p + 0.06 * c elseif b.kind == "lob" then p = p - 0.1 * c end
    -- A bullet from close in is on the receiver before he can get his hands up.
    if b.kind == "bullet" and b.short then p = p - 0.07 end
    p = p + HANDS[hands]
    -- A ball caught at full stretch is harder to hold.
    if lay then p = p - 0.06 end
    -- A swat knocks most balls down and catches none; going for the pick breaks up fewer, wins the ball more
    -- often, and leaves the defender on the ground if the catch is made; a dive reaches further than either,
    -- knocks down fewer than a swat and now and then comes up with the ball.
    if jump then p = p - (jump == "swat" and 0.32 or (jump == "dive" and 0.22 or 0.1)) end
    if random() < clamp(p, 0.05, 0.97) then
      if jump == "pick" then u.state, u.timer = "stun", 0.9 end
      return catch(rec, hands == 2, lay)
    end
    -- The computer's quarterback is picked off more readily than the coach's own (PICKS).
    if c > 0.3 and jump ~= "swat" and random() < (0.08 + 0.22 * c * near.int / 100) * (near.hawk and 1.4 or 1) * (jump == "pick" and 2.6 or 1) * (S.ai and PICKS or 1) then
      return intercept(near)
    end
    if jump == "swat" then say("SWATTED!", u, "lime") elseif jump == "dive" then say("KNOCKED AWAY!", u, "lime") end
    return finish("incomplete", { note = jump == "swat" and "SWATTED AWAY" or (jump == "dive" and "KNOCKED AWAY" or (c > 0.3 and "BROKEN UP" or "DROPPED")) })
  end
  if near and nd <= (S.ai and 1.6 or 1.2) and jump ~= "swat" and random() < 0.3 * near.int / 70 * (jump == "pick" and 2 or 1) * (S.ai and PICKS or 1) then return intercept(near) end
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
      if r < 0.09 * d.int / 70 * (S.ai and PICKS or 1) then return intercept(d) end
      if r < 0.5 then
        say("BATTED!", d, "sun")
        return finish("incomplete", { note = "BATTED DOWN" })
      end
    end
  end
end

local function launch(tx, ty, speed, peak, rec, kind)
  local q = S.qb
  S.uplay = nil
  S.ball = {
    state = "air", x = q.x, y = q.y, z = 2, fx = q.x, fy = q.y, tx = tx, ty = ty, t = 0,
    T = clamp(dist(q.x, q.y, tx, ty) / speed, 0.25, 2.5), peak = peak, target = rec, kind = kind, tried = {},
  }
  S.carrier, S.charge = nil, nil
  q.pose, q.poseT = "throw", 0.35
  q.face = tx >= q.x and 1 or -1
  sfx.play("drop")
end

-- Where a throw to rec is aimed, how far it is likely to miss by (both in yards) and the ball's speed.
-- ax, ay move the aim off the spot the receiver is running to.
local function aim(rec, th, ax, ay)
  local q = S.qb
  local speed = th.spd * (0.86 + q.arm / 500)
  local tx, ty = rec.x, rec.y
  for _ = 1, 2 do
    tx, ty = predict(rec, clamp(dist(q.x, q.y, tx, ty) / speed, 0.25, 2.5))
  end
  tx, ty = tx + ax, ty + ay
  -- A quarterback whose feet are not set, or who has a rusher in his face, sails the ball.
  local hurry = 1 + 0.8 * clamp(1 - S.still / SET, 0, 1)
  for _, e in ipairs(S.def) do
    if e.state == "ok" and dist(e.x, e.y, q.x, q.y) < 2.2 then
      hurry = hurry + 0.9
      break
    end
  end
  return tx, ty, dist(q.x, q.y, tx, ty) * (0.03 + (100 - q.acc) * 0.0012) * hurry * th.err * S.diff.err, speed
end

local function throw(rec, power, lob, ax, ay)
  local q = S.qb
  local th = throwSpec(power, lob, dist(q.x, q.y, rec.x, rec.y))
  local kind = th.kind
  local rx, ry = 0, 0
  if not S.ai then rx, ry = input.stick("right") end
  local tx, ty, err, speed = aim(rec, th, (ax or 0) + rx * 3, (ay or 0) + ry * 3)
  S.thrown = { pl = rec.pl, kind = kind }
  local ang, mag = random() * math.pi * 2, err * (random() + random()) * 0.6 * (S.aiHurry and 1.7 or 1)
  tx = clamp(tx + math.cos(ang) * mag, 0.5, 119.5)
  ty = ty + math.sin(ang) * mag
  local far = dist(q.x, q.y, tx, ty)
  launch(tx, ty, speed, th.arc * far + th.lift, rec, kind)
  S.ball.short = far < 6
  for _, e in ipairs(S.def) do
    e.react = nil
    if e.state == "ok" and e.assign.type ~= "rush" then
      if e.assign.type == "man" and e.assign.target == rec then
        e.react = S.t + S.diff.react * (0.6 + random() * 0.5)
      elseif dist(e.x, e.y, tx, ty) < (S.ai and 22 or 13) then
        e.react = S.t + S.diff.react * (0.9 + random() * 0.7)
      end
    end
  end
end

-- A pump fake: the quarterback shows the ball and men in coverage may jump it and stand flat-footed. It costs him
-- a moment in the pocket, and it fools fewer each time he tries it in one play.
local function pump()
  local q = S.qb
  S.pumps = S.pumps + 1
  S.pumpT, S.charge = S.t + 0.3, nil
  q.pose, q.poseT = "wind", 0.3
  local sold = 0.5 / S.pumps
  for _, e in ipairs(S.def) do
    -- A deep safety's job is to stay deep, so he seldom moves on a fake.
    if e.state == "ok" and e.assign.type ~= "rush" and random() < sold * (1.3 - e.cov / 160) * (e.assign.deep and 0.3 or 1) then
      e.bite = S.t + 0.22 + S.diff.react * 0.6
      say("!", e, "sun")
    end
  end
  sfx.play("move")
end

throwAway = function()
  local q = S.qb
  S.charge = nil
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
  -- The player steers the nearest man of his own side after it, when his side had the ball.
  S.chaser = not S.ai and near or nil
  say("FUMBLE!", c, S.ai and "lime" or "coral", 2)
  fx.shake(4)
  sfx.play(S.ai and "clear" or "error")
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
  local good = mine ~= S.ai
  b.state, b.holder = "held", best
  b.x, b.y = best.x, best.y
  best.state, best.vx, best.vy = "down", 0, 0
  say(mine and "RECOVERED!" or "TURNOVER!", best, good and "lime" or "coral", 2)
  sfx.play(good and "pop" or "lose")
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

-- The nearest standing defender to a spot, and how far away he is. ahead: only men past this field x.
local function nearestDef(x, y, ahead)
  local best, bd
  for _, d in ipairs(S.def) do
    if d.state == "ok" and (not ahead or d.x > ahead) then
      local dd = dist(d.x, d.y, x, y)
      if not best or dd < bd then best, bd = d, dd end
    end
  end
  return best, bd or 99
end


-- The computer's quarterback in the pocket. From his first read he looks at one receiver at a time, about three
-- a second, and throws to the first who is clear enough: well clear early, a step clear late, and clearer
-- still when he is deep. With a free rusher on him he does one of four things, settled once a play: never
-- feels it, takes whoever is nearest to open, throws it away, or runs.
local function aiPass()
  local q = S.qb
  local _, heat = nearestDef(q.x, q.y)
  -- A free rusher close by, or his own clock running out, and he has to do something now.
  if not S.aiPanic and ((heat < 4.5 and S.t > 0.7) or S.t > S.aiClock) then
    S.aiPanic = random()
    S.aiRead = min(S.aiRead, S.t)
    -- With a man bearing down it takes him a moment to get rid of it, and the throw is rushed.
    -- A blitz gets there sooner than he expects.
    if heat < (S.call == "blitz" and 4.2 or 3.2) then S.aiHurry, S.aiT = true, S.t + 0.2 + random() * (S.call == "blitz" and 0.35 or 0.2) end
  end
  if S.t < S.aiRead or S.t < S.aiT then return end
  S.aiT = S.t + 0.3
  local wait = S.t - S.aiRead
  local hot = S.aiPanic and S.aiPanic >= 0.12
  -- A running passer who is flushed takes off more often than not, without a last look downfield, if there is
  -- with room in front of him.
  if hot and S.ostyle == "mobile" and S.aiPanic >= 0.3 then
    local crowd = 0
    for _, d in ipairs(S.def) do
      if d.state == "ok" and d.x > q.x - 1 and d.x < q.x + 13 and abs(d.y - q.y) < 7 then crowd = crowd + 1 end
    end
    if crowd <= 1 then
      S.scramble, S.charge = true, nil
      S.readT = S.t + S.diff.react * 0.5
      return goDownfield()
    end
  end
  local need = clamp(3.2 - wait * 0.5, 1.8, 3.2)
  local style = S.ostyle
  if style == "quick" then need = need - 0.5 end
  local best, bs
  local n = #S.eligible
  S.aiLook = (S.aiLook or random(n)) % n + 1
  -- In a hurry he looks at everybody and takes less. A deep-ball passer looks at everybody too, and of the men
  -- who are open he takes the one furthest downfield.
  for i, r in ipairs(S.eligible) do
    if r.state == "ok" and S.t >= r.route.delay + 0.3 and (hot or style == "deep" or i == S.aiLook) then
      local e, open = nearestDef(r.x, r.y)
      local depth = r.x - S.los
      -- Downfield with his man trailing and nobody over the top, a receiver is open enough for a passer who
      -- likes to throw long.
      if style == "deep" and depth >= 12 and e and e.x < r.x - 0.4 and open > 1 then
        local over = false
        for _, d in ipairs(S.def) do
          if d.state == "ok" and d.x > r.x + 1 and dist(d.x, d.y, r.x, r.y) < 4.5 then over = true end
        end
        if not over then open = max(open, 3.6) end
      end
      local want = open + (style == "deep" and not hot and max(0, depth) * 0.22 or 0)
      -- He holds the ball for a long one until his clock has nearly run out, and only then looks short.
      local held = style == "deep" and not hot and depth < 10 and S.t < S.aiClock - 0.4
      if not held and open >= (hot and 1.5 or need) + max(0, depth - 10) * (style == "deep" and 0.03 or 0.07) and (not bs or want > bs) then best, bs = r, want end
    end
  end
  if best then
    local far = dist(q.x, q.y, best.x, best.y)
    local lob = best.x - S.los > 17 and far > 18
    -- He puts it on the side away from the nearest man, as far as his accuracy allows.
    local ax, ay = 0, 0
    local e, ed = nearestDef(best.x, best.y)
    if e and ed < 3.5 then
      local k = 0.4 + q.acc / 120
      ax, ay = (best.x - e.x) / max(0.1, ed) * k, (best.y - e.y) / max(0.1, ed) * k
    end
    return throw(best, far < 8 and 0.2 or 0.75, lob, ax, ay)
  end
  if not hot then return end
  -- Most passers throw it away as often as they run. A running passer nearly always runs.
  if S.aiPanic < (style == "mobile" and 0.2 or 0.5) then return throwAway() end
  S.scramble, S.charge = true, nil
  S.readT = S.t + S.diff.react * 0.5
  goDownfield()
end

-- Where the computer's ball carrier wants to go: straight upfield, bending away from the nearest free man in
-- front of him and off the sideline, with a move when that man is on him. In the pocket the quarterback only
-- slides away from the nearest rusher.
local function aiSteer(c)
  if c == S.qb and not S.scramble and S.play.kind == "pass" then
    local e, ed = nearestDef(c.x, c.y)
    if e and ed < 4.5 and ed > 0.1 then return (c.x - e.x) / ed * 0.5, (c.y - e.y) / ed * 0.5 end
    return 0, 0
  end
  local my = 0
  local e, ed = nearestDef(c.x, c.y, c.x - 1)
  if e and ed < 7 then
    my = (c.y >= e.y and 1 or -1) * 0.7
    -- One chance at a move for each man who closes on him, more often for a back who breaks tackles.
    if ed < 1.9 and e ~= c.met then
      c.met = e
      if not c.move and not c.stagger and random() < 0.25 + (c.brk - 60) * 0.006 then
        local name = random() < 0.5 and "stiff" or "spin"
        if S.cd[name] <= 0 then startMove(c, name) end
      end
    end
  end
  if c.y < 2.5 then my = max(my, 0.3) elseif c.y > WID - 2.5 then my = min(my, -0.3) end
  return 1, my
end

local function carrierTick(c)
  if c == S.qb and S.play.handoff and not S.handed then
    seek(c, S.mesh[1], S.mesh[2], 0.8, true)
    if S.t >= S.play.handoff.t then handoff() end
    return
  end
  if c.dive then return end
  -- Winding up or pumping, the quarterback plants his feet; the D-pad places the throw instead of moving him.
  if c == S.qb and not S.scramble and (S.charge or S.t < S.pumpT) then
    c.auto = false
    return steer(c, 0, 0)
  end
  local mx, my
  if S.ai then
    c.auto = false
    mx, my = aiSteer(c)
  else
    mx, my = input.move()
  end
  if c.auto then
    if mx * mx + my * my > 0.09 or c.route.i > #c.route.pts then
      c.auto = false
    else
      return followPath(c)
    end
  end
  local k = 1
  local sprint = S.ai or input.down("r2")
  if sprint and (c ~= S.qb or S.scramble or not S.ai) and S.stamina > 0 and (mx ~= 0 or my ~= 0) then
    -- The computer's runner has less of a burst than the player's, so his breakaways can be run down.
    k = S.ai and 1.07 or 1.12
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
  if d.bite then
    if S.t < d.bite then return steer(d, 0, 0) end
    d.bite = nil
  end
  if S.play.fake and S.t < 0.85 and d.pos == "LB" then return seek(d, S.los + 1.5, d.hy, 0.9) end
  if a.type == "man" then
    local m = a.target
    local k = min(1, DT * 6 * S.diff.cover * (0.62 + d.cov / 190))
    d.rx = d.rx + (m.x + m.vx * 0.2 - d.rx) * k
    d.ry = d.ry + (m.y + m.vy * 0.2 - d.ry) * k
    return seek(d, min(119, max(d.rx + 1, min(d.hx, d.rx + 3))), d.ry, S.diff.cover, true)
  end
  local tx, ty = a.x, a.y
  local best, bd, over
  for _, p in ipairs(S.eligible) do
    local dd = dist(p.x, p.y, a.x, a.y)
    if dd < 10 and (not best or dd < bd) then best, bd = p, dd end
    if a.deep and abs(p.y - a.y) < 11 and p.x + 4 > tx then tx, over = p.x + 4, p end
  end
  if best then
    ty = ty + (best.y - ty) * 0.6
    if not a.deep then tx = tx + (best.x - tx) * 0.6 end
  end
  -- In the deep call each deep man sits over the top of the deepest route in his third.
  if over and S.call == "deep" then ty = a.y + (over.y - a.y) * 0.75 end
  -- A deep defender gives ground at full speed so nothing gets behind him; in the deep call he never loses
  -- that race, whatever the level.
  local k = (a.deep and 1.02 or 0.9) * S.diff.cover
  if a.deep and S.call == "deep" then k = max(k, 1.05) end
  seek(d, min(tx, 119), ty, k, true)
end

-- The player's defender. He keeps to his job until the stick moves, and from then on goes where he is sent.
-- Returns false while he is still on his own.
local function userTick(d)
  if d.lunge then
    -- A dive at the runner: he is committed until it lands or misses.
    d.lunge = d.lunge - DT
    if d.lunge <= 0 then d.lunge, d.state, d.timer = nil, "stun", 0.8 end
    return true
  end
  local mx, my = input.move()
  if S.flip then mx = -mx end
  if mx * mx + my * my > 0.09 then d.free = true end
  if not d.free then return false end
  local k = 1
  if input.down("r2") and S.ustam > 0 and (mx ~= 0 or my ~= 0) then
    k = 1.1
    S.ustam = S.ustam - DT
  else
    S.ustam = min(STAMINA, S.ustam + DT * 0.35)
  end
  steer(d, mx * d.spd * k, my * d.spd * k)
  return true
end

-- The last man. A defender of the coach's with the runner coming straight at him and nobody else between the
-- runner and the goal line does not fly at him: he gives a little ground, stays in front and squares up, so the
-- tackle is surer. A runner going past him to one side he chases like anybody else. Returns true when it has
-- moved him.
local function contain(d, c)
  if not S.ai or c.team ~= "off" or d == S.user or d.x < c.x + 2 then return false end
  local gap = dist(d.x, d.y, c.x, c.y)
  if gap < 3.4 or gap > 9 or abs(c.y + c.vy * 0.5 - d.y) > 3.5 then return false end
  for _, e in ipairs(S.def) do
    if e ~= d and e.state == "ok" and e.x > c.x and dist(e.x, e.y, c.x, c.y) < gap then return false end
  end
  d.squared = S.t
  seek(d, min(119, d.x + 1.5), clamp(c.y + c.vy * 0.35, 1, WID - 1), 0.6)
  return true
end

local function defTick(d)
  if d.state == "engaged" then return engagedTick(d) end
  if d.state ~= "ok" then return steer(d, 0, 0) end
  local c = S.carrier
  if S.ball.state == "loose" then return chase(d) end
  if d == S.user then
    if S.intercepted and d == c then
      -- He has picked it off: the stick runs it back, and left alone he heads for the goal line by himself.
      local mx, my = input.move()
      if S.flip then mx = -mx end
      if mx * mx + my * my > 0.09 then return steer(d, mx * d.spd, my * d.spd) end
    elseif not S.intercepted and not S.returning and userTick(d) then
      return
    end
  end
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
    -- A man of the coach's who was already breaking on the throw keeps coming once it is caught.
    local running = (c ~= S.qb or S.scramble) and (S.t >= S.readT + (d.pos == "CB" and 0.25 or 0) or (S.ai and S.caught and d.react ~= nil))
    if running then
      if contain(d, c) then return end
      return pursue(d, c, S.diff.pursuit)
    end
    if d.assign.type == "rush" then return pursue(d, c) end
  end
  coverage(d)
end

local function tryTackle(d, c)
  d.tcd = 0.7
  local p
  local hit = d.hit and d.hit > S.t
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
    -- A dive is a surer tackle than an arm, and so, by less, is a hit he has set himself for.
    if d.lunge then p = p + 0.1 elseif hit then p = p + 0.04 end
    -- The last man, squared up for it (contain).
    if d.squared and S.t - d.squared < 0.8 then p = p + 0.1 end
    if speedOf(c) < 2.5 then p = p + 0.12 end
    if S.t - (c.lastBreak or -9) < 0.6 then p = p + 0.12 end
    p = clamp(p, 0.08, 0.97)
  end
  if random() >= p then
    d.state, d.timer, d.lunge = "stun", d.lunge and 1.0 or (hit and 0.9 or 0.7), nil
    -- Breaking a tackle costs the runner his stride for a moment.
    c.lastBreak, c.stagger = S.t, 0.45
    S.breaks = S.breaks + 1
    c.vx, c.vy = c.vx * 0.5, c.vy * 0.5
    say(c.move == "spin" and "SPIN!" or (c.move == "stiff" and "STIFF ARM!" or "BROKEN!"), c, "sun")
    sfx.play("bump")
    return
  end
  c.state, c.vx, c.vy = "down", 0, 0
  fx.shake(2)
  sfx.play("hit")
  if c.team == "def" then return finish("int", { spot = c.x, intBy = S.pickedBy }) end
  if hit and c.team == "off" then say("BIG HIT!", d, "lime") end
  -- A hit jars the ball loose three times as often as an ordinary tackle.
  if (c ~= S.qb or S.returning) and random() < 0.011 * (1 + (70 - c.sec) * 0.025) * (hit and 3 or 1) then return fumble(c, d) end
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

-- After a touchdown the scorer celebrates one of three ways, by who he is, and the men near him come running:
-- he takes the ball to the crowd behind the end zone, does a burnout (spins on the spot in his own smoke), or
-- jumps for joy.
local function party()
  local star = S.carrier
  if not star or star.state == "down" then return false end
  S.partyT = (S.partyT or 0) + DT
  local t = S.partyT
  local kind = star.pl.id % 3
  local far = star.x > 60 and 1 or -1
  for i, p in ipairs(S.players) do
    if p.state ~= "down" then
      if p == star then
        if kind == 0 and t < 1.1 then
          seek(p, far == 1 and 117 or 3, p.y < MID and 2 or WID - 2, 0.75, true)
          p.pose = nil
        else
          steer(p, 0, 0)
          p.pose = "cheer"
          p.burn = kind == 1 and t or nil
          p.move, p.moveT = kind == 1 and t < 1.6 and "spin" or nil, 1
          p.lift = kind == 2 and abs(math.sin(t * 8)) * 5 or 0
        end
      elseif p.team == star.team and dist(p.x, p.y, star.x, star.y) < 32 then
        local tx, ty = star.x - far * (1.5 + (i % 3)), star.y + ((i % 5) - 2) * 1.4
        if dist(p.x, p.y, tx, ty) > 1.2 and t < 2.2 then
          seek(p, tx, ty, 0.85, true)
        else
          steer(p, 0, 0)
          p.pose, p.lift = "cheer", abs(math.sin(t * 7 + i)) * 2.5
        end
      else
        steer(p, 0, 0)
      end
    end
  end
  return true
end

local function step()
  if S.phase == "done" then
    local r = S.result
    if not (r and (r.kind == "td" or r.defTD) and party()) then
      for _, p in ipairs(S.players) do
        if p.state ~= "down" then steer(p, 0, 0) end
      end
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
  S.still = speedOf(S.qb) < 1.5 and S.still + DT or 0
  if S.ai and c == S.qb and not S.scramble and S.play.kind == "pass" and S.ball.state == "held" and S.phase == "live" then
    aiPass()
  end
  local ch = S.charge
  if ch then
    -- The longer the hold the harder the throw, and the D-pad slides the aim off the receiver.
    ch.t = ch.t + DT
    local mx, my = input.move()
    local k = 14 * DT
    ch.ax = ch.ax + clamp(mx * LEAD - ch.ax, -k, k)
    ch.ay = ch.ay + clamp(my * LEAD - ch.ay, -k, k)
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
    -- S.diff.reach lengthens the arms of the player's own defenders a little, so a runner cannot brush past them.
    if d.state == "ok" and d.tcd <= 0 and dist(d.x, d.y, c.x, c.y) < TACKLE_R + (c.team == "off" and S.diff.reach or 0) + (d.lunge and 0.7 or 0) + (d.hit and d.hit > S.t and 0.3 or 0) then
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
    local rp = S.rp
    local speed = rp.speed
    -- Around the catch the film nearly stops.
    if rp.land and rp.i > rp.land - 7 and rp.i < rp.land + 6 then speed = 0.2 end
    rp.i = rp.i + dt * 30 * speed
    if rp.i >= rp.n then S.rp = nil end
    return
  end
  if S.phase ~= "live" and S.phase ~= "done" then return end
  S.acc = min(S.acc + dt, 0.1)
  while S.acc >= DT do
    S.acc = S.acc - DT
    tick()
  end
end

startMove = function(c, name)
  if S.cd[name] > 0 then return sfx.play("error") end
  c.move, c.moveT = name, MOVES[name].t
  -- One move at a time: the others stay locked until just after this one ends.
  for k in pairs(S.cd) do S.cd[k] = max(S.cd[k], MOVES[name].t + 0.45) end
  S.cd[name] = MOVES[name].cd
  sfx.play("move")
end

local function power(ch)
  return clamp((ch.t - 0.08) / HOLD, 0, 1)
end

-- Hands the player the defender nearest the ball.
local function switchUser()
  local b, best, bd = S.ball, nil, nil
  local tx, ty = b.x, b.y
  if b.state == "air" then tx, ty = b.tx, b.ty end
  for _, d in ipairs(S.def) do
    local dd = dist(d.x, d.y, tx, ty)
    if d ~= S.user and d.state == "ok" and (not best or dd < bd) then best, bd = d, dd end
  end
  if not best then return end
  -- The man he leaves goes back to his job; the new one keeps his until the stick moves.
  S.user.free = nil
  S.user = best
  best.free = nil
  sfx.play("move")
end

-- The buttons while the player's side defends, each doing what it does for a runner as nearly as it can: A is
-- the strong arm (a hit on the runner, or fighting off a block), B changes man, Y dives. With a pass in the air
-- A goes up to catch it, X swats it and Y dives at it.
local function userAction(a)
  local d, b, c = S.user, S.ball, S.carrier
  if S.intercepted or S.returning or b.state == "loose" then return end
  if a == "b" then return switchUser() end
  if d.state == "engaged" then
    -- Each press adds a little to the next try at getting free and brings that try a little nearer.
    if a == "a" then d.mash, d.shedT = min(0.18, (d.mash or 0) + 0.03), d.shedT - 0.02 end
    return
  end
  if d.state ~= "ok" or d.lunge then return end
  if b.state == "air" and b.target and b.kind ~= "kick" then
    if (a == "a" or a == "x" or a == "y") and not S.uplay then
      local kind = a == "a" and "pick" or (a == "x" and "swat" or "dive")
      S.uplay = { kind = kind, t = S.t }
      d.pose, d.poseT, d.free = "catch", 0.35, true
      if kind == "dive" then
        -- He lays out toward the spot the ball is coming down on, and is on the ground afterwards.
        local dx, dy = b.tx - d.x, b.ty - d.y
        local dd = max(0.1, sqrt(dx * dx + dy * dy))
        local sp = min(d.spd * 1.5, dd / 0.3)
        d.lunge = 0.3
        d.vx, d.vy = dx / dd * sp, dy / dd * sp
        sfx.play("drop")
      end
    end
    return
  end
  if not (c and c.team == "off" and b.state == "held") then return end
  if a == "y" then
    -- The dive goes at the runner when he is close, otherwise the way the defender is running.
    local dx, dy = c.x + c.vx * 0.15 - d.x, c.y + c.vy * 0.15 - d.y
    local dd = sqrt(dx * dx + dy * dy)
    if dd > 4.5 then
      local sp = speedOf(d)
      if sp < 1 then return end
      dx, dy, dd = d.vx, d.vy, sp
    end
    d.lunge, d.free = 0.24, true
    d.vx, d.vy = dx / dd * d.spd * 1.55, dy / dd * d.spd * 1.55
    sfx.play("drop")
  elseif a == "a" and (d.hitCd or 0) <= S.t then
    -- Set for the hit: for a moment his arms are longer and his tackle surer, and the ball comes loose more
    -- often. A runner who slips it leaves him standing for longer than an ordinary miss.
    d.hit, d.hitCd, d.free = S.t + 0.35, S.t + 1.2, true
    d.pose, d.poseT = "block", 0.3
    sfx.play("move")
  end
end

-- "air" while a pass the player's defender can go up for is on its way, "block" while he is held by a blocker,
-- "back" while he runs an interception back, true otherwise; nil when the player has no defender.
function S.defending()
  local d = S.user
  if not d or S.phase ~= "live" then return nil end
  if S.intercepted then return "back" end
  if d.state == "engaged" then return "block" end
  if S.ball.state == "air" and S.ball.target then return "air" end
  return true
end

-- True when the runner's move (stiff, spin or juke) has had its rest.
function S.ready(name)
  return S.cd[name] <= 0
end

-- True when the player's defender may set himself for another hit.
function S.canHit()
  return S.user ~= nil and (S.user.hitCd or 0) <= S.t and S.user.state == "ok"
end

function S.action(a)
  local c, b = S.carrier, S.ball
  if S.phase == "live" and S.ai and S.user then return userAction(a) end
  if S.phase ~= "live" or S.ai then return end
  if b.state == "air" and b.target and b.kind ~= "kick" then
    -- One press as the pass comes down: A to catch it in stride, Y to dive for it. Presses made while it is
    -- still far off are ignored.
    if (a == "a" or a == "y") and not b.press and b.T - b.t <= 0.5 then
      b.press, b.layout = b.T - b.t, a == "y"
      if b.layout then b.target.lay = true end
    end
    return
  end
  if not c or c.team ~= "off" then return end
  if c == S.qb and not S.scramble then
    if S.play.kind ~= "pass" or S.t < 0.15 or S.t < S.pumpT then return end
    -- R gets rid of the ball: a pump fake while a throw is wound up, out of bounds otherwise.
    if a == "r" then
      if S.charge then return pump() end
      return throwAway()
    end
    local rec = S.byLabel[a]
    if rec and not S.charge then S.charge = { btn = a, rec = rec, t = 0, ax = 0, ay = 0 } end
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
  if ch and ch.btn == a and S.phase == "live" and not S.ai then throw(ch.rec, power(ch), input.down("l2"), ch.ax, ch.ay) end
end

-- What the quarterback is doing with the ball, for the hints: "wind" while a throw is held, "air" while a pass
-- is on its way to a receiver, nil otherwise.
function S.passing()
  if S.phase ~= "live" or S.ai then return nil end
  if S.ball.state == "air" and S.ball.target and S.ball.kind ~= "kick" then return "air" end
  return S.charge and "wind" or nil
end

-- True once somebody on the player's side is running with the ball: a back, a receiver after the catch, a
-- quarterback past the line or a kick returner, but not a quarterback looking to throw. It stays true through a
-- fumble and after the whistle, so the camera holds where the run ended.
function S.running()
  if S.phase == "live" then
    local c = S.carrier
    if S.ball.state == "held" then
      S.ran = c ~= nil and c.team == "off" and (S.returning or c ~= S.qb or S.scramble or S.play.kind ~= "pass")
    elseif S.ball.state ~= "loose" then
      S.ran = false
    end
  end
  return S.ran
end

-- Where the camera should look: field x, y and how far to lead the action.
local function focus()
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

function S.focus()
  local x, y, lead = focus()
  if S.flip then return F.LEN - x, y, -lead end
  return x, y, lead
end

local function frameOf(p)
  local fr = sheet.meta.frames
  if p.state == "down" then return fr.down end
  if p.dive or p.lunge then return fr.dive end
  if p.lay and S.ball.state == "air" and S.ball.T - S.ball.t < 0.28 then return fr.dive end
  if p.pose == "cheer" then return fr.cheer + floor(S.time * 6) % fr.cheerN end
  if p.poseT > 0 then return fr[p.pose] end
  if S.charge and p == S.qb then return fr.wind end
  if p.state == "engaged" then return fr.block end
  if speedOf(p) > 0.8 then return fr.run + floor(p.stride * 1.7) % fr.runN end
  if S.phase == "pre" and not S.returning and (p.pos == "OL" or p.pos == "DL") then return fr.set end
  return fr.stand
end

-- A kit on a body already drawn: jersey and helmet in the club's colours, and for a club that has them its own
-- trousers and the marking on its helmet. kit: jersey, helmet, and optionally pants, design and trim.
local function wear(sh, qd, kit, f, x, y, kx, ky)
  local m = sh.meta
  local r = m.rows
  if kit.pants then
    retro.color(kit.pants)
    love.graphics.draw(sh.image, qd[r.pants][f], x, y, 0, kx, ky, m.ox, m.oy)
  end
  retro.color(kit.jersey)
  love.graphics.draw(sh.image, qd[r.jersey][f], x, y, 0, kx, ky, m.ox, m.oy)
  retro.color(kit.helmet)
  love.graphics.draw(sh.image, qd[r.helmet][f], x, y, 0, kx, ky, m.ox, m.oy)
  local d = kit.design and r.design[kit.design]
  if d then
    retro.color(kit.trim or "white")
    love.graphics.draw(sh.image, qd[d][f], x, y, 0, kx, ky, m.ox, m.oy)
  end
end

-- One man: shadow, body in his skin tone, then his kit.
local function drawBody(p, sx, sy, f, face)
  if S.flip then face = -face end
  local sh, qd, k = art()
  local m, kit = sh.meta, S.kits[p.team]
  local x, y = floor(sx * 2 + 0.5) / 2, floor(sy * 2 + 0.5) / 2
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(sh.image, qd[m.rows.skin[p.skin]][f], x, y, 0, face * k, k, m.ox, m.oy)
  wear(sh, qd, kit, f, x, y, face * k, k)
  return x, y
end

local function drawBall(bx, by, frame)
  local sh, qd, k = art()
  local m = sh.meta.ball
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(sh.image, qd.ball[frame], floor(bx), floor(by), 0, k, k, m.size / 2, m.size / 2)
end

local function drawPlayer(p)
  local z = F.zoom
  local sx, sy = SX(p.x), F.sy(p.y)
  if sx < -16 * z or sx > retro.W + 16 * z then return end
  retro.color("black", 0.3)
  love.graphics.ellipse("fill", sx, sy, 6 * z, 2.5 * z)
  if S.phase == "live" and ((p == S.carrier and p.team == "off") or (p == S.chaser and S.ball.state == "loose")) then
    retro.color("sun", 0.9)
    love.graphics.ellipse("line", sx, sy, 8 * z, 3.5 * z)
  end
  if p.hot then
    -- Redlining: a ring of fire on the grass under him.
    local k = 0.6 + 0.4 * math.sin(S.time * 11 + p.stride)
    retro.color("sun", 0.3 + 0.2 * k)
    love.graphics.ellipse("fill", sx, sy, 10 * z, 4.5 * z)
    retro.color("red", 0.95)
    love.graphics.ellipse("line", sx, sy, 10 * z, 4.5 * z)
    retro.color("sun", 0.6 + 0.4 * k)
    love.graphics.ellipse("line", sx, sy, 8 * z, 3.5 * z)
    for i = 0, 6 do
      local h = (3 + ((floor(S.time * 14) + i * 3) % 5)) * z
      retro.rect(sx + (i - 3) * 3 * z - z / 2, sy - h + 2 * z, z, h, i % 2 == 0 and "sun" or "red", 0.95)
    end
  end
  if p == S.user and S.phase ~= "done" then
    -- The player's defender: a ring on the grass and a marker over his head.
    retro.color("lime", 0.95)
    love.graphics.ellipse("line", sx, sy, 8 * z, 3.5 * z)
    love.graphics.ellipse("line", sx, sy, 9 * z, 4 * z)
    local hy = floor(sy - 26 * z + math.sin(S.time * 6) * 1.5)
    retro.color("black")
    love.graphics.polygon("fill", sx - 5, hy - 1, sx + 5, hy - 1, sx, hy + 6)
    retro.color("lime")
    love.graphics.polygon("fill", sx - 3, hy, sx + 3, hy, sx, hy + 4)
  end
  local face = p.face
  if p.move == "spin" then face = floor((p.burn and S.time or S.t) * 16) % 2 == 0 and 1 or -1 end
  if p.burn then
    -- A burnout: smoke boils up round his feet.
    for i = 0, 5 do
      local a = i * 1.05 + S.time * 3
      local r = (3 + min(p.burn, 1.5) * 5 + (i % 2) * 2) * z
      retro.color(i % 2 == 0 and "white" or "silver", 0.55)
      love.graphics.ellipse("fill", sx + math.cos(a) * r, sy - 2 * z + math.sin(a) * r * 0.35 - (i % 3) * 2 * z, (3 + i % 3) * z, (2 + i % 2) * z)
    end
  end
  local x, y = drawBody(p, sx, sy - (p.lift or 0) * z, frameOf(p), face)
  if S.flip then face = -face end
  if p.move == "stiff" then retro.rect(x + face * 7 * z, y - 13 * z, 2 * z, 2 * z, "white") end
end

-- For the help pages: one man with his feet at screen x, y, from the close camera's set or, with small, the wide
-- camera's. frame is a name from the sheet ("stand", "run", "wind", "catch", "dive" ...), step picks one stride
-- of "run", and kit is { jersey, helmet } with pants, design and trim if the club has them.
function S.sketch(x, y, frame, face, kit, step, small)
  local sh, qd = closeSheet, closeQuads
  if small then sh, qd = sheet, quads end
  local m = sh.meta
  local f = m.frames[frame] + (step or 0)
  x, y = floor(x), floor(y)
  if frame ~= "dive" and frame ~= "down" then
    retro.color("black", 0.3)
    love.graphics.ellipse("fill", x, y, small and 6 or 9, small and 2.5 or 3.5)
  end
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(sh.image, qd[m.rows.skin[1]][f], x, y, 0, face, 1, m.ox, m.oy)
  wear(sh, qd, kit, f, x, y, face, 1)
end

-- The ball for the help pages, centred on x, y.
function S.sketchBall(x, y, frame)
  local m = closeSheet.meta.ball
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(closeSheet.image, closeQuads.ball[frame or 0], floor(x), floor(y), 0, 1, 1, m.size / 2, m.size / 2)
end

-- A replay frame: the ball (x, y, height or -1 when held, the holder's facing, 1 when he is down), then x, y,
-- sprite frame and facing for every player in S.players order.
record = function()
  if S.phase == "done" then
    S.tail = S.tail + 1
    -- A touchdown keeps rolling a little longer, for the celebration.
    if S.tail > ((S.result and S.result.kind == "td") and 50 or 24) then return end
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
-- Plays the end of the last play again. A pass is shown from just before the throw: wide as the ball leaves,
-- the camera closing on it as it flies, very slow around the catch, then close on the run. Anything else is
-- shown close at about half speed. Returns false when there is too little to show.
function S.startReplay()
  local n = #S.frames
  if n < 24 then return false end
  local rp = { i = max(1, n - 150), n = n, speed = 0.55 }
  -- The last stretch of frames with the ball in the air is the throw; kicks are left alone.
  local land
  for i = n, 1, -1 do
    if S.frames[i][3] >= 0 then land = i break end
  end
  if land and not S.returning and S.thrown then
    local from = land
    while from > 1 and S.frames[from - 1][3] >= 0 do from = from - 1 end
    rp.throw, rp.land = from, land
    rp.i = max(1, from - 22)
  end
  S.rp = rp
  return true
end

-- The zoom the replay wants right now, from 1 (wide) to F.CLOSE.
function S.replayZoom()
  local rp = S.rp
  if not rp or not rp.throw then return F.CLOSE end
  if rp.i <= rp.throw then return 1 + (F.CLOSE - 1) * 0.3 end
  local k = min(1, (rp.i - rp.throw) / max(1, rp.land - rp.throw))
  return 1 + (F.CLOSE - 1) * (0.3 + 0.7 * k * k * (3 - 2 * k))
end

function S.canReplay()
  return S.phase == "done" and #S.frames >= 24
end

-- The film of the play that has just ended, to show again later, or nil when there is too little of it.
function S.tape()
  if #S.frames < 24 then return nil end
  return { frames = S.frames, players = S.players, thrown = S.thrown, returning = S.returning, flip = S.flip, kits = S.kits, play = S.play }
end

-- Shows a kept film. False when it cannot be shown.
function S.showTape(tp)
  S.frames, S.players, S.thrown, S.returning, S.flip, S.kits, S.play = tp.frames, tp.players, tp.thrown, tp.returning, tp.flip, tp.kits, tp.play
  S.phase, S.rp, S.charge, S.user = "done", nil, nil, nil
  return S.startReplay()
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
  local z = F.zoom
  for j = 1, n do
    local e = ghosts[j]
    local sx, sy = SX(e.x), F.sy(e.y)
    if sx > -16 * z and sx < retro.W + 16 * z then
      retro.color("black", 0.3)
      love.graphics.ellipse("fill", sx, sy, 6 * z, 2.5 * z)
      drawBody(e.p, sx, sy, e.f, e.face)
    end
  end
  local bx, by = SX(a[1] + (b[1] - a[1]) * k), F.sy(a[2] + (b[2] - a[2]) * k)
  local frame = 0
  if a[3] >= 0 then
    retro.color("black", 0.3)
    love.graphics.ellipse("fill", bx, by, 3 * z, 1.5 * z)
    frame = floor(rp.i * 0.5) % sheet.meta.ball.n
    by = by - a[3] * F.PZ
  elseif a[5] == 1 then
    by = by - 3 * z
  else
    bx, by = bx + a[4] * (S.flip and -4 or 4) * z, by - 9 * z
  end
  drawBall(bx, by, frame)
end

local function drawRoutes()
  love.graphics.setLineWidth(1)
  for _, p in ipairs(S.off) do
    local r = p.route
    if r and (p.label or p.role == "carry" or p.role == "lead") then
      local c = p.label and CHIP[p.label] or "white"
      local pts = { SX(p.hx), F.sy(p.hy) - 1 }
      for _, w in ipairs(r.pts) do
        pts[#pts + 1] = SX(w[1])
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

-- Over each receiver, the button that throws to him: drawn whole in its place in the diamond of four, with a thin
-- circle where each of the other three sits.
local function drawLabels()
  local passing = S.phase == "pre" or (S.phase == "live" and S.carrier == S.qb and not S.scramble and S.play.kind == "pass")
  if not passing or S.play.kind ~= "pass" or S.ai then return end
  for _, p in ipairs(S.eligible) do
    local sx, sy = SX(p.x), F.sy(p.y) - 32 * F.zoom
    local cx = floor(clamp(sx, 11, retro.W - 11))
    local cy = floor(clamp(sy, F.TOP + 11, F.TOP + F.VIEW - 16))
    local hot = S.charge and S.charge.rec == p
    if S.phase == "live" then
      -- A green bar under the diamond: nobody is within reach of him right now.
      local nd = 99
      for _, d in ipairs(S.def) do
        if d.state == "ok" then nd = min(nd, dist(d.x, d.y, p.x, p.y)) end
      end
      if nd > 3.2 then
        retro.rect(cx - 5, cy + 11, 11, 4, "black", 0.6)
        retro.rect(cx - 4, cy + 12, 9, 2, "lime")
      end
    end
    -- While one throw is wound up the others fade back.
    Pad.diamond(p.label, cx, cy, hot, (S.charge and not hot) and 0.6 or 1)
    if cx ~= floor(sx) then retro.rect(sx < cx and cx - 12 or cx + 11, cy - 1, 2, 3, "white") end
  end
end

-- While a throw is held: a ring where the ball is aimed, as wide as the likely miss and coloured by how close the
-- nearest defender is to that spot, a line from the receiver to it, and the power bar over the quarterback.
local function drawAim()
  local ch = S.charge
  if not ch or S.phase ~= "live" then return end
  local q, pw, lob = S.qb, power(ch), input.down("l2")
  local th = throwSpec(pw, lob, dist(q.x, q.y, ch.rec.x, ch.rec.y))
  local tx, ty, err = aim(ch.rec, th, ch.ax, ch.ay)
  local nd = 99
  for _, d in ipairs(S.def) do
    if d.state == "ok" then nd = min(nd, dist(d.x, d.y, tx, ty)) end
  end
  local c = nd > 3.5 and "lime" or (nd > 2 and "sun" or "coral")
  local sx, sy = SX(tx), F.sy(ty)
  local rx, ry = max(6, err * 0.8 * F.PX), max(3, err * 0.8 * F.PY)
  love.graphics.setLineWidth(1)
  retro.color(c, 0.6)
  love.graphics.line(SX(ch.rec.x), F.sy(ch.rec.y), sx, sy)
  retro.color("black", 0.5)
  love.graphics.ellipse("line", sx + 1, sy + 1, rx, ry)
  retro.color(c, 1)
  love.graphics.ellipse("line", sx, sy, rx, ry)
  love.graphics.ellipse("line", sx, sy, rx + 1, ry + 0.5)
  -- Four ticks and a centre mark make a small ring easy to find against the turf.
  sx, sy = floor(sx), floor(sy)
  retro.rect(sx - rx - 4, sy, 3, 1, "white")
  retro.rect(sx + rx + 2, sy, 3, 1, "white")
  retro.rect(sx, sy - ry - 3, 1, 2, "white")
  retro.rect(sx, sy + ry + 2, 1, 2, "white")
  retro.rect(sx - 1, sy - 1, 3, 3, "black", 0.6)
  retro.rect(sx, sy, 1, 1, "white")

  local bx, by = floor(SX(q.x)) - 9, floor(F.sy(q.y) - 31 * F.zoom)
  retro.rect(bx - 1, by - 1, 20, 5, "black", 0.7)
  retro.rect(bx, by, 18, 3, "steel")
  if lob then
    retro.rect(bx, by, 18, 3, "sky")
  else
    retro.rect(bx, by, max(1, floor(18 * pw)), 3, pw >= 0.6 and "coral" or "sun")
    retro.rect(bx + 11, by, 1, 3, "black", 0.5)
  end
  retro.text(lob and (th.kind == "lob" and "LOB" or "TOSS") or (pw >= 0.6 and "BULLET" or "TOUCH"), bx + 9, by - 9, { align = "center", c = "white", shadow = true })
end

function S.draw(routes)
  if S.phase == "idle" then return end
  if S.rp then return drawReplay() end
  if routes then drawRoutes() end
  local b = S.ball
  if b.state == "air" then
    local sx, sy, z = SX(b.tx), F.sy(b.ty), F.zoom
    love.graphics.setLineWidth(1)
    retro.color("sun", 0.5 + 0.4 * math.sin(S.time * 18))
    love.graphics.ellipse("line", sx, sy, 7 * z, 3 * z)
    if b.target and b.kind ~= "kick" and not b.press and not S.ai then
      -- A ring closes on the spot as the pass comes down, and turns white when it is time to press A.
      local left = b.T - b.t
      local k = 1 + min(left, 0.9) * 3
      retro.color(left <= 0.16 and "white" or "lime", left <= 0.5 and 0.95 or 0.4)
      love.graphics.ellipse("line", sx, sy, 7 * z * k, 3 * z * k)
    end
  end
  local n = #S.players
  for i = 1, n do order[i] = S.players[i] end
  for i = n + 1, #order do order[i] = nil end
  table.sort(order, function(p, q) return p.y < q.y end)
  for i = 1, n do drawPlayer(order[i]) end

  local m, z = sheet.meta.ball, F.zoom
  local bx, by = SX(b.x), F.sy(b.y)
  local frame = 0
  if b.state == "air" then
    retro.color("black", 0.3)
    love.graphics.ellipse("fill", bx, by, 3 * z, 1.5 * z)
    frame = floor(b.t * 14) % m.n
    by = by - b.z * F.PZ
  elseif b.holder then
    if b.holder.state == "down" then by = by - 3 * z else bx, by = bx + b.holder.face * (S.flip and -4 or 4) * z, by - 9 * z end
  elseif b.state == "loose" then
    retro.color("black", 0.3)
    love.graphics.ellipse("fill", bx, by, 3 * z, 1.5 * z)
    frame = floor(b.t * 18) % m.n
    by = by - 2 * z - b.z * F.PZ
  else
    by = by - 2 * z - b.z * F.PZ
  end
  drawBall(bx, by, frame)
  drawLabels()
  drawAim()
  if b.state == "air" and b.target and b.kind ~= "kick" and not b.press and not S.ai and b.T - b.t <= 0.5 then
    -- Over the receiver once a press will count: the catch button, ringed when the moment has come.
    local r = b.target
    Pad.diamond("a", clamp(SX(r.x), 11, retro.W - 11), max(F.TOP + 11, F.sy(r.y) - 32 * z), b.T - b.t <= 0.16)
  end
end

return S
