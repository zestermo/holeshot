local retro = require("lib.retro")
local fx = require("lib.fx")
local sfx = require("lib.sfx")
local save = require("lib.save")
local ui = require("lib.ui")
local input = require("lib.input")
local juice = require("lib.juice")
local gui = require("gridiron.gui")
local skin = require("gridiron.skin")
local Pad = require("gridiron.pad")
local F = require("gridiron.field")
local S = require("gridiron.sim")
local book = require("gridiron.playbook")
local D = require("gridiron.drive")
local T = require("gridiron.teams")
local L = require("gridiron.league")
local P = require("gridiron.players")
local Kick = require("gridiron.kick")
local Mo = require("gridiron.momentum")
local Honours = require("gridiron.honours")

-- One played match: downs, clock, scoring, the huddle, and the opponent's possessions on the drive screen.
-- The player's team always attacks right; m.yl is yards from the goal line of the team with the ball.
-- M is a screen for gridiron.gui. Start it with M.begin(o).
local floor, min, max = math.floor, math.min, math.max
local MID = F.MID
local RUNOFF = 6
local DOWNS = { "1ST", "2ND", "3RD", "4TH" }
local M = { QUARTERS = { 60, 120, 180, 300 } }
-- react: seconds before defenders respond. cover and rush scale coverage and pass rush. tackle shifts tackle odds.
-- err scales the player's throwing error. opp is the edge the opponent's offence gets on its drives.
M.DIFFS = {
  { name = "ROOKIE", react = 0.5, cover = 0.88, tackle = -0.05, rush = 0.75, err = 0.6, opp = -0.05, pursuit = 1.03 },
  { name = "PRO", react = 0.36, cover = 0.98, tackle = 0.02, rush = 1, err = 1, opp = 0, pursuit = 1.08 },
  { name = "ALL-STAR", react = 0.28, cover = 1.04, tackle = 0.06, rush = 1.2, err = 1.15, opp = 0.05, pursuit = 1.09 },
  { name = "LEGEND", react = 0.19, cover = 1.08, tackle = 0.1, rush = 1.45, err = 1.3, opp = 0.09, pursuit = 1.11 },
}

-- The same numbers for the plays where the computer has the ball and the player's side defends. Here they
-- describe the player's own defenders, so a higher level makes them slower and looser, and err is the opposing
-- quarterback's throwing error.
M.DDIFFS = {
  { react = 0.26, cover = 1.04, tackle = -0.04, rush = 1.0, err = 2.6, pursuit = 1.07, shed = 0.4, reach = 0.25 },
  { react = 0.3, cover = 1.0, tackle = -0.07, rush = 0.95, err = 2.2, pursuit = 1.06, shed = 0.34, reach = 0.22 },
  { react = 0.33, cover = 0.98, tackle = -0.08, rush = 0.92, err = 2.0, pursuit = 1.055, shed = 0.3, reach = 0.2 },
  { react = 0.36, cover = 0.96, tackle = -0.09, rush = 0.88, err = 1.8, pursuit = 1.05, shed = 0.26, reach = 0.18 },
}

function M.defLevel(di, dyn)
  local b = M.DDIFFS[di]
  dyn = dyn or 0
  return {
    react = b.react * (1 + dyn), cover = b.cover * (1 - dyn * 0.6), tackle = b.tackle - dyn * 0.4,
    rush = b.rush * (1 - dyn), err = b.err * (1 - dyn), pursuit = b.pursuit * (1 - dyn * 0.3), shed = b.shed * (1 - dyn), reach = b.reach,
  }
end

-- The defensive calls of D.calls as the field knows them, and what the coach is told about each.
local CALLS = { "man2", "blitz", "run", "deep" }
local CALL_NOTES = {
  "Man to man with two safeties deep. Sound against anything.",
  "Two linebackers rush. Quick pressure, one safety left deep.",
  "Eight men near the line. Stops the run, thin behind it.",
  "Three men deep behind man coverage. Nothing over the top; the middle is soft.",
}

-- The difficulty row for a level, bent by the dynamic adjustment (-0.1 easier .. 0.1 harder).
function M.level(di, dyn)
  local b = M.DIFFS[di]
  dyn = dyn or 0
  return {
    name = b.name, react = b.react * (1 - dyn), cover = b.cover * (1 + dyn * 0.6), tackle = b.tackle + dyn * 0.4,
    rush = b.rush * (1 + dyn), err = b.err * (1 + dyn), opp = b.opp + dyn * 0.3, pursuit = b.pursuit * (1 + dyn * 0.3),
  }
end

local function clamp(v, a, b)
  return max(a, min(b, v))
end

local function round(v)
  return floor(v + 0.5)
end

local function gainText(g)
  if g > 0 then return "GAIN OF " .. g end
  if g < 0 then return "LOSS OF " .. -g end
  return "NO GAIN"
end

local function clockText(c)
  local s = math.ceil(c)
  return string.format("%d:%02d", floor(s / 60), s % 60)
end

-- own has the ball yl yards from its own goal line.
local function ballOn(own, other, yl)
  if yl == 50 then return "MIDFIELD" end
  if yl < 50 then return own.abbr .. " " .. yl end
  return other.abbr .. " " .. (100 - yl)
end

-- How far apart two palette colours are: 0 for the same colour, about 1.7 for black and white.
local function apart(a, b)
  local p, q = retro.pal[a], retro.pal[b]
  return math.sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2 + (p[3] - q[3]) ^ 2)
end

-- The visitors' kit: a white jersey under a helmet in their own colour. Against a home side in white helmets
-- that would be the same two colours the other way up, so there they wear their second colour as the jersey,
-- unless it is pale or close to the home jersey. A club with a change kit of its own (team.away, from the kit
-- room) wears that, with its own helmet, unless its jersey is too like the home one; and nobody changes into
-- white against a home side that plays in it.
local function visitors(team, home)
  local a = team.away
  if a and a.jersey and apart(a.jersey, home.jersey) > 0.3 then
    return { jersey = a.jersey, helmet = team.helmet, pants = a.pants, trim = team.trim, design = team.design }
  end
  if apart(home.jersey, "white") < 0.35 and apart(team.jersey, "white") >= 0.35 then
    return { jersey = team.jersey, helmet = team.helmet, pants = team.pants, trim = team.trim, design = team.design }
  end
  if a then
    return { jersey = "white", helmet = team.helmet, pants = a.pants, trim = team.trim, design = team.design }
  end
  local second = team.helmet
  if apart(home.helmet, "white") < 0.35 and apart(second, "white") >= 0.35 and apart(second, home.jersey) > 0.45 then
    return { jersey = second, helmet = team.jersey }
  end
  return { jersey = "white", helmet = team.jersey }
end

-- o.practice names a drill instead of a game: "offence", "defence" (with o.they "run" or "pass" to limit what the
-- other side calls), "fg", "punt" or "return". A drill has no clock, score, flags or change of possession: every
-- repetition starts from the same spot, and B in a huddle or on a result calls o.done().
-- o: C (career), me and opp (team ids), home (the player is at home), playoff, qlen, diff, key (save name for the
-- checkpoint), resume (a checkpoint to carry on from), done(result).
function M.begin(o)
  local self = M
  self.o, self.C = o, o.C
  self.me, self.opp = T[o.me], T[o.opp]
  self.mine, self.theirs = D.side(L, o.C, o.me), D.side(L, o.C, o.opp)
  local kitMe = o.home and self.me or visitors(self.me, self.opp)
  local kitOpp = o.home and visitors(self.opp, self.me) or self.opp
  self.kits = { off = kitMe, def = kitOpp }
  -- When the opponent has the ball the same kits swap sides.
  self.dkits = { off = kitOpp, def = kitMe }
  self.qlen, self.diff = o.qlen, o.diff
  self.ddiff = o.ddiff or M.defLevel(o.C and o.C.di or 2, o.C and o.C.dyn or 0)
  self.defView, self.simDrive, self.sawReplay = false, false, false
  -- The close camera for runs is the coach's choice, kept with his career.
  self.close = not (o.C and o.C.cam == "wide")
  F.setZoom(1, true)
  self.navHeld, self.msg, self.fn, self.dr = nil, nil, nil, nil
  self.routes, self.showSim, self.special = true, false, false
  self.call = 1
  -- The defender the coach plays himself when the other side has the ball: a place in S.USERS, or 0 to watch.
  self.duser = (o.defend or (o.C and o.C.defend)) and 1 or 0
  -- The move pad on the field: on unless Settings turned it off.
  self.guide = not (o.C and o.C.guide == false)
  -- The huddle's pages: favourites first, then the whole book by formation, then the kicking page.
  self.pages = book.huddle(o.C and o.C.fav)
  self:setPage(1)
  fx.reset()
  self.moShown = 0
  local r = o.resume
  if r and r.m then
    self.m, self.box = r.m, {}
    -- The box score is keyed by player id, which the save file cannot hold as a sparse list.
    for _, e in ipairs(r.box or {}) do self.box[e.id] = e.b end
    self.g = love.math.newRandomGenerator(1)
    self.g:setState(r.rs)
    Mo.start(self.m)
    self.tapes = {}
    F.snapTo(10 + self.m.yl, MID, 0)
    if r.at == "drive" then
      self:startDrive(r.oppYl)
    elseif r.at == "kick" then
      self:begin2(r.oppYl, "kick")
    else
      self:toHuddle()
    end
    return self
  end
  self.g = love.math.newRandomGenerator(o.seed or os.time(), 7)
  self.box = {}
  self.prac, self.pracN = o.practice, 0
  if self.prac then
    self.m = {
      q = 1, clock = 0, me = 0, opp = 0, down = 1, togo = 10, yl = 30, toMe = 0, run = false, conv = false,
      first = "me", ot = false, otN = 0, mine = {}, theirs = {},
    }
    Mo.start(self.m)
    if self.prac == "defence" then self.duser = max(1, self.duser) end
    F.snapTo(40, MID, 0)
    sfx.play("whistle")
    self.showSim = false
    -- The drill starts from a banner, not from here: a kicking drill opens a screen of its own, which has to go
    -- on top of this one.
    self:banner("PRACTICE", "sun", 1.1, function() self:drill() end, o.title)
    return self
  end
  if o.moment then
    -- A Great Moment: the match starts where the story does.
    local st = o.moment
    self.m = {
      q = st.q, clock = st.clock, me = st.me, opp = st.opp, down = st.down or 1, togo = min(st.togo or 10, 100 - st.yl), yl = st.yl,
      toMe = st.to or 0, run = false, conv = false, first = "me", ot = false, otN = 0, mine = {}, theirs = {},
    }
    Mo.start(self.m)
    self.tapes = {}
    if st.ball == "opp" then self.duser = max(1, self.duser) end
    F.snapTo(st.ball == "me" and 10 + st.yl or 110 - st.yl, MID, 0)
    sfx.play("whistle")
    self.showSim = false
    self:banner(o.title, "sun", 2.6, function()
      if st.ball == "me" then
        self.sels = nil
        self:setPage(1)
        return self:toHuddle()
      end
      self:startDrive(st.yl, st.down, st.togo)
    end, o.sub)
    return self
  end
  local first = self.g:random(2) == 1 and "me" or "opp"
  self.m = {
    q = 1, clock = self.qlen, me = 0, opp = 0, down = 1, togo = 10, yl = 25, toMe = 3, run = false, conv = false,
    first = first, ot = false, otN = 0, mine = {}, theirs = {},
  }
  Mo.start(self.m)
  F.snapTo(35, MID, 0)
  sfx.play("whistle")
  self.showSim = false
  self.tapes = {}
  local toss = function()
    self:banner(first == "me" and "YOU RECEIVE" or self.opp.city .. " RECEIVES", "sun", 2, function()
      self:begin2(first, "kick")
    end, (o.home and "AT " or "AWAY AT ") .. (o.home and self.me or self.opp).stadium)
  end
  if o.trophy then
    -- A trophy game is announced with the trophy itself.
    self:banner(o.trophy.name, "sun", 3, toss, "HELD BY " .. T[o.trophy.holder].city .. ". THE WINNER TAKES IT HOME.")
    self.msg.trophy = o.trophy.k
  else
    toss()
  end
  return self
end

-- Sets up the next repetition of the drill.
local FG_FROM = { 87, 77, 67 } -- the yard lines for kicks of 30, 40 and 50 yards
function M:drill()
  local m, p = self.m, self.prac
  m.down, m.togo, m.run, m.conv, m.me, m.opp, m.yl = 1, 10, false, false, 0, 0, 30
  self.pracN = self.pracN + 1
  if p == "defence" then
    self.dr = D.new(self.theirs, self.mine, 30, {}, {})
    self.simDrive = false
    return self:defHuddle()
  elseif p == "fg" then
    m.yl = FG_FROM[(self.pracN - 1) % #FG_FROM + 1]
    return self:fieldGoal()
  elseif p == "punt" then
    m.yl = 35
    return self:punt()
  elseif p == "return" then
    return self:kickReturn()
  end
  self:toHuddle()
end

-- A drill's play is over: say what happened and line up again. def: the coach's side was defending.
function M:pracOver(r, def)
  local from = def and self.dr.yl or self.m.yl
  local g = clamp(round((r.spot or 10 + from) - 10), 1, 99) - from
  local good, text, sub = nil, nil, nil
  if r.kind == "td" then
    text, good = "TOUCHDOWN!", not def
  elseif r.kind == "int" then
    text, good, sub = def and "INTERCEPTED!" or "INTERCEPTED", def, r.intBy and "BY " .. D.last(r.intBy) or nil
  elseif r.kind == "fumble" and r.lost then
    text, good = "FUMBLE LOST", def
  elseif r.kind == "incomplete" then
    text, good = r.note or "INCOMPLETE", def
  elseif r.sack then
    text, good, sub = "SACKED", def, gainText(g)
  elseif r.kind == "downed" then
    text = "DOWNED"
  elseif self.prac == "return" then
    text, good = "RETURNED " .. max(0, round(r.spot - S.landing[1])) .. " YARDS", r.spot - S.landing[1] >= 25
  else
    text = gainText(g)
    if g >= 10 then good, sub = not def, "FIRST DOWN" elseif g <= 0 then good = def end
  end
  sfx.play(good == true and "select" or "whistle")
  self:banner(text, good == nil and "white" or (good and "lime" or "coral"), 1.6, function() self:drill() end, sub)
end

function M:checkpoint(at, oppYl)
  if not self.o.key then return end
  local box = {}
  for id, b in pairs(self.box) do box[#box + 1] = { id = id, b = b } end
  save.store(self.o.key, { m = self.m, at = at, oppYl = oppYl, box = box, rs = self.g:getState(), opp = self.o.opp, week = self.o.week })
end

function M:los()
  return self.m.conv and 108 or 10 + self.m.yl
end

-- Momentum. v > 0 is for the coach's side. When a side gets on a roll the crowd says so.
function M:swing(v)
  if self.prac then return end
  local turn = Mo.swing(self.m, v)
  if not turn then return end
  local mine = turn == 1
  fx.popup((mine and self.me or self.opp).city .. " HAS THE MOMENTUM", retro.W / 2, F.TOP + 22, mine and "lime" or "coral")
  if mine == (self.o.home == true) then sfx.play("crowd") end
end

-- A big play by one man. The second in a row sets him off.
function M:fire(p, mine)
  if self.prac or not p then return end
  if Mo.big(self.m, p, mine) then
    fx.popup(D.last(p) .. " IS REDLINING", retro.W / 2, F.TOP + 34, mine and "sun" or "coral")
    sfx.play("drum")
  end
end

-- The level's numbers bent by momentum, for a play where the coach's side has the ball (mine) or defends.
function M:tilt(d, mine)
  local side = self.prac and 0 or Mo.side(self.m)
  if side == 0 then return d end
  local t = {}
  for k, v in pairs(d) do t[k] = v end
  if mine then
    t.err, t.tackle = d.err * (side == 1 and 0.88 or 1.1), d.tackle - 0.03 * side
  else
    t.err, t.tackle = d.err * (side == 1 and 1.1 or 0.92), d.tackle + 0.03 * side
    -- A home crowd on its feet makes the visitors' quarterback hurry.
    if side == 1 and self.o.home then t.err = t.err * 1.06 end
  end
  return t
end

-- The home crowd is on top of the coach's side: away from home, with the other side on a roll. A loud ground
-- or a roof needs much less to set it off.
function M:noise()
  local sc = F.scene
  if self.prac or self.o.home or self.o.neutral or (sc.fill or 0) < 0.5 then return false end
  local loud = sc.ground == "loud" or sc.ground == "dome"
  return Mo.side(self.m, loud and 12 or Mo.EDGE) == -1
end

-- What the ground does to the two sides today. Returns the pace of each side for S.setup, { off =, def = },
-- and the points a wet or frozen ball takes off every pair of hands. mine: the coach's side has the ball.
function M:going(mine)
  local sc, q = F.scene, self.m.q
  local late = min(3, q - 1)
  local base, grip, tired = 1, 0, 1
  if sc.ground == "fast" and sc.weather == "clear" then base = 1.025 end
  if sc.weather == "rain" and sc.ground == "mud" then base, grip = base - 0.012 * late, 3 * late end
  if sc.weather == "snow" then grip = grip + (sc.ground == "frost" and 5 or 3) end
  if q >= 4 and sc.ground == "heat" then tired = 0.96 elseif q >= 4 and sc.ground == "altitude" then tired = 0.975 end
  -- How worn the pitch is, for the field to draw.
  sc.wear = min(1, (q - 1) / 3)
  local me, they = base, base
  if not self.o.neutral then
    if self.o.home then they = they * tired else me = me * tired end
  end
  return { off = mine and me or they, def = mine and they or me }, grip
end

local HROWS = 5 -- plays shown at once in the huddle

-- Turns to a huddle page, coming back to the play last picked on it.
function M:setPage(n, sel)
  self.sels = self.sels or {}
  if sel then self.sels[n] = sel end
  self.page, self.sel = n, self.sels[n] or 1
  local pg = self.pages[n]
  self.sel = min(self.sel, #(pg.plays or pg.special))
  self.top = max(1, min(self.sel - 2, #(pg.plays or pg.special) - HROWS + 1))
end

-- The play under the cursor, or nil on the kicking page.
function M:picked()
  local pg = self.pages[self.page]
  return pg.plays and book.plays[pg.plays[self.sel]] or nil
end

function M:preview()
  self.special = not self.pages[self.page].plays
  S.setup(self:picked() or book.plays[1], self:los(), { preview = true, diff = self.diff, kits = self.kits, off = self.mine.lu })
end

function M:toHuddle()
  local m = self.m
  self.mode, self.showSim, self.defView, self.sawReplay, self.kickView = "huddle", true, false, false, false
  if m.conv and self.pages[self.page].special then self:setPage(1) end
  if not m.conv then self:checkpoint("huddle") end
  self:preview()
end

function M:lineUp(play)
  local m = self.m
  -- The play's dice come from the match's own generator, so a resumed match replays the same snap.
  love.math.setRandomSeed(self.g:random(1, 2000000000))
  local pace, grip = self:going(true)
  S.setup(play, self:los(), {
    diff = self:tilt(self.diff, true), kits = self.kits, down = m.down, togo = m.togo, off = self.mine.lu, def = self.theirs.lu,
    dstyle = self.opp.def, hot = Mo.hot(m), pace = pace, grip = grip,
  })
  self.mode = "presnap"
  sfx.play("select")
end

function M:snap()
  local m = self.m
  if m.run then m.clock = min(m.clock, max(1, m.clock - RUNOFF)) end
  m.run = false
  if not m.conv and not self.prac then
    -- A flag before the snap: somebody moved early.
    local roll = self.g:random()
    -- With the crowd roaring nobody can hear the count.
    if roll < 0.011 * self:sloppy() * (self:noise() and 3 or 1) then return self:flag("FALSE START", -5, false, "ON " .. self.me.city) end
    if roll > 0.988 then return self:flag("OFFSIDE", 5, false, "ON " .. self.opp.city) end
  end
  S.snap()
  self.mode = "live"
end

function M:timeout()
  local m = self.m
  if not m.run or m.toMe <= 0 or m.conv then return sfx.play("error") end
  m.run, m.toMe = false, m.toMe - 1
  fx.popup("TIMEOUT", retro.W / 2, 70, "sun", 2)
  sfx.play("whistle")
end

-- Shows a result across the screen, then calls fn.
function M:banner(text, color, wait, fn, sub)
  self.mode = "after"
  self.msg = { text = text, color = color or "white", sub = sub, t = 0 }
  self.wait, self.fn = wait, fn
end

function M:scoreLine()
  return self.me.abbr .. " " .. self.m.me .. "   " .. self.opp.abbr .. " " .. self.m.opp
end

-- n: "huddle" (same possession), "me" (the player takes over at yl), "opp" (the opponent takes over at yl),
-- or "drive" (the opponent's drive carries on).
function M:begin2(n, yl)
  local m = self.m
  if self.prac then return self:drill() end
  if yl == "kick" then
    self:checkpoint("kick", n)
    if n == "me" then return self:kickReturn() end
    return self:kickOff()
  end
  if n == "opp" then return self:startDrive(yl or 25) end
  if n == "drive" then
    if not self.simDrive then return self:defHuddle() end
    self.mode, self.driveT = "drive", 0.8
    return
  end
  if n == "me" then
    m.yl, m.down, m.run = yl or 25, 1, false
    m.togo = min(10, 100 - m.yl)
    self.sels = nil
    self:setPage(1)
  end
  self:toHuddle()
end

function M:endQuarter(n, yl)
  local m = self.m
  local o = self.o
  -- A Great Moment has no overtime: level at the whistle is not a win.
  if m.q >= 4 and o.moment then return self:final() end
  if m.q >= 4 then
    if m.me ~= m.opp or (m.q >= 5 and not o.playoff) then return self:final() end
    m.q, m.clock, m.run, m.ot, m.otN, m.toMe = m.q + 1, self.qlen, false, true, 0, 2
    sfx.play("whistle")
    local first = self.g:random(2) == 1 and "me" or "opp"
    return self:banner("OVERTIME", "sun", 2.6, function() self:begin2(first, "kick") end,
      first == "me" and "YOU GET THE BALL FIRST" or self.opp.city .. " GETS THE BALL FIRST")
  end
  m.q, m.clock, m.run = m.q + 1, self.qlen, false
  sfx.play("whistle")
  if m.q == 3 then
    m.toMe = 3
    local to = m.first == "me" and "opp" or "me"
    self:banner("HALFTIME", "sun", 9, function() self:begin2(to, "kick") end, self:scoreLine())
    self.msg.board, self.showSim = true, false
  else
    self:banner("END OF QUARTER " .. (m.q - 1), "sun", 2.2, function() self:begin2(n, yl) end, self:scoreLine())
  end
end

-- Moves on after a play. A change of possession (n is "me" or "opp") ends a drive, which matters in overtime.
function M:next(n, yl)
  local m = self.m
  if self.prac then return self:drill() end
  -- A Great Moment of one drive is over when the ball changes hands.
  if self.o.moment and self.o.drive and (n == "me" or n == "opp") then return self:final() end
  if m.ot and (n == "me" or n == "opp") then
    m.otN = m.otN + 1
    if m.me ~= m.opp and m.otN >= 2 then return self:final() end
  end
  if m.clock <= 0 then return self:endQuarter(n, yl) end
  self:begin2(n, yl)
end

-- Keeps the film of the play that has just ended if it is one of the three best of the match so far.
-- w: how good it was. cap: what to print under it.
function M:keep(w, cap)
  if not self.tapes or self.prac or w < 15 then return end
  local m = self.m
  if m.q >= 4 and math.abs(m.me - m.opp) <= 8 then w = w * 1.3 end
  local tp = S.tape()
  if not tp then return end
  tp.w, tp.cap = w, (m.q > 4 and "OT" or "Q" .. m.q) .. "  " .. cap
  local list = self.tapes
  list[#list + 1] = tp
  table.sort(list, function(p, q) return p.w > q.w end)
  list[4] = nil
end

-- A player's game in a few lines, from his row of the box score.
local function gameLines(b)
  local out = {}
  if (b.pa or 0) > 0 then
    out[#out + 1] = (b.pc or 0) .. " OF " .. b.pa .. " FOR " .. (b.py or 0) .. " YARDS" .. ((b.pt or 0) > 0 and ", " .. b.pt .. " TD" or "")
  end
  if (b.ra or 0) > 0 and (b.ry or 0) ~= 0 then
    out[#out + 1] = b.ra .. " RUNS FOR " .. (b.ry or 0) .. ((b.rt or 0) > 0 and ", " .. b.rt .. " TD" or "")
  end
  if (b.rc or 0) > 0 then
    out[#out + 1] = b.rc .. (b.rc == 1 and " CATCH FOR " or " CATCHES FOR ") .. (b.cy or 0) .. ((b.ct or 0) > 0 and ", " .. b.ct .. " TD" or "")
  end
  if (b.tk or 0) + (b.sk or 0) + (b.it or 0) > 0 then
    local parts = {}
    if (b.tk or 0) > 0 then parts[#parts + 1] = b.tk .. (b.tk == 1 and " TACKLE" or " TACKLES") end
    if (b.sk or 0) > 0 then parts[#parts + 1] = b.sk .. (b.sk == 1 and " SACK" or " SACKS") end
    if (b.it or 0) > 0 then parts[#parts + 1] = b.it .. (b.it == 1 and " INTERCEPTION" or " INTERCEPTIONS") end
    out[#out + 1] = table.concat(parts, ", ")
  end
  if (b.fa or 0) > 0 then out[#out + 1] = (b.fm or 0) .. " OF " .. b.fa .. " FIELD GOALS" end
  return out
end

M.lines = gameLines

-- The best player on the field today: { p, lines, mine }, or nil when nobody did anything.
function M:best()
  local won = self.m.me > self.m.opp and self.o.me or (self.m.opp > self.m.me and self.o.opp or 0)
  local top, ts
  for id, b in pairs(self.box) do
    local p = self.C.players[id]
    if p and (p.team == self.o.me or p.team == self.o.opp) then
      local v = (b.py or 0) * 0.04 + (b.pt or 0) * 4 - (b.pi or 0) * 3 + (b.ry or 0) * 0.1 + (b.rt or 0) * 6 + (b.cy or 0) * 0.1
        + (b.ct or 0) * 6 + (b.tk or 0) * 0.8 + (b.sk or 0) * 3 + (b.it or 0) * 6 + (b.fm or 0) * 2.5 - (b.fl or 0) * 3
      if p.team == won then v = v * 1.25 end
      if v > 3 and (not ts or v > ts) then top, ts = { p = p, lines = gameLines(b), mine = p.team == self.o.me, t = 0 }, v end
    end
  end
  return top
end

-- The player of the game has the field to himself for a moment.
function M:star(fn)
  local e = self:best()
  if not e then return fn() end
  self.starInfo, self.starFn = e, fn
  self.mode, self.showSim = "star", false
  sfx.play("clear")
end

-- The best plays of the match once more, third best first. B stops the show.
function M:reel(fn)
  local list = self.tapes or {}
  local i = #list
  local function nextOne()
    if i < 1 or self.reelStop then
      self.reelCap, self.reelTag = nil, nil
      S.stopReplay()
      return fn()
    end
    local tp = list[i]
    i = i - 1
    if not S.showTape(tp) then return nextOne() end
    self.mode, self.afterReplay = "replay", nextOne
    self.showSim, self.defView, self.kickView = true, false, false
    self.reelCap, self.reelTag = tp.cap, i == 0 and "PLAY OF THE GAME" or "HIGHLIGHTS"
  end
  self.reelStop = false
  nextOne()
end

-- The final whistle: the score, the trophy if there was one to play for, the player of the game, the best
-- plays once more, and then the match hands its result back.
function M:final()
  local m = self.m
  if self.o.key then save.remove(self.o.key) end
  m.mine.yds = (m.mine.pyd or 0) + (m.mine.ryd or 0)
  m.theirs.yds = (m.theirs.pyd or 0) + (m.theirs.ryd or 0)
  sfx.play(m.me > m.opp and "win" or "lose")
  local best = self:best()
  local out = function()
    self.mode = "final"
    self.o.done({ me = m.me, opp = m.opp, box = self.box, mine = m.mine, theirs = m.theirs, ot = m.ot, star = best and best.p.id,
      clock = m.clock, q = m.q, toMe = m.toMe })
  end
  -- A short game (a Great Moment) goes straight back.
  local show = self.o.quick and out or function() self:star(function() self:reel(out) end) end
  local t = self.o.trophy
  if t and m.me ~= m.opp then
    local to = m.me > m.opp and self.me or self.opp
    local after = show
    show = function()
      sfx.play(to == self.me and "clear" or "lose")
      self:banner(t.name, "sun", 3.2, after, (t.holder == to.id and "STAYS WITH " or "GOES TO ") .. to.city)
      self.msg.trophy = t.k
    end
  end
  self.showSim = false
  self:banner("FINAL", m.me > m.opp and "lime" or (m.me == m.opp and "sun" or "coral"), 2.6, show, self:scoreLine())
end

local function bump(t, k, n)
  t[k] = (t[k] or 0) + n
end

-- Credits the players in a finished play. gain is the yards the offence made.
function M:credit(r, gain, td)
  local box, st = self.box, self.m.mine
  local add = D.add
  if r.kind == "incomplete" and r.note == "THROWN AWAY" then return add(box, r.passer, "pa") end
  bump(st, "plays", 1)
  if r.kind == "int" then
    add(box, r.passer, "pa")
    add(box, r.passer, "pi")
    add(box, r.intBy, "it")
    Mo.cold(self.m, r.passer)
    self:fire(r.intBy, false)
    return bump(st, "to", 1)
  end
  if r.sack then
    add(box, r.tackler, "sk")
    add(box, r.tackler, "tk")
    self:fire(r.tackler, false)
    return bump(st, "pyd", gain)
  end
  if r.passer and r.caught then
    if gain >= 15 or td then self:fire(r.target, true) end
    if gain >= 20 or td then self:fire(r.passer, true) end
  elseif r.carrier and not r.passer then
    if gain >= 10 or td then self:fire(r.carrier, true) end
    if gain <= -2 then self:fire(r.tackler, false) end
  end
  if r.kind == "fumble" and r.lost then Mo.cold(self.m, r.carrier) end
  if r.passer then
    add(box, r.passer, "pa")
    if r.caught then
      add(box, r.passer, "pc")
      add(box, r.passer, "py", gain)
      add(box, r.target, "rc")
      add(box, r.target, "cy", gain)
      if td then
        add(box, r.passer, "pt")
        add(box, r.target, "ct")
      end
      bump(st, "pyd", gain)
    end
  elseif r.carrier then
    add(box, r.carrier, "ra")
    add(box, r.carrier, "ry", gain)
    if td then add(box, r.carrier, "rt") end
    bump(st, "ryd", gain)
  end
  add(box, r.tackler, "tk")
  if r.kind == "fumble" and r.lost then
    add(box, r.carrier, "fl")
    bump(st, "to", 1)
  end
end

function M:playOver(r)
  local m = self.m
  if self.prac then return self:pracOver(r, false) end
  local n, yl, text, color, sound, sub = "huddle", nil, nil, "white", "whistle", nil
  Mo.play(m)
  if not m.conv then
    local roll = self.g:random()
    local made = clamp(round(r.spot - 10), 1, 99) - m.yl
    if (r.kind == "tackle" or r.kind == "oob") and not r.sack and made >= 4 and roll < 0.025 * self:sloppy() then
      -- Holding wipes the play out.
      return self:flag("HOLDING", -10, false, "ON " .. self.me.city)
    elseif r.kind == "incomplete" and r.note == "BROKEN UP" and roll < 0.06 then
      D.add(self.box, r.passer, "pa")
      return self:flag("PASS INTERFERENCE", 15, true, "ON " .. self.opp.city)
    elseif r.sack and roll < 0.05 then
      return self:flag("ROUGHING THE PASSER", 15, true, "ON " .. self.opp.city)
    end
  end
  if m.conv then
    m.conv = false
    if r.kind == "td" then
      m.me = m.me + 2
      self:swing(8)
      text, color, sound = "TWO POINTS!", "lime", "clear"
    else
      text, color = "NO GOOD", "coral"
    end
    n, yl = "opp", "kick"
  elseif r.kind == "td" then
    m.me = m.me + 6
    self:credit(r, 100 - m.yl, true)
    self:swing(30)
    fx.burst(retro.W / 2, 80, "sun", 40, 150)
    fx.flash("white", 0.4)
    sfx.play("clear")
    local who = r.carrier and D.last(r.carrier) or self.me.name
    self:keep(60 + (100 - m.yl) * 0.6, who .. " SCORES FOR " .. self.me.city)
    return self:banner("TOUCHDOWN!", "lime", 2.2, function()
      local pat = function() self.mode, self.patSel = "pat", 1 end
      if self.sawReplay or self:replays() == "off" then return pat() end
      self:replay(pat)
    end, who .. " SCORES FOR " .. self.me.city)
  elseif r.kind == "int" or (r.kind == "fumble" and r.lost) then
    sound, color = "lose", "coral"
    self:credit(r, clamp(round(r.spot - 10), 1, 99) - m.yl, false)
    self:swing(r.defTD and -45 or -30)
    if r.defTD then
      m.opp = m.opp + 6 + (self.g:random() < 0.95 and 1 or 0)
      text, sub, n, yl = r.kind == "int" and "PICK SIX" or "FUMBLE", "RETURNED FOR A TOUCHDOWN", "me", "kick"
      if r.kind == "fumble" then sub = self.opp.city .. " FALLS ON IT FOR A TOUCHDOWN" end
    else
      text, n = r.kind == "int" and "INTERCEPTED" or "FUMBLE LOST", "opp"
      sub = r.intBy and "BY " .. D.last(r.intBy) or (r.recover and "RECOVERED BY " .. D.last(r.recover) or nil)
      yl = r.touchback and 20 or clamp(round(110 - r.spot), 1, 99)
    end
  elseif r.kind == "safety" then
    m.opp = m.opp + 2
    self:credit(r, -m.yl, false)
    self:swing(-30)
    text, color, sound, n, yl = "SAFETY", "coral", "lose", "opp", 40
  else
    local spot = r.kind == "incomplete" and m.yl or clamp(round(r.spot - 10), 1, 99)
    local g = spot - m.yl
    self:credit(r, g, false)
    -- A long catch or a long run is worth a second look.
    self.bigGain = self:replays() == "big" and r.kind ~= "fumble" and (g >= 15 and (not r.passer or g >= 20))
    m.yl = spot
    m.run = r.kind == "tackle" or r.kind == "fumble"
    if g >= 15 then self:swing(g >= 25 and 15 or 10) elseif r.sack then self:swing(-10) end
    if g >= m.togo then
      self:swing(5)
      m.down, m.togo = 1, min(10, 100 - spot)
      bump(m.mine, "fd", 1)
      text, color, sound, sub = "FIRST DOWN", "sun", "select", gainText(g)
    else
      m.down, m.togo = m.down + 1, m.togo - g
      if r.kind == "incomplete" then
        text = r.note or "INCOMPLETE"
      elseif r.sack then
        text, color, sub = "SACKED", "coral", (r.tackler and "BY " .. D.last(r.tackler) .. ". " or "") .. gainText(g)
      elseif r.kind == "fumble" then
        text, sub = "FUMBLE", "RECOVERED. " .. gainText(g)
      else
        text = gainText(g)
      end
      if m.down > 4 then
        n, yl, sub, color, m.run = "opp", 100 - spot, "TURNOVER ON DOWNS", "coral", false
        self:swing(-18)
      end
    end
  end
  sfx.play(sound)
  if r.kind == "int" or (r.kind == "fumble" and r.lost) then
    self:keep(r.defTD and 75 or 45, text .. (sub and " " .. sub or ""))
  elseif r.carrier and text == "FIRST DOWN" and sub then
    local g = tonumber(sub:match("%d+")) or 0
    self:keep(g, D.last(r.carrier) .. ", " .. sub)
  end
  local go = function() self:next(n, yl) end
  if self.bigGain then
    self.bigGain = nil
    local after = go
    go = function()
      if self.sawReplay then return after() end
      self:replay(after)
    end
  end
  self:banner(text, color, 1.7, go, sub)
end

-- Which replays are shown without asking: "big" (touchdowns and big plays), "td" or "off".
function M:replays()
  return self.C and self.C.replays or "big"
end

-- Opens the kicking meter for one of the player's kickers. fn gets the meter's result.
function M:meter(kind, pl, dist, fn)
  -- The kick is played on the field: an extra point from the 2, a kickoff from the kicker's own 35.
  local los = kind == "kickoff" and 45 or (kind == "pat" and 108 or 10 + self.m.yl)
  self.mode, self.showSim, self.kickView, self.defView = "kick", true, true, false
  self.kickLos = kind ~= "kickoff" and los or nil
  Kick.open({
    kind = kind, dist = dist, acc = pl.r[10], pow = pl.r[9], level = self.C and self.C.di or 2,
    assist = self.C and self.C.assist, name = D.last(pl), g = self.g, done = fn,
    los = los, off = self.mine.lu, def = self.theirs.lu, kits = self.kits, diff = self.diff, wind = F.scene.wind,
  })
end

-- The opponent's kick on fourth down, shown on the field before its result is announced.
-- The other side punts and the coach's man runs it back. The model's punt is where a return would end on an
-- ordinary day, so the ball comes down a little short of that and the return decides the rest.
function M:puntReturn(ev)
  local m = self.m
  m.clock = max(0, m.clock - ev.time)
  love.math.setRandomSeed(self.g:random(1, 2000000000))
  S.setupReturn({
    diff = self.diff, kits = self.kits, off = self.mine.lu, def = self.theirs.lu,
    punt = { from = 110 - ev.from, land = 10 + clamp(ev.yl2 - 7, 4, 70) },
  })
  self.mode, self.showSim, self.special, self.defView, self.kickView, self.punted = "return", true, false, false, false, true
  self.kickT = 1.2
  m.run = false
  F.snapTo(110 - ev.from, MID, 0)
  fx.popup(self.opp.city .. " PUNTS", retro.W / 2, F.TOP + 34, "white")
  sfx.play("whistle")
end

function M:oppKick(ev)
  local punt = ev.done == "punt"
  if punt and ev.yl2 >= 12 and ev.yl2 <= 70 and not ev.text:find("TOUCHBACK", 1, true) then return self:puntReturn(ev) end
  local pl = punt and self.theirs.lu.P[1] or self.theirs.lu.K[1]
  self.mode, self.showSim, self.kickView, self.defView = "kick", true, true, true
  self.kickLos = 110 - ev.from
  Kick.open({
    kind = punt and "punt" or "fg", dist = 100 - ev.from + 17, acc = pl.r[10], pow = pl.r[9], name = D.last(pl), g = self.g,
    title = self.opp.city .. (punt and " PUNTS" or " FOR THREE"),
    los = 10 + ev.from, off = self.theirs.lu, def = self.mine.lu, kits = self.dkits, diff = self.ddiff, flip = true,
    wind = F.scene.wind,
    auto = { good = ev.done == "fg", land = punt and 110 - ev.yl2 or nil, touchback = punt and ev.text:find("TOUCHBACK", 1, true) ~= nil },
    done = function() self:driveEvent(ev) end,
  })
end

function M:punt()
  local m = self.m
  local p = self.mine.lu.P[1]
  m.clock, m.run = max(0, m.clock - 5), false
  self:meter("punt", p, nil, function(res)
    local net, yl, text = res.net, nil, nil
    if m.yl + net >= 100 then
      net, yl, text = 80 - m.yl, 20, "TOUCHBACK"
    else
      yl, text = 100 - (m.yl + net), "PUNT " .. net .. " YARDS"
    end
    D.add(self.box, p, "pn")
    D.add(self.box, p, "pd", net)
    self:banner(text, "white", 1.6, function() self:next("opp", yl) end, self.opp.city .. " BALL ON THE " .. ballOn(self.opp, self.me, yl))
  end)
end

function M:fieldGoal()
  local m = self.m
  local k = self.mine.lu.K[1]
  local dist = 100 - m.yl + 17
  m.clock, m.run = max(0, m.clock - 5), false
  D.add(self.box, k, "fa")
  self:meter("fg", k, dist, function(res)
    if res.good then
      m.me = m.me + 3
      D.add(self.box, k, "fm")
      self:swing(10)
      sfx.play("clear")
      self:banner("FIELD GOAL IS GOOD", "lime", 1.6, function() self:next("opp", "kick") end, D.last(k) .. " FROM " .. dist .. " YARDS")
    else
      local yl = max(20, 100 - (m.yl - 7))
      self:swing(-12)
      sfx.play("lose")
      self:banner("NO GOOD", "coral", 1.6, function() self:next("opp", yl) end, D.last(k) .. " MISSES FROM " .. dist)
    end
  end)
end

function M:extraPoint()
  local m = self.m
  local k = self.mine.lu.K[1]
  local after = function() self:next("opp", "kick") end
  D.add(self.box, k, "xa")
  self:meter("pat", k, 19, function(res)
    if res.good then
      m.me = m.me + 1
      D.add(self.box, k, "xm")
      sfx.play("select")
      self:banner("EXTRA POINT IS GOOD", "lime", 1.3, after)
    else
      sfx.play("error")
      self:banner("EXTRA POINT NO GOOD", "coral", 1.3, after)
    end
  end)
end

-- The player kicks off: the better the strike, the deeper the other side starts.
function M:kickOff()
  self.defView = false
  local k = self.mine.lu.K[1]
  self:meter("kickoff", k, nil, function(res)
    local yl = clamp(round(41 - 21 * res.q - (k.r[9] - 70) * 0.1) + self.g:random(-3, 3), 10, 48)
    -- A kickoff out of bounds is a gift: they start at their own 40.
    if res.oob then yl = 40 end
    self:banner(res.oob and "OUT OF BOUNDS" or "KICKOFF", "white", 1.4, function() self:startDrive(yl) end, self.opp.city .. " STARTS ON THE " .. ballOn(self.opp, self.me, yl))
  end)
end

-- The player receives: the return is played on the field.
function M:kickReturn()
  love.math.setRandomSeed(self.g:random(1, 2000000000))
  S.setupReturn({ diff = self.diff, kits = self.kits, off = self.mine.lu, def = self.theirs.lu })
  self.mode, self.showSim, self.special, self.defView, self.kickView, self.punted = "return", true, false, false, false, false
  self.kickT = 1.3
  self.m.run = false
  F.snapTo(72, MID, 0)
  sfx.play("whistle")
end

function M:returnOver(r)
  local m = self.m
  if self.prac then return self:pracOver(r, false) end
  local spot = clamp(round(r.spot - 10), 1, 99)
  if r.kind == "td" then
    m.me = m.me + 6
    self:swing(35)
    self:fire(r.carrier, true)
    self:fire(r.carrier, true)
    self:keep(95, (r.carrier and D.last(r.carrier) or self.me.name) .. " TAKES THE KICK ALL THE WAY BACK")
    fx.burst(retro.W / 2, 80, "sun", 40, 150)
    fx.flash("white", 0.4)
    sfx.play("clear")
    return self:banner("TOUCHDOWN!", "lime", 2.2, function()
      self:replay(function() self.mode, self.patSel = "pat", 1 end)
    end, (r.carrier and D.last(r.carrier) or self.me.name) .. " TAKES IT ALL THE WAY BACK")
  end
  if r.kind == "fumble" and r.lost then
    sfx.play("lose")
    self:swing(r.defTD and -45 or -30)
    if r.defTD then
      m.opp = m.opp + 6 + (self.g:random() < 0.95 and 1 or 0)
      return self:banner("FUMBLE", "coral", 1.9, function() self:next("me", "kick") end, self.opp.city .. " FALLS ON IT FOR A TOUCHDOWN")
    end
    return self:banner("FUMBLE LOST", "coral", 1.9, function() self:next("opp", 100 - spot) end, self.opp.city .. " BALL ON THE " .. ballOn(self.opp, self.me, 100 - spot))
  end
  if r.spot <= 10 then spot = 25 end
  local text = r.spot <= 10 and "TOUCHBACK" or (r.kind == "downed" and "DOWNED" or "RETURNED TO THE " .. ballOn(self.me, self.opp, spot))
  sfx.play("whistle")
  self:banner(text, spot >= 40 and "lime" or "white", 1.5, function()
    -- After a punt the clock may have run out on the quarter; a kickoff return never ends one.
    if self.punted then return self:next("me", spot) end
    self:begin2("me", spot)
  end,
    r.carrier and r.kind ~= "downed" and D.last(r.carrier) .. " BRINGS IT OUT" or nil)
end

-- Plays the last play again, then calls fn.
function M:replay(fn)
  if not S.startReplay() then return fn() end
  self.mode, self.afterReplay = "replay", fn
end

-- Moves the ball for a penalty and shows the flag. yards > 0 is against the defence. first: an automatic first
-- down. A flag never moves the ball more than half the distance to the goal line.
function M:flag(text, yards, first, sub)
  local m = self.m
  local moved
  if yards > 0 then
    moved = min(yards, max(1, floor((100 - m.yl) / 2)))
    m.yl, m.togo = m.yl + moved, m.togo - moved
    if first or m.togo <= 0 then m.down, m.togo = 1, min(10, 100 - m.yl) end
  else
    moved = min(-yards, max(1, floor(m.yl / 2)))
    m.yl, m.togo = m.yl - moved, m.togo + moved
  end
  m.run = false
  sfx.play("whistle")
  fx.flash("sun", 0.25)
  local line = moved .. " YARDS. " .. ((first or (yards > 0 and m.down == 1)) and "FIRST DOWN" or "REPLAY THE DOWN")
  self:banner(text, "sun", 2, function() self:next("huddle") end, (sub and sub .. ". " or "") .. line)
end

-- How likely the player's line is to draw a flag: careless linemen are flagged more.
function M:sloppy()
  local s = 0
  for _, p in ipairs(self.mine.lu.OL) do s = s + p.r[P.DIS] end
  return clamp(1 + (70 - s / 5) / 50, 0.5, 1.8)
end

-- The opponent's possession. Each play is run on the field with the computer on offence: the coach picks how
-- his defence lines up, snaps it and watches. X hands the rest of the drive to the play-by-play model.
function M:startDrive(yl, down, togo)
  local m = self.m
  m.run = false
  self.dr = D.new(self.theirs, self.mine, yl, self.box, m.theirs)
  if down then self.dr.down, self.dr.togo = down, min(togo or 10, 100 - yl) end
  self.simDrive = false
  self.driveT, self.driveEnd, self.log, self.shown = 1.2, nil, {}, yl
  self:checkpoint("drive", yl)
  self:defHuddle()
end

function M:ctx()
  local m = self.m
  return { q = m.q, clock = m.clock, qlen = self.qlen, lead = m.opp - m.me, playoff = self.o.playoff, air = F.scene.kick }
end

-- What the opponent runs: a pass or a run by the drive model's odds, from the goal-line plays when he is a yard
-- away, otherwise from the rest of the book, to either side.
local function oppPlay(self)
  local d = self.dr
  local pass = self.g:random() < D.passChance(d, self:ctx())
  if self.o.they then pass = self.o.they == "pass" end
  local short = d.togo <= 1 or d.yl >= 97
  local pool = {}
  -- His club's favourite plays go in three times over.
  local style = T.OFF[self.opp.off]
  local fav = {}
  for _, name in ipairs(style.plays or {}) do fav[name] = true end
  for _, p in ipairs(book.plays) do
    if (p.kind == "pass") == pass and (p.form == "GOAL LINE") == short then
      for _ = 1, fav[p.name] and 3 or 1 do pool[#pool + 1] = p end
    end
  end
  if #pool == 0 then pool = book.plays end
  local play = pool[self.g:random(#pool)]
  if self.g:random(2) == 1 then play = book.mirror(play) end
  return play
end

function M:defHuddle()
  local d = self.dr
  -- A fourth-down kick or a flag is settled before anybody lines up.
  local ev = not self.prac and D.before(d, self:ctx(), self.g, self.diff.opp)
  if ev then return self:driveEvent(ev) end
  self.oppPlay = oppPlay(self)
  self.dseed = self.g:random(1, 2000000000)
  self.dlos = 110 - d.yl
  self.dgain = d.yl + d.togo < 100 and 110 - (d.yl + d.togo) or nil
  self.mode, self.showSim, self.special, self.defView, self.sawReplay, self.kickView = "dhuddle", true, false, true, false, false
  self:defPreview()
end

-- Lines both sides up for the next play with the call that is lit. The same seed each time, so changing the
-- call moves the defence and nothing else.
function M:defPreview()
  local d = self.dr
  love.math.setRandomSeed(self.dseed)
  local pace, grip = self:going(false)
  S.setup(self.oppPlay, 10 + d.yl, {
    diff = self:tilt(self.ddiff, false), kits = self.dkits, down = d.down, togo = d.togo, off = self.theirs.lu, def = self.mine.lu,
    ai = true, flip = true, call = CALLS[self.call], user = self.duser > 0 and self.duser or nil, ostyle = self.opp.off,
    hot = Mo.hot(self.m), pace = pace, grip = grip,
  })
end

function M:defSnap()
  S.snap()
  self.mode = "dlive"
end

function M:simRest()
  local d = self.dr
  self.simDrive, self.mode, self.showSim, self.kickView = true, "drive", false, false
  self.driveT, self.driveEnd, self.log, self.shown = 0.4, nil, {}, d.yl
  sfx.play("select")
end

-- What a step of the other side's drive does to the momentum.
function M:oppSwing(ev)
  local m = self.m
  Mo.play(m)
  if ev.done == "td" then
    self:swing(-28)
  elseif ev.done == "fg" then
    self:swing(-8)
  elseif ev.defPts == 6 then
    self:swing(45)
  elseif ev.defPts == 2 then
    self:swing(30)
  elseif ev.done == "int" or ev.done == "fumble" then
    self:swing(30)
  elseif ev.done == "downs" then
    self:swing(20)
  elseif ev.done == "missfg" then
    self:swing(12)
  elseif ev.done then
    -- A punt, and a quick one is worth more.
    self:swing(self.dr.plays <= 3 and 12 or 6)
  elseif ev.kind == "sack" then
    self:swing(10)
  elseif ev.kind ~= "flag" then
    if ev.text and ev.text:find("FIRST DOWN", 1, true) then self:swing(-5) end
    if (ev.gain or 0) >= 15 then self:swing(-8) end
  end
end

function M:defOver(r)
  if self.prac then return self:pracOver(r, true) end
  local ev = D.live(self.dr, r)
  -- Hot hands on both sides of the ball.
  local gain, td = ev.gain or 0, ev.done == "td"
  if ev.done == "int" then
    Mo.cold(self.m, r.passer)
    self:fire(r.intBy, true)
  elseif ev.kind == "sack" then
    self:fire(r.tackler, true)
  elseif ev.done == "fumble" then
    Mo.cold(self.m, r.carrier)
    self:fire(r.tackler, true)
  elseif r.passer and r.caught then
    if gain >= 15 or td then self:fire(r.target, false) end
    if gain >= 20 or td then self:fire(r.passer, false) end
  elseif r.carrier and not r.passer then
    if gain >= 10 or td then self:fire(r.carrier, false) end
    if gain <= -2 then self:fire(r.tackler, true) end
  end
  -- The film of it, if it was something to see.
  local w = td and 45 + gain * 0.5 or (ev.done == "int" and 60 or (ev.done == "fumble" and 50 or (ev.kind == "sack" and 24 - gain or (ev.done == "downs" and 30 or (gain >= 20 and gain * 0.8 or 0)))))
  if ev.defPts == 6 then w = w + 30 end
  self:keep(w, ev.text or "")
  local loss = ev.kind == "sack" and (ev.gain or 0) <= -6
  ev.big = self:replays() == "big" and (ev.done == "int" or ev.done == "fumble" or ev.done == "safety" or loss)
  self:driveEvent(ev)
end

-- Shows what happened on one step of the opponent's drive and moves the match on from it.
function M:driveEvent(ev)
  local m, d = self.m, self.dr
  if ev.kind == "kick" and not ev.shown and not self.simDrive then
    ev.shown = true
    return self:oppKick(ev)
  end
  local n, yl, sound, color, text, extra = nil, nil, "whistle", "white", nil, nil
  self:oppSwing(ev)
  local sub = ev.text and ev.text:gsub("%. TOUCHDOWN$", ""):gsub("%. FIRST DOWN$", ""):gsub("%. SAFETY$", "") or nil
  m.clock = max(0, m.clock - ev.time)
  if ev.kind ~= "flag" and ev.kind ~= "kick" then bump(m.theirs, "plays", 1) end
  if ev.kind ~= "flag" and ev.text and ev.text:find("FIRST DOWN", 1, true) then bump(m.theirs, "fd", 1) end
  if ev.kind == "flag" or (ev.kind == "kick" and not ev.shown) then self.showSim = false end
  if ev.done == "td" then
    local pts, how = D.convert(d, self:ctx(), self.g)
    m.opp = m.opp + 6 + pts
    text, color, n, yl, sound, extra = "TOUCHDOWN", "coral", "me", "kick", "lose", how
  elseif ev.done == "fg" then
    m.opp = m.opp + 3
    text, color, n, yl, sound = "FIELD GOAL", "coral", "me", "kick", "lose"
  elseif ev.defPts == 6 then
    m.me = m.me + 6 + (self.g:random() < D.patChance(self.mine.u.k) and 1 or 0)
    text, color, n, yl, sound = ev.done == "int" and "PICK SIX!" or "SCOOP AND SCORE!", "lime", "opp", "kick", "clear"
  elseif ev.defPts == 2 then
    m.me = m.me + 2
    text, color, n, yl, sound = "SAFETY!", "lime", "me", ev.yl2, "clear"
  elseif ev.done then
    n, yl = "me", ev.yl2
    if ev.done == "int" then
      text, color, sound = "INTERCEPTED!", "lime", "clear"
    elseif ev.done == "fumble" then
      text, color, sound = "FUMBLE!", "lime", "clear"
    elseif ev.done == "downs" then
      text, color, sound = "STOPPED ON DOWNS", "lime", "clear"
    elseif ev.done == "missfg" then
      text, color, sound = "NO GOOD", "lime", "clear"
    else
      text = "PUNT"
    end
  elseif ev.kind == "flag" then
    text, color = "FLAG", "sun"
  elseif ev.kind == "sack" then
    text, color, sound = "SACK!", "lime", "select"
  elseif ev.kind == "inc" then
    text = "INCOMPLETE"
  elseif ev.text and ev.text:find("FIRST DOWN", 1, true) then
    text, color, sound = "FIRST DOWN", "coral", "card"
  else
    text = gainText(ev.gain or 0)
  end
  sfx.play(sound)
  local go = function()
    if n then return self:next(n, yl) end
    self:next("drive")
  end
  if extra then
    -- The try after the touchdown is rolled and gets a line of its own.
    local after = go
    go = function() self:banner("AFTER THE SCORE", "coral", 1.4, after, extra) end
  end
  if ev.big then
    local after = go
    go = function()
      if self.sawReplay then return after() end
      self:replay(after)
    end
  end
  self:banner(text, color, 1.7, go, sub)
end

function M:driveStep(quiet)
  local m = self.m
  local d = self.dr
  local ctx = self:ctx()
  local ev = D.step(d, ctx, self.g, self.call, self.diff.opp - 0.015 * Mo.side(m))
  self:oppSwing(ev)
  local text, n, yl, sound = ev.text, nil, nil, "card"
  m.clock = max(0, m.clock - ev.time)
  if ev.kind ~= "flag" and ev.kind ~= "kick" then bump(m.theirs, "plays", 1) end
  if ev.kind ~= "flag" and ev.text and ev.text:find("FIRST DOWN", 1, true) then bump(m.theirs, "fd", 1) end
  if ev.done == "td" then
    local pts, how = D.convert(d, ctx, self.g)
    m.opp = m.opp + 6 + pts
    self.log[#self.log + 1] = text
    text, n, yl, sound = how, "me", "kick", "lose"
  elseif ev.done == "fg" then
    m.opp = m.opp + 3
    n, yl, sound = "me", "kick", "lose"
  elseif ev.defPts == 6 then
    m.me = m.me + 6 + (self.g:random() < D.patChance(self.mine.u.k) and 1 or 0)
    n, yl, sound = "opp", "kick", "clear"
  elseif ev.defPts == 2 then
    m.me = m.me + 2
    n, yl, sound = "me", ev.yl2, "clear"
  elseif ev.done then
    if ev.done == "int" or ev.done == "fumble" then sound = "clear" end
    n, yl = "me", ev.yl2
  end
  self.log[#self.log + 1] = text
  while #self.log > 5 do table.remove(self.log, 1) end
  if n then
    self.driveEnd, self.driveT = { n = n, yl = yl }, 1.9
  elseif m.clock <= 0 then
    self.driveEnd, self.driveT = { n = "drive" }, 1.2
  else
    self.driveT = 1.3
  end
  if not quiet then sfx.play(sound) end
end

function M:stickNav()
  local x, y = input.stick("left")
  local d
  if y < -0.6 then d = "up" elseif y > 0.6 then d = "down" elseif x < -0.6 then d = "left" elseif x > 0.6 then d = "right" end
  if d ~= self.navHeld then
    self.navHeld = d
    if d then self:action(d) end
  end
end

-- The close camera comes in while somebody is running with the ball, and for every replay.
function M:camera()
  local mode = self.mode
  -- A replay sets its own zoom frame by frame: it closes in on a pass as the ball flies.
  if mode == "replay" then return F.setZoom(S.replayZoom(), true) end
  local live = mode == "live" or mode == "return" or mode == "dlive" or (mode == "after" and self.showSim)
  F.setZoom(self.close and live and S.running() and F.CLOSE or 1)
end

function M:flipCamera()
  self.close = not self.close
  if self.C then self.C.cam = self.close and "close" or "wide" end
  fx.popup(self.close and "RUN CAMERA: CLOSE" or "RUN CAMERA: WIDE", retro.W / 2, F.TOP + 34, "white")
  sfx.play("move")
end

function M:update(dt)
  local mode = self.mode
  if mode == "huddle" or mode == "pat" or mode == "drive" or mode == "dhuddle" then self:stickNav() end
  if mode == "final" then return end
  self:camera()
  if mode == "dhuddle" or mode == "dlive" then
    S.update(dt)
    local x, y, lead = S.focus()
    F.follow(dt, x, y, lead, mode == "dhuddle" and 4 or 6)
    if mode == "dlive" and S.phase == "done" then self:defOver(S.result) end
    return
  end

  if mode == "huddle" or mode == "presnap" then
    S.update(dt)
    F.follow(dt, self:los(), MID, mode == "huddle" and -9 or 8, 4)
  elseif mode == "live" then
    S.update(dt)
    if S.phase == "live" and not self.m.conv and not self.prac then self.m.clock = max(0, self.m.clock - dt) end
    local x, y, lead = S.focus()
    F.follow(dt, x, y, lead, 6)
    if S.phase == "done" then self:playOver(S.result) end
  elseif mode == "return" then
    if S.phase == "pre" then
      self.kickT = self.kickT - dt
      if self.kickT <= 0 then S.kick() end
    end
    S.update(dt)
    local x, y, lead = S.focus()
    F.follow(dt, x, y, lead, S.phase == "pre" and 4 or 5)
    if S.phase == "done" then self:returnOver(S.result) end
  elseif mode == "star" then
    self.starInfo.t = self.starInfo.t + dt
    if self.starInfo.t > 8 and self.starFn then
      local fn = self.starFn
      self.starFn = nil
      fn()
    end
  elseif mode == "replay" then
    S.update(dt)
    if S.replaying() then
      local x, y, lead = S.focus()
      F.follow(dt, x, y, lead, 7)
    else
      local fn = self.afterReplay
      self.afterReplay = nil
      fn()
    end
  elseif mode == "after" or mode == "pat" then
    if self.showSim then
      S.update(dt)
      local x, y, lead = S.focus()
      F.follow(dt, x, y, lead, 6)
    end
    if mode == "after" then
      self.msg.t = self.msg.t + dt
      self.wait = self.wait - dt
      if self.wait <= 0 then
        local fn = self.fn
        self.fn = nil
        fn()
      end
    end
  elseif mode == "drive" then
    self.driveT = self.driveT - dt * (input.down("a") and 4 or 1)
    self.shown = self.shown + (self.dr.yl - self.shown) * min(1, dt * 5)
    F.follow(dt, 110 - self.shown, MID, -4, 4)
    if self.driveT <= 0 then
      local e = self.driveEnd
      if e then
        self.driveEnd = nil
        self:next(e.n, e.yl)
      else
        self:driveStep()
      end
    end
  end
end

local function wrap(v, n)
  return (v - 1) % n + 1
end

function M:action(a)
  local mode, m = self.mode, self.m
  if self.prac and a == "b" and (mode == "huddle" or mode == "dhuddle" or mode == "after") then
    sfx.play("back")
    return self.o.done()
  end
  if mode == "huddle" then
    local pg = self.pages[self.page]
    local list = pg.plays or pg.special
    if a == "up" or a == "down" then
      self.sel = wrap(self.sel + (a == "up" and -1 or 1), #list)
      self.sels[self.page] = self.sel
      self.top = max(1, min(self.top, self.sel), self.sel - HROWS + 1)
      sfx.play("move")
      self:preview()
    elseif a == "left" or a == "right" or a == "l" or a == "r" then
      local back = a == "left" or a == "l"
      -- The kicking page is the last one; a two-point try has no use for it.
      self:setPage(wrap(self.page + (back and -1 or 1), #self.pages - (m.conv and 1 or 0)))
      sfx.play("move")
      self:preview()
    elseif a == "a" then
      if pg.plays then
        self:lineUp(self:picked())
      elseif self.sel == 1 then
        self:punt()
      else
        self:fieldGoal()
      end
    elseif a == "select" then
      self:timeout()
    end
  elseif mode == "presnap" then
    if a == "a" then
      self:snap()
    elseif a == "b" then
      self.mode = "huddle"
      sfx.play("back")
      self:preview()
    elseif a == "y" then
      self.routes = not self.routes
      sfx.play("move")
    elseif a == "select" then
      self:timeout()
    end
  elseif mode == "dhuddle" then
    if a == "up" or a == "down" or a == "left" or a == "right" then
      self.call = wrap(self.call + ((a == "up" or a == "left") and -1 or 1), #D.calls)
      sfx.play("move")
      self:defPreview()
    elseif a == "l" or a == "r" then
      -- L and R go round the defenders he can take, and "nobody" to call it and watch.
      local n = #S.USERS + 1
      self.duser = (self.duser + (a == "r" and 1 or -1)) % n
      sfx.play("move")
      self:defPreview()
    elseif a == "a" then
      self:defSnap()
    elseif a == "x" and not self.prac then
      self:simRest()
    end
  elseif mode == "dlive" then
    if a == "select" then return self:flipCamera() end
    S.action(a)
  elseif mode == "live" or mode == "return" then
    if a == "select" then return self:flipCamera() end
    S.action(a)
  elseif mode == "replay" then
    if a == "b" and self.reelCap then self.reelStop = true end
    if a == "a" or a == "b" then S.stopReplay() end
  elseif mode == "star" then
    if (a == "a" or a == "b") and self.starInfo.t > 0.5 then
      local fn = self.starFn
      self.starFn = nil
      sfx.play("select")
      fn()
    end
  elseif mode == "after" then
    if a == "a" and self.msg.t > 0.35 then
      self.wait = 0
    elseif a == "y" and self.showSim and S.canReplay() then
      -- Look at it again, then carry on from the same call.
      local msg, wait, fn = self.msg, self.wait, self.fn
      self.sawReplay = true
      self:replay(function() self.mode, self.msg, self.wait, self.fn = "after", msg, max(wait, 0.7), fn end)
    end
  elseif mode == "pat" then
    if a == "up" or a == "down" then
      self.patSel = 3 - self.patSel
      sfx.play("move")
    elseif a == "a" then
      if self.patSel == 2 then
        m.conv = true
        self:setPage(1)
        sfx.play("select")
        return self:toHuddle()
      end
      self:extraPoint()
    end
  elseif mode == "drive" then
    if a == "left" or a == "right" then
      self.call = wrap(self.call + (a == "left" and -1 or 1), #D.calls)
      sfx.play("move")
    elseif a == "x" and not self.driveEnd then
      for _ = 1, 60 do
        if self.driveEnd then break end
        self:driveStep(true)
      end
      self.driveT = 1.2
      sfx.play("select")
    end
  end
end

function M:release(a)
  if self.mode == "live" or self.mode == "return" then S.release(a) end
end

-- What the scoreboard and the boards remember between frames: when each score last changed, when the mode changed,
-- and the spring under the lit play.
local hud = { me = 0, opp = 0, tMe = -9, tOpp = -9, at = 0 }

-- A score in the heading face. It jumps and glows for a moment after it changes.
local function score(v, x, at)
  local age = love.timer.getTime() - at
  local k = 1 + 0.6 * math.exp(-age * 4) * math.abs(math.cos(age * 8))
  skin.head(v, x, 2 - (k - 1) * 9, { s = k, align = "center", c = age < 1.2 and "sun" or "white" })
end

local function drawHud(self)
  local m = self.m
  local mine = self.mode ~= "drive" and not self.defView
  local now = love.timer.getTime()
  if m.me ~= hud.me then hud.me, hud.tMe = m.me, now end
  if m.opp ~= hud.opp then hud.opp, hud.tOpp = m.opp, now end
  local bar = F.TOP - 1
  retro.rect(0, 0, retro.W, F.TOP, "night")
  skin.plate(96, 0, 128, bar, retro.mix("steel", "night", 0.55))
  -- Each club's end of the board is a plate in its own colours; the side with the ball is lit.
  skin.plate(-12, 0, 92, bar, self.me.jersey, mine and 1 or 0.45)
  skin.plate(83, 0, 3, bar, self.me.helmet or "white", mine and 1 or 0.45)
  skin.plate(retro.W - 88, 0, 100, bar, self.opp.jersey, mine and 0.45 or 1)
  skin.plate(retro.W - 93, 0, 3, bar, self.opp.helmet or "white", mine and 0.45 or 1)
  if mine then retro.rect(0, bar - 2, 76, 2, "sun") else retro.rect(retro.W - 80, bar - 2, 80, 2, "sun") end
  gui.logo(self.me.id, 3, 3, 16)
  retro.text(self.me.abbr, 22, 3, { c = "white", shadow = true })
  score(m.me, 56, hud.tMe)
  for i = 1, 3 do retro.rect(22 + (i - 1) * 5, 14, 3, 3, i <= m.toMe and "sun" or "black", i <= m.toMe and 1 or 0.4) end
  gui.logo(self.opp.id, retro.W - 19, 3, 16)
  retro.text(self.opp.abbr, retro.W - 22, 3, { align = "right", c = "white", shadow = true })
  score(m.opp, retro.W - 54, hud.tOpp)
  retro.rect(0, bar, retro.W, 1, "black")
  if not self.prac and m.mo then
    -- The momentum needle: a bar that grows from the middle of the board toward the side that has it.
    self.moShown = self.moShown + (m.mo - self.moShown) * min(1, love.timer.getDelta() * 6)
    local shown = self.moShown
    local len = floor(math.abs(shown) / 100 * 56)
    local roll = math.abs(m.mo) >= Mo.EDGE
    local c = shown > 0 and (self.me.helmet or "white") or (self.opp.helmet or "white")
    retro.rect(104, bar - 2, 112, 2, "black", 0.5)
    retro.rect(159, bar - 3, 2, 3, "silver")
    if len > 0 then
      local x = shown > 0 and 160 - len or 160
      retro.rect(x, bar - 2, len, 2, c)
      if roll and floor(now * 5) % 2 == 0 then retro.rect(x, bar - 2, len, 1, "white", 0.7) end
    end
  end
  retro.text(self.prac and "PRACTICE" or ((m.q > 4 and "OT" or "Q" .. m.q) .. "  " .. clockText(m.clock)), retro.W / 2, 3, { align = "center", c = "sun" })

  local line
  if m.conv then
    line = "TWO-POINT TRY"
  elseif self.mode == "drive" or self.defView then
    local d = self.dr
    if d.yl < 100 and d.down <= 4 then
      line = DOWNS[d.down] .. " & " .. (d.yl + d.togo >= 100 and "GOAL" or d.togo) .. "  " .. ballOn(self.opp, self.me, d.yl)
    end
  elseif self.mode == "return" then
    line = self.punted and "PUNT RETURN" or "KICKOFF"
  elseif self.showSim and m.down <= 4 and S.play.kind ~= "return" then
    line = DOWNS[m.down] .. " & " .. (m.yl + m.togo >= 100 and "GOAL" or m.togo) .. "  " .. ballOn(self.me, self.opp, m.yl)
  end
  if line then retro.text(line, retro.W / 2, 13, { align = "center", c = "cream" }) end
end

-- The player has the ball in his hands and is running with it.
local function carrying(self)
  if self.mode == "return" then return S.carrier ~= nil end
  return self.mode == "live" and S.ball.state == "held" and S.carrier and S.carrier.team == "off"
    and not (S.carrier == S.qb and not S.scramble and S.play.kind == "pass") and (S.handed or S.downfield or S.scramble)
end

local RUNNER, CATCHER = {}, { a = { "CATCH" }, y = { "DIVE" } }
local HELD = { a = { "FIGHT OFF" }, b = { "SWITCH" } }
local PASSDEF = { a = { "CATCH" }, b = { "SWITCH" }, x = { "SWAT" }, y = { "DIVE" } }
local TACKLER = { a = { "HIT" }, b = { "SWITCH" }, y = { "DIVE" } }

-- The move pad: the four face buttons in a corner of the field, each in its place with what it does right now.
-- It sits behind the play: bottom left when the coach's side has the ball, bottom right when it defends.
local function drawPad(self)
  if not self.guide or not self.showSim or S.replaying() then return end
  local mode, list = self.mode, nil
  if carrying(self) then
    RUNNER.a, RUNNER.b = { "STIFF ARM", S.ready("stiff") }, { "SPIN", S.ready("spin") }
    RUNNER.x, RUNNER.y = { "JUKE", S.ready("juke") }, { "DIVE" }
    list = RUNNER
  elseif mode == "live" and S.passing() == "air" then
    list = CATCHER
  elseif mode == "dlive" then
    local st = S.defending()
    if st == "block" then
      list = HELD
    elseif st == "air" then
      list = PASSDEF
    elseif st == true then
      TACKLER.a[2] = S.canHit()
      list = TACKLER
    end
  end
  if not list then return end
  Pad.moves(mode == "dlive" and retro.W - 4 or 4, F.TOP + F.VIEW - 35, list, mode == "dlive" and "right" or "left")
end

local function drawFooter(self)
  local m, mode = self.m, self.mode
  retro.rect(0, F.TOP + F.VIEW, retro.W, retro.H - F.TOP - F.VIEW, "night")
  retro.rect(0, F.TOP + F.VIEW, retro.W, 1, "black")
  local hints
  local RUN = { { "D-PAD", "RUN" }, { "R2", "SPRINT" }, { "SEL", "CAMERA" } }
  if mode == "huddle" then
    hints = { { "A", "CALL IT" }, { "L-R", "PAGE" } }
    if m.run and m.toMe > 0 and not m.conv then hints[#hints + 1] = { "SEL", "TIMEOUT" } end
    if self.prac then hints[#hints + 1] = { "B", "DRILLS" } end
  elseif mode == "presnap" then
    hints = { { "A", "HIKE" }, { "B", "HUDDLE" }, { "Y", "ROUTES" } }
  elseif mode == "return" then
    if S.carrier then
      hints = RUN
    elseif S.ball.state == "loose" then
      hints = { { "D-PAD", "GET ON THE BALL" } }
    else
      hints = { { "D-PAD", "GET UNDER THE KICK" } }
    end
  elseif mode == "replay" then
    hints = { { "A", "SKIP" } }
  elseif mode == "dhuddle" then
    hints = { { "A", "SNAP" }, { "D-PAD", "CALL" }, { "L/R", "PLAY AS" }, self.prac and { "B", "DRILLS" } or { "X", "SIM DRIVE" } }
  elseif mode == "dlive" then
    local st = S.defending()
    if st == "back" then
      hints = { { "D-PAD", "RUN IT BACK" } }
    elseif st then
      hints = { { "D-PAD", "MOVE HIM" }, { "R2", "SPRINT" }, { "SEL", "CAMERA" } }
      if not self.guide then
        if st == "block" then
          hints = { { "A", "FIGHT OFF" }, { "B", "SWITCH" } }
        elseif st == "air" then
          hints = { { "A", "CATCH" }, { "X", "SWAT" }, { "Y", "DIVE" }, { "B", "SWITCH" } }
        else
          hints = { { "A", "HIT" }, { "Y", "DIVE" }, { "B", "SWITCH" }, { "R2", "SPRINT" } }
        end
      end
    else
      hints = { { "SEL", "CAMERA" } }
    end
  elseif mode == "live" then
    if S.ball.state == "loose" then
      hints = { { "D-PAD", "GET ON THE BALL" } }
    elseif S.passing() == "air" then
      hints = { { "A", "CATCH AS THE RING CLOSES" }, { "Y", "DIVE FOR IT" } }
    elseif S.passing() == "wind" then
      hints = { { "D-PAD", "LEAD HIM" }, { "L2", "LOB" }, { "R", "PUMP" }, { "LET GO", "THROW" } }
    elseif S.carrier == S.qb and not S.scramble and S.play.kind == "pass" then
      hints = { { "HOLD", "HIS BUTTON TO THROW" }, { "R", "THROW AWAY" }, { "R2", "SPRINT" } }
    elseif carrying(self) then
      hints = self.guide and RUN or { { "A", "STIFF" }, { "B", "SPIN" }, { "X", "JUKE" }, { "Y", "DIVE" }, { "R2", "SPRINT" } }
      retro.rect(retro.W / 2 - 40, F.TOP + F.VIEW + 3, 80, 2, "steel")
      retro.rect(retro.W / 2 - 40, F.TOP + F.VIEW + 3, 80 * max(0, S.stamina) / S.STAMINA, 2, "lime")
    end
  elseif mode == "after" then
    hints = { { "A", self.prac and "AGAIN" or "NEXT" } }
    if self.showSim and S.canReplay() then hints[2] = { "Y", "REPLAY" } end
    if self.prac then hints[#hints + 1] = { "B", "DRILLS" } end
  elseif mode == "pat" then
    hints = { { "A", "CHOOSE" } }
  elseif mode == "drive" then
    hints = { { "D-PAD", "DEFENCE" }, { "A", "FASTER" }, { "X", "SKIP" } }
  end
  if hints then ui.hints(hints, retro.W / 2, F.TOP + F.VIEW + 9, "center") end
end

local function drawHuddle(self)
  local m = self.m
  local pg = self.pages[self.page]
  local list = pg.plays or pg.special
  local y, w = 30, 124
  -- The play sheet is slapped down from the sideline.
  local age = love.timer.getTime() - hud.at
  local x = 6 - floor(150 * math.exp(-age * 15))
  skin.panel(x, y, w, 104)
  skin.plate(x + 3, y + 4, w - 10, 12, skin.colors[1])
  local nudge = math.sin(love.timer.getTime() * 6) * 1.2
  retro.text("<", x + 8 - nudge, y + 6, { c = "white" })
  retro.text(">", x + w - 13 + nudge, y + 6, { c = "white" })
  retro.text(pg.name, x + w / 2, y + 6, { align = "center", c = "white", shadow = true })
  local top = self.top
  -- The lit play is a leaning plate on a spring.
  local want = y + 20 + (self.sel - top) * 10
  hud.bar = hud.bar or juice.spring(want, 420, 30)
  if math.abs(hud.bar.x - want) > 25 then hud.bar:set(want) end
  hud.bar.target = want
  hud.bar:update(min(love.timer.getDelta(), 1 / 20))
  skin.plate(x + 3, hud.bar.x - 2, w - 12, 10, skin.colors[1])
  skin.plate(x + 3, hud.bar.x - 2, 2, 10, skin.colors[2])
  for i = top, min(#list, top + HROWS - 1) do
    local e = list[i]
    local ry = y + 20 + (i - top) * 10
    local on = i == self.sel
    if on then retro.text(">", x + 8, ry, { c = "sun" }) end
    local play = pg.plays and book.plays[e]
    retro.text(play and play.name or e, x + 15, ry, { c = on and "white" or "silver" })
    if play and play.kind == "run" then
      retro.text("RUN", x + w - 9, ry, { align = "right", c = on and "cream" or "slate" })
    end
  end
  if #list > HROWS then
    -- A slim bar down the side shows where the list is.
    local h = HROWS * 10
    retro.rect(x + w - 6, y + 18, 2, h, "steel")
    retro.rect(x + w - 6, y + 18 + h * (top - 1) / #list, 2, h * HROWS / #list, "silver")
  end
  local note
  local play = self:picked()
  if play then
    note = play.note
  elseif self.sel == 1 then
    note = "Kick it away and play defence."
  else
    local dist = 100 - m.yl + 17
    local mph = Kick.windSpeed(F.scene.wind)
    note = dist .. " yard try. About " .. round(D.kickChance(dist / (F.scene.kick or 1), self.mine.u.k) * 100) .. " in 100 go through."
    if mph >= 6 then note = note .. " Wind " .. mph .. "." end
  end
  for i, line in ipairs(retro.wrap(note, w - 14)) do
    retro.text(line, x + 7, y + 73 + (i - 1) * 9, { c = "cream" })
  end
  -- What the other side's defence is known for, on a tab under the sheet.
  local ty = y + 106
  if self.opp.def ~= "balanced" then
    skin.panel(x, ty, w, 14, 0.8)
    retro.text("THEIR D", x + 7, ty + 3, { c = "slate" })
    retro.text(T.DEF[self.opp.def].name, x + w - 9, ty + 3, { c = "coral", align = "right" })
    ty = ty + 15
  end
  local star = not self.prac and Mo.star(self.m, true)
  if star and self.C.players[star] then
    skin.panel(x, ty, w, 14, 0.8)
    retro.text("REDLINING", x + 7, ty + 3, { c = "sun" })
    retro.text(D.last(self.C.players[star]), x + w - 9, ty + 3, { c = "white", align = "right" })
    ty = ty + 15
  end
  if self:noise() and floor(love.timer.getTime() * 3) % 2 == 0 then
    skin.plate(x + 3, ty + 1, w - 10, 11, "red")
    retro.text("CROWD NOISE", x + w / 2, ty + 3, { c = "white", align = "center" })
  end
end

-- The defensive call sheet, on the side of the screen behind the offence so the coach's own men stay in view.
local function drawDefHuddle(self)
  local w, y = 128, 30
  local age = love.timer.getTime() - hud.at
  local x = retro.W - 6 - w + floor(150 * math.exp(-age * 15))
  local hotOne = not self.prac and Mo.star(self.m, false)
  hotOne = hotOne and self.C.players[hotOne]
  skin.panel(x, y, w, hotOne and 150 or 140)
  if hotOne then
    retro.text("REDLINING", x + 7, y + 136, { c = "red" })
    retro.text(hotOne.pos .. " " .. D.last(hotOne), x + w - 9, y + 136, { c = "coral", align = "right" })
  end
  skin.plate(x + 3, y + 4, w - 10, 12, skin.colors[1])
  retro.text("YOUR DEFENCE", x + w / 2, y + 6, { align = "center", c = "white", shadow = true })
  local want = y + 20 + (self.call - 1) * 10
  hud.dbar = hud.dbar or juice.spring(want, 420, 30)
  hud.dbar.target = want
  hud.dbar:update(min(love.timer.getDelta(), 1 / 20))
  skin.plate(x + 3, hud.dbar.x - 2, w - 12, 10, skin.colors[1])
  skin.plate(x + 3, hud.dbar.x - 2, 2, 10, skin.colors[2])
  for i, name in ipairs(D.calls) do
    local ry = y + 20 + (i - 1) * 10
    local on = i == self.call
    if on then retro.text(">", x + 8, ry, { c = "sun" }) end
    retro.text(name, x + 15, ry, { c = on and "white" or "silver" })
  end
  for i, line in ipairs(retro.wrap(CALL_NOTES[self.call], w - 14)) do
    retro.text(line, x + 7, y + 63 + (i - 1) * 9, { c = "cream" })
  end
  retro.text(T.OFF[self.opp.off].name, x + 7, y + 104, { c = "coral" })
  retro.text("THEY SHOW " .. self.oppPlay.form, x + 7, y + 114, { c = "sun" })
  local u = S.USERS[self.duser]
  retro.text("YOU PLAY", x + 7, y + 125, { c = "slate" })
  retro.text(u and u.name or "NOBODY", x + w - 9, y + 125, { c = u and "lime" or "silver", align = "right" })
end

local function drawPat(self)
  gui.boxBegin(86, 86, 148, 58, love.timer.getTime() - hud.at)
  retro.text("AFTER THE SCORE", retro.W / 2, 94, { align = "center", c = "sun" })
  for i, label in ipairs({ "KICK FOR ONE", "GO FOR TWO" }) do
    local ry = 98 + i * 14
    local on = i == self.patSel
    if on then
      skin.plate(91, ry - 2, 135, 11, skin.colors[1])
      skin.plate(91, ry - 2, 2, 11, skin.colors[2])
    end
    retro.text(label, retro.W / 2, ry, { align = "center", c = on and "white" or "silver" })
  end
  gui.boxEnd()
end

-- The halftime board: both emblems, the score and how the half went.
local function drawBoard(self)
  local m, t = self.m, self.msg.t
  local w, h = 244, 152
  local x = (retro.W - w) / 2
  local k = 1 - math.exp(-t * 9)
  retro.rect(0, F.TOP, retro.W, F.VIEW, "black", 0.55 * k)
  local y = floor(46 - (1 - k) * 60)
  skin.panel(x, y, w, h)
  skin.plate(x + 4, y + 4, w - 12, 20, self.me.jersey == self.opp.jersey and "steel" or "night")
  gui.logo(gui.LEAGUE, x + w / 2 - 16, y - 14, 32)
  skin.head("HALFTIME", x + w / 2, y + 20, { align = "center", c = "sun", s = 0.8 })
  gui.logo(self.me.id, x + 12, y + 42, 48)
  gui.logo(self.opp.id, x + w - 60, y + 42, 48)
  retro.text(self.me.abbr, x + 36, y + 93, { align = "center", c = "white" })
  retro.text(self.opp.abbr, x + w - 36, y + 93, { align = "center", c = "white" })
  skin.big(tostring(m.me), x + 92, y + 50, { align = "center", c = "white" })
  skin.big(tostring(m.opp), x + w - 92, y + 50, { align = "center", c = "white" })
  retro.text("-", x + w / 2, y + 62, { align = "center", c = "slate" })
  local a, b = m.mine, m.theirs
  local rows = {
    { "YARDS", (a.pyd or 0) + (a.ryd or 0), (b.pyd or 0) + (b.ryd or 0) }, { "PASSING", a.pyd or 0, b.pyd or 0 },
    { "RUNNING", a.ryd or 0, b.ryd or 0 }, { "FIRST DOWNS", a.fd or 0, b.fd or 0 }, { "TURNOVERS", a.to or 0, b.to or 0, true },
  }
  for i, r in ipairs(rows) do
    local ry = y + 96 + i * 10
    local best = r[4] and min(r[2], r[3]) or max(r[2], r[3])
    retro.text(r[1], x + w / 2, ry, { align = "center", c = "slate" })
    retro.text(r[2], x + 76, ry, { align = "right", c = r[2] == best and r[2] ~= r[3] and "sun" or "cream" })
    retro.text(r[3], x + w - 76, ry, { c = r[3] == best and r[2] ~= r[3] and "sun" or "cream" })
  end
end

local function drawBanner(self)
  local msg = self.msg
  if msg.board then return drawBoard(self) end
  local t = msg.t
  local big = retro.displayWidth("gridiron_big", msg.text) <= 304
  local fh = big and 30 or 20
  local h = fh + (msg.sub and 20 or 8)
  -- A touchdown's band rides high, clear of the celebration under it.
  local top = floor((msg.text == "TOUCHDOWN!" and 52 or 74) - h / 2)
  -- The band whips across from the left, then the call slides in on it and settles.
  local reach = retro.W * min(1, t * 7)
  retro.clip(0, top - 3, reach, h + 6)
  retro.rect(0, top, retro.W, h, "black", 0.74)
  for i = -1, 8 do skin.plate(i * 40 + (t * 26) % 40, top, 13, h, "white", 0.035) end
  retro.rect(0, top - 2, retro.W, 2, msg.color)
  retro.rect(0, top + h, retro.W, 2, msg.color)
  skin.plate(retro.W - 70, top - 2, 22, 2, "white")
  skin.plate(40, top + h, 22, 2, "white")
  retro.clip()
  if reach < retro.W then skin.plate(reach - 8, top - 3, 10, h + 6, "white", 0.8) end
  local k = max(0, t - 0.08)
  local slide = math.exp(-k * 13) * math.cos(k * 11)
  if t > 0.08 then
    retro.display(big and "gridiron_big" or "gridiron_head", msg.text, retro.W / 2 - slide * 190, top + 4, { align = "center", c = msg.color })
  end
  if msg.sub then
    retro.text(msg.sub, retro.W / 2, top + fh + 7, { align = "center", c = "cream", shadow = true, a = min(1, max(0, t - 0.25) * 6) })
  end
  if msg.trophy and t > 0.2 then
    -- The trophy drops onto a plate under the band and gleams.
    local drop = math.exp(-(t - 0.2) * 9) * 40
    local ty = top + h + 10 - drop
    skin.plate(retro.W / 2 - 34, top + h + 6, 68, 56, "black", 0.7)
    Honours.trophy(msg.trophy, retro.W / 2 - 24, ty, true)
    local g = (t * 0.7) % 1
    if g < 0.25 then retro.rect(retro.W / 2 - 24 + g * 4 * 44, ty + 6, 2, 30, "white", 0.5) end
  end
end

-- The player of the game: his club's colours, the man himself and what he did.
local function drawStar(self)
  local e = self.starInfo
  local k = 1 - math.exp(-e.t * 8)
  retro.rect(0, F.TOP, retro.W, F.VIEW, "black", 0.6 * k)
  local w, h = 236, 108
  local x, y = (retro.W - w) / 2, floor(62 + (1 - k) * 90)
  local club = e.mine and self.me or self.opp
  skin.panel(x, y, w, h)
  skin.plate(x + 4, y + 4, w - 12, 18, club.jersey)
  skin.plate(x + 4, y + 20, w - 12, 2, club.helmet or "white")
  skin.head("PLAYER OF THE GAME", x + w / 2, y + 4, { align = "center", c = "white", s = 0.6 })
  gui.logo(club.id, x + 8, y + 30, 48)
  for i = 0, 5 do
    local a = e.t * 1.4 + i * 1.047
    retro.rect(x + 86 + math.cos(a) * 20, y + 62 + math.sin(a) * 9, 2, 2, "sun", 0.8)
  end
  S.sketch(x + 86, y + 84, "cheer", 1, e.mine and self.kits.off or self.kits.def, floor(e.t * 6) % 2)
  retro.text(e.p.name, x + 114, y + 30, { c = "white", shadow = true })
  retro.text(e.p.pos .. "  " .. club.name, x + 114, y + 41, { c = "silver" })
  for i = 1, min(3, #e.lines) do
    retro.text(e.lines[i], x + 114, y + 46 + i * 11, { c = "cream" })
  end
end

local function statLine(self)
  local qb = self.theirs.lu.QB[1]
  local b = self.box[qb.id] or {}
  return D.last(qb) .. " " .. (b.pc or 0) .. "/" .. (b.pa or 0) .. "  " .. (b.py or 0) .. " YDS"
end

local function drawDrive(self)
  local d = self.dr
  local sx, sy = F.sx(110 - self.shown), F.sy(MID)
  retro.color("black", 0.35)
  love.graphics.ellipse("fill", sx, sy + 2, 6, 2.5)
  retro.color("brown")
  love.graphics.ellipse("fill", sx, sy - 3, 5, 3)
  retro.rect(sx - 2, sy - 4, 4, 1, "cream")
  retro.text(self.opp.abbr, sx, sy - 18, { align = "center", c = "white", shadow = true })

  skin.panel(6, 30, 126, 32)
  retro.text("YOUR DEFENCE", 69, 36, { align = "center", c = "silver" })
  retro.text("< " .. D.calls[self.call] .. " >", 69, 48, { align = "center", c = "sun" })

  skin.panel(6, 140, retro.W - 12, 72)
  retro.text(statLine(self), retro.W - 14, 145, { align = "right", c = "slate" })
  for i, text in ipairs(self.log) do
    retro.text(text, 14, 156 + (i - 1) * 11, { c = i == #self.log and "white" or "slate" })
  end
  if #self.log == 0 then
    retro.text(self.opp.city .. " BALL ON THE " .. ballOn(self.opp, self.me, d.yl), 14, 156, { c = "white" })
  end
end

function M:draw()
  local mode, m = self.mode, self.m
  if mode ~= hud.mode then hud.mode, hud.at = mode, love.timer.getTime() end
  if self.kickView and self.showSim then
    F.draw(self.me, self.opp, self.kickLos)
    S.draw(false)
  elseif mode == "drive" then
    local gain = 110 - (self.dr.yl + self.dr.togo)
    F.draw(self.me, self.opp, 110 - self.shown, gain > 10 and gain or nil)
    drawDrive(self)
  elseif self.showSim and S.play.kind == "return" then
    F.draw(self.me, self.opp)
    S.draw(false)
  elseif self.showSim and self.defView then
    F.draw(self.me, self.opp, self.dlos, self.dgain)
    S.draw(false)
  elseif self.showSim then
    local los = self:los()
    F.draw(self.me, self.opp, los, not m.conv and los + m.togo or nil)
    -- With the home crowd roaring the play art comes and goes.
    local heard = not (mode == "presnap" and self:noise()) or floor(love.timer.getTime() * 7) % 3 == 0
    S.draw((mode == "huddle" and not self.special) or (mode == "presnap" and self.routes and heard))
  else
    F.draw(self.me, self.opp)
  end
  F.drawWeather()
  if mode == "huddle" then
    drawHuddle(self)
  elseif mode == "dhuddle" then
    drawDefHuddle(self)
  elseif mode == "pat" then
    drawPat(self)
  elseif mode == "after" then
    drawBanner(self)
  elseif mode == "star" then
    drawStar(self)
  elseif mode == "replay" and self.reelCap then
    -- The highlights: film bars, what the play was and which of the three it is.
    retro.rect(0, F.TOP, retro.W, 13, "black", 0.8)
    retro.rect(0, F.TOP + F.VIEW - 13, retro.W, 13, "black", 0.8)
    skin.plate(6, F.TOP + 1, 112, 11, "red")
    retro.text(self.reelTag, 62, F.TOP + 3, { align = "center", c = "white" })
    retro.text(self.reelCap, retro.W / 2, F.TOP + F.VIEW - 10, { align = "center", c = "cream" })
  elseif mode == "replay" then
    -- Film bars top and bottom and a tag that blinks.
    retro.rect(0, F.TOP, retro.W, 9, "black", 0.8)
    retro.rect(0, F.TOP + F.VIEW - 9, retro.W, 9, "black", 0.8)
    if floor(love.timer.getTime() * 2.5) % 2 == 0 then
      skin.plate(8, F.TOP + 13, 58, 15, "red")
      skin.head("REPLAY", 37, F.TOP + 11, { align = "center", c = "white", s = 0.6 })
    end
  end
  drawPad(self)
  drawHud(self)
  drawFooter(self)
end

-- The tune for this moment of a match: the drumline and the organ take the first three quarters in turn, the
-- fourth and overtime get the hurry-up, and a win is played off the field.
function M.tune()
  local m = M.m
  if not m then return "drumline" end
  if M.mode == "final" then return m.me > m.opp and "victory" or "frontoffice" end
  if m.q >= 4 then return "twominute" end
  return m.q % 2 == 1 and "drumline" or "organ"
end

-- True while the sticks steer a player instead of a menu.
function M.live()
  return M.mode == "live" or M.mode == "presnap" or M.mode == "return"
end

return M
