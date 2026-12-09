local retro = require("lib.retro")
local sfx = require("lib.sfx")
local gui = require("gridiron.gui")
local T = require("gridiron.teams")
local S = require("gridiron.sim")
local Honours = require("gridiron.honours")

-- The front page. After a game worth a headline the league's paper prints one: a title won or lost, a playoff
-- game, a trophy changing hands, a shut-out, a rout, a giant killed, a man with the game of his life.
-- Paper.write decides whether there is a story and returns the page (plain strings and numbers, so it can be kept
-- in the career's history); Paper.show puts a page on the screen.
local Paper = { KEEP = 12 }
local floor, min, max = math.floor, math.min, math.max

local function pick(list, n)
  return list[n % #list + 1]
end

-- x: { tid, opp, my, their, home, ot, week, year, playoff (the round's name or nil), final, nextRound, trophy
-- ({ name, moved, mine, k }), star ({ name, lines }), starMine, mine, theirs (the match's team totals), record,
-- oppPct, myPct, others (other scores as strings) }.
function Paper.write(x)
  local me, opp = T[x.tid], T[x.opp]
  local won, lost = x.my > x.their, x.my < x.their
  local margin = math.abs(x.my - x.their)
  local n = x.my * 7 + x.their * 3 + x.week
  local head, sub
  if x.final and won then
    head, sub = "CHAMPIONS!", me.city .. " TAKE THE GRAND FINAL FROM " .. opp.city
  elseif x.final then
    head, sub = pick({ "SO CLOSE", "HEARTBREAK" }, n), opp.city .. " LIFT THE TROPHY. " .. me.city .. " COME UP SHORT"
  elseif x.playoff and won then
    head, sub = pick({ "MARCHING ON", "STILL ALIVE", "ONE STEP CLOSER" }, n), "THE " .. (x.nextRound or "NEXT ROUND") .. " IS NEXT FOR " .. me.city
  elseif x.playoff then
    head, sub = pick({ "SEASON OVER", "END OF THE ROAD" }, n), opp.city .. " END " .. me.city .. "'S RUN IN THE " .. x.playoff
  elseif x.trophy and x.trophy.moved and x.trophy.mine then
    head, sub = "IT COMES HOME", x.trophy.name .. " IS BACK IN " .. me.city
  elseif x.trophy and x.trophy.moved then
    head, sub = "IT IS GONE", opp.city .. " TAKE " .. x.trophy.name .. " AWAY"
  elseif won and x.their == 0 then
    head, sub = pick({ "SHUT OUT!", "NOTHING DOING" }, n), opp.city .. " DO NOT SCORE A POINT"
  elseif won and margin >= 28 then
    head, sub = pick({ "A ROUT", "RUN RIOT", "NO CONTEST" }, n), me.city .. " WIN BY " .. margin
  elseif won and (x.oppPct or 0) >= 0.7 and (x.myPct or 1) < 0.5 then
    head, sub = "GIANT KILLERS", "NOBODY GAVE " .. me.city .. " A CHANCE"
  elseif won and x.ot then
    head, sub = pick({ "OVERTIME THRILLER", "SUDDEN JOY" }, n), me.city .. " WIN IT AFTER FOUR QUARTERS COULD NOT"
  elseif lost and margin >= 28 then
    head, sub = pick({ "HUMBLED", "A LONG AFTERNOON" }, n), opp.city .. " WIN BY " .. margin
  elseif x.clinch then
    head, sub = "PLAYOFFS!", me.city .. " ARE IN"
  elseif won and x.starMine and x.big then
    head, sub = pick({ "ONE-MAN SHOW", "UNSTOPPABLE" }, n), x.star.name .. " HAS THE GAME OF HIS LIFE"
  else
    return nil
  end
  local body = {}
  local where = x.home and "AT HOME" or "ON THE ROAD"
  if won then
    body[#body + 1] = me.city .. " BEAT " .. opp.city .. " " .. x.my .. "-" .. x.their .. (x.ot and " IN OVERTIME" or "") .. " " .. where .. "."
  elseif lost then
    body[#body + 1] = opp.city .. " BEAT " .. me.city .. " " .. x.their .. "-" .. x.my .. (x.ot and " IN OVERTIME" or "") .. "."
  else
    body[#body + 1] = me.city .. " AND " .. opp.city .. " FINISHED LEVEL AT " .. x.my .. "."
  end
  if x.star and x.star.lines[1] then
    body[#body + 1] = x.star.name .. ": " .. x.star.lines[1] .. "."
  end
  if x.mine and x.theirs then
    body[#body + 1] = (x.mine.yds or 0) .. " YARDS TO " .. (x.theirs.yds or 0) .. ". TURNOVERS " .. (x.mine.to or 0) .. " TO " .. (x.theirs.to or 0) .. "."
  end
  if x.record and not x.playoff then body[#body + 1] = me.city .. " ARE NOW " .. x.record .. "." end
  return {
    head = head, sub = sub, body = body, tid = x.tid, win = won, date = (x.playoff or "WEEK " .. x.week) .. ", " .. x.year,
    score = me.name .. " " .. x.my .. ", " .. opp.name .. " " .. x.their,
    star = x.star and x.star.name or nil, starMine = x.starMine or false, others = x.others or {},
    trophy = x.trophy and x.trophy.k or nil, city = me.city,
  }
end

-- Keeps a page in the career's history, newest last.
function Paper.file(C, page)
  local list = C.hist.papers or {}
  C.hist.papers = list
  list[#list + 1] = page
  while #list > Paper.KEEP do table.remove(list, 1) end
end

local INK, RULE = "night", "bark"

local function ink(s, x, y, align, c)
  retro.text(s, x, y, { c = c or INK, align = align })
end

-- Draws the page with its top-left corner at 0, 0; it is 252 wide and 198 tall.
local function drawPage(p, t)
  local W, H = 252, 198
  retro.rect(3, 3, W, H, "black", 0.5)
  retro.rect(0, 0, W, H, "cream")
  retro.dither(0, 0, W, H, "sun", 0.08)
  retro.rect(0, 0, W, 1, "white")
  -- the masthead
  retro.text("THE GRIDIRON GAZETTE", W / 2, 5, { align = "center", c = INK, s = 2 })
  retro.rect(6, 22, W - 12, 1, RULE)
  ink(p.city .. " EDITION", 8, 25, nil, RULE)
  ink(p.date, W - 8, 25, "right", RULE)
  retro.rect(6, 34, W - 12, 2, INK)
  -- the headline, as big as the page allows
  local hw = retro.displayWidth("gridiron_big", p.head)
  local hs = min(1, (W - 16) / hw)
  retro.display("gridiron_big", p.head, W / 2, 38, { align = "center", c = "red", s = hs })
  local y = 38 + floor(32 * hs)
  for _, line in ipairs(retro.wrap(p.sub, W - 20)) do
    ink(line, W / 2, y, "center")
    y = y + 9
  end
  retro.rect(6, y + 1, W - 12, 1, RULE)
  y = y + 5
  -- the photograph: the man of the hour in front of the stand, or the trophy
  local pw, ph = 92, H - y - 26
  retro.rect(8, y, pw, ph, INK)
  retro.rect(9, y + 1, pw - 2, ph - 2, retro.mix("green", "cream", 0.35))
  retro.rect(9, y + 1, pw - 2, floor(ph * 0.38), retro.mix("steel", "cream", 0.4))
  for i = 0, 13 do
    retro.rect(11 + i * 6 + (i % 2), y + 3 + (i * 7) % 6, 3, 3, i % 3 == 0 and INK or "slate", 0.5)
  end
  local me = T[p.tid]
  -- The club's emblem hangs behind him like a scoreboard, and a trophy won stands on the grass.
  gui.logo(p.tid, 8 + pw / 2 - 16, y + 5, 32)
  if p.trophy and p.win then Honours.trophy(p.trophy, 8 + pw - 30, y + ph - 28, false) end
  S.sketch(8 + pw / 2 - (p.trophy and p.win and 12 or 0), y + ph - 5, p.win and "cheer" or "stand", 1, me, p.win and floor((t or 0) * 5) % 2 or 0)
  retro.dither(9, y + 1, pw - 2, ph - 2, "cream", 0.16)
  ink(p.star and p.starMine and p.star or me.name, 8 + pw / 2, y + ph + 2, "center", RULE)
  -- the story
  local tx, ty = 8 + pw + 8, y
  ink(p.score, tx, ty, nil, "wine")
  ty = ty + 11
  for _, para in ipairs(p.body) do
    for _, line in ipairs(retro.wrap(para, W - tx - 8)) do
      if ty < H - 30 then ink(line, tx, ty) end
      ty = ty + 9
    end
    ty = ty + 3
  end
  -- elsewhere
  retro.rect(6, H - 13, W - 12, 1, RULE)
  if #p.others > 0 then
    ink("ALSO: " .. p.others[1] .. (p.others[2] and "   " .. p.others[2] or ""), W / 2, H - 10, "center", RULE)
  end
end

-- Shows a page: it spins up out of the dark, then waits for A.
function Paper.show(page, after)
  local s = { t = 0 }
  sfx.play("card")
  function s:update(dt)
    self.t = self.t + dt
    if not self.hit and self.t > 0.55 then
      self.hit = true
      sfx.play("place")
    end
  end
  function s:action(a)
    if (a == "a" or a == "b") and self.t > 0.7 then
      sfx.play("select")
      gui.pop()
      if after then after() end
    end
  end
  function s:draw()
    local lg = love.graphics
    retro.rect(0, 0, retro.W, retro.H, "black")
    for i = 0, 9 do retro.rect(0, i * 24, retro.W, 12, "night", 0.5) end
    local k = min(1, self.t / 0.55)
    local e = 1 - (1 - k) * (1 - k)
    lg.push()
    lg.translate(retro.W / 2, 108)
    lg.rotate((1 - e) * 9)
    lg.scale(0.15 + 0.85 * e)
    lg.translate(-126, -99)
    drawPage(page, self.t)
    lg.pop()
    if self.t > 0.7 then gui.hints({ { "A", "CONTINUE" } }) end
  end
  return gui.push(s)
end

return Paper
