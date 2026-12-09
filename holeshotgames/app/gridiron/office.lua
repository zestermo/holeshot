local retro = require("lib.retro")
local sfx = require("lib.sfx")
local save = require("lib.save")
local juice = require("lib.juice")
local app = require("lib.app")
local fx = require("lib.fx")
local gui = require("gridiron.gui")
local P = require("gridiron.players")
local T = require("gridiron.teams")
local L = require("gridiron.league")
local D = require("gridiron.drive")
local K = require("gridiron.career")
local M = require("gridiron.match")
local F = require("gridiron.field")
local E = require("gridiron.events")
local skin = require("gridiron.skin")
local Paper = require("gridiron.paper")
local Mm = require("gridiron.moments")
local Honours = require("gridiron.honours")

-- The coach's office: the hub between games, game day, and the screens that only show things.
-- Roster moves, money and the offseason are added to O by gridiron.front.
local O = {}
local floor, min, max = math.floor, math.min, math.max
local C
local dress -- set further down: puts the club's colours on the screens

local function txt(s, x, y, c, align, scale)
  retro.text(s, x, y, { c = c or "white", align = align, s = scale })
end
O.txt = txt

function O.career()
  return C
end

function O.accent(tid)
  local j = T[tid or C.team].jersey
  return (j == "black" or j == "night" or j == "steel") and "slate" or j
end

function O.when()
  if C.phase == "reg" then return "WEEK " .. C.week .. " OF " .. L.WEEKS end
  if C.phase == "post" then return K.ROUNDS[C.post.round] end
  return C.year .. " OFFSEASON"
end

function O.frame(title)
  gui.frame(title, T[C.team].abbr .. " " .. L.record(C.teams[C.team]) .. "  " .. O.when(), O.accent())
end

local function back(a)
  if a == "b" then
    sfx.play("back")
    gui.pop()
    return true
  end
end
O.back = back

function O.teamLine(tid)
  return T[tid].abbr .. " (" .. L.record(C.teams[tid]) .. ")"
end

-- "2ND PACIFIC WEST"
local PLACE = { "1ST", "2ND", "3RD", "4TH" }
function O.place(tid)
  local order = L.division(C, T[tid].div)
  for i, id in ipairs(order) do
    if id == tid then return PLACE[i] .. " " .. T.divName(T[tid].div) end
  end
end

local function injured(tid)
  local n = 0
  for _, p in ipairs(L.roster(C, tid)) do
    if p.inj > 0 then n = n + 1 end
  end
  return n
end

-- ---------------------------------------------------------------- game day

local function statLine(p, b)
  if not b then return nil end
  local who = p.pos .. " " .. P.short(p)
  if (b.pa or 0) > 0 then
    return { who, (b.pc or 0) .. "/" .. b.pa .. ", " .. (b.py or 0) .. " YDS, " .. (b.pt or 0) .. " TD, " .. (b.pi or 0) .. " INT" }
  elseif (b.ra or 0) > 0 and (b.ry or 0) >= (b.cy or 0) then
    return { who, b.ra .. " RUNS, " .. (b.ry or 0) .. " YDS, " .. (b.rt or 0) .. " TD" }
  elseif (b.rc or 0) > 0 then
    return { who, b.rc .. " CATCHES, " .. (b.cy or 0) .. " YDS, " .. (b.ct or 0) .. " TD" }
  elseif (b.tk or 0) > 0 then
    return { who, b.tk .. " TACKLES, " .. (b.sk or 0) .. " SACKS, " .. (b.it or 0) .. " INT" }
  end
end

-- The best lines of a box score for one team: passer, runner, receiver and defender.
local function stars(box, tid)
  local best = {}
  local function pick(slot, p, v)
    if v > 0 and (not best[slot] or v > best[slot].v) then best[slot] = { p = p, v = v } end
  end
  for id, b in pairs(box) do
    local p = C.players[id]
    if p and p.team == tid then
      pick(1, p, (b.py or 0))
      pick(2, p, (b.ry or 0))
      pick(3, p, (b.cy or 0))
      pick(4, p, (b.tk or 0) + (b.sk or 0) * 3 + (b.it or 0) * 5)
    end
  end
  local out = {}
  local seen = {}
  for slot = 1, 4 do
    local e = best[slot]
    if e and not seen[e.p] then
      seen[e.p] = true
      local b = box[e.p.id]
      if slot == 2 then b = { ra = b.ra, ry = b.ry, rt = b.rt } elseif slot == 3 then b = { rc = b.rc, cy = b.cy, ct = b.ct } end
      if slot == 4 then b = { tk = b.tk or 0, sk = b.sk, it = b.it } end
      out[#out + 1] = statLine(e.p, b)
    end
  end
  return out
end

function O.postgame(info)
  local s = { list = gui.list(info.scores, 7), t = 0, burst = 0 }
  function s:update(dt)
    self.t = self.t + dt
    if info.champion then
      self.burst = self.burst - dt
      if self.burst <= 0 then
        self.burst = 0.18
        local colors = { "sun", "red", "sky", "lime", "white", "pink" }
        fx.burst(love.math.random(20, retro.W - 20), love.math.random(20, 60), colors[love.math.random(#colors)], 7, 70, 160)
      end
    end
  end
  function s:action(a)
    if gui.move(self.list, a) then return end
    if a == "a" or a == "b" then
      sfx.play("select")
      gui.pop()
      if info.after then info.after() end
    end
  end
  function s:draw()
    gui.frame(info.title or "FINAL", info.sub, O.accent())
    local won = info.my > info.their
    local color = won and "lime" or (info.my == info.their and "sun" or "coral")
    local slide = math.exp(-gui.age * 9) * math.cos(gui.age * 10)
    skin.head(won and "VICTORY" or (info.my == info.their and "DRAW" or "DEFEAT"), 12 - slide * 120, 26, { c = color })
    gui.logo(C.team, 10, 46, 32)
    txt(info.my, 46, 54, "white", nil, 2)
    gui.logo(info.opp, 84, 46, 32)
    txt(info.their, 120, 54, "white", nil, 2)
    if info.ot then txt("OT", 150, 58, "sun") end
    txt("YARDS " .. (info.mine.yds or 0) .. " - " .. (info.theirs.yds or 0), 12, 82, "cream")
    txt("TURNOVERS " .. (info.mine.to or 0) .. " - " .. (info.theirs.to or 0), 12, 92, "cream")
    txt("FIRST DOWNS " .. (info.mine.fd or 0) .. " - " .. (info.theirs.fd or 0), 12, 102, "cream")
    for i, line in ipairs(info.stars) do
      txt(line[1], 12, 98 + i * 21, "sun")
      txt(line[2], 12, 107 + i * 21, "white")
    end
    retro.rect(168, 28, 1, 180, "steel")
    if info.numbers then
      txt("THE NUMBERS", 244, 30, "sun", "center")
      txt(T[C.team].abbr, 216, 46, "silver", "right")
      txt(T[info.opp].abbr, 272, 46, "silver")
      for i, r in ipairs(info.numbers) do
        local y = 46 + i * 13
        txt(r[1], 244, y, "slate", "center")
        txt(r[2], 196, y, r[2] > r[3] and "sun" or "cream", "right")
        txt(r[3], 292, y, r[3] > r[2] and "sun" or "cream")
      end
    else
      txt("AROUND THE LEAGUE", 244, 30, "sun", "center")
      gui.drawList(self.list, 174, 46, 136, 12, function(e, x, y)
        txt(e[1], x + 4, y, e[5] and "white" or "silver")
        txt(e[2], x + 40, y, "white", "right")
        txt(e[3], x + 74, y, e[5] and "white" or "silver")
        txt(e[4], x + 110, y, "white", "right")
      end)
    end
    if info.note then
      retro.rect(0, 196, retro.W, 14, "black", 0.5)
      txt(info.note, retro.W / 2, 199, "sun", "center")
    end
    gui.hints({ { "A", "CONTINUE" } })
  end
  return gui.push(s)
end

-- Books the player's game, plays out the rest of the week and moves the calendar on.
local function finish(gm, home, index, res, mine, theirs)
  local playoff = C.phase == "post"
  local title = playoff and K.ROUNDS[C.post.round] or "WEEK " .. C.week .. " FINAL"
  local opp = home and gm.a or gm.h
  local week, year, round = C.week, C.year, playoff and C.post.round or nil
  local myPct, oppPct = L.pct(C.teams[C.team]), L.pct(C.teams[opp])
  if not gm.hs then
    K.book(C, gm, res, D.side(L, C, gm.h), D.side(L, C, gm.a), L.gameRng(C, C.week, index), playoff)
  end
  K.simRest(C)
  local scores, others = {}, {}
  for _, g2 in ipairs(K.games(C)) do
    scores[#scores + 1] = { T[g2.a].abbr, g2.as, T[g2.h].abbr, g2.hs, g2 == gm }
    if g2 ~= gm then others[#others + 1] = T[g2.a].abbr .. " " .. g2.as .. " " .. T[g2.h].abbr .. " " .. g2.hs end
  end
  local info = {
    title = title, opp = opp, my = home and gm.hs or gm.as, their = home and gm.as or gm.hs, ot = gm.ot,
    mine = mine, theirs = theirs, stars = stars(res.box, C.team), scores = scores,
  }
  -- The player of the game goes in the news, and on his own record.
  local star = res.star and C.players[res.star]
  if star then
    star.pg = (star.pg or 0) + 1
    if star.team == C.team then L.news(C, star.name .. " WAS THE PLAYER OF THE GAME AGAINST " .. T[opp].city .. ".") end
  end
  local final = playoff and C.post.round == 4
  local record = L.record(C.teams[C.team])
  K.endWeek(C)
  local tr = gm.trophy
  if final then
    info.champion = info.my > info.their
    info.note = info.champion and "YOU ARE THE CHAMPIONS!" or "SO CLOSE. THE TITLE SLIPS AWAY."
  elseif playoff and info.my < info.their then
    info.note = "THE SEASON ENDS HERE."
  elseif C.phase == "post" and not playoff then
    info.note = K.inPlayoffs(C, C.team) and "YOU ARE IN THE PLAYOFFS!" or "NO PLAYOFFS THIS YEAR."
  elseif tr then
    local name = T.TROPHIES[tr.k].name
    info.note = tr.to == C.team and name .. (tr.moved and " COMES HOME!" or " STAYS WITH YOU.") or name .. (tr.moved and " IS LOST." or " STAYS AWAY.")
  end
  -- A game worth a headline gets a front page, shown after the final card and kept in the museum.
  local b = star and res.box[star.id] or {}
  local page = Paper.write({
    tid = C.team, opp = opp, my = info.my, their = info.their, home = home, ot = gm.ot, week = week, year = year,
    playoff = playoff and K.ROUNDS[round] or nil, final = final, nextRound = round and K.ROUNDS[round + 1] or nil,
    trophy = tr and { name = T.TROPHIES[tr.k].name, moved = tr.moved, mine = tr.to == C.team, k = tr.k } or nil,
    star = star and { name = star.name, lines = M.lines(b) } or nil, starMine = star and star.team == C.team,
    big = (b.py or 0) >= 300 or (b.ry or 0) >= 150 or (b.cy or 0) >= 150 or (b.pt or 0) + (b.rt or 0) + (b.ct or 0) >= 4 or (b.sk or 0) >= 3 or (b.it or 0) >= 2,
    mine = mine, theirs = theirs, record = record, myPct = myPct, oppPct = oppPct, others = others,
    clinch = C.phase == "post" and not playoff and K.inPlayoffs(C, C.team),
  })
  if page then
    Paper.file(C, page)
    info.after = function() Paper.show(page) end
  end
  K.save(C)
  gui.pop()
  O.postgame(info)
end

-- The day's conditions at the home club's ground: the same for a given week of a given career every time.
function O.conditions(gm)
  local t = C.teams[gm.h]
  local g = love.math.newRandomGenerator(C.seed + C.year * 977 + C.week * 31 + gm.h)
  local roll, night = g:random(), g:random() < 0.3 or C.phase == "post"
  local ground = T[gm.h].ground
  local roof = ground == "dome"
  local weather = "clear"
  if not roof then
    -- A heavy pitch is one where it rains a lot, a frozen field one where the snow comes early, and it
    -- seldom rains on a furnace.
    local snow = ground == "frost" and (C.phase ~= "reg" or C.week >= 8) and 0.3 or ((C.phase == "reg" and C.week >= 11) and 0.09 or 0)
    local rain = ground == "mud" and 0.42 or (ground == "heat" and 0.1 or 0.22)
    if roll < snow then weather = "snow" elseif roll < rain then weather = "rain" end
  end
  local att = K.gate(C, gm.h)
  -- Old enemies fill the ground.
  local tr = O.trophy(gm)
  if tr then att = min(K.capacity(t), floor(att * (1.05 + tr.heat / 400))) end
  -- The wind: none under a roof, a breeze most days, a blow in bad weather, and always a blow in a wind tunnel.
  local wind = { x = 0, y = 0 }
  if not roof then
    local mph = g:random() * 12 + (weather ~= "clear" and 4 + g:random() * 6 or 0) + (ground == "wind" and 9 or 0)
    local ang = g:random() * math.pi * 2
    wind = { x = math.cos(ang) * mph, y = math.sin(ang) * mph }
  end
  local kick = ground == "altitude" and 1.08 or 1
  if weather == "snow" then kick = kick * (ground == "frost" and 0.9 or 0.95) end
  -- The home club's titles hang over the wall, and at the coach's own ground so do the names of its greats.
  local banners, greats = {}, {}
  for _, e in ipairs(C.hist.past or {}) do
    if e.champ == gm.h then banners[#banners + 1] = e.year end
  end
  for _, e in ipairs(C.hist.seasons) do
    if e.champ == gm.h then banners[#banners + 1] = e.year end
  end
  if gm.h == C.team then
    for _, e in ipairs(C.hist.museum) do
      if e.kind == "jersey" then greats[#greats + 1] = e.name:match("(%S+)$") or e.name end
    end
  end
  return {
    tier = t.fac.stadium, fill = att / K.capacity(t), weather = weather, night = night, logo = gm.h, wind = wind,
    ground = ground, kick = kick, banners = banners, greats = greats, colors = { T[gm.h].jersey, T[gm.h].helmet },
  }
end

-- What the day's ground does, in a line for the screens before a game: "THIN AIR: KICKS CARRY FURTHER."
function O.groundLine(tid)
  local gr = T.GROUND[T[tid].ground]
  return gr and gr.name .. ": " .. gr.note:upper() or nil
end

-- The trophy a game is played for, or nil: { k, name, holder, heat }.
function O.trophy(gm)
  local k = T.trophyFor(gm.h, gm.a)
  if not k then return nil end
  local r = K.rivalry(C, gm.h)
  return { k = k, name = T.TROPHIES[k].name, holder = r.holder, heat = r.heat }
end

local function play(gm, home, index)
  local opp = home and gm.a or gm.h
  local key = K.matchKey(C.slot)
  local resume
  if save.exists(key) then
    local r = save.load(key)
    if r.week == C.week and r.opp == opp then resume = r end
  end
  local diff = M.level(C.di, C.dyn)
  if C.focus == 4 then diff.opp = diff.opp - 0.02 end
  if C.assist then diff.err = diff.err * 0.75 end
  -- The same level seen from the other side, for the plays where the opponent has the ball.
  local ddiff = M.defLevel(C.di, C.dyn)
  if C.focus == 4 then ddiff.tackle = ddiff.tackle + 0.02 end
  local scene = O.conditions(gm)
  F.setScene(scene)
  -- A wet or frozen ball is harder to throw straight.
  if scene.weather ~= "clear" then diff.err, ddiff.err = diff.err * 1.15, ddiff.err * 1.15 end
  K.save(C)
  -- The two emblems face each other first; then a whistle and a sweep of the club colours take the screen from
  -- the office to the field and back.
  O.versus(gm, scene, function() app.wipe(function() gui.pop() gui.push(M.begin({
    C = C, me = C.team, opp = opp, home = home, playoff = C.phase == "post", qlen = K.qlen(C), diff = diff, ddiff = ddiff, key = key,
    week = C.week, resume = resume, seed = C.seed + C.year * 100 + C.week, trophy = O.trophy(gm),
    done = function(r)
      app.wipe(function()
        gui.pop()
        local res = { hs = home and r.me or r.opp, as = home and r.opp or r.me, box = r.box, ot = r.ot, star = r.star }
        finish(gm, home, index, res, r.mine, r.theirs)
      end)
    end,
  })) end) end)
end

-- The card before kickoff: the visitors' emblem and the home club's face to face, their records and the day.
-- It moves on by itself after a few seconds, or at once on A.
function O.versus(gm, scene, go)
  local a, b = gm.a, gm.h
  local s = { t = 0 }
  local function leave()
    if s.left then return end
    s.left = true
    go()
  end
  function s:update(dt)
    self.t = self.t + dt
    if not self.hit and self.t > 0.4 then
      self.hit = true
      sfx.play("drum")
      fx.shake(3)
    end
    if self.t > 5 then leave() end
  end
  function s:action(k)
    if k == "a" and self.t > 0.5 then
      sfx.play("select")
      leave()
    end
  end
  local trophy = O.trophy(gm)
  local function side(tid, cx, k, label)
    local t = T[tid]
    gui.logo(tid, cx - 48, 54, 96)
    txt(label, cx, 44, "silver", "center")
    txt(t.city, cx, 154, "white", "center")
    local scale = math.min(0.8, (trophy and 122 or 132) / retro.displayWidth("gridiron_head", t.name))
    skin.head(t.name, cx, 163, { align = "center", c = "sun", s = scale })
    txt(gm.lines and gm.lines[tid] or L.record(C.teams[tid]), cx, 178, "cream", "center")
    txt(T.identity(tid), cx, 187, "white", "center")
  end
  function s:draw()
    local t = self.t
    local lg = love.graphics
    local k = 1 - math.exp(-t * 7)
    retro.rect(0, 0, retro.W, retro.H, "black")
    retro.color(retro.mix(O.accent(a), "night", 0.45))
    lg.polygon("fill", 0, 0, 178, 0, 142, retro.H, 0, retro.H)
    retro.color(retro.mix(O.accent(b), "night", 0.45))
    lg.polygon("fill", 178, 0, retro.W, 0, retro.W, retro.H, 142, retro.H)
    for i = 0, 7 do skin.plate(-60 + i * 56 + (t * 6) % 56, 0, 16, retro.H, "white", 0.03) end
    retro.color("black")
    lg.polygon("fill", 173, 0, 183, 0, 147, retro.H, 137, retro.H)
    retro.color("sun")
    lg.polygon("fill", 177, 0, 179, 0, 143, retro.H, 141, retro.H)
    -- Each side comes in from its own edge of the screen.
    lg.push()
    lg.translate(math.floor((k - 1) * 170), 0)
    side(a, 72, k, "VISITORS")
    lg.pop()
    lg.push()
    lg.translate(math.floor((1 - k) * 170), 0)
    side(b, retro.W - 72, k, "HOME")
    lg.pop()
    gui.logo(gui.LEAGUE, retro.W / 2 - 16, 4, 32)
    if t > 0.4 then
      local pop = 1 + math.exp(-(t - 0.4) * 10) * 0.6
      skin.plate(132, 88, 50, 34, "black", 0.85)
      skin.plate(132, 88, 50, 2, "sun")
      skin.plate(132, 120, 50, 2, "sun")
      skin.big("VS", retro.W / 2, 104 - 14 * pop, { align = "center", c = "sun", s = pop })
    end
    if trophy and t > 0.7 then
      -- What they are playing for stands between them.
      local drop = math.exp(-(t - 0.7) * 9) * 30
      require("gridiron.honours").trophy(trophy.k, retro.W / 2 - 24, 126 - drop, true)
      txt(trophy.name, retro.W / 2, 36, "sun", "center")
    end
    retro.rect(0, 196, retro.W, 22, "black", 0.72)
    txt((gm.label or O.when()) .. "   " .. T[gm.h].stadium, retro.W / 2, 199, "sun", "center")
    local sky = scene.weather == "rain" and "RAIN" or (scene.weather == "snow" and "SNOW" or "DRY")
    local mph = require("gridiron.kick").windSpeed(scene.wind)
    txt("CROWD " .. K.gate(C, gm.h) .. "   " .. sky .. (scene.night and "   NIGHT GAME" or "") .. (mph >= 6 and "   WIND " .. mph or ""), retro.W / 2, 208, "silver", "center")
    gui.hints({ { "A", "KICK OFF" } })
  end
  return gui.push(s)
end

-- An exhibition: one game between any two clubs, outside every career. The clubs are the ones a new league
-- starts with, the same each time, and nothing about the game is kept but the choices made here.
function O.exhibition()
  local X = K.new({ seed = 20270911, coach = "COACH", team = 1 })
  X.dynOn = false
  C = X
  local set = save.exists("gridiron_exhibition") and save.load("gridiron_exhibition") or {}
  local e = {
    me = set.me or 1, opp = set.opp or 17, home = set.home ~= false, di = set.di or 2, qi = set.qi or 2,
    defend = set.defend or false, sky = set.sky or 1,
  }
  local units = {}
  local function unit(tid)
    units[tid] = units[tid] or L.units(X, tid)
    return units[tid]
  end
  local SKY = { "AS IT COMES", "DRY", "RAIN", "SNOW" }
  local rows = {
    { "YOUR CLUB", function() return T[e.me].city .. " " .. T[e.me].name end, function(d) e.me = (e.me - 1 + d) % 32 + 1 end, true },
    { "OPPONENT", function() return T[e.opp].city .. " " .. T[e.opp].name end, function(d) e.opp = (e.opp - 1 + d) % 32 + 1 end, true },
    { "GROUND", function() return (e.home and "HOME, " or "AWAY, ") .. T[e.home and e.me or e.opp].stadium end, function() e.home = not e.home end },
    { "LEVEL", function() return M.DIFFS[e.di].name end, function(d) e.di = (e.di - 1 + d) % #M.DIFFS + 1 end },
    { "QUARTERS", function() return K.QUARTERS[e.qi] / 60 .. (K.QUARTERS[e.qi] == 60 and " MINUTE" or " MINUTES") end,
      function(d) e.qi = (e.qi - 1 + d) % #K.QUARTERS + 1 end },
    { "ON DEFENCE", function() return e.defend and "PLAY A DEFENDER" or "CALL AND WATCH" end, function() e.defend = not e.defend end },
    { "WEATHER", function() return SKY[e.sky] end, function(d) e.sky = (e.sky - 1 + d) % #SKY + 1 end },
    { "KICK OFF" },
  }
  local s = { sel = 1 }
  local function kickOff()
    if e.me == e.opp then return gui.message("EXHIBITION", "A club cannot play itself. Pick another opponent.", nil, "coral") end
    save.store("gridiron_exhibition", e)
    X.team, X.di, X.qi, X.defend, X.assist = e.me, e.di, e.qi, e.defend, true
    -- A new day each time, so the weather, the wind and the bounces are not the same game twice.
    X.seed, X.week = os.time() % 100000000, love.math.random(1, L.WEEKS)
    dress()
    local gm = { h = e.home and e.me or e.opp, a = e.home and e.opp or e.me, label = "EXHIBITION", lines = {} }
    for _, tid in ipairs({ e.me, e.opp }) do
      gm.lines[tid] = "OFF " .. floor(unit(tid).off + 0.5) .. "  DEF " .. floor(unit(tid).def + 0.5)
    end
    local diff, ddiff = M.level(e.di, 0), M.defLevel(e.di, 0)
    diff.err = diff.err * 0.75
    local scene = O.conditions(gm)
    if e.sky > 1 and scene.ground ~= "dome" then
      scene.weather = ({ "clear", "clear", "rain", "snow" })[e.sky]
      scene.kick = (scene.ground == "altitude" and 1.08 or 1) * (scene.weather == "snow" and (scene.ground == "frost" and 0.9 or 0.95) or 1)
    end
    F.setScene(scene)
    if scene.weather ~= "clear" then diff.err, ddiff.err = diff.err * 1.15, ddiff.err * 1.15 end
    O.versus(gm, scene, function() app.wipe(function() gui.pop() gui.push(M.begin({
      C = X, me = e.me, opp = e.opp, home = e.home, qlen = K.QUARTERS[e.qi], diff = diff, ddiff = ddiff, seed = X.seed, trophy = O.trophy(gm),
      done = function(r)
        app.wipe(function()
          gui.pop()
          O.postgame({
            title = "EXHIBITION FINAL", opp = e.opp, my = r.me, their = r.opp, ot = r.ot, mine = r.mine, theirs = r.theirs,
            stars = stars(r.box, e.me), scores = {},
            numbers = {
              { "PASSING", r.mine.pyd or 0, r.theirs.pyd or 0 }, { "RUNNING", r.mine.ryd or 0, r.theirs.ryd or 0 },
              { "FIRST DOWNS", r.mine.fd or 0, r.theirs.fd or 0 }, { "PLAYS", r.mine.plays or 0, r.theirs.plays or 0 },
              { "TAKEAWAYS", r.theirs.to or 0, r.mine.to or 0 },
            },
          })
        end)
      end,
    })) end) end)
  end
  function s:action(a)
    local row = rows[self.sel]
    if a == "up" or a == "down" then
      self.sel = (self.sel - 1 + (a == "up" and -1 or 1)) % #rows + 1
      sfx.play("move")
    elseif (a == "left" or a == "right") and row[3] then
      row[3](a == "left" and -1 or 1)
      sfx.play("move")
    elseif (a == "l" or a == "r") and row[4] then
      -- L and R step a whole division at a time through the clubs.
      row[3](a == "l" and -4 or 4)
      sfx.play("move")
    elseif a == "a" then
      if row[3] then
        row[3](1)
        return sfx.play("move")
      end
      sfx.play("select")
      kickOff()
    elseif a == "x" then
      sfx.play("select")
      kickOff()
    elseif a == "y" then
      repeat e.opp = love.math.random(1, 32) until e.opp ~= e.me
      sfx.play("move")
    elseif a == "b" then
      sfx.play("back")
      gui.pop()
    end
  end
  function s:draw()
    gui.frame("EXHIBITION", "ONE GAME, ANY TWO CLUBS", O.accent(e.me))
    local function club(tid, cx, label)
      gui.logo(tid, cx - 24, 30, 48)
      txt(label, cx < 160 and cx - 32 or cx + 32, 50, "slate", cx < 160 and "right" or "left")
      txt(T[tid].abbr .. "  OFF " .. floor(unit(tid).off + 0.5) .. "  DEF " .. floor(unit(tid).def + 0.5), cx, 80, "cream", "center")
      txt(T.identity(tid), cx < 160 and 80 or 240, 90, "sun", "center")
    end
    club(e.me, 84, "YOU")
    club(e.opp, retro.W - 84, "THEM")
    skin.head("VS", retro.W / 2, 46, { align = "center", c = "sun" })
    for i, r in ipairs(rows) do
      local y = 104 + (i - 1) * 12
      local on = i == self.sel
      if on then
        skin.plate(10, y - 2, 300, 11, skin.colors[1])
        skin.plate(10, y - 2, 2, 11, skin.colors[2])
      end
      if r[2] then
        txt(r[1], 18, y, on and "white" or "slate")
        txt((on and "< " or "") .. r[2]() .. (on and " >" or ""), 304, y, on and "white" or "cream", "right")
      else
        txt(r[1], retro.W / 2, y, on and "white" or "sun", "center")
      end
    end
    gui.hints({ { "D-PAD", "CHANGE" }, { "X", "KICK OFF" }, { "Y", "ANY OPPONENT" }, { "B", "BACK" } })
  end
  return gui.push(s)
end

-- The practice field: one drill at a time against a sparring side, with no clock, no score and no flags. Every
-- repetition starts from the same spot, and B in a huddle or on a result comes back here.
local DRILLS = {
  { "OFFENCE", "offence", nil, "Any play in the book from your own 30. Every snap is first and ten: throw, catch and run until it feels right." },
  { "DEFENCE: ANY PLAY", "defence", nil, "They snap it from their 30 and you play a defender: hit, dive, switch, swat and intercept." },
  { "DEFENCE: RUNS", "defence", "run", "They hand it off every time. Fight off the block, close on the runner and bring him down." },
  { "DEFENCE: PASSES", "defence", "pass", "They throw every time. Get under the ball and catch it, swat it or dive at it." },
  { "FIELD GOALS", "fg", nil, "Kicks of 30, 40 and 50 yards in turn, in today's wind." },
  { "PUNTS", "punt", nil, "Punts from your own 35: aim for the corner and keep it out of the end zone." },
  { "KICK RETURNS", "return", nil, "Field the kickoff and run it back behind your wall." },
}

function O.practice()
  local X = K.new({ seed = 20270911, coach = "COACH", team = 1 })
  X.dynOn = false
  C = X
  local set = save.exists("gridiron_practice") and save.load("gridiron_practice") or {}
  local e = { me = set.me or 1, drill = math.min(set.drill or 1, #DRILLS), di = set.di or 2 }
  local rows = {
    { "YOUR CLUB", function() return T[e.me].city .. " " .. T[e.me].name end, function(d) e.me = (e.me - 1 + d) % 32 + 1 end, true },
    { "DRILL", function() return DRILLS[e.drill][1] end, function(d) e.drill = (e.drill - 1 + d) % #DRILLS + 1 end },
    { "LEVEL", function() return M.DIFFS[e.di].name end, function(d) e.di = (e.di - 1 + d) % #M.DIFFS + 1 end },
    { "TAKE THE FIELD" },
  }
  local s = { sel = 2 }
  local function start()
    save.store("gridiron_practice", e)
    local opp = e.me % 32 + 1
    X.team, X.di, X.assist, X.defend = e.me, e.di, true, true
    X.seed, X.week = os.time() % 100000000, love.math.random(1, L.WEEKS)
    dress()
    local scene = O.conditions({ h = e.me, a = opp })
    scene.weather = "clear"
    F.setScene(scene)
    local d = DRILLS[e.drill]
    app.wipe(function()
      gui.push(M.begin({
        C = X, me = e.me, opp = opp, home = true, qlen = 60, diff = M.level(e.di, 0), ddiff = M.defLevel(e.di, 0),
        practice = d[2], they = d[3], title = d[1],
        done = function() app.wipe(function() gui.pop() end) end,
      }))
    end)
  end
  function s:resume()
    C = X
    dress()
  end
  function s:action(a)
    local row = rows[self.sel]
    if a == "up" or a == "down" then
      self.sel = (self.sel - 1 + (a == "up" and -1 or 1)) % #rows + 1
      sfx.play("move")
    elseif (a == "left" or a == "right") and row[3] then
      row[3](a == "left" and -1 or 1)
      sfx.play("move")
    elseif (a == "l" or a == "r") and row[4] then
      row[3](a == "l" and -4 or 4)
      sfx.play("move")
    elseif a == "a" and row[3] then
      row[3](1)
      sfx.play("move")
    elseif a == "a" or a == "x" then
      sfx.play("select")
      start()
    elseif a == "b" then
      sfx.play("back")
      gui.pop()
    end
  end
  function s:draw()
    gui.frame("PRACTICE", "NO CLOCK, NO SCORE", O.accent(e.me))
    gui.logo(e.me, retro.W / 2 - 24, 30, 48)
    skin.head(DRILLS[e.drill][1], retro.W / 2, 82, { align = "center", c = "sun" })
    for i, line in ipairs(retro.wrap(DRILLS[e.drill][4], 280)) do txt(line, retro.W / 2, 96 + i * 10, "cream", "center") end
    for i, r in ipairs(rows) do
      local y = 146 + (i - 1) * 13
      local on = i == self.sel
      if on then
        skin.plate(10, y - 2, 300, 11, skin.colors[1])
        skin.plate(10, y - 2, 2, 11, skin.colors[2])
      end
      if r[2] then
        txt(r[1], 18, y, on and "white" or "slate")
        txt((on and "< " or "") .. r[2]() .. (on and " >" or ""), 304, y, on and "white" or "cream", "right")
      else
        txt(r[1], retro.W / 2, y, on and "white" or "sun", "center")
      end
    end
    gui.hints({ { "D-PAD", "CHANGE" }, { "X", "TAKE THE FIELD" }, { "B", "BACK" } })
  end
  return gui.push(s)
end

-- Great Moments: the ladder, what each one asks for each medal, and the best medal won so far.
function O.moments()
  local X = K.new({ seed = 20270911, coach = "COACH", team = 1 })
  X.dynOn = false
  C = X
  local kept = save.exists("gridiron_moments") and save.load("gridiron_moments") or {}
  local best = kept.best or {}
  local by = {}
  for i = 1, 32 do by[T[i].abbr] = i end
  local s = { sel = math.min(kept.sel or 1, #Mm.LIST), t = 0 }
  local function result(mo, medal, r)
    local sc = { t = 0 }
    function sc:update(dt) self.t = self.t + dt end
    function sc:action(a)
      if (a == "a" or a == "b") and self.t > 0.6 then
        sfx.play("select")
        gui.pop()
      end
    end
    function sc:draw()
      gui.frame("GREAT MOMENTS", mo.name, O.accent(by[mo.me]))
      local drop = math.exp(-self.t * 7) * math.cos(self.t * 9) * 60
      skin.head(medal > 0 and Mm.MEDALS[medal] .. "!" or "NOT THIS TIME", retro.W / 2, 34 - drop, { align = "center", c = medal > 0 and "sun" or "coral" })
      for j = 1, 3 do
        local x = retro.W / 2 - 54 + (j - 1) * 42
        Honours.medal(medal >= j and j or 0, x, 64, true)
      end
      txt(T[by[mo.me]].abbr .. " " .. r.me .. "   " .. T[by[mo.opp]].abbr .. " " .. r.opp, retro.W / 2, 98, "white", "center")
      local rows = { { mo.goal, medal >= 1 }, { mo.silver[1], medal >= 2 }, { mo.gold[1], medal >= 3 } }
      for j, row in ipairs(rows) do
        local y = 104 + j * 18
        Honours.medal(row[2] and j or 0, 40, y - 2, false)
        txt(row[1]:upper(), 58, y, row[2] and "white" or "slate")
      end
      if medal > 0 and medal < 3 then txt("THERE IS A BETTER MEDAL TO BE HAD.", retro.W / 2, 184, "cream", "center") end
      if medal == 0 then txt("THE MOMENT IS STILL THERE. GO AGAIN.", retro.W / 2, 184, "cream", "center") end
      gui.hints({ { "A", "BACK TO THE LADDER" } })
    end
    return gui.push(sc)
  end
  local function start()
    local mo = Mm.LIST[s.sel]
    local me, opp = by[mo.me], by[mo.opp]
    kept.sel = s.sel
    save.store("gridiron_moments", kept)
    X.team, X.di, X.assist, X.defend = me, mo.level, true, mo.defend or false
    X.seed, X.week = 20270911 + s.sel, 12
    dress()
    local gm = { h = mo.home and me or opp, a = mo.home and opp or me }
    local scene = O.conditions(gm)
    scene.weather, scene.night, scene.fill = scene.ground == "dome" and "clear" or (mo.weather or "clear"), mo.night or false, 1
    scene.kick = (scene.ground == "altitude" and 1.08 or 1) * (scene.weather == "snow" and (scene.ground == "frost" and 0.9 or 0.95) or 1)
    F.setScene(scene)
    local diff, ddiff = M.level(mo.level, 0), M.defLevel(mo.level, 0)
    if scene.weather ~= "clear" then diff.err, ddiff.err = diff.err * 1.15, ddiff.err * 1.15 end
    app.wipe(function()
      gui.push(M.begin({
        C = X, me = me, opp = opp, home = mo.home, qlen = 120, diff = diff, ddiff = ddiff, seed = os.time() % 100000000,
        moment = mo.set, drive = mo.drive, quick = true, defend = mo.defend, title = mo.name, sub = mo.goal:upper(),
        done = function(r)
          app.wipe(function()
            gui.pop()
            local medal = Mm.medal(mo, r)
            if medal > (best[mo.id] or 0) then
              best[mo.id] = medal
              kept.best = best
              save.store("gridiron_moments", kept)
            end
            result(mo, medal, r)
          end)
        end,
      }))
    end)
  end
  function s:resume()
    C = X
    dress()
  end
  function s:update(dt) self.t = self.t + dt end
  function s:action(a)
    if a == "up" or a == "down" then
      self.sel = (self.sel - 1 + (a == "up" and -1 or 1)) % #Mm.LIST + 1
      sfx.play("move")
    elseif a == "a" then
      if not Mm.open(self.sel, best) then return sfx.play("error") end
      sfx.play("select")
      start()
    elseif a == "b" then
      sfx.play("back")
      gui.pop()
    end
  end
  function s:draw()
    local mo = Mm.LIST[self.sel]
    local me, opp = by[mo.me], by[mo.opp]
    local n = { 0, 0, 0 }
    for _, e in ipairs(Mm.LIST) do
      local b = best[e.id] or 0
      if b > 0 then n[b] = n[b] + 1 end
    end
    gui.frame("GREAT MOMENTS", nil, O.accent(me))
    -- The medal count so far, in the corner.
    for j = 3, 1, -1 do
      local mx = 222 + (3 - j) * 32
      Honours.medal(j, mx, 6, false)
      txt(n[j], mx + 14, 8, "white")
    end
    for i, e in ipairs(Mm.LIST) do
      local y = 28 + (i - 1) * 14.5
      local on = i == self.sel
      local open = Mm.open(i, best)
      if on then
        skin.plate(6, y - 2, 140, 13, skin.colors[1])
        skin.plate(6, y - 2, 2, 13, skin.colors[2])
      end
      Honours.medal(best[e.id] or 0, 10, y - 2, false, open and 1 or 0.4)
      txt(open and e.name or "LOCKED", 26, y, on and "white" or (open and "cream" or "slate"))
    end
    local x = 154
    retro.rect(x - 4, 28, 1, 176, "steel")
    if not Mm.open(self.sel, best) then
      txt("LOCKED", x, 30, "slate")
      for i, line in ipairs(retro.wrap("Win any medal in the moment before this one to open it.", 156)) do
        txt(line, x, 44 + (i - 1) * 9, "cream")
      end
    else
      gui.logo(me, x, 28, 32)
      gui.logo(opp, x + 124, 28, 32)
      txt("VS", x + 78, 40, "sun", "center")
      txt(T[me].abbr, x + 40, 34, "white")
      txt(T[opp].abbr, x + 116, 34, "white", "right")
      txt(M.DIFFS[mo.level].name .. (mo.defend and "  DEFENCE" or ""), x + 78, 52, "slate", "center")
      local y = 66
      for _, line in ipairs(retro.wrap(mo.text, 158)) do
        txt(line, x, y, "cream")
        y = y + 9
      end
      y = math.max(y + 4, 132)
      local b = best[mo.id] or 0
      for j, row in ipairs({ mo.goal, mo.silver[1], mo.gold[1] }) do
        Honours.medal(b >= j and j or 0, x, y - 2, false)
        for k, line in ipairs(retro.wrap(row, 140)) do
          txt(line, x + 16, y, b >= j and "white" or "silver")
          y = y + 9
        end
        y = y + 6
      end
    end
    gui.hints({ { "A", "PLAY IT" }, { "B", "BACK" } })
  end
  return gui.push(s)
end

local function simulate(gm, home, index)
  local res = K.simGame(C, gm, index, C.phase == "post")
  finish(gm, home, index, res, res.stat[home and 1 or 2], res.stat[home and 2 or 1])
end

local function keyMen(tid)
  local lu = L.lineup(C, tid)
  local out = {}
  for _, e in ipairs({ { "QB", 1 }, { "RB", 1 }, { "WR", 1 }, { "DL", 1 }, { "LB", 1 }, { "CB", 1 } }) do
    local p = lu[e[1]][e[2]]
    if p then out[#out + 1] = p end
  end
  return out
end

function O.pregame()
  local gm, home, index = K.myGame(C)
  local opp = home and gm.a or gm.h
  local mine, theirs = L.units(C, C.team), L.units(C, opp)
  local menA, menB = keyMen(C.team), keyMen(opp)
  local resume = save.exists(K.matchKey(C.slot))
  local scene = O.conditions(gm)
  local sky = (scene.weather == "rain" and "RAIN" or (scene.weather == "snow" and "SNOW" or "DRY")) .. (scene.night and ", UNDER LIGHTS" or "")
  local mph = require("gridiron.kick").windSpeed(scene.wind)
  if mph >= 6 then sky = sky .. "   WIND " .. mph end
  local s = {}
  function s:action(a)
    if back(a) then return end
    if a == "a" then
      sfx.play("select")
      play(gm, home, index)
    elseif a == "x" then
      gui.confirm("Let the game play out without you? The result stands.", function() simulate(gm, home, index) end, "SIMULATE")
    elseif a == "y" then
      O.scout(opp)
    end
  end
  function s:draw()
    O.frame("GAME DAY")
    local att = K.gate(C, gm.h)
    txt((home and "HOME" or "AWAY") .. " AT " .. T[gm.h].stadium, retro.W / 2, 28, "sun", "center")
    txt("CROWD " .. att .. "   " .. sky, retro.W / 2, 38, scene.weather == "clear" and "slate" or "ice", "center")
    for side = 1, 2 do
      local tid = side == 1 and C.team or opp
      local u = side == 1 and mine or theirs
      local x = side == 1 and 8 or 166
      retro.rect(x, 50, 146, 20, O.accent(tid))
      gui.logo(tid, x + 2, 52, true)
      txt(T[tid].city, x + 22, 52, "white")
      txt(T[tid].name, x + 22, 61, "white")
      txt(L.record(C.teams[tid]), x + 141, 56, "white", "right")
      txt("OFFENCE", x + 4, 76, "silver")
      gui.rating(x + 60, 76, u.off, 56)
      txt("DEFENCE", x + 4, 87, "silver")
      gui.rating(x + 60, 87, u.def, 56)
      txt("PASSING", x + 4, 98, "slate")
      gui.rating(x + 60, 98, u.pass, 56)
      txt("RUNNING", x + 4, 109, "slate")
      gui.rating(x + 60, 109, u.run, 56)
      for i, p in ipairs(side == 1 and menA or menB) do
        local y = 114 + i * 10
        txt(p.pos, x + 4, y, "sun")
        txt(P.short(p), x + 24, y, "cream")
        txt(P.overall(p), x + 141, y, gui.ratingColor(P.overall(p)), "right")
      end
    end
    txt("VS", retro.W / 2, 56, "sun", "center")
    local gl = O.groundLine(gm.h)
    if gl then txt(gl, retro.W / 2, 185, "sky", "center") end
    txt(C.focus == 4 and "FILM STUDY: THEIR OFFENCE LOSES A STEP." or K.FOCUS[C.focus].name .. " THIS WEEK", retro.W / 2, 195, "slate", "center")
    txt(M.DIFFS[C.di].name .. "  " .. K.qlen(C) / 60 .. " MINUTE QUARTERS", retro.W / 2, 204, "slate", "center")
    gui.hints({ { "A", resume and "RESUME" or "PLAY" }, { "X", "SIMULATE" }, { "Y", "SCOUT" }, { "B", "BACK" } })
  end
  return gui.push(s)
end

-- A playoff round the player's club is not in.
local function simRound()
  local round = C.post.round
  K.simRest(C)
  local lines = {}
  for _, g2 in ipairs(K.games(C)) do
    lines[#lines + 1] = T[g2.a].abbr .. " " .. g2.as .. "  AT  " .. T[g2.h].abbr .. " " .. g2.hs
  end
  K.endWeek(C)
  K.save(C)
  gui.message(K.ROUNDS[round], lines)
end

-- ---------------------------------------------------------------- the hub

-- This week's story, if there is one. It stays on the career until it is answered, so quitting cannot dodge it.
function O.event()
  if C.phase == "off" and not C.off then return end
  C.event = C.event or E.pick(C)
  local inst = C.event
  if not inst then return end
  local opts = {}
  for i, c in ipairs(inst.choices) do
    opts[i] = { c.label, function()
      local lines = E.resolve(C, inst, i)
      C.event = nil
      K.save(C)
      gui.pop()
      gui.message(inst.title, lines)
    end, c.note }
  end
  sfx.play("card")
  gui.choose(inst.title, opts, { text = inst.text, must = true, keep = true, width = 296, notes = true })
end

function O.hub()
  local s = {}
  local function build()
    local items = {}
    local function add(label, fn, note)
      items[#items + 1] = { label = label, fn = fn, note = note }
    end
    if C.phase == "off" then
      add(O.stageName(), function() O.offseason() end, "The next step of the offseason.")
    elseif K.myGame(C) then
      local gm, home = K.myGame(C)
      local opp = home and gm.a or gm.h
      add((home and "PLAY VS " or "PLAY AT ") .. T[opp].abbr, function() O.pregame() end, T[opp].city .. " " .. T[opp].name .. " (" .. L.record(C.teams[opp]) .. ")")
      add("AUTO PREPARE", function() O.autoPrepare() end, "Set the lineup, pick the week's training and fill any gaps.")
    else
      add("SIMULATE " .. K.ROUNDS[C.post.round], simRound, "Your season is over. Watch the rest of the playoffs.")
    end
    add("ROSTER", function() O.roster(C.team) end, "Every player, his ratings and his contract.")
    add("DEPTH CHART", function() O.depth() end, "Who starts and who waits.")
    add("TRAINING", function() O.training() end, "What the team works on this week.")
    if C.phase ~= "off" and K.myGame(C) then
      add("SCOUT OPPONENT", function()
        local gm, home = K.myGame(C)
        O.scout(home and gm.a or gm.h)
      end, "Strengths, weaknesses and the men to watch.")
    end
    add("STANDINGS", function() O.standings() end, "Divisions and the playoff race.")
    add("SCHEDULE", function() O.schedule() end, "Your games and every score.")
    if C.post then add("PLAYOFFS", function() O.bracket() end, "The road to the Grand Final.") end
    add("LEAGUE LEADERS", function() O.leaders() end, "The best numbers in the league.")
    add("FREE AGENTS", function() O.freeAgents() end, "Players without a club.")
    add("TRADES", function() O.trades() end, "Swap players with another club.")
    add("FINANCES", function() O.finances() end, "Income, costs and ticket prices.")
    add("FACILITIES", function() O.facilities() end, "Build up the stadium and the club.")
    add("PLAYBOOK", function() O.playbook() end, "Pick the plays you carry on game day.")
    add("NEWS", function() O.news() end, "What has happened lately.")
    add("MUSEUM", function() O.museum() end, "Trophies, records and retired greats.")
    add("SETTINGS", function() O.settings() end, "Quarter length, level and assists.")
    add("SAVE AND QUIT", function()
      K.save(C)
      app.title()
    end, "Your career is saved every week.")
    local sel = s.list and s.list.sel or 1
    s.list = gui.list(items, 14)
    s.list.sel = C.phase == s.phase and sel or 1
    s.phase = C.phase
  end
  function s:enter() build() end
  function s:resume()
    build()
    O.event()
  end
  function s:action(a)
    if gui.move(self.list, a) then return end
    if a == "a" then
      sfx.play("select")
      gui.selected(self.list).fn()
    end
  end
  function s:draw()
    O.frame("THE OFFICE")
    gui.drawList(self.list, 6, 30, 146, 13, function(e, x, y, on)
      txt(e.label, x + 5, y, on and "white" or "silver")
    end)
    local t = C.teams[C.team]
    local x = 164
    retro.rect(x, 28, 150, 36, O.accent())
    retro.rect(x, 62, 150, 2, "black", 0.3)
    gui.logo(C.team, x + 2, 30)
    txt(T[C.team].city, x + 40, 33, "white")
    txt(T[C.team].name, x + 40, 43, "white")
    txt(C.year, x + 145, 53, "cream", "right")
    txt("COACH " .. C.coach, x + 2, 69, "cream")
    txt(L.record(t) .. "  " .. (O.place(C.team) or ""), x + 2, 80, "white")
    txt("CAP ROOM", x + 2, 94, "silver")
    txt(gui.cap(K.capRoom(C, C.team)), x + 145, 94, K.capRoom(C, C.team) < 0 and "red" or "white", "right")
    txt("CASH", x + 2, 104, "silver")
    txt(gui.cash(t.cash), x + 145, 104, t.cash < 0 and "red" or "white", "right")
    txt("FANS", x + 2, 114, "silver")
    gui.rating(x + 70, 114, t.fans, 50)
    local hurt = injured(C.team)
    txt("HURT", x + 2, 124, "silver")
    txt(hurt, x + 145, 124, hurt > 0 and "coral" or "white", "right")
    retro.rect(x, 135, 150, 1, "steel")
    local e = gui.selected(self.list)
    local y = 140
    for _, line in ipairs(retro.wrap(e.note or "", 148)) do
      txt(line, x + 2, y, "sun")
      y = y + 9
    end
    y = max(y + 3, 162)
    local n = C.news[1]
    if n then
      txt("LATEST", x + 2, y, "slate")
      for i, line in ipairs(retro.wrap(n.text, 148)) do
        if y + i * 9 < 208 then txt(line, x + 2, y + i * 9, "silver") end
      end
    end
    gui.hints({ { "A", "CHOOSE" }, { "L", "PAGE" }, { "R", "PAGE" } })
  end
  return gui.push(s)
end

-- ---------------------------------------------------------------- standings, schedule, playoffs

function O.standings()
  local s = { page = T[C.team].div }
  function s:action(a)
    if back(a) then return end
    if a == "left" or a == "l" then
      self.page = (self.page - 2) % 10 + 1
      sfx.play("move")
    elseif a == "right" or a == "r" then
      self.page = self.page % 10 + 1
      sfx.play("move")
    end
  end
  local function row(tid, y, i, seed)
    local t = C.teams[tid]
    local c = tid == C.team and "sun" or "white"
    if tid == C.team then retro.rect(6, y - 2, 308, 11, "wine", 0.6) end
    txt(seed or i, 10, y, "slate")
    txt(T[tid].abbr, 24, y, c)
    txt(T[tid].name, 50, y, c)
    txt(t.w, 150, y, c, "right")
    txt(t.l, 168, y, c, "right")
    txt(t.t, 186, y, c, "right")
    txt(string.format("%.3f", L.pct(t)), 224, y, "silver", "right")
    txt(t.pf, 254, y, "silver", "right")
    txt(t.pa, 282, y, "silver", "right")
    txt(t.strk > 0 and "W" .. t.strk or (t.strk < 0 and "L" .. -t.strk or "-"), 310, y, t.strk > 0 and "lime" or "coral", "right")
  end
  function s:draw()
    O.frame("STANDINGS")
    local div = self.page <= 8
    txt("< " .. (div and T.divName(self.page) or T.confs[self.page - 8] .. " CONFERENCE") .. " >", retro.W / 2, 28, "sun", "center")
    for _, h in ipairs({ { "W", 150 }, { "L", 168 }, { "T", 186 }, { "PCT", 224 }, { "PF", 254 }, { "PA", 282 }, { "STK", 310 } }) do
      txt(h[1], h[2], 40, "slate", "right")
    end
    gui.logo(gui.conf(div and (self.page <= 4 and 1 or 2) or self.page - 8), 8, 25, 16)
    if div then
      local order = L.division(C, self.page)
      for i, tid in ipairs(order) do row(tid, 40 + i * 13, i) end
      for i, tid in ipairs(order) do
        local x = 28 + (i - 1) * 72
        gui.logo(tid, x, 112, 48)
        txt(T[tid].abbr, x + 24, 163, tid == C.team and "sun" or "silver", "center")
      end
      txt("DIVISION WINNERS AND THE THREE BEST OTHERS", retro.W / 2, 180, "slate", "center")
      txt("IN EACH CONFERENCE REACH THE PLAYOFFS.", retro.W / 2, 190, "slate", "center")
    else
      local conf = self.page - 8
      local seeds = L.seeds(C, conf)
      local seedOf = {}
      for i, tid in ipairs(seeds) do seedOf[tid] = i end
      local order = {}
      for i, tid in ipairs(seeds) do order[i] = tid end
      for _, tid in ipairs(L.conference(C, conf)) do
        if not seedOf[tid] then order[#order + 1] = tid end
      end
      for i, tid in ipairs(order) do
        if i <= 15 then row(tid, 39 + i * 11, i, seedOf[tid] and "*" .. seedOf[tid] or i) end
      end
    end
    gui.hints({ { "L", "BACK" }, { "R", "NEXT" }, { "B", "CLOSE" } })
  end
  return gui.push(s)
end

local function weekScores(week)
  local lines = {}
  for _, gm in ipairs(C.sched[week]) do
    lines[#lines + 1] = gm.hs and string.format("%s %d  AT  %s %d", T[gm.a].abbr, gm.as, T[gm.h].abbr, gm.hs) or T[gm.a].abbr .. "  AT  " .. T[gm.h].abbr
  end
  local s = { overlay = true, list = gui.list(lines, 14) }
  function s:action(a)
    if gui.move(self.list, a) then return end
    if a == "a" or a == "b" then
      sfx.play("back")
      gui.pop()
    end
  end
  function s:draw()
    self.born = self.born or love.timer.getTime()
    retro.rect(0, 0, retro.W, retro.H, "black", 0.6)
    gui.boxBegin(60, 14, 200, 204, love.timer.getTime() - self.born)
    txt("WEEK " .. week, retro.W / 2, 21, "sun", "center")
    gui.drawList(self.list, 68, 34, 180, 13, function(e, x, y) txt(e, x + 90, y, "white", "center") end)
    gui.boxEnd()
  end
  return gui.push(s)
end

function O.schedule()
  local rows = {}
  for w = 1, L.WEEKS do
    local gm, home = L.gameOf(C, C.team, w)
    rows[#rows + 1] = { week = w, gm = gm, home = home }
  end
  local s = { list = gui.list(rows, 11) }
  s.list.sel = min(C.week, L.WEEKS)
  function s:action(a)
    if back(a) or gui.move(self.list, a) then return end
    if a == "a" then
      sfx.play("select")
      weekScores(gui.selected(self.list).week)
    end
  end
  function s:draw()
    O.frame("SCHEDULE")
    gui.drawList(self.list, 6, 30, 304, 17, function(e, x, y)
      local gm = e.gm
      local opp = e.home and gm.a or gm.h
      txt("WK " .. e.week, x + 4, y + 2, "slate")
      txt(e.home and "VS" or "AT", x + 40, y + 2, "silver")
      gui.logo(opp, x + 56, y - 3, 16)
      txt(T[opp].city .. " " .. T[opp].name, x + 76, y + 2, "white")
      if gm.hs then
        local my, their = e.home and gm.hs or gm.as, e.home and gm.as or gm.hs
        txt(my > their and "W" or (my < their and "L" or "T"), x + 236, y + 2, my > their and "lime" or (my < their and "coral" or "sun"))
        txt(my .. "-" .. their .. (gm.ot and " OT" or ""), x + 250, y + 2, "white")
      else
        txt(L.record(C.teams[opp]), x + 250, y + 2, "slate")
      end
    end)
    gui.hints({ { "A", "ALL SCORES" }, { "B", "CLOSE" } })
  end
  return gui.push(s)
end

function O.bracket()
  local po = C.post
  local s = { conf = T[C.team].conf }
  function s:action(a)
    if back(a) then return end
    if a == "left" or a == "right" or a == "l" or a == "r" then
      self.conf = 3 - self.conf
      sfx.play("move")
    end
  end
  function s:draw()
    O.frame("PLAYOFFS")
    txt("< " .. T.confs[self.conf] .. " CONFERENCE >", retro.W / 2, 28, "sun", "center")
    gui.logo(gui.conf(self.conf), 10, 24, 16)
    local alive = {}
    for _, sd in ipairs(po.alive[self.conf]) do alive[sd] = true end
    for i, tid in ipairs(po.seeds[self.conf]) do
      local y = 28 + i * 14
      local out = po.out[tid]
      local c = tid == C.team and "sun" or (alive[i] and "white" or "slate")
      txt(i, 12, y, "slate")
      gui.logo(tid, 22, y - 4, 16, (alive[i] or po.champ == tid) and 1 or 0.45)
      txt(T[tid].city .. " " .. T[tid].name, 42, y, c)
      txt(L.record(C.teams[tid]), 200, y, c)
      txt(po.champ == tid and "CHAMPIONS" or (out and "OUT: " .. K.ROUNDS[out] or (alive[i] and "ALIVE" or "")), 310, y, po.champ == tid and "lime" or (out and "coral" or "lime"), "right")
    end
    local y = 142
    if po.champ then
      gui.logo(gui.LEAGUE, retro.W / 2 - 56, y + 22, 32)
      gui.logo(po.champ, retro.W / 2 + 24, y + 22, 32)
      txt(T[po.champ].city .. " " .. T[po.champ].name .. " ARE CHAMPIONS", retro.W / 2, y, "lime", "center")
      txt(T[po.final.a].abbr .. " " .. po.final.as .. "   " .. T[po.final.h].abbr .. " " .. po.final.hs, retro.W / 2, y + 12, "white", "center")
    else
      txt(K.ROUNDS[po.round], retro.W / 2, y, "sun", "center")
      local n = 0
      for _, gm in ipairs(po.games) do
        if gm.final or gm.conf == self.conf then
          n = n + 1
          local line = gm.hs and string.format("%s %d  AT  %s %d", T[gm.a].abbr, gm.as, T[gm.h].abbr, gm.hs) or T[gm.a].abbr .. "  AT  " .. T[gm.h].abbr
          txt(line, retro.W / 2, y + n * 12, "white", "center")
        end
      end
    end
    gui.hints({ { "L", "OTHER SIDE" }, { "B", "CLOSE" } })
  end
  return gui.push(s)
end

local BOARDS = {
  { "py", "PASSING YARDS" }, { "pt", "PASSING TOUCHDOWNS" }, { "ry", "RUSHING YARDS" }, { "rt", "RUSHING TOUCHDOWNS" },
  { "rc", "CATCHES" }, { "cy", "RECEIVING YARDS" }, { "ct", "RECEIVING TOUCHDOWNS" }, { "tk", "TACKLES" }, { "sk", "SACKS" },
  { "it", "INTERCEPTIONS" }, { "fm", "FIELD GOALS" },
}
function O.leaders()
  local s = { page = 1 }
  local function load()
    s.rows = K.leaders(C, BOARDS[s.page][1], 12)
  end
  load()
  function s:action(a)
    if back(a) then return end
    if a == "left" or a == "l" then
      self.page = (self.page - 2) % #BOARDS + 1
    elseif a == "right" or a == "r" then
      self.page = self.page % #BOARDS + 1
    else
      return
    end
    sfx.play("move")
    load()
  end
  function s:draw()
    O.frame("LEAGUE LEADERS")
    local key = BOARDS[self.page][1]
    txt("< " .. BOARDS[self.page][2] .. " >", retro.W / 2, 28, "sun", "center")
    for i, p in ipairs(self.rows) do
      local y = 30 + i * 13
      local c = p.team == C.team and "sun" or "white"
      if p.team == C.team then retro.rect(6, y - 2, 308, 11, "wine", 0.6) end
      txt(i, 22, y, "slate", "right")
      txt(p.pos, 30, y, "silver")
      txt(p.name, 52, y, c)
      txt(T[p.team].abbr, 232, y, "silver")
      txt(p.st[key], 308, y, c, "right")
    end
    if #self.rows == 0 then txt("NO GAMES PLAYED YET", retro.W / 2, 100, "slate", "center") end
    gui.hints({ { "L", "BACK" }, { "R", "NEXT" }, { "B", "CLOSE" } })
  end
  return gui.push(s)
end

-- ---------------------------------------------------------------- scouting, training, news

function O.scout(tid)
  local mine, theirs = L.units(C, C.team), L.units(C, tid)
  local men = L.roster(C, tid)
  table.sort(men, L.byOverall)
  local notes = {}
  local function note(text) notes[#notes + 1] = text end
  -- What the club is known for comes first, then what the numbers say.
  local off, def = T.OFF[T[tid].off], T.DEF[T[tid].def]
  if off.tip then note(off.tip) end
  if def.tip then note(def.tip) end
  if not off.tip and theirs.pass - theirs.run > 4 then note("THEY LIVE BY THE PASS. THE DEEP CALL SLOWS THEM.") end
  if not off.tip and theirs.run - theirs.pass > 4 then note("THEY WANT TO RUN. RUN STOP ON EARLY DOWNS.") end
  if theirs.rush - mine.pblk > 5 then note("THEIR PASS RUSH BEATS YOUR LINE. THROW QUICKLY.") end
  if mine.pass - theirs.pdef > 5 then note("THEIR COVERAGE IS SOFT. GO DEEP.") end
  if mine.run - theirs.rdef > 5 then note("THEY CANNOT STOP THE RUN. POUND IT.") end
  if theirs.pdef - mine.pass > 5 then note("THEIR SECONDARY IS STRONG. RUN AND THROW SHORT.") end
  if #notes == 0 then note("AN EVEN MATCH. NO OBVIOUS WEAKNESS.") end
  local s = {}
  function s:action(a) back(a) end
  function s:draw()
    O.frame("SCOUTING")
    retro.rect(8, 28, 304, 17, O.accent(tid))
    gui.logo(tid, 10, 28, true)
    txt(T[tid].city .. " " .. T[tid].name .. "  " .. L.record(C.teams[tid]), 30, 33, "white")
    local rows = {
      { "PASSING", theirs.pass, "YOUR PASS DEFENCE", mine.pdef }, { "RUNNING", theirs.run, "YOUR RUN DEFENCE", mine.rdef },
      { "PASS DEFENCE", theirs.pdef, "YOUR PASSING", mine.pass }, { "RUN DEFENCE", theirs.rdef, "YOUR RUNNING", mine.run },
    }
    for i, r in ipairs(rows) do
      local y = 36 + i * 11
      txt(r[1], 10, y, "silver")
      gui.rating(84, y, r[2], 40)
      txt(r[3], 160, y, "slate")
      gui.rating(264, y, r[4], 26)
    end
    txt("KNOWN FOR", 10, 92, "sun")
    txt(T.identity(tid), 72, 92, "white")
    txt("MEN TO WATCH", 10, 104, "sun")
    for i = 1, min(4, #men) do
      local p = men[i]
      local y = 104 + i * 10
      txt(p.pos, 10, y, "silver")
      txt(p.name, 32, y, "white")
      txt(P.overall(p), 190, y, gui.ratingColor(P.overall(p)), "right")
      if p.inj > 0 then txt("HURT", 200, y, "coral") end
    end
    local y = 158
    for _, text in ipairs(notes) do
      for _, line in ipairs(retro.wrap(text, 300)) do
        if y < 208 then txt(line, 10, y, "cream") end
        y = y + 10
      end
    end
    gui.hints({ { "B", "CLOSE" } })
  end
  return gui.push(s)
end

function O.training()
  local s = { sel = C.focus }
  function s:action(a)
    if back(a) then return end
    if a == "up" or a == "down" then
      self.sel = (self.sel - 1 + (a == "up" and -1 or 1)) % #K.FOCUS + 1
      sfx.play("move")
    elseif a == "a" then
      C.focus = self.sel
      sfx.play("select")
    end
  end
  function s:draw()
    O.frame("TRAINING")
    txt("WHAT DOES THE TEAM WORK ON THIS WEEK?", 10, 30, "cream")
    for i, f in ipairs(K.FOCUS) do
      local y = 32 + i * 22
      local on = i == self.sel
      retro.rect(8, y - 3, 304, 20, on and "wine" or "steel", on and 1 or 0.4)
      txt(f.name, 14, y, on and "white" or "silver")
      txt(f.note, 14, y + 9, on and "cream" or "slate")
      if i == C.focus then txt("CHOSEN", 306, y, "lime", "right") end
    end
    local hurt = {}
    for _, p in ipairs(L.roster(C, C.team)) do
      if p.inj > 0 then hurt[#hurt + 1] = p end
    end
    txt(#hurt == 0 and "NOBODY IS HURT." or "ON THE TRAINER'S TABLE", 10, 148, "sun")
    for i, p in ipairs(hurt) do
      if i <= 5 then txt(p.pos .. " " .. p.name .. "  " .. p.inj .. (p.inj == 1 and " WEEK" or " WEEKS"), 10, 148 + i * 10, "coral") end
    end
    gui.hints({ { "A", "CHOOSE" }, { "B", "CLOSE" } })
  end
  return gui.push(s)
end

function O.news()
  local lines = {}
  for _, n in ipairs(C.news) do
    local wrapped = retro.wrap(n.text, 290)
    for i, line in ipairs(wrapped) do lines[#lines + 1] = { text = line, first = i == 1 } end
  end
  local s = { list = gui.list(lines, 15) }
  function s:action(a)
    if back(a) then return end
    gui.move(self.list, a)
  end
  function s:draw()
    O.frame("NEWS")
    gui.drawList(self.list, 6, 30, 304, 12, function(e, x, y)
      if e.first then retro.rect(x + 3, y + 2, 3, 3, "sun") end
      txt(e.text, x + 10, y, e.first and "white" or "silver")
    end)
    gui.hints({ { "B", "CLOSE" } })
  end
  return gui.push(s)
end

-- Entry points. slot is 1..3.
-- The whole game dresses in the coach's club: plates, headers and wipes take its two colours.
dress = function()
  local trim = T[C.team].helmet
  local main = O.accent()
  if trim == main or trim == "night" or trim == "black" or trim == "steel" or trim == "navy" then trim = "white" end
  skin.colors = { main, trim }
end

O.dress = dress

function O.open(career)
  C = career
  T.custom(C.club)
  dress()
  gui.reset()
  if C.fan then return O.fantasy() end
  O.hub()
  if C.phase ~= "off" and save.exists(K.matchKey(C.slot)) and K.myGame(C) then O.pregame() else O.event() end
end

require("gridiron.front")(O)

return O
