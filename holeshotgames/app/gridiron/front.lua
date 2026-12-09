local retro = require("lib.retro")
local sfx = require("lib.sfx")
local input = require("lib.input")
local gui = require("gridiron.gui")
local skin = require("gridiron.skin")
local P = require("gridiron.players")
local T = require("gridiron.teams")
local Logo = require("gridiron.logos")
local Room = require("gridiron.kitroom")
local L = require("gridiron.league")
local K = require("gridiron.career")
local M = require("gridiron.match")
local book = require("gridiron.playbook")
local Honours = require("gridiron.honours")
local Paper = require("gridiron.paper")

-- The front office: rosters, contracts, trades, money, the offseason, and starting or loading a career.
-- This file adds its screens to the office table O.
local floor, min, max = math.floor, math.min, math.max

return function(O)
  local txt, back = O.txt, O.back
  local function C()
    return O.career()
  end

  local function limit()
    return C().phase == "off" and 45 or 32
  end

  local function grade(p)
    if p.age > 26 then return "-" end
    local gap = p.pot - P.overall(p)
    return gap >= 12 and "A" or (gap >= 8 and "B" or (gap >= 4 and "C" or "D"))
  end

  local function statLines(s, pos)
    local out = {}
    if not s then return out end
    if (s.pa or 0) > 0 then out[#out + 1] = (s.pc or 0) .. "/" .. s.pa .. " " .. (s.py or 0) .. " YDS " .. (s.pt or 0) .. " TD " .. (s.pi or 0) .. " INT" end
    if (s.ra or 0) > 0 then out[#out + 1] = s.ra .. " RUNS " .. (s.ry or 0) .. " YDS " .. (s.rt or 0) .. " TD" end
    if (s.rc or 0) > 0 then out[#out + 1] = s.rc .. " CATCHES " .. (s.cy or 0) .. " YDS " .. (s.ct or 0) .. " TD" end
    if (s.tk or 0) > 0 or (s.sk or 0) > 0 or (s.it or 0) > 0 then
      out[#out + 1] = (s.tk or 0) .. " TACKLES " .. (s.sk or 0) .. " SACKS " .. (s.it or 0) .. " INT"
    end
    if (s.fa or 0) > 0 then out[#out + 1] = (s.fm or 0) .. "/" .. s.fa .. " FIELD GOALS" end
    if (s.pn or 0) > 0 then out[#out + 1] = s.pn .. " PUNTS " .. string.format("%.1f", (s.pd or 0) / s.pn) .. " AVG" end
    if #out == 0 and (s.gp or 0) > 0 then out[1] = s.gp .. " GAMES" end
    local _ = pos
    return out
  end

  -- ---------------------------------------------------------------- player card

  -- actions: { { label, fn, note } } offered on X.
  function O.card(p, actions)
    local s = {}
    function s:action(a)
      if back(a) then return end
      if a == "x" and actions and #actions > 0 then
        sfx.play("select")
        gui.choose(p.name, actions)
      end
    end
    function s:draw()
      local c = C()
      local def = P.DEF[p.pos]
      local prospect = p.sc ~= nil
      O.frame(p.name)
      local where = p.team > 0 and T[p.team].city or (prospect and "DRAFT PROSPECT" or (c.fan and "IN THE DRAFT POOL" or "FREE AGENT"))
      txt(P.FULL[p.pos] .. "  AGE " .. p.age .. "  " .. where, 10, 28, "cream")
      -- his portrait, framed in his club's colours
      local kit = p.team > 0 and T[p.team] or nil
      retro.rect(281, 26, 32, 32, kit and kit.helmet or "silver")
      retro.rect(282, 27, 30, 30, "night")
      gui.face(p, 283, 28, kit and O.accent(p.team) or "steel")
      local o = prospect and p.sc[1] or P.overall(p)
      txt("OVERALL", 10, 42, "silver")
      txt(o, 62, 38, gui.ratingColor(o), nil, 2)
      txt(prospect and "CEILING" or "GROWTH", 96, 42, "silver")
      txt(prospect and p.sc[2] or grade(p), 146, 38, "sun", nil, 2)
      for i = 9, 11 do
        local y = 58 + (i - 9) * 10
        txt(def.skills[i - 8], 10, y, "white")
        if prospect then txt("?", 96, y, "slate") else gui.rating(86, y, p.r[i], 44) end
      end
      for i = 1, 8 do
        local y = 90 + (i - 1) * 10
        txt(P.COMMON[i], 10, y, def.w[i] > 0 and "silver" or "slate")
        gui.rating(86, y, p.r[i], 44)
      end
      local x = 166
      retro.rect(x - 6, 40, 1, 168, "steel")
      local y = 42
      local function line(k, v, col)
        txt(k, x, y, "silver")
        -- The first lines stop short of the portrait.
        txt(v, y < 60 and 276 or 312, y, col or "white", "right")
        y = y + 10
      end
      if prospect then
        line("SCOUTS SAY", p.sc[1] .. " NOW, " .. p.sc[2] .. " LATER")
      else
        if p.team > 0 then
          line("SALARY", gui.cap(p.sal) .. " A YEAR")
          line("YEARS LEFT", p.yrs)
        else
          line("ASKS", gui.cap(K.asking(c, p)) .. " A YEAR")
        end
        line("WORTH", gui.cap(P.worth(p)))
        line("MORALE", floor(p.mor), p.mor < 45 and "coral" or "white")
      end
      if p.inj > 0 then line("HURT", p.inj .. (p.inj == 1 and " WEEK" or " WEEKS"), "coral") end
      if p.dr then line("DRAFTED", p.dr[1] .. " RD " .. p.dr[2]) end
      if p.tr then
        for _, id in ipairs(p.tr) do
          local tr = P.TRAITS[id]
          y = y + 2
          txt(tr.name, x, y, tr.bad and "coral" or "lime")
          y = y + 9
          for _, w in ipairs(retro.wrap(tr.note, 146)) do
            txt(w, x, y, "slate")
            y = y + 9
          end
        end
      end
      y = y + 3
      local season = statLines(p.st, p.pos)
      if #season > 0 then
        txt(c.phase == "off" and "LAST SEASON" or "THIS SEASON", x, y, "sun")
        y = y + 10
        for _, w in ipairs(season) do
          if y < 196 then txt(w, x, y, "white") end
          y = y + 9
        end
      end
      local career = statLines(p.ca, p.pos)
      if #career > 0 and y < 180 then
        y = y + 2
        txt("CAREER", x, y, "sun")
        y = y + 10
        for _, w in ipairs(career) do
          if y < 204 then txt(w, x, y, "silver") end
          y = y + 9
        end
      end
      if actions and #actions > 0 then gui.hints({ { "X", "OPTIONS" }, { "B", "CLOSE" } }) else gui.hints({ { "B", "CLOSE" } }) end
    end
    return gui.push(s)
  end

  -- ---------------------------------------------------------------- roster

  local GROUPS = {
    { "ALL" }, { "OFFENCE", QB = true, RB = true, WR = true, TE = true, OL = true }, { "DEFENCE", DL = true, LB = true, CB = true, S = true },
    { "KICKERS", K = true, P = true },
  }
  local rankOf = {}
  for i, pos in ipairs(P.ORDER) do rankOf[pos] = i end

  local function rosterRows(tid, group)
    local c = C()
    local rows = {}
    for _, p in ipairs(L.roster(c, tid)) do
      if group == 1 or GROUPS[group][p.pos] then rows[#rows + 1] = p end
    end
    table.sort(rows, function(a, b)
      if rankOf[a.pos] ~= rankOf[b.pos] then return rankOf[a.pos] < rankOf[b.pos] end
      return L.byOverall(a, b)
    end)
    return rows
  end

  local function playerRow(p, x, y, on, showTeam)
    local o = P.overall(p)
    txt(p.pos, x + 4, y, "sun")
    txt(p.name, x + 26, y, on and "white" or "cream")
    txt(p.age, x + 176, y, "silver", "right")
    txt(o, x + 198, y, gui.ratingColor(o), "right")
    txt(grade(p), x + 214, y, "silver", "right")
    txt(gui.cap(p.sal), x + 248, y, "white", "right")
    txt(p.yrs .. "Y", x + 268, y, p.yrs <= 1 and "coral" or "silver", "right")
    if p.inj > 0 then
      txt("OUT" .. p.inj, x + 302, y, "coral", "right")
    elseif showTeam and p.team > 0 then
      txt(T[p.team].abbr, x + 302, y, "slate", "right")
    end
  end
  O.playerRow = playerRow

  local function rosterHead(y)
    for _, h in ipairs({ { "AGE", 176 }, { "OVR", 198 }, { "GR", 214 }, { "PAY", 248 }, { "YRS", 268 } }) do
      txt(h[1], 6 + h[2], y, "slate", "right")
    end
  end
  O.rosterHead = rosterHead

  local function releasePlayer(p, after)
    local c = C()
    gui.confirm("Release " .. p.name .. "? He becomes a free agent and his salary comes off the books.", function()
      K.release(c, p)
      L.news(c, "RELEASED: " .. p.name .. " (" .. p.pos .. ").")
      if after then after() end
    end, "RELEASE")
  end

  function O.roster(tid)
    local c = C()
    local mine = tid == c.team
    local s = { group = 1 }
    local function load()
      local sel = s.list and s.list.sel or 1
      s.list = gui.list(rosterRows(tid, s.group), 13)
      s.list.sel = sel
    end
    load()
    function s:resume() load() end
    function s:action(a)
      if back(a) or gui.move(self.list, a) then return end
      if a == "left" or a == "right" then
        self.group = (self.group - 1 + (a == "left" and -1 or 1)) % #GROUPS + 1
        self.list = nil
        sfx.play("move")
        load()
      elseif a == "a" then
        local p = gui.selected(self.list)
        if not p then return end
        sfx.play("select")
        O.card(p, mine and { { "RELEASE", function() releasePlayer(p, function() gui.pop() end) end, "Cut him from the roster." }, { "KEEP" } } or nil)
      end
    end
    function s:draw()
      O.frame(mine and "ROSTER" or T[tid].abbr .. " ROSTER")
      local n = K.count(c, tid)
      txt("< " .. GROUPS[self.group][1] .. " >", 10, 28, "sun")
      txt(n .. " PLAYERS   CAP " .. gui.cap(L.payroll(c, tid)) .. " OF " .. gui.cap(L.CAP), 132, 28, "cream")
      rosterHead(40)
      gui.drawList(self.list, 6, 51, 304, 12, function(p, x, y, on) playerRow(p, x, y, on) end)
      gui.hints({ { "A", "PLAYER" }, { "D-PAD", "GROUP" }, { "B", "CLOSE" } })
    end
    return gui.push(s)
  end

  -- ---------------------------------------------------------------- depth chart

  function O.depth()
    local c = C()
    local t = c.teams[c.team]
    local s = { pi = 1, sel = 1, held = false }
    local function rows()
      return L.depth(c, c.team)[P.ORDER[s.pi]]
    end
    local function store(list)
      t.depth = t.depth or {}
      local ids = {}
      for i, p in ipairs(list) do ids[i] = p.id end
      t.depth[P.ORDER[s.pi]] = ids
    end
    function s:action(a)
      local list = rows()
      if a == "b" then
        if self.held then
          self.held = false
          return sfx.play("back")
        end
        return back(a)
      end
      if a == "left" or a == "right" or a == "l" or a == "r" then
        self.pi = (self.pi - 1 + ((a == "left" or a == "l") and -1 or 1)) % #P.ORDER + 1
        self.sel, self.held = 1, false
        sfx.play("move")
      elseif a == "up" or a == "down" then
        local to = self.sel + (a == "up" and -1 or 1)
        if to < 1 or to > #list then return end
        if self.held then
          list[self.sel], list[to] = list[to], list[self.sel]
          store(list)
        end
        self.sel = to
        sfx.play("move")
      elseif a == "a" then
        self.held = not self.held
        sfx.play(self.held and "select" or "place")
      elseif a == "x" then
        if t.depth then t.depth[P.ORDER[self.pi]] = nil end
        self.held = false
        sfx.play("select")
      end
    end
    function s:draw()
      O.frame("DEPTH CHART")
      local pos = P.ORDER[self.pi]
      local x = 8
      for i, name in ipairs(P.ORDER) do
        local on = i == self.pi
        local w = retro.width(name) + 8
        retro.rect(x, 27, w, 11, on and "wine" or "steel")
        txt(name, x + 4, 29, on and "white" or "silver")
        x = x + w + 2
      end
      txt(P.FULL[pos] .. ": " .. P.START[pos] .. (P.START[pos] == 1 and " STARTS" or " START"), 10, 44, "cream")
      local list = rows()
      for i, p in ipairs(list) do
        local y = 46 + i * 14
        local on = i == self.sel
        if on then retro.rect(6, y - 3, 308, 13, self.held and "gold" or "wine") end
        txt(i <= P.START[pos] and "START" or "BENCH", 12, y, i <= P.START[pos] and "lime" or "slate")
        txt(p.name, 58, y, on and (self.held and "black" or "white") or "cream")
        txt(P.overall(p), 220, y, on and self.held and "black" or gui.ratingColor(P.overall(p)), "right")
        txt("AGE " .. p.age, 262, y, on and self.held and "black" or "silver", "right")
        if p.inj > 0 then txt("OUT " .. p.inj, 308, y, "coral", "right") end
      end
      gui.hints({ { "A", self.held and "DROP" or "MOVE" }, { "X", "BEST FIRST" }, { "L", "POS" }, { "R", "POS" } })
    end
    return gui.push(s)
  end

  -- ---------------------------------------------------------------- free agents

  local function signDialog(p, after)
    local c = C()
    local ask = K.asking(c, p)
    local n = K.count(c, c.team)
    if n >= limit() then return gui.message("ROSTER FULL", "You have " .. n .. " players. Release someone first.") end
    if ask > K.capRoom(c, c.team) then
      return gui.message("NO CAP ROOM", p.name .. " wants " .. gui.cap(ask) .. " a year and you have " .. gui.cap(K.capRoom(c, c.team)) .. " to spend.")
    end
    local opts = {}
    for yrs = 1, 4 do
      opts[yrs] = { yrs .. (yrs == 1 and " YEAR" or " YEARS") .. " AT " .. gui.cap(ask), function()
        K.sign(c, p, c.team, ask, yrs)
        L.news(c, "SIGNED: " .. p.name .. " (" .. p.pos .. ") FOR " .. yrs .. (yrs == 1 and " YEAR." or " YEARS."))
        if after then after() end
      end }
    end
    gui.choose("SIGN " .. P.short(p), opts, { text = "He asks " .. gui.cap(ask) .. " a year. Cap room: " .. gui.cap(K.capRoom(c, c.team)) .. "." })
  end
  O.signDialog = signDialog

  -- done: when set, X closes the screen and calls it (the offseason uses this to move on).
  function O.freeAgents(done)
    local c = C()
    local s = { pi = 0 }
    local function load()
      local sel = s.list and s.list.sel or 1
      s.list = gui.list(K.freeAgents(c, s.pi > 0 and P.ORDER[s.pi] or nil), 12)
      s.list.sel = sel
    end
    load()
    function s:resume() load() end
    function s:action(a)
      if gui.move(self.list, a) then return end
      if a == "b" and not done then return back(a) end
      if a == "left" or a == "right" then
        self.pi = (self.pi + (a == "left" and -1 or 1)) % (#P.ORDER + 1)
        self.list = nil
        sfx.play("move")
        load()
      elseif a == "a" then
        local p = gui.selected(self.list)
        if p then
          sfx.play("select")
          O.card(p, { { "OFFER A CONTRACT", function() signDialog(p, function() gui.pop() end) end }, { "NOT NOW" } })
        end
      elseif a == "x" and done then
        sfx.play("select")
        done()
      elseif a == "y" then
        O.roster(c.team)
      end
    end
    function s:draw()
      O.frame("FREE AGENTS")
      txt("< " .. (self.pi == 0 and "ALL" or P.FULL[P.ORDER[self.pi]]) .. " >", 10, 28, "sun")
      txt("CAP ROOM " .. gui.cap(K.capRoom(c, c.team)) .. "   ROSTER " .. K.count(c, c.team) .. "/" .. limit(), 310, 28, "cream", "right")
      for _, h in ipairs({ { "AGE", 176 }, { "OVR", 198 }, { "GR", 214 }, { "ASKS", 262 } }) do txt(h[1], 6 + h[2], 40, "slate", "right") end
      gui.drawList(self.list, 6, 51, 304, 12, function(p, x, y, on)
        local o = P.overall(p)
        txt(p.pos, x + 4, y, "sun")
        txt(p.name, x + 26, y, on and "white" or "cream")
        txt(p.age, x + 176, y, "silver", "right")
        txt(o, x + 198, y, gui.ratingColor(o), "right")
        txt(grade(p), x + 214, y, "silver", "right")
        txt(gui.cap(K.asking(c, p)), x + 262, y, "white", "right")
      end)
      if done then
        gui.hints({ { "A", "PLAYER" }, { "Y", "MY ROSTER" }, { "X", "DONE" } })
      else
        gui.hints({ { "A", "PLAYER" }, { "Y", "MY ROSTER" }, { "B", "CLOSE" } })
      end
    end
    return gui.push(s)
  end

  -- ---------------------------------------------------------------- trades

  local function pickMine(tid, theirs)
    local c = C()
    local s = { list = gui.list(rosterRows(c.team, 1), 12), chosen = {} }
    local function offer()
      local mine = {}
      for _, p in ipairs(s.list.items) do
        if s.chosen[p] then mine[#mine + 1] = p end
      end
      return mine
    end
    function s:action(a)
      if back(a) or gui.move(self.list, a) then return end
      local p = gui.selected(self.list)
      if a == "a" and p then
        local n = #offer()
        if self.chosen[p] then
          self.chosen[p] = nil
        elseif n < 3 then
          self.chosen[p] = true
        else
          return sfx.play("error")
        end
        sfx.play("place")
      elseif a == "x" then
        local mine = offer()
        if #mine == 0 then return sfx.play("error") end
        if K.count(c, c.team) - #mine + 1 > limit() then return gui.message("ROSTER FULL", "That trade leaves you with too many players.") end
        local ok, why = K.tradeOK(c, tid, mine, { theirs })
        if not ok then return gui.message("NO DEAL", why, nil, "coral") end
        gui.confirm(T[tid].city .. " agree. Make the trade for " .. theirs.name .. "?", function()
          K.trade(c, tid, mine, { theirs })
          gui.pop()
          gui.pop()
          gui.message("TRADE MADE", theirs.name .. " joins " .. T[c.team].city .. ".", nil, "lime")
        end, "TRADE")
      end
    end
    function s:draw()
      O.frame("WHAT DO YOU OFFER?")
      txt("FOR " .. theirs.pos .. " " .. theirs.name .. " (" .. P.overall(theirs) .. ")  PAY " .. gui.cap(theirs.sal), 10, 28, "sun")
      rosterHead(40)
      gui.drawList(self.list, 6, 51, 304, 12, function(p, x, y, on)
        if self.chosen[p] then retro.rect(x, y - 2, 304, 11, "green", 0.5) end
        playerRow(p, x, y, on)
      end)
      gui.hints({ { "A", "ADD OR REMOVE" }, { "X", "PROPOSE" }, { "B", "BACK" } })
    end
    return gui.push(s)
  end

  local function theirRoster(tid)
    local s = { list = gui.list(rosterRows(tid, 1), 12) }
    function s:action(a)
      if back(a) or gui.move(self.list, a) then return end
      local p = gui.selected(self.list)
      if a == "a" and p then
        sfx.play("select")
        pickMine(tid, p)
      elseif a == "y" and p then
        O.card(p)
      end
    end
    function s:draw()
      O.frame(T[tid].abbr .. ": WHO DO YOU WANT?")
      txt(T[tid].city .. " " .. T[tid].name .. "  " .. L.record(C().teams[tid]), 10, 28, "sun")
      rosterHead(40)
      gui.drawList(self.list, 6, 51, 304, 12, function(p, x, y, on) playerRow(p, x, y, on) end)
      gui.hints({ { "A", "ASK FOR HIM" }, { "Y", "PLAYER" }, { "B", "BACK" } })
    end
    return gui.push(s)
  end

  function O.trades()
    local c = C()
    local ids = {}
    for tid = 1, 32 do
      if tid ~= c.team then ids[#ids + 1] = tid end
    end
    local s = { list = gui.list(ids, 13) }
    function s:action(a)
      if back(a) or gui.move(self.list, a) then return end
      if a == "a" then
        sfx.play("select")
        theirRoster(gui.selected(self.list))
      end
    end
    function s:draw()
      O.frame("TRADES")
      txt("PICK A CLUB TO DEAL WITH", 10, 28, "sun")
      gui.drawList(self.list, 6, 42, 304, 12, function(tid, x, y, on)
        txt(T[tid].abbr, x + 4, y, "sun")
        txt(T[tid].city .. " " .. T[tid].name, x + 32, y, on and "white" or "cream")
        txt(L.record(c.teams[tid]), x + 200, y, "silver")
        txt("CAP " .. gui.cap(K.capRoom(c, tid)), x + 300, y, "slate", "right")
      end)
      gui.hints({ { "A", "CHOOSE" }, { "B", "CLOSE" } })
    end
    return gui.push(s)
  end

  -- ---------------------------------------------------------------- money

  function O.finances()
    local c = C()
    local s = {}
    function s:action(a)
      if back(a) then return end
      if a == "left" or a == "right" then
        c.price = max(20, min(160, c.price + (a == "left" and -5 or 5)))
        sfx.play("move")
      end
    end
    function s:draw()
      O.frame("FINANCES")
      local t = c.teams[c.team]
      local l = c.ledger
      txt("IN THE BANK", 10, 30, "silver")
      txt(gui.cash(t.cash), 150, 30, t.cash < 0 and "red" or "lime", "right")
      txt("THIS SEASON", 10, 46, "sun")
      local rows = {
        { "TICKETS", l.gate }, { "SHIRTS AND HATS", l.merch }, { "SPONSORS", l.sponsor }, { "LEAGUE SHARE", l.league },
        { "STAFF", -l.staff }, { "STADIUM COSTS", -l.ops }, { "BUILDING WORK", -l.upgrades }, { "EVENTS", l.events or 0 },
      }
      local total = 0
      for i, r in ipairs(rows) do
        local y = 46 + i * 11
        total = total + r[2]
        txt(r[1], 10, y, "silver")
        txt(gui.cash(r[2]), 150, y, r[2] < 0 and "coral" or "white", "right")
      end
      retro.rect(10, 147, 140, 1, "steel")
      txt("BALANCE", 10, 151, "white")
      txt(gui.cash(total), 150, 151, total < 0 and "red" or "lime", "right")

      local x = 170
      retro.rect(x - 8, 30, 1, 176, "steel")
      local att, gate = K.gate(c, c.team)
      txt("TICKET PRICE", x, 30, "sun")
      txt("< $" .. c.price .. " >", x, 42, "white", nil, 2)
      txt("SEATS", x, 66, "silver")
      txt(K.capacity(t), 312, 66, "white", "right")
      txt("EXPECTED CROWD", x, 77, "silver")
      txt(att, 312, 77, att >= K.capacity(t) and "lime" or "white", "right")
      txt("GATE A GAME", x, 88, "silver")
      txt(gui.cash(gate), 312, 88, "white", "right")
      txt("FANS", x, 99, "silver")
      gui.rating(x + 70, 99, t.fans, 50)
      for i, w in ipairs(retro.wrap("Salaries come out of the cap, never out of this account. Cash pays for buildings.", 140)) do
        txt(w, x, 116 + i * 9, "slate")
      end
      txt("SALARY CAP", x, 168, "sun")
      txt(gui.cap(L.payroll(c, c.team)) .. " OF " .. gui.cap(L.CAP), x, 179, "white")
      gui.hints({ { "D-PAD", "PRICE" }, { "B", "CLOSE" } })
    end
    return gui.push(s)
  end

  function O.facilities()
    local c = C()
    local s = { list = gui.list(K.FACILITIES, 7) }
    function s:action(a)
      if back(a) or gui.move(self.list, a) then return end
      if a == "a" then
        local f = gui.selected(self.list)
        local t = c.teams[c.team]
        local cost = K.upgradeCost(t, f.id)
        if not cost then return gui.message(f.name, "This is as good as it gets.") end
        if t.cash < cost then return gui.message("NOT ENOUGH CASH", "Level " .. (t.fac[f.id] + 1) .. " costs " .. gui.cash(cost) .. ". You have " .. gui.cash(t.cash) .. ".", nil, "coral") end
        gui.confirm("Raise " .. f.name .. " to level " .. (t.fac[f.id] + 1) .. " for " .. gui.cash(cost) .. "? You will have " .. gui.cash(t.cash - cost) .. " left. Running costs rise a little.", function()
          K.upgrade(c, f.id)
          sfx.play("clear")
          L.news(c, f.name .. " RAISED TO LEVEL " .. t.fac[f.id] .. ".")
        end, "BUILD")
      end
    end
    function s:draw()
      O.frame("FACILITIES")
      local t = c.teams[c.team]
      txt("CASH " .. gui.cash(t.cash), 310, 28, "lime", "right")
      txt("FIVE LEVELS EACH", 10, 28, "sun")
      gui.drawList(self.list, 6, 44, 304, 23, function(f, x, y, on)
        local lv = t.fac[f.id]
        txt(f.name, x + 5, y, on and "white" or "cream")
        for i = 1, 5 do retro.rect(x + 110 + (i - 1) * 9, y + 1, 7, 5, i <= lv and "lime" or "black") end
        local cost = K.upgradeCost(t, f.id)
        txt(cost and gui.cash(cost) or "BEST", x + 298, y, cost and (t.cash >= cost and "white" or "coral") or "lime", "right")
        txt(f.note, x + 5, y + 10, on and "silver" or "slate")
      end)
      gui.hints({ { "A", "BUILD" }, { "B", "CLOSE" } })
    end
    return gui.push(s)
  end

  -- ---------------------------------------------------------------- playbook, museum, settings

  -- A play drawn as a coach would chalk it: the offence goes up the screen, routes in their button colours.
  local CHALK = { "red", "gold", "purple", "green", "sky" }
  local function chalk(play, x, y, w, h)
    local cx, base, kx, ky = x + w / 2, y + h - 30, 3, 3.5
    local function px(dy) return cx + dy * kx end
    local function py(dx) return base - dx * ky end
    retro.rect(x, y, w, h, "green", 0.22)
    for yd = 5, 25, 5 do retro.rect(x, py(yd), w, 1, "white", 0.1) end
    retro.rect(x, py(0), w, 1, "sky", 0.55)
    love.graphics.setLineWidth(1)
    local function path(sx, sy, pts, c, a, cap)
      local line = { px(sy), py(sx) }
      for _, q in ipairs(pts) do
        line[#line + 1] = px(q[2])
        line[#line + 1] = max(y + 4, py(q[1]))
      end
      retro.color(c, a)
      love.graphics.line(line)
      local ex, ey = line[#line - 1], line[#line]
      if cap == "sit" then
        retro.rect(ex - 2, ey - 2, 4, 4, c)
      elseif cap == "go" then
        retro.rect(ex - 3, ey - 1, 6, 2, c)
        retro.rect(ex - 1, ey - 1, 2, 4, c)
      end
      return ex, ey
    end
    for i = 1, 5 do retro.rect(px((i - 3) * 1.5) - 1.5, py(-0.7) - 1.5, 4, 4, "silver") end
    local qx, qy = play.qb[1], play.qb[2]
    if play.drop then path(qx, qy, { { play.drop[1], play.drop[2] } }, "white", 0.5) end
    if play.keeper then
      local pts = type(play.keeper) == "table" and play.keeper or { { 3, 0 } }
      path(qx, qy, pts, "white", 0.9, "go")
    end
    retro.circle(px(qy), py(qx), 2, "white")
    local n = 0
    for _, sl in ipairs(play.slots) do
      local side = sl.dy < 0 and -1 or 1
      local c, a = "silver", 0.6
      if sl.role == "route" then
        n = n + 1
        c, a = CHALK[n], 1
      elseif sl.role == "carry" then
        c, a = "white", 1
      end
      if sl.route then
        local pts = {}
        for k, q in ipairs(sl.route) do pts[k] = { sl.dx + q[1], sl.dy + q[2] * side } end
        local ex, ey = path(sl.dx, sl.dy, pts, c, a, sl.role == "lead" and "sit" or sl.after or "go")
        if sl.role == "route" and play.kind == "pass" then
          txt(({ "A", "B", "X", "Y", "L" })[n], min(x + w - 8, max(x + 3, ex + 4)), max(y + 3, ey - 9), c)
        end
      end
      if sl.role == "block" then
        retro.rect(px(sl.dy) - 2, py(sl.dx) - 2, 4, 4, "silver")
      else
        retro.circle(px(sl.dy), py(sl.dx), 2, c)
      end
    end
  end

  -- Browse the book by formation and star the plays to carry on game day. C.fav holds their names.
  function O.playbook()
    local c = C()
    local s = { page = 1 }
    local function favs()
      -- An empty list means the default set, so it is written out the first time something changes.
      local out = {}
      for _, i in ipairs(book.favourites(c.fav)) do out[#out + 1] = book.plays[i].name end
      return out
    end
    local function starred(name)
      for i, n in ipairs(favs()) do
        if n == name then return i end
      end
    end
    local function pages()
      local list = { { name = "FAVOURITES", plays = book.favourites(c.fav) } }
      for _, pg in ipairs(book.formations()) do list[#list + 1] = pg end
      return list
    end
    function s:turn(n)
      self.pages = pages()
      self.page = (n - 1) % #self.pages + 1
      local rows = {}
      for _, i in ipairs(self.pages[self.page].plays) do rows[#rows + 1] = book.plays[i] end
      self.list = gui.list(rows, 10)
    end
    s:turn(1)
    function s:action(a)
      if back(a) then return end
      if a == "left" or a == "l" or a == "right" or a == "r" then
        sfx.play("move")
        return self:turn(self.page + ((a == "left" or a == "l") and -1 or 1))
      end
      if a == "a" then
        local play = gui.selected(self.list)
        local list = favs()
        local at = starred(play.name)
        if at then
          if #list <= book.FAV_MIN then
            sfx.play("error")
            return gui.message("TOO FEW", "Carry at least " .. book.FAV_MIN .. " favourites.")
          end
          table.remove(list, at)
          sfx.play("back")
        else
          if #list >= book.FAV_MAX then
            sfx.play("error")
            return gui.message("FULL", "You can carry " .. book.FAV_MAX .. " favourites. Drop one first.")
          end
          list[#list + 1] = play.name
          sfx.play("select")
        end
        c.fav = list
        return
      end
      gui.move(self.list, a)
    end
    function s:draw()
      O.frame("PLAYBOOK")
      local pg = self.pages[self.page]
      txt("<", 8, 30, "silver")
      txt(">", 132, 30, "silver")
      txt(pg.name, 73, 30, "sun", "center")
      gui.drawList(self.list, 6, 44, 128, 11, function(e, x, y, on)
        if starred(e.name) then
          retro.rect(x + 3, y + 1, 4, 4, "sun")
        else
          retro.rect(x + 4, y + 2, 2, 2, "steel")
        end
        txt(e.name, x + 11, y, on and "white" or "cream")
        if e.kind == "run" then txt("RUN", x + 125, y, on and "cream" or "slate", "right") end
      end)
      local play = gui.selected(self.list)
      txt(#favs() .. " OF " .. book.FAV_MAX .. " FAVOURITES", 73, 160, "slate", "center")
      if play then
        chalk(play, 146, 30, 168, 128)
        txt(play.name, 146, 164, "white")
        txt(play.form .. (play.kind == "run" and "  RUN" or "  PASS"), 314, 164, "slate", "right")
        for i, line in ipairs(retro.wrap(play.note, 300)) do
          txt(line, 10, 178 + (i - 1) * 10, "cream")
        end
      end
      gui.hints({ { "A", starred(play and play.name) and "DROP" or "CARRY" }, { "L-R", "FORMATION" }, { "B", "CLOSE" } })
    end
    return gui.push(s)
  end

  function O.museum()
    local c = C()
    local h = c.hist
    local s = { page = 1, sel = 1 }
    local pages = { "TROPHIES", "SEASONS", "RECORDS", "GREATS", "HALL", "PAPERS" }
    local papers = h.papers or {}
    function s:action(a)
      if back(a) then return end
      if self.page == 6 and #papers > 0 then
        -- The front pages, newest first: A reads one.
        if a == "up" or a == "down" then
          self.sel = (self.sel - 1 + (a == "up" and -1 or 1)) % #papers + 1
          sfx.play("move")
        elseif a == "a" then
          Paper.show(papers[#papers + 1 - self.sel])
        end
      end
      if a == "left" or a == "l" then
        self.page = (self.page - 2) % #pages + 1
        sfx.play("move")
      elseif a == "right" or a == "r" then
        self.page = self.page % #pages + 1
        sfx.play("move")
      end
    end
    function s:draw()
      O.frame("MUSEUM")
      gui.tabs(pages, self.page, 27)
      local y = 46
      if self.page == 1 then
        local titles = h.titles or {}
        txt("GRAND FINAL WINS: " .. #titles, 10, y, "sun")
        for i, year in ipairs(titles) do
          local x, ty = 14 + ((i - 1) % 8) * 38, y + 14 + floor((i - 1) / 8) * 34
          retro.rect(x + 8, ty, 12, 12, "gold")
          retro.rect(x + 5, ty + 2, 3, 6, "gold")
          retro.rect(x + 20, ty + 2, 3, 6, "gold")
          retro.rect(x + 12, ty + 12, 4, 5, "sun")
          retro.rect(x + 8, ty + 17, 12, 3, "brown")
          txt(year, x + 14, ty + 22, "cream", "center")
        end
        if #titles == 0 then txt("THE TROPHY CASE IS EMPTY. GO AND FILL IT.", 10, y + 16, "slate") end
        txt("DIVISION TITLES: " .. (c.teams[c.team].div1 or 0), 10, 138, "sun")
        txt("SEASONS IN CHARGE: " .. #h.seasons, 10, 149, "cream")
        -- The old enemy and the trophy the two clubs play for: on the shelf when it is here, a faint outline
        -- of it when it is not.
        local r, k, row = K.rivalry(c, c.team)
        local other = T[c.team].rival
        local here = r.holder == c.team
        retro.rect(8, 162, 304, 1, "steel")
        Honours.trophy(k, 10, 168, true, here and 1 or 0.3)
        txt(row.name, 64, 170, here and "sun" or "silver")
        txt(here and "ON YOUR SHELF" or "WITH " .. T[other].city, 64, 181, here and "lime" or "coral")
        local mineW, theirW = row.a == c.team and r.wa or r.wb, row.a == c.team and r.wb or r.wa
        txt("AGAINST " .. T[other].name .. ": WON " .. mineW .. ", LOST " .. theirW, 64, 192, "cream")
        txt(r.heat >= 75 and "BITTER" or (r.heat >= 50 and "HEATED" or (r.heat >= 30 and "WARM" or "COOL")), 310, 170, r.heat >= 50 and "coral" or "slate", "right")
      elseif self.page == 2 then
        for i = #h.seasons, max(1, #h.seasons - 11), -1 do
          local e = h.seasons[i]
          txt(e.year, 10, y, "sun")
          txt(e.w .. "-" .. e.l .. (e.t > 0 and "-" .. e.t or ""), 44, y, "white")
          txt(e.mine, 86, y, e.mine == "CHAMPIONS" and "lime" or "silver")
          txt(T[e.champ].abbr .. " WON", 310, y, "slate", "right")
          y = y + 12
        end
        if #h.seasons == 0 then txt("YOUR FIRST SEASON IS STILL BEING WRITTEN.", 10, y, "slate") end
      elseif self.page == 3 then
        local rec = h.records or {}
        for _, r in ipairs(K.RECORDS) do
          local e = rec[r[1]]
          txt(r[2], 10, y, "silver")
          if e then
            txt(e.v, 170, y, "white", "right")
            txt(e.name .. " " .. e.year, 180, y, "cream")
          else
            txt("-", 170, y, "slate", "right")
          end
          y = y + 12
        end
      elseif self.page == 5 then
        -- The league's Hall of Fame: the biggest careers that have ended since the coach arrived.
        local list = h.hall or {}
        txt("HALL OF FAME", 10, y, "sun")
        y = y + 13
        for i = #list, max(1, #list - 6), -1 do
          local e = list[i]
          txt(e.pos, 10, y, "sun")
          txt(e.name, 32, y, "white")
          txt((T[e.team] and T[e.team].abbr or "") .. "  " .. e.year, 310, y, "slate", "right")
          local lines = statLines(e.ca, e.pos)
          txt((e.aw > 0 and e.aw .. (e.aw == 1 and " AWARD. " or " AWARDS. ") or "") .. (lines[1] or ""), 32, y + 9, "cream")
          y = y + 21
        end
        if #list == 0 then txt("NOBODY YET. THE GREATS OF TODAY ARE STILL PLAYING.", 10, y, "slate") end
      elseif self.page == 6 then
        txt("FRONT PAGES", 10, y, "sun")
        y = y + 13
        for i = 1, #papers do
          local p = papers[#papers + 1 - i]
          local on = i == self.sel
          if on then
            skin.plate(8, y - 2, 304, 11, skin.colors[1])
            skin.plate(8, y - 2, 2, 11, skin.colors[2])
          end
          txt(p.date, 14, y, on and "white" or "slate")
          txt(p.head, 306, y, on and "white" or (p.win and "lime" or "cream"), "right")
          y = y + 12
        end
        if #papers == 0 then txt("NO GAME OF YOURS HAS MADE THE FRONT PAGE YET.", 10, y, "slate") end
      else
        -- The five latest shirts on the wall, each with the man's picture and his career line.
        local list = h.museum
        for i = #list, max(1, #list - 4), -1 do
          local e = list[i]
          local id = e.id
          if not id then
            id = 0
            for k = 1, #e.name do id = id + e.name:byte(k) * k end
          end
          retro.rect(9, y - 1, 30, 30, T[c.team].helmet)
          retro.rect(10, y, 28, 28, "night")
          gui.face({ id = id, age = e.age or 36 }, 10, y, O.accent())
          txt(e.pos, 46, y + 2, "sun")
          txt(e.name, 68, y + 2, "white")
          txt("RETIRED " .. e.year, 310, y + 2, "slate", "right")
          local lines = statLines(e.ca, e.pos)
          txt(lines[1] or "A CLUB GREAT", 46, y + 14, "cream")
          y = y + 32
        end
        if #list == 0 then txt("NO PLAYER HAS HAD HIS SHIRT RETIRED YET.", 10, y, "slate") end
      end
      if self.page == 6 and #papers > 0 then
        gui.hints({ { "A", "READ" }, { "L", "BACK" }, { "R", "NEXT" }, { "B", "CLOSE" } })
      else
        gui.hints({ { "L", "BACK" }, { "R", "NEXT" }, { "B", "CLOSE" } })
      end
    end
    return gui.push(s)
  end

  function O.settings()
    local c = C()
    local rows = {
      { function() return "QUARTERS: " .. K.QUARTERS[c.qi] / 60 .. " MIN" end, function(d) c.qi = (c.qi - 1 + d) % #K.QUARTERS + 1 end,
        "Applies to every game in the league, so the numbers stay comparable." },
      { function() return "LEVEL: " .. M.DIFFS[c.di].name end, function(d) c.di = (c.di - 1 + d) % #M.DIFFS + 1 end,
        "How quickly defenders react and how well the opponent's offence plays." },
      { function() return "ADAPTIVE LEVEL: " .. (c.dynOn and "ON" or "OFF") end, function()
        c.dynOn = not c.dynOn
        if not c.dynOn then c.dyn = 0 end
      end, "Nudges the level between games from your last five results. Never during a game." },
      { function() return "ADAPTIVE NOW: " .. string.format("%+d%%", floor(c.dyn * 100 + 0.5)) .. "  (RESET)" end, function() c.dyn, c.form = 0, {} end,
        "The current nudge. Choose this to set it back to zero." },
      { function() return "PASSING HELP: " .. (c.assist and "ON" or "OFF") end, function() c.assist = not c.assist end,
        "Makes throws a little more accurate." },
      { function() return "ON DEFENCE: " .. (c.defend and "PLAY A DEFENDER" or "CALL AND WATCH") end, function() c.defend = not c.defend end,
        "Whether you start each defensive play steering one of your men. L and R in the defensive huddle change it for a play." },
      { function() return "MOVE PAD: " .. (c.guide ~= false and "ON" or "OFF") end, function() c.guide = c.guide == false end,
        "Shows the four buttons in a corner of the field with what each does at that moment." },
      { function() return "REPLAYS: " .. ({ big = "BIG PLAYS", td = "TOUCHDOWNS", off = "OFF" })[c.replays or "big"] end, function(d)
        local order = { "big", "td", "off" }
        local at = 1
        for i, v in ipairs(order) do if v == (c.replays or "big") then at = i end end
        c.replays = order[(at - 1 + d) % #order + 1]
      end, "Which plays are shown again without asking. Y on a result always shows one." },
    }
    if c.club then
      rows[#rows + 1] = { function() return "KIT ROOM" end, function()
        Room.open(c.team, T[c.team].name, c.club.kit, T[c.team].stadium, function(k, ground)
          c.club.kit, c.club.ground = k, ground
          T.custom(c.club)
          O.dress()
          gui.pop()
        end, function() gui.pop() end)
      end, "Change your club's jerseys, trousers, helmet and the name of its ground." }
    end
    local s = { sel = 1 }
    function s:action(a)
      if back(a) then return end
      if a == "up" or a == "down" then
        self.sel = (self.sel - 1 + (a == "up" and -1 or 1)) % #rows + 1
        sfx.play("move")
      elseif a == "left" or a == "right" or a == "a" then
        rows[self.sel][2](a == "left" and -1 or 1)
        sfx.play("select")
      end
    end
    function s:draw()
      O.frame("SETTINGS")
      for i, r in ipairs(rows) do
        local y = 20 + i * 14
        local on = i == self.sel
        if on then retro.rect(8, y - 3, 304, 13, "wine") end
        txt(r[1](), 16, y, on and "white" or "silver")
      end
      for i, w in ipairs(retro.wrap(rows[self.sel][3], 296)) do txt(w, 12, 160 + i * 10, "cream") end
      gui.hints({ { "D-PAD", "CHANGE" }, { "B", "CLOSE" } })
    end
    return gui.push(s)
  end

  -- ---------------------------------------------------------------- auto prepare

  function O.autoPrepare()
    local c = C()
    local did = {}
    local hurt = 0
    for _, p in ipairs(L.roster(c, c.team)) do
      if p.inj > 0 then hurt = hurt + 1 end
    end
    local focus = hurt >= 3 and 3 or (c.week % 3 == 0 and 4 or (c.week % 2 == 0 and 2 or 1))
    local moves = K.autoRoster(c, true)
    local function apply()
      c.teams[c.team].depth = nil
      c.focus = focus
      K.autoRoster(c, false)
      did[#did + 1] = "LINEUP SET: BEST MEN START."
      did[#did + 1] = "TRAINING: " .. K.FOCUS[focus].name .. "."
      for _, m in ipairs(moves) do did[#did + 1] = m .. "." end
      gui.message("READY FOR GAME DAY", did, nil, "lime")
    end
    if #moves > 0 then
      gui.confirm("Auto prepare will also make these roster moves: " .. table.concat(moves, ", ") .. ".", apply, "GO AHEAD")
    else
      apply()
    end
  end

  -- ---------------------------------------------------------------- the offseason

  local STAGES = { "SEASON REVIEW", "CONTRACTS", "THE DRAFT", "FREE AGENCY", "TRAINING CAMP" }
  function O.stageName()
    return STAGES[C().off.stage]
  end

  local function setStage(n)
    local c = C()
    c.off.stage = n
    K.save(c)
  end

  local function review()
    local c = C()
    local off = c.off
    local e = c.hist.seasons[#c.hist.seasons]
    local s = { page = 1 }
    function s:action(a)
      if a == "a" then
        sfx.play("select")
        if self.page < 3 then
          self.page = self.page + 1
        else
          gui.pop()
          setStage(#off.expiring > 0 and 2 or 3)
          O.offseason()
        end
      elseif a == "b" and self.page > 1 then
        self.page = self.page - 1
        sfx.play("back")
      end
    end
    function s:draw()
      gui.frame(e.year .. " IN REVIEW", self.page .. " OF 3", O.accent())
      local y = 30
      if self.page == 1 then
        txt(T[c.team].city .. " " .. T[c.team].name .. ": " .. e.w .. "-" .. e.l .. (e.t > 0 and "-" .. e.t or ""), 10, y, "white")
        txt(e.mine, 10, y + 12, e.mine == "CHAMPIONS" and "lime" or "sun")
        txt("POINTS " .. e.pf .. " FOR, " .. e.pa .. " AGAINST", 10, y + 24, "silver")
        txt("CHAMPIONS: " .. T[e.champ].city .. " " .. T[e.champ].name, 10, y + 44, "cream")
        txt("BEAT " .. T[e.runner].city .. " " .. e.score .. " IN THE GRAND FINAL", 10, y + 55, "silver")
        for i, a in ipairs(e.awards) do
          txt(a.title, 10, y + 66 + i * 22, "sun")
          txt(a.pos .. " " .. a.name .. ", " .. T[a.team].city, 10, y + 76 + i * 22, a.team == c.team and "lime" or "white")
        end
      elseif self.page == 2 then
        txt("GOODBYES", 10, y, "sun")
        if #off.retired == 0 then txt("NOBODY ON YOUR ROSTER RETIRED.", 10, y + 14, "slate") end
        for i, r in ipairs(off.retired) do
          if i <= 13 then txt(r.pos .. " " .. r.name .. " RETIRES AT " .. r.age, 10, y + 2 + i * 12, "white") end
        end
      else
        txt("A YEAR OLDER: WHO GREW AND WHO FADED", 10, y, "sun")
        local n = #off.changes
        local shown = {}
        for i = 1, min(7, n) do shown[#shown + 1] = off.changes[i] end
        for i = max(8, n - 5), n do shown[#shown + 1] = off.changes[i] end
        for i, ch in ipairs(shown) do
          local up = ch.to > ch.from
          txt(ch.pos .. " " .. ch.name, 10, y + 2 + i * 12, "white")
          txt(ch.from .. " TO " .. ch.to, 250, y + 2 + i * 12, up and "lime" or "coral", "right")
          txt((up and "+" or "") .. (ch.to - ch.from), 290, y + 2 + i * 12, up and "lime" or "coral", "right")
        end
        if n == 0 then txt("NO CHANGES TO REPORT.", 10, y + 14, "slate") end
      end
      gui.hints({ { "A", "NEXT" } })
    end
    return gui.push(s)
  end

  local function contracts()
    local c = C()
    local s = {}
    local function load()
      local rows = {}
      for _, id in ipairs(c.off.expiring) do
        local p = c.players[id]
        if p.team == c.team and p.yrs <= 0 then rows[#rows + 1] = p end
      end
      table.sort(rows, L.byOverall)
      local sel = s.list and s.list.sel or 1
      s.list = gui.list(rows, 12)
      s.list.sel = sel
    end
    load()
    function s:resume() load() end
    local function finishStage()
      K.letGo(c)
      K.draftUntilMine(c)
      gui.pop()
      setStage(3)
      O.offseason()
    end
    function s:action(a)
      if gui.move(self.list, a) then return end
      local p = gui.selected(self.list)
      if a == "a" and p then
        sfx.play("select")
        local ask = K.asking(c, p)
        local room = K.capRoom(c, c.team) + p.sal
        if ask > room then return gui.message("NO CAP ROOM", p.name .. " wants " .. gui.cap(ask) .. " a year. You can spend " .. gui.cap(room) .. ".") end
        local opts = {}
        for yrs = 1, 4 do
          opts[yrs] = { yrs .. (yrs == 1 and " YEAR" or " YEARS") .. " AT " .. gui.cap(ask), function() K.sign(c, p, c.team, ask, yrs) end }
        end
        opts[5] = { "LET HIM WALK", function() K.release(c, p) end }
        gui.choose(p.pos .. " " .. p.name, opts, { text = "Overall " .. P.overall(p) .. ", age " .. p.age .. ". He was paid " .. gui.cap(p.sal) .. " and asks " .. gui.cap(ask) .. "." })
      elseif a == "y" and p then
        O.card(p)
      elseif a == "x" then
        if #self.list.items > 0 then
          gui.confirm(#self.list.items .. " unsigned players will leave the club.", finishStage, "MOVE ON")
        else
          sfx.play("select")
          finishStage()
        end
      end
    end
    function s:draw()
      O.frame("CONTRACTS")
      txt("RE-SIGN THE MEN YOU WANT TO KEEP", 10, 28, "sun")
      txt("CAP ROOM " .. gui.cap(K.capRoom(c, c.team)), 310, 28, "cream", "right")
      for _, h in ipairs({ { "AGE", 176 }, { "OVR", 198 }, { "GR", 214 }, { "WAS", 248 }, { "ASKS", 290 } }) do txt(h[1], 6 + h[2], 40, "slate", "right") end
      gui.drawList(self.list, 6, 51, 304, 12, function(p, x, y, on)
        local o = P.overall(p)
        txt(p.pos, x + 4, y, "sun")
        txt(p.name, x + 26, y, on and "white" or "cream")
        txt(p.age, x + 176, y, "silver", "right")
        txt(o, x + 198, y, gui.ratingColor(o), "right")
        txt(grade(p), x + 214, y, "silver", "right")
        txt(gui.cap(p.sal), x + 248, y, "silver", "right")
        txt(gui.cap(K.asking(c, p)), x + 290, y, "white", "right")
      end)
      gui.hints({ { "A", "OFFER" }, { "Y", "PLAYER" }, { "X", "DONE" } })
    end
    return gui.push(s)
  end

  local function draft()
    local c = C()
    local s = { pi = 0, last = nil }
    local function load()
      local rows = {}
      for _, p in ipairs(K.prospects(c)) do
        if s.pi == 0 or p.pos == P.ORDER[s.pi] then rows[#rows + 1] = p end
      end
      local sel = s.list and s.list.sel or 1
      s.list = gui.list(rows, 11)
      s.list.sel = sel
    end
    load()
    local function after(p)
      s.last = p
      K.draftUntilMine(c)
      if not K.onTheClock(c) then
        local names = {}
        for _, id in ipairs(c.draft.mine) do
          local q = c.players[id]
          names[#names + 1] = q.pos .. " " .. q.name
        end
        K.endDraft(c)
        gui.pop()
        setStage(4)
        gui.message("YOUR DRAFT CLASS", names, function() O.offseason() end, "lime")
      else
        s.list = nil
        load()
        K.save(c)
      end
    end
    function s:resume() load() end
    function s:action(a)
      if gui.move(self.list, a) then return end
      local p = gui.selected(self.list)
      if a == "left" or a == "right" then
        self.pi = (self.pi + (a == "left" and -1 or 1)) % (#P.ORDER + 1)
        self.list = nil
        sfx.play("move")
        load()
      elseif a == "a" and p then
        gui.confirm("Draft " .. p.pos .. " " .. p.name .. "?", function()
          sfx.play("clear")
          after(K.draftPick(c, p))
        end, "DRAFT HIM")
      elseif a == "y" and p then
        O.card(p)
      elseif a == "x" then
        sfx.play("select")
        after(K.autoPick(c))
      elseif a == "select" then
        gui.confirm("Let your scouts make every remaining pick?", function()
          K.draftUntilMine(c, true)
          after(nil)
        end, "AUTO DRAFT")
      end
    end
    function s:draw()
      O.frame("THE DRAFT")
      local _, round, n = K.onTheClock(c)
      if round then txt("ROUND " .. round .. "  PICK " .. n .. ": YOU ARE ON THE CLOCK", 10, 28, "lime") end
      if self.last then txt("YOU TOOK " .. self.last.pos .. " " .. P.short(self.last), 310, 28, "cream", "right") end
      txt("< " .. (self.pi == 0 and "ALL" or P.FULL[P.ORDER[self.pi]]) .. " >", 10, 40, "sun")
      txt("NOW", 6 + 212, 40, "slate", "right")
      txt("LATER", 6 + 252, 40, "slate", "right")
      txt("AGE", 6 + 176, 40, "slate", "right")
      gui.drawList(self.list, 6, 52, 304, 12, function(p, x, y, on)
        txt(p.pos, x + 4, y, "sun")
        txt(p.name, x + 26, y, on and "white" or "cream")
        txt(p.age, x + 176, y, "silver", "right")
        txt(p.sc[1], x + 212, y, gui.ratingColor(p.sc[1]), "right")
        txt(p.sc[2], x + 252, y, gui.ratingColor(p.sc[2]), "right")
      end)
      local _, by = K.count(c, c.team)
      local needs = {}
      for _, pos in ipairs(P.ORDER) do
        if (by[pos] or 0) < P.ROSTER[pos] then needs[#needs + 1] = pos end
      end
      txt("THIN AT: " .. (#needs > 0 and table.concat(needs, " ") or "NOWHERE"), 10, 196, "silver")
      gui.hints({ { "A", "DRAFT" }, { "X", "SCOUTS PICK" }, { "Y", "PLAYER" }, { "SEL", "AUTO ALL" } })
    end
    return gui.push(s)
  end

  local function camp()
    local c = C()
    local s = {}
    function s:resume() end
    function s:action(a)
      local probs = K.problems(c, c.team)
      if a == "a" then
        if #probs > 0 then
          local moves = K.autoRoster(c, true)
          if #moves == 0 then return gui.message("YOUR CALL", "Auto fix has nothing left to try. Use the roster and free agents.") end
          gui.confirm("Auto fix will: " .. table.concat(moves, ", ") .. ".", function() K.autoRoster(c, false) end, "FIX IT")
        else
          sfx.play("clear")
          K.startSeason(c)
          K.save(c)
          gui.pop()
          gui.message(c.year .. " SEASON", "The schedule is out. " .. L.WEEKS .. " games stand between you and the playoffs.", nil, "lime")
        end
      elseif a == "x" then
        O.roster(c.team)
      elseif a == "y" then
        O.freeAgents()
      end
    end
    function s:draw()
      O.frame("TRAINING CAMP")
      local probs = K.problems(c, c.team)
      local n = K.count(c, c.team)
      txt("ROSTER " .. n .. " OF 32    CAP " .. gui.cap(L.payroll(c, c.team)) .. " OF " .. gui.cap(L.CAP), 10, 30, "cream")
      if #probs == 0 then
        txt("THE ROSTER IS READY.", 10, 52, "lime")
        txt("START THE SEASON WHEN YOU ARE.", 10, 64, "white")
      else
        txt("BEFORE THE SEASON CAN START:", 10, 52, "sun")
        for i, text in ipairs(probs) do txt(text, 10, 54 + i * 12, "coral") end
      end
      gui.hints({ { "A", #probs == 0 and "START SEASON" or "AUTO FIX" }, { "X", "ROSTER" }, { "Y", "FREE AGENTS" } })
    end
    return gui.push(s)
  end

  function O.offseason()
    local c = C()
    local stage = c.off.stage
    if stage == 1 then
      review()
    elseif stage == 2 then
      contracts()
    elseif stage == 3 then
      if not K.onTheClock(c) then
        if not c.draft.done then K.endDraft(c) end
        setStage(4)
        return O.offseason()
      end
      K.draftUntilMine(c)
      draft()
    elseif stage == 4 then
      O.freeAgents(function()
        gui.pop()
        setStage(5)
        O.offseason()
      end)
    else
      camp()
    end
  end

  -- ---------------------------------------------------------------- the fantasy draft

  -- Every club picks a whole squad from one pool. The other clubs' picks tick by between the coach's turns.
  function O.fantasy()
    local c = C()
    local f = c.fan
    local s = { pi = 0, tick = 0.7, n = 0 }
    local function load()
      local rows = {}
      for _, id in ipairs(f.pool) do
        local p = c.players[id]
        if s.pi == 0 or p.pos == P.ORDER[s.pi] then rows[#rows + 1] = p end
      end
      local sel = s.list and s.list.sel or 1
      s.list = gui.list(rows, 11)
      s.list.sel = max(1, min(sel, #rows))
    end
    load()
    local function finish()
      local squad = {}
      for _, p in ipairs(L.roster(c, c.team)) do squad[#squad + 1] = p end
      table.sort(squad, L.byOverall)
      local names = {}
      for i = 1, min(10, #squad) do names[i] = squad[i].pos .. " " .. squad[i].name .. "  " .. P.overall(squad[i]) end
      K.fantasyFinish(c)
      K.save(c)
      sfx.play("clear")
      gui.message("YOUR SQUAD", names, function() O.open(c) end, "lime")
    end
    local function take(id)
      if not id or not K.fantasyTake(c, c.team, id) then return sfx.play("error") end
      sfx.play("clear")
      s.tick, s.mine, s.note = 0.4, false, nil
      load()
    end
    function s:resume() end
    function s:update(dt)
      if self.over then return end
      local tid = K.fantasyTurn(c)
      if not tid then
        self.over = true
        return finish()
      end
      if tid == c.team then
        if not self.mine then
          self.mine = true
          load()
          K.save(c)
          sfx.play("select")
        end
        return
      end
      self.mine = false
      self.tick = self.tick - dt * (input.down("a") and 6 or 1)
      while self.tick <= 0 and tid and tid ~= c.team do
        K.fantasyTake(c, tid, K.fantasyBest(c, tid))
        self.n = self.n + 1
        if self.n % 4 == 0 then sfx.play("move") end
        self.tick = self.tick + 0.06
        tid = K.fantasyTurn(c)
      end
    end
    function s:action(a)
      if self.over then return end
      if gui.move(self.list, a) then return end
      if a == "left" or a == "right" then
        self.pi = (self.pi + (a == "left" and -1 or 1)) % (#P.ORDER + 1)
        self.list = nil
        sfx.play("move")
        return load()
      end
      local p = gui.selected(self.list)
      if a == "y" and p then return O.card(p) end
      if a == "select" then
        return gui.confirm("Let your scouts pick the rest of your squad?", function() K.fantasyRun(c, true) end, "AUTO DRAFT")
      end
      if K.fantasyTurn(c) ~= c.team then return end
      if a == "a" and p then
        if K.fantasyNeeds(c, c.team, p.pos) <= 0 then
          self.note = "YOUR SQUAD HAS NO ROOM LEFT AT " .. P.FULL[p.pos]
          return sfx.play("error")
        end
        take(p.id)
      elseif a == "x" then
        take(K.fantasyBest(c, c.team))
      end
    end
    function s:draw()
      local tid, round, n
      if not self.over then tid, round, n = K.fantasyTurn(c) end
      gui.frame("FANTASY DRAFT", round and "ROUND " .. round .. " OF 32" or "ALL DONE", O.accent())
      local mine = tid == c.team
      if mine then
        txt("PICK " .. n .. ": YOU ARE ON THE CLOCK", 10, 28, floor(love.timer.getTime() * 3) % 2 == 0 and "lime" or "white")
      elseif tid then
        txt("PICK " .. n .. ": " .. T[tid].city .. " IS CHOOSING", 10, 28, "silver")
      end
      txt("< " .. (self.pi == 0 and "ALL" or P.FULL[P.ORDER[self.pi]]) .. " >", 10, 40, "sun")
      for _, h in ipairs({ { "AGE", 162 }, { "OVR", 184 }, { "GR", 200 } }) do txt(h[1], 6 + h[2], 40, "slate", "right") end
      gui.drawList(self.list, 6, 52, 206, 12, function(p, x, y, on)
        local open = (f.need[c.team][p.pos] or 0) > 0
        local o = P.overall(p)
        txt(p.pos, x + 4, y, open and "sun" or "slate")
        txt(p.name, x + 26, y, on and (open and "white" or "silver") or (open and "cream" or "slate"))
        txt(p.age, x + 162, y, "silver", "right")
        txt(o, x + 184, y, gui.ratingColor(o), "right")
        txt(grade(p), x + 200, y, "silver", "right")
      end)
      -- the ticker: who has just gone where
      skin.panel(218, 38, 96, 148)
      txt("LATEST PICKS", 266, 43, "sun", "center")
      for i = 1, min(11, #f.log) do
        local e = f.log[#f.log - i + 1]
        local p = c.players[e.id]
        local line = T[e.tid].abbr .. " " .. p.pos .. " " .. P.short(p)
        txt(line:sub(1, 15), 222, 44 + i * 12, e.tid == c.team and "lime" or (i == 1 and "white" or "slate"))
      end
      if self.note then
        txt(self.note, 10, 192, "coral")
      else
        local needs = {}
        for _, pos in ipairs(P.ORDER) do
          local k = f.need[c.team][pos] or 0
          if k > 0 then needs[#needs + 1] = pos .. k end
        end
        txt("NEED " .. (#needs > 0 and table.concat(needs, " ") or "NOTHING MORE"), 10, 192, "silver")
      end
      if mine then
        gui.hints({ { "A", "DRAFT" }, { "X", "SCOUTS PICK" }, { "Y", "PLAYER" }, { "SEL", "AUTO ALL" } })
      else
        gui.hints({ { "A", "FASTER" }, { "Y", "PLAYER" }, { "SEL", "AUTO ALL" } })
      end
    end
    return gui.push(s)
  end

  -- ---------------------------------------------------------------- starting a career

  -- Level, quarter length, how the defence is played and the squad: the last questions before a career starts.
  local function terms(c, done)
    local function squad()
      gui.choose("YOUR SQUAD", {
        { "KEEP THIS SQUAD", function()
          K.save(c)
          done(c)
        end, "Start with the players the club has today." },
        { "FANTASY DRAFT", function()
          K.fantasyStart(c)
          K.save(c)
          done(c)
        end, "Every player in the league goes into one pool and all 32 clubs pick again, 32 rounds." },
      }, { must = true, width = 220 })
    end
    local function quarters()
      local opts = {}
      for i, q in ipairs(K.QUARTERS) do
        opts[i] = { q / 60 .. (q == 60 and " MINUTE" or " MINUTES"), function()
          c.qi = i
          gui.choose("WHEN THEY HAVE THE BALL", {
            { "CALL IT AND WATCH", function()
              c.defend = false
              squad()
            end, "You pick the defence for each play and your players carry it out." },
            { "PLAY A DEFENDER", function()
              c.defend = true
              squad()
            end, "You pick the defence and take one man yourself: chase, hit, dive, swat and intercept." },
          }, { must = true, width = 220, text = "L and R in the defensive huddle change it play by play, and Settings can change it later." })
        end }
      end
      gui.choose("QUARTER LENGTH", opts, { must = true, text = "Every game in the league uses it. Settings can change it later." })
    end
    local opts = {}
    for i, d in ipairs(M.DIFFS) do
      opts[i] = { d.name, function()
        c.di = i
        quarters()
      end }
    end
    gui.choose("LEVEL", opts, { must = true, text = "How sharp the other side is. Settings can change it later." })
  end

  -- Founding a club, last step: the kit room, for its colours, helmet and the name of its ground.
  local function pickKit(c, tid, name, logo, done)
    c.club = { tid = tid, name = name, logo = logo }
    T.custom(c.club)
    local kit = Room.default(tid)
    local sp = Logo.spare()
    local e = sp.list[logo - sp.first + 1]
    if e then kit.jersey, kit.helmet, kit.trim = e.jersey, e.helmet, e.jersey end
    Room.open(tid, name, kit, nil, function(k, ground)
      c.club.kit, c.club.ground = k, ground
      T.custom(c.club)
      K.take(c, tid)
      terms(c, done)
    end, function()
      c.club = nil
      T.custom(nil)
      gui.pop()
    end)
  end

  -- Founding a club, third step: its emblem. The wall has two pages: the 32 the league's clubs wear, where the
  -- one he takes comes with its colours and the club that wore it takes what his city's club gives up, and the
  -- spare ones nobody wears. want: the spare emblem that goes with the name he chose, if there is one.
  local function pickEmblem(c, tid, name, done, want)
    local sp = Logo.spare()
    local s = { sel = want and want - sp.first + 1 or tid, page = want and 2 or 1 }
    local function count(page) return page == 1 and 32 or #sp.list end
    function s:action(a)
      local n = count(self.page)
      local rows = math.ceil(n / 8)
      local col, row = (self.sel - 1) % 8, floor((self.sel - 1) / 8)
      if a == "left" then col = (col - 1) % 8
      elseif a == "right" then col = (col + 1) % 8
      elseif a == "up" then row = (row - 1) % rows
      elseif a == "down" then row = (row + 1) % rows
      elseif (a == "l" or a == "r") and #sp.list > 0 then
        self.page = 3 - self.page
        self.sel = math.min(self.sel, count(self.page))
        return sfx.play("move")
      elseif a == "b" then
        sfx.play("back")
        return gui.pop()
      elseif a == "a" then
        local pick = self.page == 1 and self.sel or sp.first + self.sel - 1
        sfx.play("select")
        return pickKit(c, tid, name, pick, done)
      else
        return
      end
      self.sel = math.min(row * 8 + col + 1, n)
      sfx.play("move")
    end
    function s:draw()
      gui.frame("EMBLEM", T[tid].city .. " " .. name)
      local n = count(self.page)
      for i = 1, n do
        local x, y = 18 + ((i - 1) % 8) * 36, 28 + floor((i - 1) / 8) * 36
        if i == self.sel then
          retro.rect(x - 2, y - 2, 36, 36, "white", 0.9)
          retro.rect(x - 1, y - 1, 34, 34, "night")
        end
        Logo.draw(self.page == 1 and i or sp.first + i - 1, x, y, 32, 1, 1, true)
      end
      local note, a, b
      if self.page == 1 then
        local t = T[self.sel]
        a, b = t.jersey, t.helmet
        note = self.sel == tid and (t.city .. " wears it today. Keep it.")
          or (t.city .. " wears it today. You take it and its colours, and " .. t.city .. " takes " .. T[tid].city .. "'s.")
      else
        local e = sp.list[self.sel]
        a, b = e.jersey, e.helmet
        note = e.name .. ". A spare emblem: no club in the league wears it."
      end
      retro.rect(12, 178, 14, 12, a)
      retro.rect(26, 178, 7, 12, b)
      for i, line in ipairs(retro.wrap(note, 266)) do txt(line, 40, 166 + i * 10, i == 1 and "white" or "silver") end
      txt(self.page == 1 and "THE LEAGUE'S 32" or "SPARE EMBLEMS", 308, 200, "slate", "right")
      local hints = { { "A", "CHOOSE" } }
      if #sp.list > 0 then hints[2] = { "L/R", self.page == 1 and "SPARE EMBLEMS" or "LEAGUE EMBLEMS" } end
      hints[#hints + 1] = { "B", "BACK" }
      gui.hints(hints)
    end
    gui.push(s)
  end

  -- Founding a club, second step: its name. The city's own, one that goes with a spare emblem, one from the
  -- spare names, or one he types.
  local function pickName(c, tid, done)
    local t = T[tid]
    local sp = Logo.spare()
    local names = { { name = t.name, note = "THE NAME " .. t.city .. " HAS TODAY" }, { name = "TYPE YOUR OWN", type = true, note = "UP TO TWELVE LETTERS" } }
    for i, e in ipairs(sp.list) do names[#names + 1] = { name = e.name, logo = sp.first + i - 1, note = "COMES WITH A SPARE EMBLEM" } end
    for _, n in ipairs(T.SPARE) do names[#names + 1] = { name = n } end
    local s = { list = gui.list(names, 10) }
    function s:action(a)
      if gui.move(self.list, a) then return end
      local e = gui.selected(self.list)
      if a == "b" then
        sfx.play("back")
        gui.pop()
      elseif a == "a" then
        sfx.play("select")
        if e.type then return gui.keyboard("NAME THE CLUB", "", 12, function(n) pickEmblem(c, tid, n, done) end) end
        pickEmblem(c, tid, e.name, done, e.logo)
      end
    end
    function s:draw()
      gui.frame("NAME THE CLUB", t.city)
      gui.drawList(self.list, 6, 34, 304, 17, function(e, x, y, on)
        if e.logo then Logo.draw(e.logo, x + 4, y - 3, 16, 1, 1, true) end
        txt(e.type and e.name or (t.city .. " " .. e.name), x + 26, y + 1, on and "white" or (e.type and "sun" or "cream"))
        if e.note then txt(e.note, x + 296, y + 1, on and "white" or "slate", "right") end
      end)
      gui.hints({ { "A", "CHOOSE" }, { "L", "PAGE" }, { "R", "PAGE" }, { "B", "BACK" } })
    end
    gui.push(s)
  end

  local function newCareer(slot, done)
    local c = K.new({ seed = os.time() % 100000000 + slot, coach = "COACH", slot = slot })
    local order = {}
    for tid = 1, 32 do order[tid] = { tid = tid, u = L.units(c, tid) } end
    -- found: he is choosing a city for a club of his own, not a club to take over as it stands.
    local function clubs(found, again)
      local s = { list = gui.list(order, 12) }
      function s:action(a)
        if gui.move(self.list, a) then return end
        local e = gui.selected(self.list)
        if a == "b" then
          sfx.play("back")
          gui.pop()
          return again()
        elseif a == "a" and found then
          sfx.play("select")
          pickName(c, e.tid, done)
        elseif a == "a" then
          gui.confirm("Take charge of the " .. T[e.tid].city .. " " .. T[e.tid].name .. "?", function()
            K.take(c, e.tid)
            terms(c, done)
          end, "TAKE THE JOB")
        end
      end
      function s:draw()
        gui.frame(found and "CHOOSE A CITY" or "CHOOSE A CLUB", "COACH " .. c.coach)
        txt("OFF", 222, 28, "slate", "right")
        txt("DEF", 250, 28, "slate", "right")
        txt("CITY", 300, 28, "slate", "right")
        gui.drawList(self.list, 6, 40, 304, 12, function(e, x, y, on)
          local t = T[e.tid]
          if not found then
            retro.rect(x + 3, y, 5, 7, t.jersey)
            retro.rect(x + 8, y, 3, 7, t.helmet)
          end
          txt(found and t.city or (t.city .. " " .. t.name), x + (found and 6 or 16), y, on and "white" or "cream")
          txt(floor(e.u.off + 0.5), x + 216, y, gui.ratingColor(e.u.off), "right")
          txt(floor(e.u.def + 0.5), x + 244, y, gui.ratingColor(e.u.def), "right")
          txt(string.rep("*", t.market), x + 296, y, "sun", "right")
        end)
        local e = gui.selected(self.list)
        txt(T.divName(T[e.tid].div) .. "   " .. T[e.tid].stadium, 10, 194, "silver")
        txt("KNOWN FOR", 10, 205, "slate")
        txt(T.identity(e.tid), 72, 205, "sun")
        gui.hints({ { "A", "CHOOSE" }, { "L", "PAGE" }, { "R", "PAGE" }, { "B", "BACK" } })
      end
      gui.push(s)
    end
    local function ask()
      gui.choose("YOUR CLUB", {
        { "TAKE OVER A CLUB", function() clubs(false, ask) end, "Its name, emblem, colours, ground and squad as they stand." },
        { "FOUND YOUR OWN", function() clubs(true, ask) end, "A city, then a name, then an emblem. The other 31 clubs carry on round it." },
      }, { must = true, width = 230, text = "Take over one of the 32 clubs, or pick a city and give its club a name and an emblem of your own." })
    end
    gui.keyboard("YOUR NAME, COACH", "", 10, function(name)
      c.coach = name
      ask()
    end)
  end

  -- The three career slots. open(career) is called with the one chosen.
  function O.slots(open)
    local s = { sel = 1 }
    local info = {}
    local function load()
      -- No career is open here, so every club is as the league list has it.
      T.custom(nil)
      for i = 1, 3 do info[i] = K.peek(i) end
    end
    load()
    function s:resume() load() end
    -- Under the three slots: the things to do without a career.
    local extras = {
      { "GREAT MOMENTS", "FAMOUS FINISHES, FOR MEDALS", "THE LADDER", function() return O.moments() end },
      { "EXHIBITION GAME", "ANY TWO CLUBS, ONE GAME", "SET IT UP", function() return O.exhibition() end },
      { "PRACTICE FIELD", "ANY DRILL, NO SCORE", "CHOOSE A DRILL", function() return O.practice() end },
    }
    function s:action(a)
      if a == "up" or a == "down" then
        self.sel = (self.sel - 1 + (a == "up" and -1 or 1)) % (3 + #extras) + 1
        sfx.play("move")
      elseif a == "a" then
        sfx.play("select")
        if self.sel > 3 then return extras[self.sel - 3][4]() end
        if info[self.sel] then
          local c = K.load(self.sel)
          if c then return open(c) end
          gui.message("DAMAGED SAVE", "This career cannot be read.", nil, "coral")
        else
          newCareer(self.sel, open)
        end
      elseif a == "x" and info[self.sel] then
        local slot = self.sel
        gui.confirm("Delete the career in slot " .. slot .. " for good?", function()
          K.delete(slot)
          load()
        end, "DELETE")
      end
    end
    function s:draw()
      gui.frame("CAREERS")
      for i = 1, 3 do
        local y = 27 + (i - 1) * 42
        local on = i == self.sel
        local e = info[i]
        skin.panel(14, y, 292, 39, on and 1 or 0.5)
        if on then
          retro.rect(14, y + 2, 292, 37, "steel", 0.45)
          skin.plate(6, y, 9, 39, skin.colors[1])
          skin.plate(17, y, 2, 39, skin.colors[2])
        end
        if e then
          Logo.draw(e.logo or e.team, 24, y + 4, 32, 1, 1, true)
          txt("COACH " .. e.coach, 62, y + 7, "white")
          txt(T[e.team].city .. " " .. (e.name or T[e.team].name), 62, y + 19, "cream")
          txt(e.year .. (e.phase == "off" and " OFFSEASON" or (e.phase == "post" and " PLAYOFFS" or " WEEK " .. e.week)), 296, y + 5, "sun", "right")
          txt(e.record, 296, y + 16, "white", "right")
          if e.titles > 0 then txt(e.titles .. (e.titles == 1 and " TITLE" or " TITLES"), 296, y + 27, "lime", "right") end
        else
          txt("SLOT " .. i, 26, y + 7, "slate")
          txt("EMPTY. START A NEW CAREER.", 26, y + 19, on and "white" or "slate")
        end
      end
      for i, x in ipairs(extras) do
        local y, on = 154 + (i - 1) * 19, self.sel == i + 3
        skin.panel(14, y, 292, 17, on and 1 or 0.5)
        if on then
          retro.rect(14, y + 2, 292, 15, "steel", 0.45)
          skin.plate(6, y, 9, 17, skin.colors[1])
          skin.plate(17, y, 2, 17, skin.colors[2])
        end
        if i == 1 then Honours.medal(3, 28, y + 3, false) else gui.logo(gui.LEAGUE, 26, y + 1, 16) end
        txt(x[1], 48, y + 5, on and "white" or "cream")
        txt(x[2], 298, y + 5, "slate", "right")
      end
      local hints = { { "A", self.sel > 3 and extras[self.sel - 3][3] or (info[self.sel] and "CONTINUE" or "NEW CAREER") } }
      if info[self.sel] then hints[2] = { "X", "DELETE" } end
      gui.hints(hints)
    end
    gui.reset()
    return gui.push(s)
  end
end
