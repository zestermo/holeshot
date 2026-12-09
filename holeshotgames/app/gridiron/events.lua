local P = require("gridiron.players")
local T = require("gridiron.teams")
local L = require("gridiron.league")

-- The things that happen around a club between games: a knock on the office door, a letter, a storm.
-- E.pick(C) may hand back one event for the week as plain data; E.resolve(C, inst, i) carries out a choice.
-- Events only ever touch cash, fans, morale, fitness, learning, a rating point or a trait. Nobody is ever
-- signed, cut or traded here, and the salary cap is never touched.
local E = {}
local floor, min, max = math.floor, math.min, math.max

local CHANCE = { reg = 0.45, post = 0.6, off = 0.5 }
local WRAP = 38
local EV, BY = {}, {}

local function ev(def)
  EV[#EV + 1] = def
  BY[def.id] = def
end

local function clamp(v, a, b)
  return max(a, min(b, v))
end

local function ovr(p)
  return P.overall(p)
end

local function has(p, id)
  return P.hasTrait(p, id)
end

local function room(p)
  return not p.tr or #p.tr < 2
end

local function stat(p, k)
  return p.st and p.st[k] or 0
end

local function fit(p)
  return p.inj == 0
end

local function field(p)
  return p.pos ~= "K" and p.pos ~= "P"
end

local OFF = { QB = true, RB = true, WR = true, TE = true, OL = true }
local function offence(p)
  return OFF[p.pos] == true
end

local function defence(p)
  return not OFF[p.pos] and field(p)
end

local function young(p)
  return p.age <= 24
end

local function money(n)
  local s = n < 0 and "-" or "+"
  n = math.abs(n)
  if n >= 1000 then return s .. string.format("$%.2fM", n / 1000) end
  return s .. "$" .. n .. "K"
end

local function signed(n)
  return (n >= 0 and "+" or "") .. n
end

local function myGame(C)
  local games = C.phase == "post" and C.post and C.post.games or (C.phase == "reg" and C.sched[C.week]) or {}
  for _, gm in ipairs(games) do
    if gm.h == C.team or gm.a == C.team then return gm, gm.h == C.team end
  end
end

local function live(C, id)
  local p = id and C.players[id]
  if p and not p.gone and p.team == C.team then return p end
end

-- Fills the names into a text: {p} {ps} {pos} for the player, {q} {qs} for a second one, {opp} {oppn} for the
-- opponent, {city} {team} {stad} {coach} for the club.
local function fill(C, text, d)
  local me = T[C.team]
  local p, q = d.p and C.players[d.p], d.q and C.players[d.q]
  local o = d.opp and T[d.opp]
  local map = {
    p = p and p.name or "A PLAYER", ps = p and P.short(p) or "A PLAYER", pos = p and P.FULL[p.pos] or "PLAYER",
    q = q and q.name or "A TEAMMATE", qs = q and P.short(q) or "A TEAMMATE",
    opp = o and o.city or "THE OPPONENT", oppn = o and o.name or "OPPONENTS",
    city = me.city, team = me.name, stad = me.stadium, coach = C.coach,
  }
  return (text:gsub("{(%a+)}", function(k) return map[k] or "{" .. k .. "}" end))
end

local function wrapInto(out, text)
  local line = ""
  for word in text:gmatch("%S+") do
    if #line > 0 and #line + 1 + #word > WRAP then
      out[#out + 1] = line
      line = word
    else
      line = #line > 0 and line .. " " .. word or word
    end
  end
  if #line > 0 then out[#out + 1] = line end
end

-- ---------------------------------------------------------------- what a choice can do

-- The tools a choice works with. Every change is clamped here, and every change is written down so the player
-- is told exactly what happened.
local function actor(C, d)
  local t = C.teams[C.team]
  local g = L.g
  local a = { C = C, t = t, p = live(C, d.p), q = live(C, d.q), opp = d.opp }
  local said, notes = {}, {}
  local sum = { cash = 0, fans = 0 }

  local function note(text)
    notes[#notes + 1] = text
  end

  function a.say(text)
    said[#said + 1] = fill(C, text, d)
  end

  function a.roll(chance)
    return g:random() < chance
  end

  function a.roster(f)
    local out = {}
    for _, p in ipairs(L.roster(C, C.team)) do
      if not f or f(p) then out[#out + 1] = p end
    end
    return out
  end

  function a.rand(f)
    local list = a.roster(f)
    if #list > 0 then return list[g:random(#list)] end
  end

  function a.cash(n)
    n = floor(n)
    t.cash = t.cash + n
    sum.cash = sum.cash + n
    if C.ledger then C.ledger.events = (C.ledger.events or 0) + n end
  end

  function a.fans(n)
    local before = t.fans
    t.fans = clamp(t.fans + n, 10, 100)
    sum.fans = sum.fans + (t.fans - before)
  end

  function a.mor(p, n)
    if not p then return end
    p.mor = clamp(p.mor + n, 5, 99)
    note(P.short(p) .. " morale " .. signed(n) .. ".")
  end

  -- Morale for the whole roster, or for the part of it that f picks out.
  function a.team(n, f, label)
    for _, p in ipairs(a.roster(f)) do p.mor = clamp(p.mor + n, 5, 99) end
    note((label or "Team") .. " morale " .. signed(n) .. ".")
  end

  function a.xp(p, n)
    if not p then return end
    p.xp = clamp((p.xp or 0) + n, 0, 100)
    note(P.short(p) .. (n >= 0 and " learns from it." or " loses ground in practice."))
  end

  function a.teamXp(n, f, label)
    for _, p in ipairs(a.roster(f)) do p.xp = clamp((p.xp or 0) + n, 0, 100) end
    note((label or "The team") .. (n >= 0 and " gets good work in." or " loses practice time."))
  end

  function a.hurt(p, weeks)
    if not p then return end
    weeks = clamp(weeks, 1, 4)
    if has(p, "ironman") then weeks = max(1, weeks - 1) end
    p.inj = min(8, p.inj + weeks)
    note(P.short(p) .. " is out " .. p.inj .. (p.inj == 1 and " week." or " weeks."))
    L.news(C, P.short(p) .. " (" .. p.pos .. ") IS HURT. OUT " .. p.inj .. (p.inj == 1 and " WEEK." or " WEEKS."))
  end

  function a.heal(p, weeks)
    if not p or p.inj <= 0 then return end
    p.inj = max(0, p.inj - weeks)
    note(p.inj == 0 and P.short(p) .. " is fit to play." or P.short(p) .. " is now out " .. p.inj .. (p.inj == 1 and " week." or " weeks."))
  end

  -- One rating moves by one or two points, never more.
  function a.rate(p, i, n)
    if not p then return end
    n = clamp(n, -2, 2)
    local before = p.r[i]
    p.r[i] = clamp(before + n, 20, 99)
    if p.r[i] ~= before then
      local name = i <= 8 and P.COMMON[i] or P.DEF[p.pos].skills[i - 8]
      note(P.short(p) .. " " .. name .. " " .. signed(p.r[i] - before) .. ".")
    end
  end

  function a.trait(p, id)
    if not p or not P.TRAITS[id] or has(p, id) or not room(p) then return false end
    if id == "deep" and p.pos ~= "WR" then return false end
    if id == "hawk" and p.pos ~= "CB" and p.pos ~= "S" then return false end
    p.tr = p.tr or {}
    p.tr[#p.tr + 1] = id
    note(P.short(p) .. " is now " .. P.TRAITS[id].name .. ".")
    L.news(C, P.short(p) .. " (" .. p.pos .. ") EARNS A NAME: " .. P.TRAITS[id].name .. ".")
    return true
  end

  function a.untrait(p, id)
    if not p or not has(p, id) then return false end
    for i, tr in ipairs(p.tr) do
      if tr == id then
        table.remove(p.tr, i)
        break
      end
    end
    if #p.tr == 0 then p.tr = nil end
    note(P.short(p) .. " is no longer " .. P.TRAITS[id].name .. ".")
    return true
  end

  function a.focus(i)
    C.focus = clamp(i, 1, 4)
    note("Training this week: " .. require("gridiron.career").FOCUS[C.focus].name .. ".")
  end

  function a.price(n)
    local before = C.price or 60
    C.price = clamp(before + n, 20, 160)
    if C.price ~= before then note("Tickets are now $" .. C.price .. ".") end
  end

  function a.news(text)
    L.news(C, fill(C, text, d))
  end

  function a.lines()
    local out = {}
    for _, s in ipairs(said) do wrapInto(out, s) end
    local tail = {}
    if sum.cash ~= 0 then tail[#tail + 1] = "Cash " .. money(sum.cash) .. "." end
    if sum.fans ~= 0 then tail[#tail + 1] = "Fans " .. signed(floor(sum.fans + (sum.fans >= 0 and 0.5 or -0.5))) .. "." end
    for _, s in ipairs(notes) do tail[#tail + 1] = s end
    if #tail > 0 then wrapInto(out, table.concat(tail, " ")) end
    if #out == 0 then out[1] = "Nothing changes." end
    return out
  end

  return a
end

-- ---------------------------------------------------------------- the regular season

-- An event: id, w (weight), phase ("reg" unless given), title, text, and two or three choices
-- { label, note, fn(a) }. Optional: need(x) says when it can happen, who(x) and who2(x) find its people (no
-- player found means no event), home = true or false, div = true (a division game), wk = { first, last },
-- alive (playoffs: still in or already out), stage = { first, last } (offseason steps), traits = { ids it can
-- hand out }.

ev({ id = "street_fair", w = 8, title = "STREET FAIR",
  text = "A street fair two blocks from {stad} wants players to hand out prizes on Thursday evening. It would cost you part of a practice.",
  choices = {
    { "SEND THE TEAM", "The neighbourhood loves it. The week's work suffers a little.", function(a) a.fans(3) a.team(2) a.teamXp(-2) end },
    { "SEND A CHEQUE", "Pay for the bouncy castle and keep practising.", function(a) a.cash(-150) a.fans(1) end },
    { "SAY NO", "Football comes first. Some will call it cold.", function(a) a.fans(-1) end },
  } })

ev({ id = "radio_show", w = 7, title = "ON THE AIR",
  text = "The biggest sports station in {city} offers you a weekly call-in show. Fans would hear from the coach himself, every word of it.",
  choices = {
    { "TAKE THE SHOW", "Fans like an open door. One loose sentence can sting the locker room.", function(a)
      a.fans(2)
      a.cash(120)
      if a.roll(0.25) then
        a.say("A caller baits you into naming names. The players heard it.")
        a.team(-3)
      end
    end },
    { "DECLINE", "Nothing gained, nothing said.", function(a) a.say("The station books a retired kicker instead.") end },
  } })

ev({ id = "rain_week", w = 8, wk = { 5, 17 }, title = "FOUR DAYS OF RAIN",
  text = "It has rained on {city} since Monday and the practice field is a pond. The groundsman just shakes his head.",
  choices = {
    { "PRACTISE ANYWAY", "Good work in bad footing. Somebody may slip.", function(a)
      a.teamXp(3)
      if a.roll(0.22) then
        local p = a.rand(function(p) return fit(p) and field(p) end)
        a.say("A cleat sticks in the mud and a knee goes the wrong way.")
        a.hurt(p, 1)
      end
    end },
    { "RENT THE DOME", "An indoor field across town. It is not cheap.", function(a) a.cash(-160) a.teamXp(2) end },
    { "GIVE THEM A DAY", "Dry socks and a film session. Players will thank you.", function(a) a.team(3) end },
  } })

ev({ id = "food_carts", w = 7, home = true, title = "FOOD CARTS",
  text = "A dozen food cart owners want to line the plaza outside {stad} on game days. Your own concession stands are not pleased.",
  choices = {
    { "LET THEM IN", "Charge a pitch fee. Fans get better lunches.", function(a) a.cash(220) a.fans(2) end },
    { "KEEP THEM OUT", "Protect the stands you already run.", function(a) a.cash(80) a.fans(-1) end },
  } })

ev({ id = "bridge_works", w = 7, home = true, title = "BRIDGE CLOSED",
  text = "The city closes the main bridge to {stad} for repairs on game day. Thousands of fans will be stuck on the wrong side of the river.",
  choices = {
    { "RUN SHUTTLE BUSES", "Hire buses from the park-and-ride lots.", function(a) a.cash(-180) a.fans(2) end },
    { "POST A MAP", "Tell them to leave early and hope.", function(a)
      if a.roll(0.6) then
        a.say("Kickoff comes with whole sections still in traffic.")
        a.fans(-3)
      else
        a.say("The fans find a way. They always do.")
      end
    end },
  } })

ev({ id = "sleeve_patch", w = 7, title = "A PATCH ON THE SLEEVE",
  text = "A regional tyre chain offers cash to put its badge on the shoulder of every {team} shirt for the rest of the year.",
  choices = {
    { "TAKE THE DEAL", "Money now. Purists will grumble.", function(a) a.cash(650) a.fans(-1) end },
    { "ASK FOR MORE", "They may pay up. They may walk.", function(a)
      if a.roll(0.4) then
        a.say("They blink first and nearly double the offer.")
        a.cash(1150)
        a.fans(-1)
      else
        a.say("They take the badge to a hockey team instead.")
      end
    end },
    { "KEEP IT CLEAN", "The shirt stays as it is.", function(a) a.fans(1) end },
  } })

ev({ id = "grudge_night", w = 7, title = "GRUDGE NIGHT",
  text = "The local drag strip invites the whole roster to Friday grudge night: free hot dogs and a seat by the start line.",
  choices = {
    { "LOAD THE BUS", "A night out together. Late to bed before a game.", function(a)
      a.team(5)
      a.fans(1)
      if a.roll(0.12) then
        local p = a.rand(function(p) return fit(p) and field(p) end)
        a.say("Somebody tries to push-start a stalled coupe and pulls a hamstring.")
        a.hurt(p, 1)
      end
    end },
    { "CURFEW STANDS", "Eyes on Sunday. Not everyone will be happy.", function(a) a.team(-2) a.teamXp(2) end },
  } })

ev({ id = "car_wash", w = 6, title = "CHARITY CAR WASH",
  text = "Your players want to run a charity car wash in the stadium lot on their day off, in full uniform, for the children's ward.",
  choices = {
    { "GRAB A SPONGE", "Join them. The cameras will be there.", function(a) a.fans(3) a.team(3) end },
    { "LET THEM RUN IT", "Their idea, their afternoon.", function(a) a.fans(2) a.team(1) end },
    { "TOO RISKY", "Wet tarmac and tired legs. Call it off.", function(a) a.team(-3) a.fans(-1) end },
  } })

ev({ id = "fake_tickets", w = 6, home = true, title = "FAKE TICKETS",
  text = "Hundreds of fans turn up at {stad} holding forged tickets bought outside. They paid real money and they are angry at you.",
  choices = {
    { "FIND THEM SEATS", "Honour every one this once and eat the cost.", function(a) a.cash(-260) a.fans(3) end },
    { "TURN THEM AWAY", "It is not the club's fault. It will still be the club's name in the paper.", function(a) a.fans(-3) end },
  } })

ev({ id = "torn_turf", w = 7, home = true, need = function(x) return x.fac.stadium <= 3 end, title = "TORN TURF",
  text = "A tractor pull the old owners booked years ago has chewed up one end of the field at {stad}.",
  choices = {
    { "LAY NEW SOD", "Costly, and done by Sunday.", function(a) a.cash(-420) end },
    { "ROLL IT FLAT", "Cheap. Ankles do not like it.", function(a)
      a.cash(-40)
      if a.roll(0.3) then
        local p = a.rand(function(p) return fit(p) and field(p) end)
        a.say("The seam opens in a walkthrough.")
        a.hurt(p, 2)
      else
        a.say("It holds. This time.")
      end
    end },
  } })

ev({ id = "flu_bug", w = 7, wk = { 6, 17 }, title = "A BUG GOES ROUND",
  text = "Half the defensive meeting room is coughing. The doctor says it will run through the building if you let it.",
  choices = {
    { "SEND THEM HOME", "Rest the whole squad and lose the week's drills.", function(a) a.focus(3) a.teamXp(-2) end },
    { "PUSH THROUGH", "Practise as planned. Some may not make Sunday.", function(a)
      a.teamXp(2)
      if a.roll(0.4) then
        a.say("By Friday two of them cannot get out of bed.")
        a.hurt(a.rand(function(p) return fit(p) and defence(p) end), 1)
        a.hurt(a.rand(function(p) return fit(p) and field(p) end), 1)
      else
        a.say("Soup, sleep and stubbornness see them through.")
      end
    end },
    { "CALL THE DOCTORS IN", "Medicine for everyone, paid by the club.", function(a)
      a.cash(-150)
      if a.t.fac.medical < 3 and a.roll(0.2) then a.hurt(a.rand(function(p) return fit(p) and field(p) end), 1) end
    end },
  } })

ev({ id = "plan_leaked", w = 6, title = "THE PLAN IS OUT",
  text = "This morning's paper prints three pages of your game plan against {opp}. Somebody in the building talked.",
  choices = {
    { "TEAR IT UP", "A new plan in three days. Long nights.", function(a) a.team(-2) a.focus(4) end },
    { "FIND THE LEAK", "A hunt can clear the air or poison it.", function(a)
      if a.roll(0.5) then
        a.say("An intern owns up before lunch. The room relaxes.")
        a.team(3)
      else
        a.say("Nobody owns up and everybody feels accused.")
        a.team(-5)
      end
    end },
    { "SHRUG IT OFF", "They still have to stop it.", function(a) a.say("You tell the press you hope they enjoyed the reading.") a.fans(1) end },
  } })

ev({ id = "angry_banner", w = 9, need = function(x) return x.strk <= -3 end, title = "A BANNER IN THE STANDS",
  text = "After another loss, fans in the cheap seats hold up a bedsheet that reads: {coach} OUT. It makes the evening news.",
  choices = {
    { "MEET THEM", "Coffee with the supporters' club. Listen more than you talk.", function(a) a.fans(3) end },
    { "WIN AND IT GOES", "Say nothing and get back to work.", function(a) a.teamXp(2) a.fans(-1) end },
    { "BAN BANNERS", "Your stadium, your rules. They will remember.", function(a) a.fans(-5) end },
  } })

ev({ id = "city_buzz", w = 9, need = function(x) return x.strk >= 4 end, title = "THE CITY IS BUZZING",
  text = "{city} has caught the fever. Shop windows are painted in club colours and the mayor wants an open practice in the park.",
  choices = {
    { "OPEN PRACTICE", "Thousands will come. It will not be a real practice.", function(a) a.fans(4) a.team(2) a.teamXp(-2) end },
    { "HEADS DOWN", "The streak is not finished. Neither is the work.", function(a) a.teamXp(3) end },
  } })

ev({ id = "bus_breaks", w = 6, home = false, title = "STRANDED",
  text = "The team bus dies on the motorway shoulder two hours from the hotel in {opp}. Steam everywhere.",
  choices = {
    { "CHARTER ANOTHER", "Pay whatever the nearest coach firm asks.", function(a) a.cash(-140) end },
    { "WAIT FOR THE TOW", "Free, slow and miserable.", function(a) a.team(-3) end },
    { "EVERYBODY PUSH", "The linemen think it is funny.", function(a)
      if a.roll(0.5) then
        a.say("It bump-starts on the second try. They talk about it all night.")
        a.team(4)
      else
        a.say("It does not start. Now everyone is tired as well.")
        a.team(-4)
      end
    end },
  } })

ev({ id = "hotel_alarm", w = 6, home = false, title = "3 A.M. FIRE ALARM",
  text = "The hotel alarm goes off at three in the morning before the game in {opp}. Nobody finds a fire. Nobody finds the culprit either.",
  choices = {
    { "LET THEM SLEEP IN", "Cancel the morning walkthrough.", function(a) a.team(2) a.teamXp(-2) end },
    { "KEEP THE SCHEDULE", "Tired but drilled.", function(a) a.team(-3) end },
  } })

ev({ id = "trash_talk", w = 8, div = true, title = "BULLETIN BOARD",
  text = "A {opp} linebacker tells a reporter the {team} are soft and their coach is softer. It is division week.",
  choices = {
    { "PIN IT UP", "Let the players read it every morning.", function(a) a.team(4) end },
    { "ANSWER BACK", "Give the press a line of your own. Fans enjoy a feud.", function(a)
      a.fans(2)
      if a.roll(0.3) then
        a.say("Your own hotheads take it as permission.")
        a.team(-2)
      end
    end },
    { "NO COMMENT", "Sunday will do the talking.", function(a) end },
  } })

ev({ id = "film_crew", w = 6, title = "CAMERAS IN THE BUILDING",
  text = "A documentary crew wants a week behind the scenes with the {team}: meetings, meals, the lot.",
  choices = {
    { "ROLL CAMERAS", "A fee and a wider audience. Players act differently when filmed.", function(a) a.cash(380) a.fans(2) a.team(-2) end },
    { "NO CAMERAS", "What happens in the building stays there.", function(a) a.team(1) end },
  } })

ev({ id = "misprint", w = 6, title = "FIVE THOUSAND TYPOS",
  text = "The shop takes delivery of five thousand shirts with {city} spelled wrong across the chest.",
  choices = {
    { "SELL THEM ANYWAY", "Call them collector's items and see who laughs.", function(a)
      if a.roll(0.55) then
        a.say("They sell out in a day. People queue for the mistake.")
        a.cash(320)
        a.fans(2)
      else
        a.say("The joke is on the club all week.")
        a.cash(60)
        a.fans(-2)
      end
    end },
    { "SEND THEM BACK", "Eat the print run and wait for good ones.", function(a) a.cash(-150) end },
    { "GIVE THEM AWAY", "A shelter drive in club colours, more or less.", function(a) a.cash(-150) a.fans(3) end },
  } })

ev({ id = "flicker", w = 6, home = true, need = function(x) return x.fac.stadium <= 3 end, title = "THE LIGHTS FLICKER",
  text = "One bank of floodlights at {stad} went dark twice in testing. The electrician sucks his teeth.",
  choices = {
    { "REWIRE IT NOW", "Overtime rates all week.", function(a) a.cash(-480) end },
    { "RISK IT", "It will probably hold for one more game.", function(a)
      if a.roll(0.3) then
        a.say("It goes dark in the third quarter. Twenty minutes of fans booing the ceiling.")
        a.fans(-4)
        a.cash(-200)
      else
        a.say("The lights stay on.")
      end
    end },
  } })

ev({ id = "ward_letter", w = 7, who = function(x) return x.find(function(p) return fit(p) end, true) end, title = "A LETTER",
  text = "A nine-year-old on the children's ward writes to ask if {p} is real, and if he could come and prove it.",
  choices = {
    { "SEND HIM TODAY", "He misses an afternoon of practice.", function(a) a.fans(3) a.mor(a.p, 4) a.xp(a.p, -2) end },
    { "SEND A SIGNED BALL", "Kind, quick and a little less than was asked.", function(a) a.fans(1) end },
  } })

ev({ id = "practice_fight", w = 7, who = function(x) return x.find(function(p) return fit(p) and offence(p) and field(p) end) end,
  who2 = function(x) return x.find(function(p) return fit(p) and defence(p) end) end, title = "FISTS IN PRACTICE",
  text = "{p} and {q} are pulled apart twice in one drill. Helmets come off. The whole squad stops to watch.",
  choices = {
    { "FINE THEM BOTH", "Order restored. Two unhappy men.", function(a) a.mor(a.p, -4) a.mor(a.q, -4) a.rate(a.p, P.DIS, 1) end },
    { "LET IT BURN OUT", "Sometimes it clears the air. Sometimes someone gets hurt.", function(a)
      if a.roll(0.55) then
        a.say("They shake hands at the water cooler. Practice has an edge for the rest of the week.")
        a.team(2)
        a.teamXp(2)
      else
        a.say("Round three ends with a hand in an ice bucket.")
        a.hurt(a.roll(0.5) and a.p or a.q, 1)
      end
    end },
    { "EVERYBODY RUNS", "The whole team pays in laps.", function(a) a.team(-2) a.teamXp(2) end },
  } })

ev({ id = "cold_snap", w = 7, wk = { 12, 17 }, title = "COLD SNAP",
  text = "The forecast for Sunday is well below freezing with a wind off the river. The equipment man asks what you want on the sideline.",
  choices = {
    { "HEATED BENCHES", "Rent the lot. Warm hands catch footballs.", function(a) a.cash(-130) a.team(2) end },
    { "TOUGH IT OUT", "Free. Cold muscles pull.", function(a)
      if a.roll(0.18) then
        a.hurt(a.rand(function(p) return fit(p) and field(p) end), 1)
      else
        a.say("They complain. They cope.")
        a.team(-1)
      end
    end },
  } })

ev({ id = "tailgate_rule", w = 6, title = "TAILGATE RULES",
  text = "The council wants to ban grills and open tailgates in the lots around {stad}. The supporters' club is furious.",
  choices = {
    { "FIGHT IT", "Lawyers cost money. Fans remember who stood with them.", function(a) a.cash(-220) a.fans(4) end },
    { "GO ALONG", "Keep the council sweet.", function(a) a.fans(-3) a.cash(100) end },
  } })

ev({ id = "old_coach", w = 5, title = "THE MAN BEFORE YOU",
  text = "The coach you replaced has a newspaper column now, and this week it is about everything you are doing wrong.",
  choices = {
    { "FIRE BACK", "The press room will love it. The result is a coin toss.", function(a)
      if a.roll(0.5) then
        a.say("Your answer gets the bigger laugh.")
        a.fans(2)
      else
        a.say("It reads as thin-skinned.")
        a.fans(-2)
      end
    end },
    { "LET IT LIE", "He has a column. You have a team.", function(a) end },
    { "INVITE HIM IN", "Lunch at the facility, cameras welcome.", function(a) a.fans(1) a.team(1) end },
  } })

ev({ id = "kit_stolen", w = 5, home = false, title = "THE TRUCK IS GONE",
  text = "The equipment truck vanishes from the hotel car park in {opp}. Pads, cleats and three hundred rolls of tape, all gone.",
  choices = {
    { "BUY IT ALL AGAIN", "Every sports shop in town does well today.", function(a) a.cash(-320) end },
    { "BORROW FROM THE HOSTS", "They agree, grinning. Nothing quite fits.", function(a) a.team(-3) a.cash(-60) end },
  } })

ev({ id = "club_ale", w = 5, title = "A BEER WITH YOUR NAME ON",
  text = "A small brewery across the river wants to bottle an ale in club colours and call it after the {team}.",
  choices = {
    { "SIGN THE LICENCE", "A royalty on every case.", function(a) a.cash(380) a.fans(1) end },
    { "ROOT BEER ONLY", "Family club. They can make a soda.", function(a) a.cash(150) a.fans(2) end },
    { "NO THANKS", "The badge is not for sale by the bottle.", function(a) end },
  } })

ev({ id = "naming_gift", w = 5, title = "A GENEROUS FAN",
  text = "A car dealer who has held season tickets for thirty years offers a large gift if the weight room carries his name.",
  choices = {
    { "TAKE THE GIFT", "It is only a sign over a door.", function(a) a.cash(800) a.fans(-1) end },
    { "THANK HIM, DECLINE", "Some things stay the club's own.", function(a) a.fans(1) end },
  } })

ev({ id = "mascot_down", w = 6, home = true, title = "MASCOT DOWN",
  text = "The mascot's half-time stunt on a mini-bike ends in the advertising boards. He is fine. The costume is not.",
  choices = {
    { "NEW COSTUME", "Same character, fresh fur.", function(a) a.cash(-80) a.fans(1) end },
    { "FAN DESIGN VOTE", "Let the kids draw the next one.", function(a) a.cash(-160) a.fans(3) end },
    { "RETIRE HIM", "No more stunts. No more mascot.", function(a) a.fans(-3) end },
  } })

ev({ id = "bad_call", w = 9, need = function(x) return x.week > 1 and x.margin and x.margin < 0 and x.margin >= -3 end, title = "ROBBED",
  text = "Sunday's loss turned on a call that every replay says was wrong. The league office has not rung back.",
  choices = {
    { "BLAST THE OFFICIALS", "Players and fans will cheer. The league will send a bill.", function(a) a.cash(-150) a.fans(3) a.team(3) end },
    { "TAKE THE HIGH ROAD", "No fine. A flat locker room.", function(a) a.team(-1) end },
  } })

ev({ id = "big_win", w = 9, need = function(x) return x.week > 1 and x.margin and x.margin >= 17 end, title = "A BIG WIN",
  text = "Sunday was a rout. The players are loud in the hallway and somebody has brought a cake.",
  choices = {
    { "EXTRA DAY OFF", "They earned it.", function(a) a.team(5) end },
    { "BACK TO WORK", "Good teams get better on Mondays.", function(a) a.teamXp(3) a.team(-1) end },
  } })

ev({ id = "big_loss", w = 10, need = function(x) return x.week > 1 and x.margin and x.margin <= -17 end, title = "A LONG MONDAY",
  text = "Sunday was a beating. The film is worse than the score. The room is waiting to see what you do.",
  choices = {
    { "TEAR INTO THEM", "It can light a fire. It can lose a room.", function(a)
      if a.roll(0.5) then
        a.say("Nobody argues. Practice is ferocious.")
        a.team(3)
        a.teamXp(4)
      else
        a.say("They stop listening halfway through.")
        a.team(-6)
      end
    end },
    { "CALM AND FILM", "Fix it play by play.", function(a) a.focus(4) a.team(1) end },
    { "PLAYERS ONLY", "Leave the room and let them sort it out.", function(a)
      if a.rand(function(p) return has(p, "leader") end) then
        a.say("Your leaders take the floor. It goes well.")
        a.team(6)
      elseif a.roll(0.5) then
        a.team(3)
      else
        a.say("Without a strong voice in there it turns into blame.")
        a.team(-3)
      end
    end },
  } })

ev({ id = "flooded_lot", w = 5, home = true, title = "THE EAST LOT IS A LAKE",
  text = "A burst water main has flooded the east car park at {stad} and lifted half the tarmac.",
  choices = {
    { "REPAVE IT", "Crews working nights until Sunday.", function(a) a.cash(-360) a.fans(1) end },
    { "CLOSE THE LOT", "Fans can park a mile away and walk.", function(a) a.fans(-2) end },
  } })

ev({ id = "car_show", w = 6, home = false, title = "CHROME ON THE TARMAC",
  text = "A classic car club wants the stadium car park for a show on the Sunday you are away in {opp}.",
  choices = {
    { "RENT THEM THE LOT", "Easy money for an empty car park.", function(a) a.cash(260) end },
    { "MAKE IT A CLUB DAY", "Lower fee, a watch party on the big screen, shirts on sale.", function(a) a.cash(160) a.fans(3) end },
  } })

ev({ id = "dragster_pregame", w = 5, home = true, title = "FIRE IT UP",
  text = "A speed shop wants to fire up a nitro dragster at midfield before kickoff. The noise alone would be worth the ticket.",
  choices = {
    { "DO IT", "The crowd goes wild. The turf may not.", function(a)
      a.fans(3)
      a.cash(200)
      if a.roll(0.15) then
        a.say("It leaves a scorched stripe from the logo to the forty.")
        a.cash(-300)
      end
    end },
    { "PARK IT OUTSIDE", "On show by the gates, engine off.", function(a) a.fans(1) a.cash(100) end },
    { "NOT ON MY GRASS", "The groundsman buys you a drink.", function(a) end },
  } })

ev({ id = "kids_camp", w = 6, title = "KIDS' CAMP",
  text = "Three hundred local children are signed up for a football camp on the players' day off. Somebody has to coach them.",
  choices = {
    { "ALL HANDS", "Every player on the field. A tired squad on Wednesday.", function(a) a.fans(4) a.team(-2) end },
    { "VOLUNTEERS ONLY", "Whoever wants to come.", function(a) a.fans(2) a.team(1) end },
  } })

ev({ id = "price_grumble", w = 9, need = function(x) return x.price >= 80 end, title = "PRICED OUT",
  text = "A fan group hands in a petition with eight thousand names. It says a family can no longer afford a Sunday at {stad}.",
  choices = {
    { "CUT PRICES", "Ten dollars off every seat.", function(a) a.price(-10) a.fans(3) end },
    { "A FAMILY SECTION", "Cheap seats in one corner, the rest as they are.", function(a) a.cash(-120) a.fans(2) end },
    { "HOLD THE LINE", "The seats sell. For now.", function(a) a.fans(-2) end },
  } })

ev({ id = "sold_out", w = 8, need = function(x) return x.fans >= 72 and x.price <= 65 end, title = "NOT A SEAT TO BE HAD",
  text = "Every home game is selling out within the hour and the touts are doing better than the club is.",
  choices = {
    { "RAISE PRICES", "Ten dollars on every seat.", function(a) a.price(10) a.fans(-1) end },
    { "KEEP THEM LOW", "Full and loud, and loved for it.", function(a) a.fans(2) end },
  } })

ev({ id = "empty_seats", w = 9, need = function(x) return x.fans <= 48 end, title = "ROWS OF EMPTY SEATS",
  text = "The television cameras have started avoiding the upper deck at {stad}. There is nobody in it.",
  choices = {
    { "GIVEAWAY NIGHT", "A free scarf for everyone through the gate.", function(a) a.cash(-300) a.fans(4) end },
    { "SCHOOLS DAY", "Free seats for every school team in the county.", function(a) a.cash(-100) a.fans(2) end },
    { "WINNING FIXES IT", "Spend nothing. Hope.", function(a) end },
  } })

ev({ id = "thin_wallet", w = 12, need = function(x) return x.cash < 1500 end, title = "THE BANK CALLS",
  text = "The accounts are nearly bare and the bank would like a word. The finance director has two ideas and likes neither.",
  choices = {
    { "SELL THE GATE NAME", "A sponsor's name over the main entrance for a year.", function(a) a.cash(2400) a.fans(-4) end },
    { "TIGHTEN BELTS", "Cheaper flights, cheaper lunches.", function(a) a.cash(500) a.team(-3) end },
    { "RIDE IT OUT", "Something will turn up.", function(a) end },
  } })

ev({ id = "deep_pockets", w = 8, need = function(x) return x.cash > 30000 end, title = "MONEY IN THE BANK",
  text = "The players have noticed the club is flush. A delegation of veterans arrives with a short list of comforts.",
  choices = {
    { "BETTER TRAVEL", "Bigger seats and a proper chef on the road.", function(a) a.cash(-1200) a.team(6) end },
    { "A WIN BONUS POOL", "Cash for the locker room to share.", function(a) a.cash(-800) a.team(4) end },
    { "SAVE IT", "The money is for buildings.", function(a) a.team(-2) end },
  } })

ev({ id = "sponsor_dinner", w = 6, need = function(x) return x.fac.offices >= 2 end,
  who = function(x) return x.find(function(p) return fit(p) end, true) end, title = "SPONSORS' DINNER",
  text = "Your biggest backer is hosting a dinner and has hinted that a famous face at the top table would be noticed. He means {p}.",
  choices = {
    { "SEND HIM", "He would rather be anywhere else.", function(a) a.cash(520) a.mor(a.p, -3) end },
    { "GO YOURSELF", "You are less famous and cheaper to impress.", function(a) a.cash(240) end },
  } })

ev({ id = "scout_tip", w = 6, title = "A NOTE FROM THE SCOUTS",
  text = "An advance scout has found a tell in how {opp} line up their protection. It needs film time to make use of.",
  choices = {
    { "STUDY IT", "Switch this week's training to film.", function(a) a.focus(4) end },
    { "STICK TO THE PLAN", "Keep the week as it was.", function(a) a.teamXp(1) end },
  } })

ev({ id = "new_therapy", w = 8, need = function(x) return x.fac.medical >= 2 end,
  who = function(x) return x.find(function(p) return p.inj >= 2 and ovr(p) >= 68 end, true) end, title = "A NEW TREATMENT",
  text = "The medical staff want to try a new course of treatment on {p}. It is safe, they say, but it does not always take.",
  choices = {
    { "TRY IT", "It may bring him back sooner. A small chance of a setback.", function(a)
      a.cash(-90)
      if a.roll(0.6) then
        a.heal(a.p, 1)
      elseif a.roll(0.3) then
        a.say("The swelling comes back.")
        a.hurt(a.p, 1)
      else
        a.say("No change.")
      end
    end },
    { "BY THE BOOK", "The usual rehab, the usual time.", function(a) a.mor(a.p, 1) end },
  } })

ev({ id = "back_early", w = 10, who = function(x) return x.find(function(p) return p.inj >= 2 and p.inj <= 4 and ovr(p) >= 72 end, true) end,
  title = "HE WANTS TO PLAY",
  text = "{p} is in your office with his pads on. The doctors say {ps} needs more time. He says he feels fine.",
  choices = {
    { "CLEAR HIM", "He plays on Sunday. If it goes again it goes badly.", function(a)
      a.heal(a.p, 8)
      a.mor(a.p, 5)
      if a.roll(0.35) then
        a.say("It goes again in Friday's walkthrough.")
        a.hurt(a.p, 3)
        a.rate(a.p, P.DUR, -1)
      end
    end },
    { "SIT HIM DOWN", "The doctors decide. He sulks.", function(a) a.mor(a.p, -4) end },
  } })

ev({ id = "hothead_blowup", w = 10, who = function(x) return x.find(function(p) return has(p, "hothead") and fit(p) end) end, title = "HELMET, MEET WALL",
  text = "{p} throws his helmet through the meeting-room whiteboard after a correction in film. It is not the first time.",
  choices = {
    { "SEND HIM HOME", "A day away to think. The room approves.", function(a)
      a.mor(a.p, -10)
      a.team(2)
      if a.roll(0.25) then
        a.say("He comes back quiet, and stays that way.")
        a.untrait(a.p, "hothead")
      end
    end },
    { "FINE HIM", "A week's wages to the players' fund.", function(a) a.mor(a.p, -5) a.rate(a.p, P.DIS, 1) end },
    { "LAUGH IT OFF", "He is who he is. Others notice the double standard.", function(a) a.mor(a.p, 3) a.team(-2) end },
  } })

ev({ id = "hothead_press", w = 8, who = function(x) return x.find(function(p) return has(p, "hothead") end) end, title = "ON THE RECORD",
  text = "{p} tells a reporter the play calling has been timid all year. The quote is on every back page in {city}.",
  choices = {
    { "TALK TO HIM", "Behind a closed door, man to man.", function(a)
      if a.roll(0.6) then
        a.say("He apologises to the room the next morning.")
        a.team(2)
      else
        a.say("He repeats it to your face.")
        a.mor(a.p, -4)
      end
    end },
    { "BENCH HIM IN PRACTICE", "Second team for a week of drills.", function(a) a.mor(a.p, -8) a.xp(a.p, -4) a.team(1) end },
    { "AGREE IN PUBLIC", "Say he has a point. Fans love candour.", function(a) a.fans(2) a.mor(a.p, 4) a.team(-1) end },
  } })

ev({ id = "mentor_class", w = 9, who = function(x) return x.find(function(p) return has(p, "mentor") end) end,
  who2 = function(x, p) return x.find(function(q) return q ~= p and q.pos == p.pos and young(q) end) end, title = "EXTRA CLASS",
  text = "{p} asks for the film room on Tuesday nights. He wants to take {q} through everything he knows.",
  choices = {
    { "GIVE HIM THE KEYS", "The young man learns. The old one loves it.", function(a) a.xp(a.q, 12) a.mor(a.p, 3) end },
    { "NOT THIS WEEK", "Rest matters more right now.", function(a) a.mor(a.p, -2) end },
  } })

ev({ id = "fan_signing", w = 8, who = function(x) return x.find(function(p) return has(p, "fan") end) end, title = "THE QUEUE ROUND THE BLOCK",
  text = "A shirt signing with {p} was meant to last an hour. Four hours later the queue still reaches the tram stop.",
  choices = {
    { "LET HIM STAY", "He signs every last one and misses practice.", function(a) a.fans(4) a.cash(180) a.xp(a.p, -3) end },
    { "PULL HIM OUT", "Practice starts on time. Some go home with nothing.", function(a) a.fans(-1) end },
  } })

ev({ id = "brittle_plan", w = 8, who = function(x) return x.find(function(p) return has(p, "glass") end) end, title = "A DIFFERENT PROGRAMME",
  text = "The strength coach has a plan for {p}: fewer weights, more stretching, a pool three mornings a week. {ps} thinks it is nonsense.",
  choices = {
    { "INSIST ON IT", "It costs a little and may toughen him up for good.", function(a)
      a.cash(-100)
      a.mor(a.p, -3)
      if a.roll(0.3) then
        a.say("By the end of the month he is moving like a different man.")
        a.untrait(a.p, "glass")
        a.rate(a.p, P.DUR, 2)
      else
        a.rate(a.p, P.DUR, 1)
      end
    end },
    { "LEAVE HIM BE", "He knows his own body.", function(a) a.mor(a.p, 2) end },
  } })

ev({ id = "loose_grip", w = 8, who = function(x) return x.find(function(p) return has(p, "butter") end) end, title = "HIGH AND TIGHT",
  text = "{p} has put the ball on the ground once too often. The position coach wants him carrying a football everywhere, even to lunch.",
  choices = {
    { "DO IT", "Teammates will try to punch it out all week.", function(a)
      a.mor(a.p, -3)
      if a.roll(0.35) then
        a.say("Nobody gets it off him by Friday. Something has clicked.")
        a.untrait(a.p, "butter")
      else
        a.say("He drops it in the canteen. Twice.")
      end
      if a.p and a.p.pos == "RB" then a.rate(a.p, 10, 1) end
    end },
    { "TRUST HIM", "Confidence might be the cure.", function(a) a.mor(a.p, 3) end },
  } })

ev({ id = "rookie_wall", w = 9, wk = { 9, 16 }, who = function(x) return x.find(function(p) return p.rookie and stat(p, "gp") >= 6 end) end,
  title = "THE ROOKIE WALL",
  text = "{p} has never played a season this long. His legs are gone by Thursday and his position coach is worried.",
  choices = {
    { "LIGHTEN HIS LOAD", "Half practices for a fortnight.", function(a) a.mor(a.p, 4) a.xp(a.p, -3) a.rate(a.p, P.STA, 1) end },
    { "PUSH HIM THROUGH", "This is how professionals are made. Or broken.", function(a)
      if a.roll(0.5) then
        a.say("He finds a second wind.")
        a.xp(a.p, 10)
      else
        a.say("He is running on empty and knows it.")
        a.mor(a.p, -8)
      end
    end },
  } })

ev({ id = "rookie_dinner", w = 8, wk = { 1, 8 }, who = function(x) return x.find(function(p) return p.rookie end) end, title = "THE ROOKIE PAYS",
  text = "The veterans took the position group to the best steakhouse in {city} and handed {p} the bill. It was not small.",
  choices = {
    { "TRADITION", "Every one of them paid it once.", function(a) a.team(2) a.mor(a.p, -4) end },
    { "THE CLUB PAYS", "Quietly settle it.", function(a) a.cash(-20) a.mor(a.p, 4) end },
    { "STOP IT", "No more of this. The veterans roll their eyes.", function(a) a.mor(a.p, 3) a.team(-1) end },
  } })

ev({ id = "rookie_hype", w = 8, wk = { 7, 17 }, who = function(x) return x.find(function(p) return p.rookie and stat(p, "gp") >= 5 and ovr(p) >= 70 end, true) end,
  title = "THE FUTURE, THEY SAY",
  text = "A national magazine puts {p} on its cover under the words THE FUTURE OF {city}. He has bought six copies.",
  choices = {
    { "PRAISE HIM TOO", "He walks taller. Heads can swell.", function(a)
      a.mor(a.p, 8)
      a.fans(1)
      if a.roll(0.25) then
        a.say("He starts skipping the small things.")
        a.rate(a.p, P.DIS, -1)
      end
    end },
    { "KEEP HIM HUMBLE", "Scout team reps and extra film.", function(a) a.xp(a.p, 6) a.mor(a.p, -2) end },
  } })

ev({ id = "vet_last_run", w = 8, who = function(x) return x.find(function(p) return p.age >= 33 and field(p) end, true) end, title = "ONE LAST RUN",
  text = "{p} lets slip to a reporter that this may be his final season. The locker room goes very quiet about it.",
  choices = {
    { "ASK FOR EVERYTHING", "Tell him the team needs his last year to be his best.", function(a) a.mor(a.p, 6) a.team(1) end },
    { "PLAN A FAREWELL", "A night in his honour at the last home game.", function(a) a.cash(-150) a.fans(3) a.mor(a.p, 4) end },
    { "SAY NOTHING", "It is his business.", function(a) end },
  } })

ev({ id = "vet_day_off", w = 8, who = function(x) return x.find(function(p) return p.age >= 31 and fit(p) and field(p) end) end, title = "OLD LEGS",
  text = "{p} asks to sit out Wednesday practices for the rest of the year. He is {pos} number one in the film room, he says, and his knees keep count.",
  choices = {
    { "GRANT IT", "Fresher on Sundays. A little rustier.", function(a) a.mor(a.p, 5) a.xp(a.p, -4) a.rate(a.p, P.STA, 1) end },
    { "NO EXCEPTIONS", "Everybody practises.", function(a)
      a.mor(a.p, -5)
      if a.roll(0.15) then a.hurt(a.p, 1) end
    end },
  } })

ev({ id = "unhappy_door", w = 11, who = function(x) return x.find(function(p) return p.mor < 45 end) end, title = "A KNOCK AT THE DOOR",
  text = "{p} wants a word. He is not happy with his place in things and he has stopped hiding it.",
  choices = {
    { "PROMISE HIM MORE", "He leaves smiling. Promises have a way of being overheard.", function(a)
      a.mor(a.p, 12)
      if a.roll(0.4) then
        a.say("The man ahead of him hears about it by lunch.")
        a.team(-2, function(q) return a.p and q.pos == a.p.pos and q ~= a.p end, "His position group")
      end
    end },
    { "BE HONEST", "Tell him exactly where he stands.", function(a)
      if a.roll(0.5) then
        a.say("He respects the straight answer.")
        a.mor(a.p, 7)
      else
        a.say("He did not want the straight answer.")
        a.mor(a.p, -6)
      end
    end },
    { "HEAR HIM OUT", "Listen, nod, change nothing.", function(a) a.mor(a.p, 3) end },
  } })

ev({ id = "bench_grumble", w = 9, who = function(x) return x.find(function(p) return fit(p) and ovr(p) >= 72 and not x.starter(p) and field(p) end) end,
  title = "TOO GOOD TO SIT",
  text = "{p} has been telling anyone who will listen that he should be starting. Today he told the television cameras.",
  choices = {
    { "EXTRA REPS", "Give him first-team snaps in practice to prove it.", function(a) a.mor(a.p, 6) a.xp(a.p, 5) end },
    { "COMPETE OR QUIET", "The depth chart is earned.", function(a)
      if a.roll(0.5) then a.xp(a.p, 8) else a.mor(a.p, -6) end
    end },
  } })

ev({ id = "last_year_deal", w = 8, wk = { 8, 17 }, who = function(x) return x.find(function(p) return p.yrs == 1 and ovr(p) >= 74 and p.age <= 31 end, true) end,
  title = "CONTRACT YEAR",
  text = "{p} is in the last year of his deal and his agent has started giving interviews. Nothing can be signed until the season ends.",
  choices = {
    { "SAY HE IS WANTED", "A public word costs nothing today.", function(a) a.mor(a.p, 6) end },
    { "NO COMMENT", "Business waits for the offseason.", function(a) a.mor(a.p, -3) end },
  } })

ev({ id = "star_advert", w = 7, who = function(x) return x.find(function(p) return ovr(p) >= 80 and fit(p) end, true) end, title = "LIGHTS, CAMERA",
  text = "A car dealership wants {p} for its television adverts. Filming would take two of his afternoons.",
  choices = {
    { "LET HIM", "He enjoys it. So do the fans.", function(a)
      a.mor(a.p, 5)
      a.fans(2)
      if a.roll(0.2) then a.xp(a.p, -5) end
    end },
    { "AFTER THE SEASON", "Football first. He is not pleased.", function(a) a.mor(a.p, -5) end },
  } })

ev({ id = "extra_throws", w = 8, who = function(x) return x.find(function(p) return p.pos == "QB" and fit(p) end, true) end,
  who2 = function(x) return x.find(function(p) return p.pos == "WR" and fit(p) end) end, title = "AFTER HOURS",
  text = "{p} wants the receivers out on the field after practice every night this week. {q} is the first to say yes.",
  choices = {
    { "LIGHTS ON", "Timing gets better. Tired legs can tweak.", function(a)
      a.xp(a.p, 8)
      a.teamXp(4, function(p) return p.pos == "WR" end, "The receivers")
      if a.roll(0.1) then a.hurt(a.q, 1) end
    end },
    { "SAVE THEIR LEGS", "The week is long enough.", function(a) a.mor(a.p, -2) end },
  } })

ev({ id = "kicker_yips", w = 9, who = function(x) return x.find(function(p) return p.pos == "K" and stat(p, "fa") - stat(p, "fm") >= 3 end) end, title = "THE YIPS",
  text = "{p} has missed kicks he used to make in his sleep. Now he is not sleeping either.",
  choices = {
    { "A SPORTS PSYCHOLOGIST", "An hour a week with someone who has seen it before.", function(a)
      a.cash(-80)
      if a.roll(0.6) then a.rate(a.p, 11, 1) else a.say("He says it helped. His kicks say otherwise.") end
    end },
    { "A HUNDRED KICKS A DAY", "Work it out of him.", function(a)
      if a.roll(0.5) then a.rate(a.p, 10, 1) else a.mor(a.p, -6) end
    end },
    { "LEAVE HIM ALONE", "Kickers are strange. It may pass.", function(a) a.mor(a.p, 2) end },
  } })

ev({ id = "burger_challenge", w = 6, title = "THE BIG ONE",
  text = "A burger bar near the practice field has a two-kilo challenge burger. Your offensive line has booked a table for five.",
  choices = {
    { "GO AND WATCH", "The whole team turns up to cheer.", function(a)
      a.team(6, function(p) return p.pos == "OL" end, "Linemen")
      a.fans(1)
      if a.roll(0.12) then
        a.say("One of them is green for two days.")
        a.xp(a.rand(function(p) return p.pos == "OL" end), -4)
      end
    end },
    { "DIET PLANS EXIST", "The nutritionist is watching.", function(a) a.team(-2, function(p) return p.pos == "OL" end, "Linemen") end },
  } })

ev({ id = "loud_car", w = 7, who = function(x) return x.find(function(p) return young(p) and fit(p) end) end, title = "A VERY LOUD CAR",
  text = "{p} has bought a big-block coupe with no silencers and arrived late to the nine o'clock meeting, sideways.",
  choices = {
    { "FINE HIM", "Late is late.", function(a) a.mor(a.p, -4) a.rate(a.p, P.DIS, 1) end },
    { "ASK FOR A RIDE", "The room cracks up. Discipline takes a small dent.", function(a) a.mor(a.p, 5) a.team(1) a.rate(a.p, P.DIS, -1) end },
    { "A QUIET WORD", "The car is fine. The clock is not.", function(a)
      if a.roll(0.6) then a.rate(a.p, P.DIS, 1) else a.say("He nods along. He is late again on Friday.") end
    end },
  } })

ev({ id = "bracket_racer", w = 6, who = function(x) return x.find(function(p) return fit(p) and field(p) end) end, title = "TEST AND TUNE",
  text = "{p} has been running his own car in the amateur bracket at the drag strip on Wednesday nights. Helmet, licence, all legal.",
  choices = {
    { "NOT IN SEASON", "The contract says no dangerous hobbies.", function(a) a.mor(a.p, -6) end },
    { "COME AND WATCH", "Bring the position group. He wins his class.", function(a)
      a.mor(a.p, 5)
      a.fans(1)
      if a.roll(0.08) then
        a.say("A sticky throttle and a tyre wall. He walks away, limping.")
        a.hurt(a.p, 2)
      end
    end },
  } })

ev({ id = "ironman_earned", w = 9, wk = { 13, 17 }, traits = { "ironman" },
  who = function(x) return x.find(function(p) return room(p) and not has(p, "ironman") and not has(p, "glass") and p.r[P.DUR] >= 78 and stat(p, "gp") >= x.week - 1 and field(p) end, true) end,
  title = "NEVER MISSES",
  text = "{p} has not missed a snap all year. The trainers say he has not even asked for an ice pack.",
  choices = {
    { "GAME BALL", "Say it in front of the whole team.", function(a) a.trait(a.p, "ironman") a.mor(a.p, 5) end },
    { "A NOD WILL DO", "He does not want a fuss.", function(a) a.trait(a.p, "ironman") a.xp(a.p, 3) end },
  } })

ev({ id = "clutch_earned", w = 10, traits = { "clutch" }, need = function(x) return x.week > 5 and x.margin and x.margin > 0 and x.margin <= 3 end,
  who = function(x) return x.find(function(p) return room(p) and not has(p, "clutch") and (p.pos == "QB" or p.pos == "K" or p.pos == "WR" or p.pos == "RB") and x.starter(p) and p.r[P.AWR] >= 62 end) end,
  title = "ICE IN HIS VEINS",
  text = "Sunday came down to the last minute and {p} looked like the calmest man in the building. The rest of the huddle noticed.",
  choices = {
    { "TELL THE PRESS", "Put his name on it.", function(a)
      a.fans(1)
      if a.roll(0.6) then a.trait(a.p, "clutch") else a.mor(a.p, 5) end
    end },
    { "TELL HIM", "A quiet word means more to some.", function(a)
      a.mor(a.p, 4)
      if a.roll(0.6) then a.trait(a.p, "clutch") end
    end },
  } })

ev({ id = "leader_earned", w = 10, traits = { "leader" }, need = function(x) return x.strk <= -2 end,
  who = function(x) return x.find(function(p) return room(p) and not has(p, "leader") and not has(p, "hothead") and p.age >= 27 and p.r[P.AWR] >= 72 and x.starter(p) end, true) end,
  title = "A VOICE IN THE ROOM",
  text = "With the season wobbling, {p} asks for five minutes with the team before practice. He has never asked before.",
  choices = {
    { "GIVE HIM THE FLOOR", "Step outside and let him talk.", function(a) a.trait(a.p, "leader") a.team(4) end },
    { "SPEAK YOURSELF", "It is the coach's team.", function(a) a.team(1) a.mor(a.p, -3) end },
  } })

ev({ id = "fan_earned", w = 9, wk = { 6, 17 }, traits = { "fan" },
  who = function(x) return x.find(function(p) return room(p) and not has(p, "fan") and ovr(p) >= 80 and stat(p, "gp") >= 5 end, true) end,
  title = "THEIR FAVOURITE",
  text = "The supporters' club poll is in. By a mile, the fans' player of the year so far is {p}.",
  choices = {
    { "BOBBLEHEAD NIGHT", "Ten thousand nodding heads at the next home game.", function(a) a.cash(-120) a.fans(3) a.trait(a.p, "fan") end },
    { "A QUIET THANK YOU", "No fuss, no figurines.", function(a) a.fans(1) a.mor(a.p, 2) end },
  } })

ev({ id = "mentor_earned", w = 9, traits = { "mentor" },
  who = function(x) return x.find(function(p) return room(p) and not has(p, "mentor") and not has(p, "hothead") and p.age >= 30 and p.r[P.AWR] >= 70 and field(p) end, true) end,
  who2 = function(x, p) return x.find(function(q) return q ~= p and q.pos == p.pos and young(q) end) end, title = "THE OLD HAND",
  text = "You keep finding {p} at the whiteboard after hours, walking {q} through coverages. Nobody asked him to.",
  choices = {
    { "MAKE IT OFFICIAL", "Ask him to bring the young ones along.", function(a) a.trait(a.p, "mentor") a.xp(a.q, 6) end },
    { "LET IT BE", "It works because it is his idea.", function(a) a.xp(a.q, 4) a.mor(a.p, 2) end },
  } })

ev({ id = "workhorse_earned", w = 9, wk = { 9, 17 }, traits = { "workhorse" },
  who = function(x) return x.find(function(p) return room(p) and not has(p, "workhorse") and p.r[P.STA] >= 80 and ((p.pos == "RB" and stat(p, "ra") >= 90) or (p.pos ~= "RB" and field(p) and stat(p, "gp") >= 8 and p.r[P.STA] >= 86)) end, true) end,
  title = "STILL GOING",
  text = "The fourth-quarter film tells one story: everybody else is blowing hard and {p} looks like it is the first drive.",
  choices = {
    { "LEAN ON HIM", "Tell him the late downs are his.", function(a) a.trait(a.p, "workhorse") a.mor(a.p, 4) end },
    { "KEEP HIM FRESH", "Do not wear out a good thing.", function(a) a.rate(a.p, P.STA, 1) end },
  } })

ev({ id = "deep_earned", w = 9, wk = { 8, 17 }, traits = { "deep" },
  who = function(x) return x.find(function(p) return p.pos == "WR" and room(p) and not has(p, "deep") and p.r[P.SPD] >= 86 and stat(p, "cy") >= 250 end, true) end,
  title = "OVER THE TOP",
  text = "Safeties have started lining up five yards deeper whenever {p} is on the field. He takes it as a compliment.",
  choices = {
    { "DRAW UP SHOTS", "Build the long ball around him.", function(a) a.trait(a.p, "deep") end },
    { "USE THE SPACE", "Let him pull them deep and work underneath.", function(a) a.xp(a.p, 6) a.rate(a.p, 10, 1) end },
  } })

ev({ id = "hawk_earned", w = 9, wk = { 7, 17 }, traits = { "hawk" },
  who = function(x) return x.find(function(p) return (p.pos == "CB" or p.pos == "S") and room(p) and not has(p, "hawk") and stat(p, "it") >= 3 end, true) end,
  title = "HANDS LIKE A RECEIVER",
  text = "{p} has another interception and quarterbacks have started looking the other way. He wants to gamble more.",
  choices = {
    { "TURN HIM LOOSE", "Let him jump routes.", function(a) a.trait(a.p, "hawk") end },
    { "STAY SOUND", "Coverage first, takeaways second.", function(a) a.rate(a.p, 9, 1) end },
  } })

ev({ id = "hothead_made", w = 7, traits = { "hothead" }, need = function(x) return x.week > 1 and x.margin and x.margin < 0 end,
  who = function(x) return x.find(function(p) return room(p) and not has(p, "hothead") and not has(p, "leader") and p.r[P.DIS] <= 58 and x.starter(p) and field(p) end) end,
  title = "A SCENE ON THE SIDELINE",
  text = "The cameras caught {p} screaming at a position coach during Sunday's loss. It has been replayed all week.",
  choices = {
    { "STAND BY HIM", "Passion, you call it. He may take that as a licence.", function(a)
      a.mor(a.p, 8)
      if a.roll(0.5) then a.trait(a.p, "hothead") end
    end },
    { "DISCIPLINE HIM", "A fine and an apology to the coach.", function(a) a.mor(a.p, -8) a.rate(a.p, P.DIS, 1) end },
  } })

ev({ id = "rivalry_week", w = 9, div = true, wk = { 3, 17 }, title = "RIVALRY WEEK",
  text = "{opp} are next, and in {city} that game matters more than most. The players can feel it in the car park.",
  choices = {
    { "LONG FILM NIGHTS", "Know them better than they know themselves.", function(a) a.focus(4) a.team(-1) end },
    { "PEP RALLY", "Thursday night in the square with a brass band.", function(a) a.cash(-100) a.fans(3) a.team(3) end },
    { "JUST ANOTHER GAME", "Same week as every week.", function(a) end },
  } })

ev({ id = "revenge_game", w = 9, need = function(x) return x.lostTo end, title = "THEY BEAT YOU ONCE",
  text = "{opp} again. The last meeting this season did not go your way, and the film of it is still on the server.",
  choices = {
    { "SHOW THE FILM", "Every bad snap, twice.", function(a) a.team(4) end },
    { "NEW WEEK", "That team and this one are not the same.", function(a) a.teamXp(2) end },
  } })

ev({ id = "giant_ahead", w = 8, wk = { 6, 17 }, need = function(x) return x.oppPct and x.oppPct >= 0.72 and x.pct < 0.6 end, title = "NOBODY GIVES YOU A CHANCE",
  text = "{opp} have barely lost all year and the bookmakers have stopped taking bets on Sunday.",
  choices = {
    { "NOTHING TO LOSE", "Tell them to play free.", function(a) a.team(3) end },
    { "A FEW SURPRISES", "Spend the week on things they have not seen on film.", function(a) a.teamXp(4, offence, "The offence") end },
  } })

ev({ id = "trap_game", w = 8, wk = { 6, 17 }, need = function(x) return x.oppPct and x.oppPct <= 0.28 and x.pct >= 0.55 end, title = "A TRAP",
  text = "{opp} have won almost nothing. Your players are already talking about the game after this one.",
  choices = {
    { "READ THE RIOT ACT", "Nobody looks past anybody.", function(a) a.teamXp(2) a.team(-1) end },
    { "EASY WEEK", "Save their legs. Risk their focus.", function(a)
      a.team(4)
      if a.roll(0.3) then
        a.say("Practice is sloppy and nobody stops it.")
        a.teamXp(-5)
      end
    end },
  } })

ev({ id = "old_boys", w = 6, home = true, wk = { 4, 17 }, title = "OLD BOYS' DAY",
  text = "The players of the club's early years want to walk out together at {stad} before kickoff, one more time.",
  choices = {
    { "HOST THEM PROPERLY", "Lunch, blazers and a lap of honour.", function(a) a.cash(-110) a.fans(3) a.team(2) end },
    { "A WAVE AT HALF TIME", "Cheap and brief.", function(a) a.fans(1) end },
  } })

ev({ id = "scoreboard", w = 5, home = true, need = function(x) return x.fac.stadium >= 2 end, title = "42 TO 3",
  text = "The scoreboard at {stad} froze in testing, showing the {team} losing 42 to 3. Somebody photographed it.",
  choices = {
    { "FIX IT TODAY", "The technician charges by the hour.", function(a) a.cash(-200) end },
    { "POST IT YOURSELF", "Beat them to the joke.", function(a)
      if a.roll(0.6) then
        a.say("The club's own post gets the most laughs.")
        a.fans(2)
      else
        a.say("It freezes again on Sunday. Less funny.")
        a.fans(-2)
        a.cash(-200)
      end
    end },
  } })

ev({ id = "snow_shovels", w = 7, home = true, wk = { 13, 17 }, title = "SNOW ON THE SEATS",
  text = "A foot of snow fell on {stad} overnight and there is a game here in two days.",
  choices = {
    { "HIRE THE PLOUGHS", "Contractors, clear by Saturday.", function(a) a.cash(-170) end },
    { "SHOVELS FOR TICKETS", "A free seat for anyone who digs one out.", function(a) a.cash(-60) a.fans(4) end },
  } })

ev({ id = "heat_wave", w = 7, wk = { 1, 4 }, title = "HEAT WAVE",
  text = "It is the hottest week of the year and the practice field feels like a skillet.",
  choices = {
    { "SHORT AND EARLY", "Half the work, done by nine.", function(a) a.teamXp(-2) a.team(2) end },
    { "FULL PADS", "Sundays are hot too.", function(a)
      a.teamXp(4)
      if a.roll(0.25) then
        a.say("Somebody goes down with cramps and does not get up quickly.")
        a.hurt(a.rand(function(p) return fit(p) and field(p) and p.r[P.STA] < 80 end), 1)
      end
    end },
  } })

ev({ id = "anthem_band", w = 5, home = true, title = "THE HIGH SCHOOL BAND",
  text = "A school marching band from the east side has asked to play before the game. Their bus needs paying for.",
  choices = {
    { "BOOK THEM", "Two hundred proud families in the stands.", function(a) a.cash(-40) a.fans(2) end },
    { "USE THE RECORDING", "Free, and exactly in tune.", function(a) end },
  } })

ev({ id = "weight_room_bet", w = 6, who = function(x) return x.find(function(p) return p.pos == "OL" and fit(p) end) end,
  who2 = function(x) return x.find(function(p) return p.pos == "DL" and fit(p) end) end, title = "A BET IN THE WEIGHT ROOM",
  text = "{p} and {q} have a bet on who can squat more. The whole squad has gathered and the bar is bending.",
  choices = {
    { "LET THEM LIFT", "Good for the room. Heavy for the back.", function(a)
      a.team(3)
      local w = a.roll(0.5) and a.p or a.q
      if a.roll(0.15) then
        a.say("Something pops that should not pop.")
        a.hurt(w, 1)
      else
        a.rate(w, P.STR, 1)
      end
    end },
    { "CALL IT A DRAW", "Rack the bar. Boos all round.", function(a) a.team(-1) end },
  } })

ev({ id = "study_hall", w = 7, who = function(x) return x.find(function(p) return young(p) and p.r[P.AWR] <= 62 end) end, title = "PLAYBOOK TROUBLE",
  text = "{p} has the body for the job and still lines up wrong one snap in five. The coaches are losing patience.",
  choices = {
    { "NIGHT SCHOOL", "A coach, a whiteboard and no phone, three nights a week.", function(a) a.rate(a.p, P.AWR, 2) a.mor(a.p, -3) end },
    { "A WRISTBAND", "Give him the calls on his arm and move on.", function(a) a.rate(a.p, P.AWR, 1) end },
  } })

ev({ id = "captains_vote", w = 6, wk = { 2, 6 }, who = function(x) return x.find(function(p) return has(p, "leader") end) end, title = "THE CAPTAINS' VOTE",
  text = "The players' vote for captain is nearly unanimous: {p}. A couple of loud voices wanted it for themselves.",
  choices = {
    { "CONFIRM HIM", "The room chose.", function(a) a.mor(a.p, 6) a.team(2) end },
    { "ROTATE IT WEEKLY", "Keep everybody sweet, nobody thrilled.", function(a) a.mor(a.p, -3) a.team(1) end },
  } })

ev({ id = "tape_trade", w = 5, title = "A FAVOUR FOR A FAVOUR",
  text = "A coach you know on another staff offers to swap notes on {opp}. It is not against the rules. It is not quite cricket either.",
  choices = {
    { "SWAP NOTES", "Useful. He will want something back one day.", function(a) a.focus(4) a.teamXp(1) end },
    { "DO YOUR OWN WORK", "Owe nobody anything.", function(a) a.team(1) end },
  } })

ev({ id = "league_fine_kit", w = 5, who = function(x) return x.find(function(p) return fit(p) and x.starter(p) end) end, title = "THE WRONG SOCKS",
  text = "The league has fined {p} for wearing custom cleats painted like flames. He wants the club to pay it.",
  choices = {
    { "PAY IT", "It is a small bill and he will remember.", function(a) a.cash(-30) a.mor(a.p, 5) end },
    { "HIS SOCKS, HIS FINE", "Rules are rules.", function(a) a.mor(a.p, -3) end },
    { "SELL THE CLEATS", "Auction them for charity. Everybody wins.", function(a) a.cash(60) a.fans(2) a.mor(a.p, 2) end },
  } })

ev({ id = "long_snapper", w = 5, who = function(x) return x.find(function(p) return p.pos == "P" end) end, title = "THE PUNTER'S REQUEST",
  text = "{p} would like, for once, to be introduced with the starters before a home game. He has brought a written case.",
  choices = {
    { "WHY NOT", "The crowd gives him the biggest cheer of the day.", function(a) a.mor(a.p, 10) a.fans(1) end },
    { "PUNTERS PUNT", "Tradition says no.", function(a) a.mor(a.p, -4) end },
  } })

ev({ id = "ticket_office_line", w = 6, home = true, need = function(x) return x.fans >= 55 end, title = "THE QUEUE",
  text = "The ticket windows at {stad} are so slow that fans are missing the first quarter standing in line.",
  choices = {
    { "MORE WINDOWS", "Hire staff and open the old booths.", function(a) a.cash(-140) a.fans(2) end },
    { "THEY CAN COME EARLY", "It is on the back of the ticket.", function(a) a.fans(-2) end },
  } })

ev({ id = "veteran_pay_dinner", w = 5, need = function(x) return x.strk >= 2 end,
  who = function(x) return x.find(function(p) return p.sal >= 60 and fit(p) end, true) end, title = "DINNER IS ON HIM",
  text = "{p} has rented the back room of a restaurant for the whole roster after the win. He asks if the coaches would come.",
  choices = {
    { "COME ALONG", "One night at the same table as the players.", function(a) a.team(4) end },
    { "LEAVE THEM TO IT", "It is better without the boss.", function(a) a.team(3) a.mor(a.p, 2) end },
  } })

ev({ id = "stadium_tour", w = 5, need = function(x) return x.fac.stadium >= 3 end, title = "BEHIND THE SCENES",
  text = "The commercial team wants to sell tours of {stad} on quiet weekdays, locker room included.",
  choices = {
    { "SELL TOURS", "Strangers in the locker room, money in the till.", function(a) a.cash(260) a.fans(1) a.team(-1) end },
    { "PUBLIC AREAS ONLY", "The tunnel and the pitch, not the lockers.", function(a) a.cash(130) a.fans(1) end },
  } })

ev({ id = "shop_idea", w = 5, need = function(x) return x.fac.shop >= 2 end, title = "A NEW LINE",
  text = "The shop manager wants to stock a range of garage wear: work shirts and caps with the club badge, like the pit crews wear.",
  choices = {
    { "STOCK IT", "It could fly. It could gather dust.", function(a)
      if a.roll(0.65) then
        a.say("Half the city turns up in them by the next home game.")
        a.cash(420)
        a.fans(1)
      else
        a.say("It sits on the shelf.")
        a.cash(-180)
      end
    end },
    { "STICK TO SHIRTS", "Sell what sells.", function(a) a.cash(60) end },
  } })

ev({ id = "training_gadget", w = 5, need = function(x) return x.fac.training >= 2 end, title = "A SALESMAN CALLS",
  text = "A salesman offers tracking vests that measure every stride in practice. Your strength coach's eyes light up.",
  choices = {
    { "BUY THEM", "Better loads, fewer wasted reps.", function(a) a.cash(-350) a.teamXp(4) end },
    { "A FREE TRIAL", "Two weeks, no charge, half the squad.", function(a) a.teamXp(1) end },
    { "NOT TODAY", "The stopwatch still works.", function(a) end },
  } })

ev({ id = "locker_prank", w = 6, need = function(x) return x.fac.locker >= 1 end,
  who = function(x) return x.find(function(p) return fit(p) and field(p) end) end, title = "THE PRANK WAR",
  text = "Somebody filled {p}'s car with packing peanuts. He has sworn revenge and the whole room is choosing sides.",
  choices = {
    { "LET IT RUN", "Laughter is good for a long season.", function(a)
      a.team(3)
      if a.roll(0.2) then
        a.say("The revenge involves the equipment room and a fire extinguisher.")
        a.cash(-90)
      end
    end },
    { "END IT", "Enough. Back to football.", function(a) a.team(-1) end },
  } })

-- ---------------------------------------------------------------- the playoffs

ev({ id = "po_ticket_rush", w = 10, phase = "post", alive = true, home = true, title = "PLAYOFF FEVER",
  text = "Playoff tickets for {stad} sold out in nine minutes. The commercial director wants a surcharge on the next batch.",
  choices = {
    { "ADD THE SURCHARGE", "A tidy sum. Fans will know who took it.", function(a) a.cash(450) a.fans(-2) end },
    { "SAME PRICE AS ALWAYS", "Reward the people who were here in the bad weeks.", function(a) a.fans(3) end },
  } })

ev({ id = "po_rally", w = 10, phase = "post", alive = true, title = "THE SQUARE IS FULL",
  text = "Twenty thousand people are in the city square for a rally and the mayor wants the team on the stage tonight.",
  choices = {
    { "TAKE THE STAGE", "One night of noise before the biggest game of the year.", function(a) a.fans(4) a.team(3) a.teamXp(-2) end },
    { "STAY IN", "Send a video message. Lights out at ten.", function(a) a.teamXp(3) a.fans(-1) end },
  } })

ev({ id = "po_nerves", w = 10, phase = "post", alive = true,
  who = function(x) return x.find(function(p) return young(p) and x.starter(p) and field(p) end) end, title = "FIRST TIME HERE",
  text = "{p} has never played a game this big. He has rearranged his locker three times this morning.",
  choices = {
    { "A WORD IN PRIVATE", "Tell him why he is starting.", function(a) a.mor(a.p, 7) end },
    { "TREAT IT AS NORMAL", "Any other week. It works or it does not.", function(a)
      if a.roll(0.5) then a.xp(a.p, 6) else a.mor(a.p, -5) end
    end },
  } })

ev({ id = "po_guarantee", w = 9, phase = "post", alive = true,
  who = function(x) return x.find(function(p) return x.starter(p) and field(p) and (has(p, "hothead") or p.r[P.DIS] <= 66) end) end, title = "A GUARANTEE",
  text = "{p} has guaranteed a win over {opp} on live television. It is on a billboard in {opp} by nightfall.",
  choices = {
    { "BACK HIM", "Say he only said what the room believes.", function(a) a.team(4) a.fans(2) end },
    { "MUZZLE HIM", "No more interviews until it is over.", function(a) a.mor(a.p, -6) end },
  } })

ev({ id = "po_gamble", w = 11, phase = "post", alive = true,
  who = function(x) return x.find(function(p) return p.inj >= 1 and p.inj <= 3 and ovr(p) >= 74 end, true) end, title = "NO TOMORROW",
  text = "{p} is not fit. The doctors can tape him up and get him through one game, and they will not promise what comes after.",
  choices = {
    { "TAPE HIM UP", "He plays. It may cost him later.", function(a)
      a.heal(a.p, 8)
      a.mor(a.p, 4)
      if a.roll(0.4) then
        a.say("He will pay for it in the spring.")
        a.rate(a.p, P.DUR, -2)
      end
    end },
    { "HE SITS", "There is a next year. He hates hearing it.", function(a) a.mor(a.p, -5) end },
  } })

ev({ id = "po_bonus", w = 9, phase = "post", alive = true, title = "WHAT IS A WIN WORTH",
  text = "The players' committee asks, politely, whether there is a bonus for going all the way.",
  choices = {
    { "PROMISE ONE", "Put real money on the table.", function(a) a.cash(-600) a.team(8) end },
    { "THE RING IS THE BONUS", "Glory pays. Some frown.", function(a)
      if a.roll(0.5) then a.team(1) else a.team(-2) end
    end },
  } })

ev({ id = "po_fly_early", w = 9, phase = "post", alive = true, home = false, title = "A LONG WAY TO GO",
  text = "The playoff road leads to {opp} and the forecast there is filthy. You could fly out two days early.",
  choices = {
    { "FLY EARLY", "Extra hotel nights. Settled legs.", function(a) a.cash(-220) a.team(3) end },
    { "USUAL ROUTINE", "Do what got you here.", function(a) end },
  } })

ev({ id = "po_media_day", w = 12, phase = "post", alive = true, need = function(x) return x.round == 4 end, title = "THE CIRCUS",
  text = "It is Grand Final week. There are four hundred reporters, a talking parrot and a man dressed as a goalpost outside your door.",
  choices = {
    { "EMBRACE IT", "Let the players enjoy what they earned.", function(a) a.fans(5) a.team(3) a.teamXp(-3) end },
    { "LOCK THE DOORS", "One press conference, then silence.", function(a) a.teamXp(4) a.fans(-1) end },
  } })

ev({ id = "po_old_hand", w = 9, phase = "post", alive = true,
  who = function(x) return x.find(function(p) return p.age >= 31 and field(p) end, true) end, title = "HE HAS BEEN HERE BEFORE",
  text = "{p} has more playoff games behind him than the rest of the room together. He offers to talk the young ones through the week.",
  choices = {
    { "LET HIM RUN A MEETING", "An hour of what it is really like.", function(a) a.team(3) a.teamXp(2, young, "The young players") end },
    { "KEEP IT TO FOOTBALL", "Stories can wait for the banquet.", function(a) a.teamXp(1) end },
  } })

ev({ id = "po_watching", w = 10, phase = "post", alive = false, title = "WATCHING FROM HOME",
  text = "The playoffs go on without the {team}. The building is half empty and the exit interviews are due.",
  choices = {
    { "START NOW", "Meet every player this week while it still stings.", function(a) a.teamXp(3, young, "The young players") end },
    { "GIVE THEM A FORTNIGHT", "Send them home to their families.", function(a) a.team(5) end },
  } })

ev({ id = "po_fan_letter", w = 8, phase = "post", alive = false, need = function(x) return x.pct < 0.5 end, title = "A LONG WINTER",
  text = "The season ticket office reports more cancellations than renewals this week. They ask what to tell people.",
  choices = {
    { "WRITE TO THEM ALL", "A signed letter from the coach about next year.", function(a) a.fans(2) end },
    { "FREEZE PRICES", "No rise next season, announced today.", function(a) a.fans(3) a.cash(-200) end },
    { "RESULTS WILL ANSWER", "Say nothing until there is something to say.", function(a) a.fans(-1) end },
  } })

-- ---------------------------------------------------------------- the offseason

ev({ id = "off_season_tickets", w = 9, phase = "off", title = "SEASON TICKETS",
  text = "Renewal forms go out next week. The commercial team wants to know how to pitch next year.",
  choices = {
    { "EARLY BIRD DISCOUNT", "Cheaper seats now, fuller stands later.", function(a) a.cash(-500) a.fans(5) end },
    { "PREMIUM PACKAGES", "Padded seats and parking for those who can pay.", function(a) a.cash(700) a.fans(-2) end },
    { "SAME AS LAST YEAR", "No surprises.", function(a) a.cash(100) end },
  } })

ev({ id = "off_clinics", w = 7, phase = "off", title = "COACHING CLINICS",
  text = "High school coaches from across the state would like you to speak at their spring clinic in {city}.",
  choices = {
    { "TEACH A DAY", "Share the playbook basics. They will fill your stands for years.", function(a) a.fans(3) end },
    { "SEND AN ASSISTANT", "The thought counts. A bit.", function(a) a.fans(1) end },
  } })

ev({ id = "off_monster_trucks", w = 8, phase = "off", title = "THE STADIUM IN SPRING",
  text = "Two promoters want {stad} while it stands empty: one with monster trucks, one with a touring band.",
  choices = {
    { "MONSTER TRUCKS", "The bigger fee. The pitch may never be the same.", function(a)
      a.cash(900)
      a.fans(1)
      if a.roll(0.35) then
        a.say("They leave ruts a foot deep from goal line to goal line.")
        a.cash(-500)
      end
    end },
    { "THE BAND", "A stage, a crowd and a careful clean-up.", function(a) a.cash(500) end },
    { "REST THE GRASS", "The groundsman's choice.", function(a) end },
  } })

ev({ id = "off_strip_charity", w = 7, phase = "off", title = "RACE DAY FOR CHARITY",
  text = "The drag strip is holding a charity day and wants {team} players in borrowed cars, racing each other for a good cause.",
  choices = {
    { "SIGN THEM UP", "Great fun and great pictures. Engines are engines.", function(a)
      a.fans(4)
      a.team(3)
      if a.roll(0.06) then
        a.say("A missed shift, a spin and a sore neck.")
        a.hurt(a.rand(function(p) return fit(p) and field(p) end), 2)
      end
    end },
    { "WAVE THE FLAG ONLY", "Players start the races. Nobody drives.", function(a) a.fans(2) end },
  } })

ev({ id = "off_new_kit", w = 8, phase = "off", title = "NEW THREADS",
  text = "The kit supplier has two ideas for next year: a throwback to the club's first uniform, or something nobody has seen before.",
  choices = {
    { "THE THROWBACK", "Safe and warmly received.", function(a) a.cash(600) a.fans(3) end },
    { "THE BOLD ONE", "It will be loved or laughed at.", function(a)
      if a.roll(0.5) then
        a.say("It is the best-selling shirt in the league by June.")
        a.cash(1500)
        a.fans(2)
      else
        a.say("The local paper runs a cartoon of it.")
        a.cash(200)
        a.fans(-4)
      end
    end },
    { "CHANGE NOTHING", "The shirt is the shirt.", function(a) a.fans(1) end },
  } })

ev({ id = "off_camp_site", w = 9, phase = "off", stage = { 4, 5 }, title = "WHERE TO HOLD CAMP",
  text = "Training camp needs a home. The staff have narrowed it to the high desert, the coast, or the usual fields at home.",
  choices = {
    { "HIGH DESERT", "Thin air, no distractions, a big bill.", function(a) a.cash(-700) a.teamXp(8) a.team(-1) end },
    { "THE COAST", "Cool mornings and happy families.", function(a) a.cash(-400) a.team(6) a.teamXp(3) end },
    { "STAY HOME", "Free. Fans can watch from the fence.", function(a) a.fans(2) a.teamXp(3) end },
  } })

ev({ id = "off_youth_fields", w = 7, phase = "off", title = "FIELDS FOR THE CITY",
  text = "The parks department asks whether the {team} would pay to light and line six youth pitches across {city}.",
  choices = {
    { "FUND THEM ALL", "The club's name on every one.", function(a) a.cash(-1000) a.fans(6) end },
    { "FUND TWO", "A start.", function(a) a.cash(-350) a.fans(2) end },
    { "NOT THIS YEAR", "The budget is spoken for.", function(a) a.fans(-2) end },
  } })

ev({ id = "off_rookie_report", w = 10, phase = "off", stage = { 4, 5 },
  who = function(x) return x.find(function(p) return p.rookie end, true) end, title = "THE NEW MAN",
  text = "{p} reports for his first day as a professional. He is early, nervous and carrying his own boots in a plastic bag.",
  choices = {
    { "THROW HIM IN", "First-team drills from day one.", function(a)
      a.xp(a.p, 10)
      if a.roll(0.3) then a.mor(a.p, -4) else a.mor(a.p, 3) end
    end },
    { "BRING HIM ALONG", "A veteran to shadow and a slow start.", function(a) a.xp(a.p, 4) a.mor(a.p, 5) end },
  } })

ev({ id = "off_surgery", w = 8, phase = "off", who = function(x) return x.find(function(p) return p.age >= 29 and field(p) and p.r[P.DUR] <= 74 end, true) end,
  title = "UNDER THE KNIFE",
  text = "{p} has played through a bad shoulder for two years. The surgeon says now is the time to clean it out, with the usual small risks.",
  choices = {
    { "OPERATE", "Usually it adds years. Sometimes it takes a step.", function(a)
      a.cash(-120)
      if a.roll(0.7) then
        a.rate(a.p, P.DUR, 2)
      else
        a.say("The joint is sound. The burst has not come back.")
        a.rate(a.p, P.ACC, -1)
        a.rate(a.p, P.DUR, 1)
      end
    end },
    { "REST AND REHAB", "No knife. No miracle.", function(a) a.mor(a.p, 1) end },
  } })

ev({ id = "off_extension_talk", w = 8, phase = "off", stage = { 3, 5 },
  who = function(x) return x.find(function(p) return p.yrs == 1 and ovr(p) >= 76 and p.age <= 30 end, true) end, title = "ONE YEAR LEFT",
  text = "{p} has a single year left on his deal. He tells a radio show he hopes the club still wants him when it runs out.",
  choices = {
    { "PRAISE HIM IN PUBLIC", "Words now, numbers later.", function(a) a.mor(a.p, 5) end },
    { "KEEP YOUR COUNSEL", "Contracts are not discussed on the radio.", function(a) a.mor(a.p, -4) end },
  } })

ev({ id = "off_fan_fest", w = 8, phase = "off", title = "FAN FESTIVAL",
  text = "The supporters' club wants an open day at {stad}: a kickabout on the pitch, a look at the locker room, players at every table.",
  choices = {
    { "FREE ENTRY", "Everybody welcome.", function(a) a.cash(-300) a.fans(5) a.team(1) end },
    { "TICKETED", "A small charge covers the day.", function(a) a.cash(300) a.fans(2) end },
  } })

ev({ id = "off_sponsor_renewal", w = 8, phase = "off", title = "THE MAIN SPONSOR",
  text = "The main sponsor's deal is up. They offer a decent renewal. The commercial director thinks someone else might pay more.",
  choices = {
    { "RENEW", "A known partner at a fair price.", function(a) a.cash(1200) end },
    { "SHOP AROUND", "It may double. It may halve.", function(a)
      if a.roll(0.5) then
        a.say("A haulage firm outbids everyone.")
        a.cash(2200)
      else
        a.say("The market is thin this year. You take what is left.")
        a.cash(450)
      end
    end },
  } })

ev({ id = "off_burst_pipe", w = 7, phase = "off", title = "WATER IN THE WEIGHT ROOM",
  text = "A pipe bursts over the weight room in the dead of the offseason. Nobody notices for three days.",
  choices = {
    { "FIX IT PROPERLY", "New pipes, new floor.", function(a) a.cash(-600) end },
    { "PATCH IT", "A clamp and a bucket.", function(a)
      a.cash(-150)
      if a.roll(0.4) then
        a.say("It goes again in the first week of camp.")
        a.cash(-500)
        a.teamXp(-4)
      end
    end },
  } })

ev({ id = "off_film_tablets", w = 6, phase = "off", title = "FILM IN YOUR POCKET",
  text = "A vendor will put every snap of film on a tablet for every player, to study at home through the summer.",
  choices = {
    { "BUY THE SYSTEM", "Homework for all.", function(a) a.cash(-500) a.teamXp(6) end },
    { "THE FILM ROOM IS OPEN", "They know where it is.", function(a) end },
  } })

ev({ id = "off_ring_night", w = 14, phase = "off", stage = { 1, 3 }, need = function(x) return x.last and x.last.mine == "CHAMPIONS" end, title = "RING NIGHT",
  text = "The championship rings have arrived from the jeweller. The players want a proper night for them.",
  choices = {
    { "A GALA", "Black tie, families, a film of the season.", function(a) a.cash(-450) a.fans(4) a.team(6) end },
    { "HAND THEM OUT AT CAMP", "Last year is over. A box on each chair.", function(a) a.team(-2) a.teamXp(3) end },
  } })

ev({ id = "off_sorry_letter", w = 12, phase = "off", stage = { 1, 3 }, need = function(x) return x.last and x.last.l >= 11 end, title = "AFTER A BAD YEAR",
  text = "Last season was hard to watch and the fans said so. The board asks how you want to face them.",
  choices = {
    { "AN OPEN LETTER", "Own it and promise better.", function(a) a.fans(3) end },
    { "MONEY BACK OFFER", "A refund on the last home game for anyone who asks.", function(a) a.cash(-600) a.fans(6) end },
    { "SAY NOTHING", "Talk is cheap in spring.", function(a) a.fans(-2) end },
  } })

ev({ id = "off_night_class", w = 7, phase = "off", who = function(x) return x.find(function(p) return young(p) and field(p) end) end, title = "BACK TO SCHOOL",
  text = "{p} wants to spend the spring finishing his degree. He would miss the voluntary workouts.",
  choices = {
    { "GO AND FINISH IT", "A sharper mind, a softer spring.", function(a) a.rate(a.p, P.AWR, 1) a.mor(a.p, 5) a.xp(a.p, -3) end },
    { "WORKOUTS FIRST", "The degree will still be there.", function(a) a.mor(a.p, -4) a.xp(a.p, 4) end },
  } })

ev({ id = "off_heavy_report", w = 7, phase = "off", stage = { 3, 5 }, who = function(x) return x.find(function(p) return p.pos == "OL" or p.pos == "DL" end) end,
  title = "A BIG SPRING",
  text = "{p} reports back twelve kilos heavier than he left. He says it is muscle. The scales have no opinion.",
  choices = {
    { "A NUTRITIONIST", "A plan, a chef and a weekly weigh-in.", function(a)
      a.cash(-60)
      if a.roll(0.7) then a.rate(a.p, P.STR, 1) else a.rate(a.p, P.STA, -1) end
    end },
    { "EXTRA LAPS", "He can run it off before camp.", function(a) a.mor(a.p, -3) a.rate(a.p, P.STA, 1) end },
  } })

ev({ id = "off_qb_tutor", w = 8, phase = "off", who = function(x) return x.find(function(p) return p.pos == "QB" and p.age <= 29 end, true) end,
  title = "A PRIVATE TUTOR",
  text = "{p} wants to spend six weeks with a private passing coach who rebuilds throwing motions for a living.",
  choices = {
    { "THE CLUB PAYS", "Back him. It usually helps.", function(a)
      a.cash(-200)
      a.mor(a.p, 3)
      if a.roll(0.65) then a.rate(a.p, 9, 1) else a.say("Six weeks later he throws exactly as he did.") end
    end },
    { "HIS OWN DIME", "He can go. The club is not paying.", function(a)
      a.mor(a.p, -2)
      if a.roll(0.5) then a.rate(a.p, 9, 1) end
    end },
    { "STAY WITH OUR COACHES", "One voice in his ear, not two.", function(a) a.mor(a.p, -4) a.xp(a.p, 3) end },
  } })

ev({ id = "off_speed_school", w = 8, phase = "off",
  who = function(x) return x.find(function(p) return young(p) and (p.pos == "WR" or p.pos == "CB" or p.pos == "RB" or p.pos == "S") end) end, title = "SPEED SCHOOL",
  text = "A sprint coach who trains track athletes offers {p} a place at his spring camp.",
  choices = {
    { "SEND HIM", "A few weeks of nothing but starts.", function(a)
      a.cash(-150)
      if a.roll(0.6) then a.rate(a.p, P.ACC, 1) else a.say("He comes back fit, and no faster.") end
    end },
    { "KEEP HIM HERE", "Football speed is learned on a football field.", function(a) a.xp(a.p, 3) end },
  } })

ev({ id = "off_stadium_levy", w = 6, phase = "off", title = "A NEW LEVY",
  text = "The council proposes a levy on every seat sold at {stad} to pay for road repairs around it.",
  choices = {
    { "LOBBY AGAINST IT", "Lawyers and lunches. It may not work.", function(a)
      a.cash(-300)
      if a.roll(0.6) then
        a.say("The vote goes your way by two.")
      else
        a.say("It passes anyway.")
        a.cash(-600)
      end
    end },
    { "PAY IT", "The roads do need fixing.", function(a) a.cash(-500) a.fans(1) end },
  } })

ev({ id = "off_old_trunk", w = 6, phase = "off", title = "A TRUNK IN THE ATTIC",
  text = "The family of a player from the club's first season has found his trunk: boots, a leather helmet, a team photograph. They offer it to the club.",
  choices = {
    { "BUILD A DISPLAY", "A glass case in the main concourse.", function(a) a.cash(-150) a.fans(3) end },
    { "STORE IT SAFELY", "With thanks.", function(a) a.fans(1) end },
  } })

ev({ id = "off_staff_poach", w = 7, phase = "off", title = "THEY WANT YOUR COACH",
  text = "Another club wants to hire your best position coach. He will stay for a rise.",
  choices = {
    { "PAY HIM", "Good teachers are worth it.", function(a) a.cash(-400) a.teamXp(3) end },
    { "WISH HIM LUCK", "Promote from within and save the money.", function(a) a.teamXp(-3) a.team(-1) end },
  } })

ev({ id = "off_veteran_camp", w = 7, phase = "off", stage = { 4, 5 }, who = function(x) return x.find(function(p) return p.age >= 31 and field(p) end, true) end,
  title = "HE HAS DONE CAMP BEFORE",
  text = "{p} asks to skip the two-a-days at camp. He has been through {pos} drills a thousand times, he says.",
  choices = {
    { "EXCUSE HIM", "Save his body for the games.", function(a) a.mor(a.p, 5) a.rate(a.p, P.DUR, 1) a.team(-1) end },
    { "EVERYBODY CAMPS", "No passengers.", function(a) a.mor(a.p, -4) a.xp(a.p, 4) end },
  } })

ev({ id = "off_open_tryout", w = 6, phase = "off", title = "OPEN TRYOUT",
  text = "The marketing team wants an open tryout day: any fan can run the drills on the stadium turf, with the coaches timing them.",
  choices = {
    { "HOLD IT", "Nobody will make the team. Everybody will remember the day.", function(a) a.cash(-80) a.fans(4) end },
    { "CHARGE AN ENTRY FEE", "Fewer come. It pays for itself.", function(a) a.cash(120) a.fans(1) end },
    { "NO THANKS", "The lawyers breathe out.", function(a) end },
  } })

ev({ id = "off_paint_the_town", w = 6, phase = "off", need = function(x) return x.fans <= 60 end, title = "PAINT THE TOWN",
  text = "An artists' collective offers to paint a mural of the {team} on the side of a warehouse by the river, six storeys high.",
  choices = {
    { "PAY FOR THE PAINT", "A landmark with your badge on it.", function(a) a.cash(-250) a.fans(4) end },
    { "GIVE YOUR BLESSING", "They can raise the money themselves.", function(a) a.fans(1) end },
  } })

ev({ id = "off_golf_day", w = 6, phase = "off", need = function(x) return x.fac.offices >= 2 end, title = "SPONSORS' GOLF DAY",
  text = "The sponsors want a golf day with the squad. Football players, it turns out, are mostly terrible at golf.",
  choices = {
    { "TEE IT UP", "The sponsors love beating them.", function(a) a.cash(450) a.team(2) end },
    { "SKIP IT", "The players have families to see.", function(a) a.team(1) end },
  } })

-- ---------------------------------------------------------------- picking and resolving

E.count = #EV

-- Everything the conditions look at, gathered once.
local function context(C)
  local t = C.teams[C.team]
  local g = L.g
  local roster = L.roster(C, C.team)
  local x = {
    C = C, t = t, tid = C.team, roster = roster, phase = C.phase, week = C.week or 1, strk = t.strk or 0,
    cash = t.cash, fans = t.fans, fac = t.fac, price = C.price or 60, pct = L.pct(t),
    margin = C.form and C.form[#C.form] or nil, stage = C.off and C.off.stage or 1,
    round = C.post and C.post.round or 0, last = C.hist.seasons[#C.hist.seasons],
  }
  local gm, home = myGame(C)
  if gm then
    x.opp, x.home = home and gm.a or gm.h, home
    x.div = T[x.opp].div == T[C.team].div
    x.oppPct = L.pct(C.teams[x.opp])
    if C.phase == "reg" then
      for w = 1, C.week - 1 do
        for _, old in ipairs(C.sched[w]) do
          if old.hs and ((old.h == C.team and old.a == x.opp and old.hs < old.as) or (old.a == C.team and old.h == x.opp and old.as < old.hs)) then
            x.lostTo = true
          end
        end
      end
    end
  end
  x.alive = gm ~= nil

  local starters
  function x.starter(p)
    if not starters then
      starters = {}
      local lu = L.lineup(C, C.team)
      for _, pos in ipairs(P.ORDER) do
        for _, q in ipairs(lu[pos]) do starters[q] = true end
      end
    end
    return starters[p] == true
  end

  -- One player who fits: the best of them, or any one of them.
  function x.find(f, best)
    local list = {}
    for _, p in ipairs(roster) do
      if f(p) then list[#list + 1] = p end
    end
    if #list == 0 then return nil end
    if best then
      table.sort(list, L.byOverall)
      return list[1]
    end
    return list[g:random(#list)]
  end

  return x
end

local function fits(e, x)
  if (e.phase or "reg") ~= x.phase then return false end
  if x.phase == "reg" and not x.opp then return false end
  if e.home ~= nil and e.home ~= x.home then return false end
  if e.div and not x.div then return false end
  if e.wk and (x.week < e.wk[1] or x.week > e.wk[2]) then return false end
  if e.alive ~= nil and e.alive ~= x.alive then return false end
  if e.stage and (x.stage < e.stage[1] or x.stage > e.stage[2]) then return false end
  if e.need and not e.need(x) then return false end
  return true
end

local function stamp(C)
  local n = C.phase == "reg" and C.week or (C.phase == "post" and C.post and C.post.round or (C.off and C.off.stage or 0))
  return C.year .. ":" .. C.phase .. ":" .. n
end

-- Finds the people an event needs. Returns nil when it cannot happen now.
local function cast(e, x)
  if not fits(e, x) then return nil end
  local p, q
  if e.who then
    p = e.who(x)
    if not p then return nil end
  end
  if e.who2 then
    q = e.who2(x, p)
    if not q or q == p then return nil end
  end
  return { e = e, p = p, q = q }
end

-- The plain data handed to the screens: nothing in it but text and ids.
local function build(C, c, x)
  local e = c.e
  local data = { p = c.p and c.p.id or nil, q = c.q and c.q.id or nil, opp = x.opp }
  local inst = { id = e.id, title = e.title, text = fill(C, e.text, data), choices = {}, data = data }
  for i, ch in ipairs(e.choices) do inst.choices[i] = { label = ch[1], note = fill(C, ch[2], data) } end
  return inst
end

-- Something for this week, or nil. Asking twice in the same week gets nil the second time.
function E.pick(C)
  if C.evYear ~= C.year then C.evYear, C.evSeen = C.year, {} end
  C.evSeen = C.evSeen or {}
  local at = stamp(C)
  if C.evAt == at then return nil end
  C.evAt = at
  local g = L.g
  if g:random() >= (CHANCE[C.phase] or 0) then return nil end

  local x = context(C)
  local list, total = {}, 0
  for _, e in ipairs(EV) do
    local c = not C.evSeen[e.id] and cast(e, x)
    if c then
      list[#list + 1] = c
      total = total + e.w
    end
  end
  if #list == 0 then return nil end
  local roll = g:random() * total
  local hit = list[#list]
  for _, c in ipairs(list) do
    roll = roll - c.e.w
    if roll < 0 then
      hit = c
      break
    end
  end
  C.evSeen[hit.e.id] = true
  return build(C, hit, x)
end

-- One named event, if it could happen right now. For tools: it marks nothing as seen.
function E.make(C, id)
  local e = BY[id]
  if not e then return nil end
  local x = context(C)
  local c = cast(e, x)
  return c and build(C, c, x) or nil
end

-- Carries out choice i of an event E.pick handed out. Returns the lines to show the player.
function E.resolve(C, inst, i)
  local e = inst and BY[inst.id]
  if not e then return { "The moment has passed." } end
  local d = inst.data or {}
  if (e.who and not live(C, d.p)) or (e.who2 and not live(C, d.q)) then
    return { "He is no longer with the club.", "Nothing comes of it." }
  end
  local c = e.choices[clamp(floor(i or 1), 1, #e.choices)]
  local a = actor(C, d)
  c[3](a)
  return a.lines()
end

-- Looks every event over. Returns nil when all is well, or what is wrong with the first bad one.
function E.check()
  local seen = {}
  local known = { p = 1, ps = 1, pos = 1, q = 1, qs = 1, opp = 1, oppn = 1, city = 1, team = 1, stad = 1, coach = 1 }
  local function tokens(e, text)
    for k in text:gmatch("{(%a+)}") do
      if not known[k] then return "unknown name {" .. k .. "}" end
      if (k == "p" or k == "ps" or k == "pos") and not e.who then return "{" .. k .. "} without who" end
      if (k == "q" or k == "qs") and not e.who2 then return "{" .. k .. "} without who2" end
      if (k == "opp" or k == "oppn") and (e.phase == "off" or (e.phase == "post" and e.alive ~= true)) then return "{" .. k .. "} with no game" end
    end
  end
  for n, e in ipairs(EV) do
    local where = "event " .. n .. " (" .. tostring(e.id) .. "): "
    if type(e.id) ~= "string" or seen[e.id] then return where .. "missing or repeated id" end
    seen[e.id] = true
    if type(e.w) ~= "number" or e.w <= 0 then return where .. "bad weight" end
    if type(e.title) ~= "string" or #e.title > 28 then return where .. "bad title" end
    if type(e.text) ~= "string" or #e.text < 20 or #e.text > 260 then return where .. "text missing or too long" end
    local bad = tokens(e, e.text)
    if bad then return where .. bad end
    if e.phase and e.phase ~= "reg" and e.phase ~= "post" and e.phase ~= "off" then return where .. "bad phase" end
    if e.who2 and not e.who then return where .. "who2 without who" end
    if type(e.choices) ~= "table" or #e.choices < 2 or #e.choices > 3 then return where .. "needs two or three choices" end
    for i, c in ipairs(e.choices) do
      if type(c[1]) ~= "string" or #c[1] > 24 or c[1] ~= c[1]:upper() then return where .. "choice " .. i .. " label" end
      if type(c[2]) ~= "string" or #c[2] > 90 then return where .. "choice " .. i .. " note" end
      if type(c[3]) ~= "function" then return where .. "choice " .. i .. " does nothing" end
      bad = tokens(e, c[2])
      if bad then return where .. bad end
    end
    for _, id in ipairs(e.traits or {}) do
      if not P.TRAITS[id] then return where .. "unknown trait " .. tostring(id) end
    end
  end
  return nil
end

-- The ids, for tools that want to count what has fired.
function E.ids()
  local out = {}
  for i, e in ipairs(EV) do out[i] = e.id end
  return out
end

return E
