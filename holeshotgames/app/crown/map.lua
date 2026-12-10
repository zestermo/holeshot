-- The world screen: the scrolling atlas, the panel for the chosen land, and every dialog used to give orders,
-- talk to other nations and fight battles. Time in the town stands still while this screen is open.
local retro = require("lib.retro")
local sfx = require("lib.sfx")
local fx = require("lib.fx")
local input = require("lib.input")
local D = require("crown.data")
local Realm = require("crown.realm")
local battle = require("crown.battle")
local Tech = require("crown.tech")
local Gov = require("crown.governor")
local Events = require("crown.events")
local Goals = require("crown.goals")
local Alerts = require("crown.alerts")
local Lessons = require("crown.lessons")
local sim = require("crown.sim")
local view = require("crown.view")
local hud = require("crown.hud")
local juice = require("lib.juice")
local skin = require("crown.skin")
local paper = require("crown.paper")

local M = {}
local ME = Realm.ME

local TOP, BOTTOM = 13, 227
local PANEL_X = 220              -- the land panel starts here; the map shows to its left
local VCX, VCY = 110, 121        -- centre of the map window
local VW, VH = 220, 212
local ROWS = 9                   -- rows a list shows at once

local floor, min, max = math.floor, math.min, math.max

local STEP = { up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } }
local STATUS = { peace = "Peace", war = "At war", pact = "Pact", ally = "Ally" }
local STATUS_COLOR = { peace = "silver", war = "coral", pact = "ice", ally = "lime" }

local function clamp(v, lo, hi)
  return max(lo, min(hi, v))
end

local function signed(v)
  v = floor(v + 0.5)
  return (v >= 0 and "+" or "") .. v
end

local function round(v)
  return floor(v + 0.5)
end

---------------------------------------------------------------- setting up and the camera

local function clampCam(m, a)
  local halfW, halfH = VW / 2 / m.zoom, VH / 2 / m.zoom
  if a.pw <= halfW * 2 then m.cam.x = a.pw / 2 else m.cam.x = clamp(m.cam.x, halfW, a.pw - halfW) end
  if a.ph <= halfH * 2 then m.cam.y = a.ph / 2 else m.cam.y = clamp(m.cam.y, halfH, a.ph - halfH) end
end

-- Builds everything the screen needs for this world. Call once a realm exists, before the first draw.
function M.build(game)
  local a = game.realm.atlas
  if not a.image then a:bake() end
  local decor = love.graphics.newSpriteBatch(view.image(), max(1, #a.decor))
  decor:setColor(1, 1, 1, 0.8)
  for _, d in ipairs(a.decor) do
    local w, h = view.size(d[1])
    decor:add(view.quad(d[1]), floor(d[2] - w / 2), floor(d[3] - h / 2))
  end
  local dashes = {}
  for _, rt in ipairs(a.routes) do
    local dx, dy = rt.x2 - rt.x1, rt.y2 - rt.y1
    local n = max(1, floor(math.sqrt(dx * dx + dy * dy) / 6))
    for k = 0, n - 1 do
      local t0, t1 = k / n, (k + 0.5) / n
      dashes[#dashes + 1] = { rt.x1 + dx * t0, rt.y1 + dy * t0, rt.x1 + dx * t1, rt.y1 + dy * t1 }
    end
  end
  local home = a.terr[game.realm.home]
  game.map = {
    decor = decor, dashes = dashes, cam = { x = home.cx, y = home.cy }, ptr = { x = home.cx, y = home.cy },
    zoom = 1, sel = home.id, mode = nil, from = nil, followT = 0, ptrT = 0,
  }
  clampCam(game.map, a)
end

local function choose(game, t)
  local m = game.map
  if m.sel ~= t.id then
    m.sel = t.id
    sfx.play("move")
  end
end

-- Puts a land in the middle of the screen at once.
function M.focus(game, t)
  local m = game.map
  m.sel, m.mode, m.from = t.id, nil, nil
  m.ptr.x, m.ptr.y, m.cam.x, m.cam.y = t.cx, t.cy, t.cx, t.cy
  clampCam(m, game.realm.atlas)
end

-- The D-pad jumps to the nearest land in that direction: a neighbour if there is one, else any land.
local function hop(game, dir)
  local m, terr = game.map, game.realm.atlas.terr
  local t = terr[m.sel]
  local best, bestScore = nil, math.huge
  local function try(o)
    local dx, dy = o.cx - t.cx, o.cy - t.cy
    local dist = math.sqrt(dx * dx + dy * dy)
    if dist < 1 then return end
    local along = (dx * dir[1] + dy * dir[2]) / dist
    if along > 0.38 then
      local score = dist / (along * along)
      if score < bestScore then best, bestScore = o, score end
    end
  end
  for _, id in ipairs(t.links) do try(terr[id]) end
  if not best then
    for _, o in ipairs(terr) do try(o) end
  end
  if best then
    choose(game, best)
    m.ptr.x, m.ptr.y = best.cx, best.cy
    m.followT = 1.5
  else
    sfx.play("bump")
  end
end

---------------------------------------------------------------- dialogs: lists

local function list(title, items, extra)
  local m = { world = true, kind = "list", title = title, items = items, sel = 1, top = 1, t = 0 }
  for k, v in pairs(extra or {}) do m[k] = v end
  return m
end

local function fail(m, why)
  m.foot, m.footColor = why, "coral"
  sfx.play("error")
end

local function give(game, o, done)
  return function(g, m)
    local ok, why = Realm.order(g.realm, g.capital, o)
    if ok then
      g.modal = nil
      g:say(done)
      sfx.play("place")
    else
      fail(m, why)
    end
  end
end

function M.send(game, mode, to, from)
  local r = game.realm
  local sources = from and { from } or Realm.sources(r, to)
  if #sources == 0 or Realm.free(r, sources[1]) < 1 then return nil, "No soldiers next door to send" end
  local m = { world = true, kind = "send", mode = mode, to = to, sources = sources, si = 1, n = 99, t = 0 }
  M.sendRefresh(game, m)
  return m
end

function M.sendRefresh(game, m)
  local r = game.realm
  local from = m.sources[m.si]
  m.max = Realm.free(r, from)
  if m.mode == "raid" then m.max = min(3, m.max) end
  m.n = clamp(m.n, 1, max(1, m.max))
  if m.mode ~= "move" then
    m.mods, m.notes = Realm.mods(r, from, m.to)
    m.odds = m.mode == "attack" and battle.odds(m.n, m.to.army, m.mods) or nil
  end
end

function M.recruit(game, t)
  local r, c = game.realm, game.capital
  local room = Realm.manpower(r, ME, c) - Realm.armyOf(r, ME) - Realm.recruits(r)
  if room < 1 then return nil, "No more people will serve. Grow your capital or take more land." end
  if c.gold < D.RECRUIT_COST then return nil, "A soldier costs " .. D.RECRUIT_COST .. " gold." end
  return { world = true, kind = "recruit", to = t, n = 1, max = min(room, floor(c.gold / D.RECRUIT_COST)), t = 0 }
end

local function lines(title, rows, extra)
  local m = { world = true, kind = "lines", title = title, rows = rows, t = 0 }
  for k, v in pairs(extra or {}) do m[k] = v end
  return m
end

function M.details(game)
  local r = game.realm
  local terr = r.atlas.terr
  local t = terr[game.map.sel]
  local land = D.LAND[t.terrain]
  local rows = {}
  local function add(text, color) rows[#rows + 1] = { text, color or "cream" } end
  if t.owner == ME then
    add(t.id == r.home and "Your capital. If it falls it is sacked, not lost." or "One of your lands.", "lime")
  elseif t.owner == 0 then
    add("No nation rules here. Claim it for " .. Realm.claimCost(t) .. " gold, or take it.")
  else
    local n, rec = r.nations[t.owner], r.dip[ME][t.owner]
    add((t.id == n.capital and "Capital of " or "Held by ") .. n.name .. ". " .. STATUS[rec.status] .. ", relations " .. signed(rec.rel) .. ".",
      STATUS_COLOR[rec.status])
  end
  add(land.name .. ". Pays " .. (land.yield + t.dev * D.DEV_YIELD) .. " gold a turn.")
  add("Army " .. t.army .. ". Walls " .. t.fort .. " of " .. D.FORT_MAX .. ".")
  if land.def > 0 then add("Defenders add 1 to their best die here.", "sun") end
  if land.reroll > 0 then add("Defenders roll one low die again here.", "sun") end
  if t.fort > 0 then add("Its walls help the defenders too.", "sun") end
  local names = {}
  for _, id in ipairs(t.adj) do names[#names + 1] = terr[id].name end
  for _, id in ipairs(t.sea) do names[#names + 1] = terr[id].name .. " (by sea)" end
  add("Next to " .. table.concat(names, ", ") .. ".", "silver")
  for _, o in ipairs(r.orders) do
    if o.to == t.id or o.from == t.id then add("Order: " .. Realm.orderText(r, o) .. ".", "lime") end
  end
  return lines(t.name, rows)
end

function M.ledger(game)
  local r, c = game.realm, game.capital
  local f = Realm.forecast(r, c)
  local level
  for _, l in ipairs(D.LEVELS) do
    if l.id == r.level then level = l end
  end
  local rivals = {}
  for j = 2, #r.nations do
    local n, rec = r.nations[j], r.dip[ME][j]
    if n.alive then
      rivals[#rivals + 1] = { n = n, status = rec.status, rel = rec.rel, lands = #Realm.lands(r, j), army = Realm.armyOf(r, j) }
    end
  end
  return {
    world = true, kind = "ledger", t = 0, rivals = rivals,
    sums = {
      { "Lands", tostring(#Realm.lands(r, ME)) },
      { "Army", Realm.armyOf(r, ME) .. " of " .. Realm.manpower(r, ME, c) },
      { "Lands pay", "+" .. round(f.tribute) },
      { "Trade with " .. f.partners, "+" .. round(f.trade) },
      { f.policy > 0 and "Army, policies" or "Army pay", "-" .. round(f.army + f.policy), f.army + f.policy > f.tribute + f.trade },
      { "Food sells at", round((c.market or 1) * 100) .. "%" },
    },
    note = "Rivals earn " .. round(level.ai * 100) .. "% of what their lands yield (" .. level.name .. ").",
  }
end

-- The laws of the nation. A puts one in force, paying its first turn, or ends it.
function M.policies(game, foot, color)
  local r = game.realm
  local items = {}
  for _, p in ipairs(D.POLICIES) do
    local on = r.policy[p.id] ~= nil
    items[#items + 1] = {
      text = p.name, right = on and "In force" or p.cost > 0 and (p.cost .. " a turn") or "Free", rightColor = on and "lime" or nil,
      cost = not on and p.cost > 0 and p.cost or nil, note = p.text,
      run = function(g, m)
        local ok, why = Realm.setPolicy(g.realm, g.capital, p.id, not on)
        if not ok then return fail(m, why) end
        g:refreshTowns()
        sfx.play(on and "back" or "select")
        local sel = m.sel
        g.modal = M.policies(g, p.name .. (on and " is ended." or " is in force."), on and "sun" or "lime")
        g.modal.sel, g.modal.t = sel, 1
      end,
    }
  end
  local cost = Realm.policyCost(r)
  return list("Policies", items, {
    head = cost > 0 and ("In force: " .. cost .. " gold a turn. A policy is paid for when it starts and as each turn ends.")
      or "Laws for the whole nation. A policy is paid for when it starts and as each turn ends.",
    foot = foot, footColor = color, back = function(g) g.modal = M.orders(g) end,
  })
end

-- Deals for the traders of every open route: what they buy from the capital's stores and what they bring.
function M.trade(game, foot, color)
  local r, c = game.realm, game.capital
  local f = Realm.forecast(r, c)
  local items = {}
  for _, id in ipairs(D.DEAL_GOODS) do
    local deal, mode = D.DEAL[id], r.deals[id]
    local have, room = Realm.held(c, id)
    items[#items + 1] = {
      text = deal.name .. ": " .. floor(have) .. " of " .. floor(room),
      right = mode == "buy" and ("Buy under " .. floor(room * D.DEAL_LOW)) or mode == "sell" and ("Sell over " .. floor(room * D.DEAL_HIGH)) or "No deal",
      rightColor = mode == "buy" and "sun" or mode == "sell" and "lime" or nil,
      note = "Ten sell for " .. round(deal.price * 10) .. " gold and cost " .. round(deal.price * D.DEAL_MARKUP * 10)
        .. " to buy. A changes the deal: buy, sell or none.",
      run = function(g, m)
        g.realm.deals[id] = mode == nil and "buy" or mode == "buy" and "sell" or nil
        sfx.play("select")
        local sel = m.sel
        g.modal = M.trade(g)
        g.modal.sel, g.modal.t = sel, 1
      end,
    }
  end
  local home = r.atlas.terr[r.home].name
  local head = f.partners > 0
    and (f.partners .. (f.partners == 1 and " open route carries " or " open routes carry ") .. f.carts .. " loads a turn to and from " .. home
      .. ". A load is 1 good or 3 food.")
    or "No nation trades with you yet, so no trader comes. Offer trade when you talk to one."
  return list("Trade Goods", items, { head = head, foot = foot, footColor = color, back = function(g) g.modal = M.orders(g) end })
end

function M.queue(game)
  local r = game.realm
  local items = {}
  for k, o in ipairs(r.orders) do
    items[#items + 1] = {
      text = Realm.orderText(r, o), right = o.cost > 0 and (o.cost .. " gold") or nil,
      note = "A cancels this order and gives back its gold.",
      run = function(g)
        Realm.cancel(g.realm, g.capital, k)
        sfx.play("back")
        g.modal = M.queue(g)
      end,
    }
  end
  if #items == 0 then items[1] = { text = "No orders yet", note = "Orders are carried out when the turn ends." } end
  return list("Your orders", items, { back = function(g) g.modal = M.orders(g) end })
end

function M.talk(game, j, foot, color)
  local r = game.realm
  local n, rec = r.nations[j], r.dip[ME][j]
  local t = r.atlas.terr[game.map.sel]
  local items = {}
  local function add(text, right, note, act, confirm)
    local cost = type(right) == "number" and right or nil
    items[#items + 1] = {
      text = text, right = cost and (cost .. " gold") or right, cost = cost, note = note, confirm = confirm,
      run = function(g, m, item)
        if item.confirm and m.armed ~= m.sel then
          m.armed = m.sel
          m.foot, m.footColor = "Press A again to " .. item.text:lower() .. ".", "sun"
          sfx.play("select")
          return
        end
        local ok, text2 = Realm.propose(g.realm, g.capital, j, act, t)
        sfx.play(ok and "select" or "error")
        local sel = m.sel
        g.modal = M.talk(g, j, text2, ok and "lime" or "coral")
        g.modal.sel = min(sel, #g.modal.items)
        g.modal.t = 1
      end,
    }
  end
  if rec.status == "war" then
    add("Ask for peace", nil, "Ends the war if they agree. A truce follows.", "peace")
  else
    if rec.trade < 0 then add("Offer trade", D.TRADE_SETUP, "Pays gold every turn while the way between your capitals is open. A bigger capital trades more.", "trade") end
    if rec.status == "peace" then add("Offer a pact", nil, "Neither side attacks for " .. D.PACT_TURNS .. " turns.", "pact") end
    if rec.status ~= "ally" then add("Offer alliance", nil, "Allies do not attack each other. It takes real friendship.", "ally") end
    add("Send a gift", D.GIFT, "Buys a little goodwill.", "gift")
    add("Demand tribute", nil, "They pay only if your army frightens them. They resent it either way.", "demand")
    if t.owner == j then add("Buy " .. t.name, Realm.price(t), "Offer gold for the land picked on the map.", "buy") end
    add(rec.embargo and "Lift embargo" or "Embargo", nil, "Stops all trade between you.", "embargo")
    add("Declare war", nil, "Lets you attack their lands. Other nations will think less of you.", "war", true)
  end
  local head = n.leader .. ", " .. D.KIND[n.kind].name .. ". " .. STATUS[rec.status] .. ", relations " .. signed(rec.rel)
  if rec.trade == 0 then head = head .. ", trading" elseif rec.trade > 0 then head = head .. ", trade in " .. rec.trade end
  return list(n.name, items, { head = head, foot = foot, footColor = color, nation = j, back = function(g) g.modal = M.nations(g, j) end })
end

function M.nations(game, at)
  local r = game.realm
  local items, sel = {}, 1
  for j = 2, #r.nations do
    local n, rec = r.nations[j], r.dip[ME][j]
    if n.alive then
      if j == at then sel = #items + 1 end
      items[#items + 1] = {
        text = n.name, right = STATUS[rec.status] .. " " .. signed(rec.rel), rightColor = STATUS_COLOR[rec.status], nation = j,
        note = n.leader .. ", " .. D.KIND[n.kind].name .. ". " .. #Realm.lands(r, j) .. " lands, army " .. Realm.armyOf(r, j) .. ".",
        run = function(g)
          sfx.play("select")
          g.modal = M.talk(g, j)
        end,
      }
    end
  end
  if #items == 0 then items[1] = { text = "No other nation is left", note = "The world is yours." } end
  return list("Diplomacy", items, { sel = sel, back = function(g) g.modal = M.orders(g) end })
end

-- The player's towns, to visit.
function M.towns(game)
  local items = {}
  for k, t in ipairs(game.towns) do
    local c = t.city
    local now = ""
    for _, e in ipairs(t.effects) do now = now .. " " .. e.name .. ": " .. e.turns .. (e.turns == 1 and " turn." or " turns.") end
    items[#items + 1] = {
      text = t.name .. (k == 1 and ", the capital" or ""), right = c.stat.pop .. " people",
      note = "Food " .. floor(c.food) .. " of " .. c.stat.storage .. ". Mood " .. round(c.happy * 100) .. "%. Governor: "
        .. Gov.RULES[t.governor].name .. (t.governor ~= "off" and (", " .. t.cap .. " a turn.") or ".") .. now,
      run = function(g)
        g.modal = nil
        g:visit(k)
      end,
    }
  end
  return list("Your Towns", items, { head = #game.towns .. " of " .. D.TOWN_MAX .. " towns. A visits one.", back = function(g) g.modal = M.orders(g) end })
end

-- Who runs the town on screen, and how much they may spend.
function M.governor(game, sel)
  local t = game.towns[game.at]
  local rule = Gov.RULES[t.governor]
  local function again(g, m)
    sfx.play("place")
    g.modal = M.governor(g, m.sel)
    g.modal.t = 1
  end
  local items = {
    { text = "Governor", right = rule.name, note = rule.text .. " Paid " .. D.GOV_WAGE .. " gold a turn and 1 more for every 10 people. A changes this.", run = function(g, m)
      for k, id in ipairs(Gov.ORDER) do
        if id == t.governor then
          t.governor = Gov.ORDER[k % #Gov.ORDER + 1]
          t.city.governed = t.governor ~= "off"
          break
        end
      end
      again(g, m)
    end },
    { text = "May spend", right = t.cap .. " gold a turn", note = "The most the governor takes from the treasury each turn. A changes this.",
      run = function(g, m)
        local at = 1
        for k, v in ipairs(Gov.CAPS) do
          if v == t.cap then at = k end
        end
        t.cap = Gov.CAPS[at % #Gov.CAPS + 1]
        again(g, m)
      end },
    { text = "Done", note = "A governor only adds: plots, roads, wells and granaries. Nothing you built is cleared.", run = function(g)
      sfx.play("back")
      g.modal = nil
    end },
  }
  return list("Governor", items, { head = "The town of " .. t.name, sel = sel or 1 })
end

-- What the scholars study. Discoveries not yet made come first, in the order of the ages. back says where B leads.
function M.research(game, back, foot, color, sel)
  local r, c = game.realm, game.capital
  local tech = r.tech
  local items = {}
  for pass = 1, 3 do
    for _, t in ipairs(Tech.LIST) do
      local known = tech.done[t.id] and true or false
      local locked = t.era == tech.era + 1
      local show
      if pass == 1 then show = t.era <= tech.era and not known elseif pass == 2 then show = locked else show = known end
      if show then
        local cost = Tech.cost(t)
        local right, rightColor = tostring(cost), nil
        if known then
          right = "Known"
        elseif locked then
          right = Tech.ERAS[t.era].name
        elseif tech.active == t.id then
          right, rightColor = floor(min(tech.points, cost)) .. " of " .. cost, "lime"
        else
          for k, id in ipairs(tech.queue) do
            if id == t.id then right, rightColor = "Next " .. k, "sun" end
          end
        end
        items[#items + 1] = {
          text = t.name, right = right, rightColor = rightColor, dim = known or locked, note = Tech.ERAS[t.era].name .. ". " .. t.text,
          run = function(g, m)
            local ok, said = Tech.pick(g.realm.tech, t.id)
            sfx.play(ok and "place" or "error")
            g.modal = M.research(g, back, said, ok and "lime" or "coral", m.sel)
            g.modal.t, g.modal.top = 1, m.top
          end,
        }
      end
    end
  end
  local era = Tech.ERAS[tech.era]
  local head = era.name .. " age. Study " .. round(Tech.rate(tech, c.people or c.stat.pop, #Realm.lands(r, ME), c.study, Realm.bonus(r))) .. " a turn."
  local nextEra = Tech.ERAS[tech.era + 1]
  if nextEra then
    head = head .. "\nNext: " .. min(Tech.NEED, Tech.known(tech, tech.era)) .. " of " .. Tech.NEED .. " known, "
      .. (c.people or c.stat.pop) .. " of " .. nextEra.pop .. " people"
  end
  return list("Research", items, { head = head, foot = foot, footColor = color, sel = min(sel or 1, #items), back = back })
end

-- A new age has opened.
function M.era(game, era)
  local name = Tech.ERAS[era].name
  return { world = true, kind = "era", title = "A New Age", name = name, t = 0,
    line1 = "Your people enter the " .. name .. " age.",
    line2 = (6 - Tech.known(game.realm.tech, era)) .. " new discoveries wait in Research." }
end

-- A milestone earned: the same sheet as a new age, with wax for a milestone and gold for a victory.
function M.milestone(game, goal)
  return { world = true, kind = "era", title = goal.victory and "Victory" or "A Milestone", name = goal.name, t = 0,
    line1 = goal.text, line2 = goal.victory and "Your reign goes on." or "It is written in the chronicle.",
    seal = not goal.victory and retro.pal.wine or nil }
end

-- Every milestone and how near it is.
function M.goals(game)
  local items = {}
  for _, goal in ipairs(Goals.LIST) do
    local done = game.realm.goals[goal.id]
    local need = Goals.need(goal, game)
    local right = "Done"
    if not done then right = need == 1 and "Not yet" or (math.min(goal.now(game), need) .. " of " .. need) end
    items[#items + 1] = { text = goal.name, right = right, rightColor = done and "green" or nil, dim = not done,
      note = (goal.victory and "A victory. " or "") .. goal.text }
  end
  return list("Chronicle", items, { head = "Milestones of your reign. The game goes on after a victory.", back = function(g) g.modal = M.orders(g) end })
end

-- The letter about something that has happened in a town. It must be answered.
-- What needs the player, nation first and then town by town. A goes to the town, with the map that shows the
-- trouble laid over it and the cursor on the first home that has it.
function M.alerts(game, back)
  local items = {}
  for _, a in ipairs(Alerts.list(game)) do
    items[#items + 1] = {
      text = a.text, note = a.note, right = a.color == "coral" and "urgent" or nil, rightColor = "coral",
      run = function(g)
        g.modal = nil
        if a.open == "research" then
          sfx.play("select")
          g.modal = M.research(g, back)
        elseif a.open == "world" then
          if g.screen ~= "world" then g:toWorld() end
        elseif a.town then
          local t = g.towns[a.town]
          g.overlay = a.map
          if a.spot then t.cur = { x = a.spot.x, y = a.spot.y } end
          if g.screen == "city" and g.at == a.town then
            if a.spot then g:moveTo(a.spot.x, a.spot.y) end
            sfx.play("select")
          else
            g:visit(a.town)
          end
        end
      end,
    }
  end
  local n = #items
  if n == 0 then
    items[1] = { text = "All is well", dim = true, note = "Nothing needs you just now.", run = function(g)
      sfx.play("back")
      if back then back(g) else g.modal = nil end
    end }
  end
  return list("Alerts", items, { head = n == 0 and "Your towns are in good order."
    or (n .. (n == 1 and " thing needs you." or " things need you.") .. " A goes there."), back = back })
end

-- Asked once, when a new reign begins.
function M.advisor(game)
  local function answer(lesson)
    return function(g)
      if lesson then Lessons.start(g) else g.lesson = nil end
      g.modal = nil
      sfx.play("place")
    end
  end
  return list("An Advisor", {
    { text = "Yes, teach me", note = "Nine short lessons, each done by doing it. X, Lessons puts them away.", run = answer(true) },
    { text = "No, I have ruled before", note = "X, Lessons starts them later if you change your mind.", run = answer(false) },
  }, { head = "An old steward bows. Shall he walk you through your first turns?", must = true })
end

function M.event(game)
  local ev = game.realm.event
  local e = ev and Events.BY[ev.id]
  local at = ev and game:townAt(ev.land)
  if not e or not at then
    game.realm.event = nil
    return nil
  end
  local town = game.towns[at]
  local items = {}
  for _, o in ipairs(e.options) do
    local cost = o.cost and o.cost(town) or nil
    items[#items + 1] = { text = o.label, right = cost and (cost .. " gold") or nil, cost = cost, note = o.note, run = function(g, m)
      if cost and g.capital.gold < cost then return fail(m, "The treasury does not hold " .. cost .. " gold.") end
      if cost then g.capital.gold = g.capital.gold - cost end
      o.run(town, g)
      g.realm.event = nil
      g:refreshTowns()
      sfx.play("place")
      g:nextModal()
    end }
  end
  return list(e.name, items, { head = (e.lines[ev.line] or e.lines[1]):format(town.name), must = true })
end

function M.orders(game)
  local r = game.realm
  local t = r.atlas.terr[game.map.sel]
  local items = {}
  local function add(text, right, note, run)
    local cost = type(right) == "number" and right or nil
    items[#items + 1] = { text = text, right = cost and (cost .. " gold") or right, cost = cost, note = note, run = run }
  end
  local function open(make)
    return function(g, m)
      local d, why = make(g)
      if d then
        sfx.play("select")
        g.modal = d
      else
        fail(m, why)
      end
    end
  end
  add("End turn", nil, "Runs what is left of the turn, then carries out your orders.", function(g)
    g.modal = nil
    sfx.play("select")
    g:finishTurn()
  end)
  local town = game:townAt(t.id)
  if town and town ~= game.at then
    add("Visit " .. t.name, nil, "Go to the town that stands here.", function(g)
      g.modal = nil
      g:visit(town)
    end)
  elseif t.owner == ME and not town then
    add("Found a town", D.TOWN_COST, "Raise a hall here and rule another town. A governor is given to it; visit to change that.", function(g, m)
      local ok, why = g:found(t.id)
      if ok then
        g.modal = nil
        g:say("A hall is raised at " .. t.name)
        sfx.play("win")
      else
        fail(m, why)
      end
    end)
  end
  if t.owner == ME then
    add("Recruit at " .. t.name, D.RECRUIT_COST .. " gold each", "Soldiers arrive when the turn ends. A bigger capital and more lands let you keep more.",
      open(function(g) return M.recruit(g, t) end))
    if t.fort < D.FORT_MAX then
      add("Raise walls", Realm.fortCost(t, r), "Walls make this land harder to take.", give(game, { kind = "fort", to = t.id }, "Walls ordered at " .. t.name))
    end
  elseif t.owner == 0 and Realm.touches(r, t) then
    add("Claim " .. t.name, Realm.claimCost(t), "Its people join you in peace when the turn ends. Or press A on the map to take it by force.",
      give(game, { kind = "claim", to = t.id }, "Claim ordered on " .. t.name))
  end
  if t.owner ~= ME and Realm.canAttack(r, t) then
    add("Attack " .. t.name, nil, "Send soldiers to take it. The battle is fought when the turn ends.", open(function(g) return M.send(g, "attack", t) end))
    add("Raid", nil, "Up to 3 soldiers strike once and carry off gold. The land stays theirs.", open(function(g) return M.send(g, "raid", t) end))
    if t.fort > 0 then
      add("Siege", D.SIEGE_COST, "Knocks one level off its walls when the turn ends.", give(game, { kind = "siege", to = t.id }, "Siege ordered on " .. t.name))
    end
  end
  if t.owner > ME and r.nations[t.owner].alive then
    local owner = t.owner
    add("Talk to " .. r.nations[owner].name, nil, "Trade, treaties, war and peace.", function(g)
      sfx.play("select")
      g.modal = M.talk(g, owner)
    end)
  end
  if #game.towns > 1 then
    add("Your towns", tostring(#game.towns), "Every town you rule yourself. A visits one.", function(g)
      sfx.play("select")
      g.modal = M.towns(g)
    end)
  end
  local alerts = Alerts.list(game)
  add("Alerts", #alerts > 0 and tostring(#alerts) or nil, "What needs you, in every town. A takes you there.", function(g)
    sfx.play("select")
    g.modal = M.alerts(g, function(g2) g2.modal = M.orders(g2) end)
  end)
  add("Chronicle", nil, "Milestones of your reign and the four victories.", function(g)
    sfx.play("select")
    g.modal = M.goals(g)
  end)
  add("Research", nil, "Choose what your scholars study.", function(g)
    sfx.play("select")
    g.modal = M.research(g, function(g2) g2.modal = M.orders(g2) end)
  end)
  local laws = 0
  for _ in pairs(r.policy) do laws = laws + 1 end
  if game.known.policies then add("Policies", laws > 0 and (laws .. " in force") or nil, "Laws for the whole nation: rationing, public works, education and more.", function(g)
    sfx.play("select")
    g.modal = M.policies(g)
  end) end
  local deals = 0
  for _ in pairs(r.deals) do deals = deals + 1 end
  if game.known.deals then add("Trade goods", deals > 0 and (deals .. (deals == 1 and " deal" or " deals")) or nil, "Buy and sell food and goods over your trade routes.", function(g)
    sfx.play("select")
    g.modal = M.trade(g)
  end) end
  add("Diplomacy", nil, "Every other nation and how you stand with it.", function(g)
    sfx.play("select")
    g.modal = M.nations(g)
  end)
  add("Your orders", tostring(#r.orders), "See or cancel the orders waiting for the end of the turn.", function(g)
    sfx.play("select")
    g.modal = M.queue(g)
  end)
  add("Nation ledger", nil, "Lands, army, trade and what they cost.", function(g)
    sfx.play("select")
    g.modal = M.ledger(g)
  end)
  add("Back to town", nil, "Select does this too.", function(g)
    g.modal = nil
    g:toTown()
  end)
  return list("Orders", items)
end

---------------------------------------------------------------- dialogs: news and offers

-- The turn's news, the player's own first. Returns nil when nothing happened.
function M.news(game)
  local rows = {}
  for pass = 1, 2 do
    for _, n in ipairs(game.realm.news) do
      if n.mine == (pass == 1) and #rows < 14 then rows[#rows + 1] = { n.text, n.color } end
    end
  end
  if #rows == 0 then return nil end
  return lines("World news", rows, { inked = true, hint = "Next", done = function(g) g:nextModal() end })
end

function M.ask(game, p)
  return { world = true, kind = "ask", p = p, text = Realm.askText(game.realm, p), sel = 1, t = 0 }
end

---------------------------------------------------------------- dialogs: battle

function M.battle(game, fight)
  sfx.play("drum")
  return { world = true, kind = "battle", fight = fight, att = fight.att, def = fight.def, a = {}, d = {}, lostA = 0, lostD = 0,
    phase = "ready", clock = 0, auto = false, rolled = false, t = 0 }
end

local function roll(game, m)
  m.lostA, m.lostD = battle.round(game.realm.rng, m.att, m.def, m.fight.mods, m.a, m.d)
  m.rollT = m.auto and 0.22 or 0.58
  m.phase, m.clock, m.rolled = "roll", m.rollT, true
  sfx.play("dice")
end

local function finish(game, m, retreat)
  m.phase, m.retreat, m.overT = "over", retreat, m.t
  m.won = Realm.settle(game.realm, m.fight, m.att, m.def)
  game.realm.atlas:flush()
  -- What the victory was for, read out under the seal.
  local r, to = game.realm, m.fight.to
  m.lines = {}
  if m.won then
    local prize, had = D.LAND[to.terrain].prize, 0
    for _, t in ipairs(r.atlas.terr) do
      if t.owner == ME and t.id ~= r.home and t.id ~= to.id and t.terrain == to.terrain then had = had + 1 end
    end
    local lands, all = #Realm.lands(r, ME), #r.atlas.terr
    m.lines[1] = { "Plunder: +" .. (m.fight.plunder or 0) .. " gold", paper.note }
    m.lines[2] = had < D.PRIZE_CAP and { D.LAND[to.terrain].name .. " land: " .. prize.text, paper.good }
      or { "You hold all the " .. D.LAND[to.terrain].name:lower() .. " that helps", paper.faded }
    m.lines[3] = { lands .. " of " .. math.ceil(all * 0.6) .. " lands for a Conqueror's crown", paper.faded }
  else
    m.lines[1] = { max(0, m.att) .. " came home", paper.ink }
  end
  sfx.play(m.won and "win" or "lose")
  if m.won then
    fx.burst(160, 110, "sun", 24, 90, 160)
    fx.flash("white", 0.3)
  end
end

-- Ends a battle at once, with no one watching: used when the game is left in the middle of one.
function M.finishBattle(game, m)
  if m.phase == "over" then return end
  if m.phase == "roll" then m.att, m.def = m.att - m.lostA, m.def - m.lostD end
  m.att, m.def = battle.fight(game.realm.rng, m.att, m.def, m.fight.mods, 0)
  m.phase = "over"
  Realm.settle(game.realm, m.fight, m.att, m.def)
end

local function battleUpdate(game, m, dt)
  if m.phase == "roll" then
    m.clock = m.clock - dt
    if m.clock <= 0 then
      m.att, m.def = m.att - m.lostA, m.def - m.lostD
      m.fallA, m.fallD, m.fallT = m.lostA, m.lostD, m.t
      m.phase, m.clock = "shown", m.auto and 0.22 or 0.5
      sfx.play("hit", 0.9 + love.math.random() * 0.2)
      if m.lostD > 0 then fx.burst(196, 186, "coral", 6 * m.lostD, 60, 140) end
      if m.lostA > 0 then fx.burst(124, 186, "coral", 6 * m.lostA, 60, 140) end
    end
  elseif m.phase == "shown" then
    m.clock = m.clock - dt
    if m.clock <= 0 then
      if m.def <= 0 or m.att <= 0 then
        finish(game, m, false)
      elseif m.auto then
        roll(game, m)
      else
        m.phase = "ready"
      end
    end
  end
end

local function battleAction(game, m, a)
  if m.phase == "ready" then
    if a == "a" then
      roll(game, m)
    elseif a == "x" then
      m.auto = true
      roll(game, m)
    elseif a == "b" then
      finish(game, m, true)
    end
  elseif m.phase == "over" then
    if (a == "a" or a == "b") and m.t - (m.overT or 0) > 0.5 and not m.left then
      -- The sheet stays up until the next thing covers it.
      m.left = true
      game:nextBattle()
    end
  elseif m.auto and a == "b" then
    m.auto = false
  end
end

---------------------------------------------------------------- dialog input

local function listAction(game, m, a)
  local n = #m.items
  if a == "up" or a == "down" then
    m.sel = a == "up" and (m.sel - 2) % n + 1 or m.sel % n + 1
    m.armed, m.foot = nil, nil
    sfx.play("card")
  elseif a == "a" then
    local item = m.items[m.sel]
    if item.run then item.run(game, m, item) elseif not m.back then sfx.play("error") end
  elseif a == "b" or a == "x" then
    if m.must then return sfx.play("error") end
    sfx.play("back")
    if m.back then m.back(game) else game.modal = nil end
  end
end

local function sendAction(game, m, a)
  if a == "left" or a == "right" or a == "l2" or a == "r2" then
    local n = m.n
    if a == "left" then n = n - 1 elseif a == "right" then n = n + 1 elseif a == "l2" then n = 1 else n = m.max end
    n = clamp(n, 1, max(1, m.max))
    if n == m.n then
      sfx.play("bump")
    else
      m.n = n
      M.sendRefresh(game, m)
      sfx.play("move")
    end
  elseif (a == "up" or a == "down") and #m.sources > 1 then
    m.si = a == "up" and (m.si - 2) % #m.sources + 1 or m.si % #m.sources + 1
    m.n = 99
    M.sendRefresh(game, m)
    sfx.play("move")
  elseif a == "a" then
    local from = m.sources[m.si]
    local ok, why = Realm.order(game.realm, game.capital, { kind = m.mode, from = from.id, to = m.to.id, n = m.n })
    if ok then
      game.modal = nil
      game.map.mode, game.map.from = nil, nil
      game:say(Realm.orderText(game.realm, { kind = m.mode, to = m.to.id, n = m.n }) .. ": ordered")
      sfx.play("place")
    else
      m.foot = why
      sfx.play("error")
    end
  elseif a == "b" then
    sfx.play("back")
    game.modal = nil
  end
end

local function recruitAction(game, m, a)
  if a == "left" or a == "right" or a == "l2" or a == "r2" then
    local n = m.n
    if a == "left" then n = n - 1 elseif a == "right" then n = n + 1 elseif a == "l2" then n = 1 else n = m.max end
    n = clamp(n, 1, m.max)
    if n == m.n then sfx.play("bump") else m.n = n; sfx.play("move") end
  elseif a == "a" then
    local ok, why = Realm.order(game.realm, game.capital, { kind = "recruit", to = m.to.id, n = m.n })
    if ok then
      game.modal = nil
      game:say(m.n .. (m.n == 1 and " soldier" or " soldiers") .. " will arrive at " .. m.to.name)
      sfx.play("place")
    else
      m.foot = why
      sfx.play("error")
    end
  elseif a == "b" then
    sfx.play("back")
    game.modal = nil
  end
end

function M.modalAction(game, m, a)
  if m.kind == "list" then
    listAction(game, m, a)
  elseif m.kind == "send" then
    sendAction(game, m, a)
  elseif m.kind == "recruit" then
    recruitAction(game, m, a)
  elseif m.kind == "battle" then
    battleAction(game, m, a)
  elseif m.kind == "lines" or m.kind == "ledger" then
    if (a == "a" or a == "b" or a == "y" or a == "x") and m.t > 0.25 then
      sfx.play("select")
      if m.done then m.done(game) else game.modal = nil end
    end
  elseif m.kind == "era" then
    if (a == "a" or a == "b") and m.t > 0.9 then
      sfx.play("select")
      game:nextModal()
    end
  elseif m.kind == "ask" then
    if a == "left" or a == "right" then
      m.sel = 3 - m.sel
      sfx.play("move")
    elseif a == "a" and m.t > 0.4 then
      Realm.answer(game.realm, game.capital, m.p, m.sel == 1)
      local inbox = game.realm.inbox
      for k = #inbox, 1, -1 do
        if inbox[k] == m.p then table.remove(inbox, k) end
      end
      sfx.play(m.sel == 1 and "select" or "back")
      game:nextModal()
    end
  end
end

function M.modalUpdate(game, m, dt)
  if m.kind == "battle" then battleUpdate(game, m, dt) end
  if m.kind == "era" and not m.rung and m.t > 0.45 then
    m.rung = true
    sfx.play("win")
    fx.flash("white", 0.25)
    fx.burst(160, 132, "sun", 26, 90, 170)
  end
end

---------------------------------------------------------------- map input

local function press(game)
  local r, m = game.realm, game.map
  local terr = r.atlas.terr
  local t = terr[m.sel]
  if m.mode == "target" then
    local from = terr[m.from]
    if t.id == from.id then
      m.mode, m.from = nil, nil
      sfx.play("back")
    elseif not r.atlas:linked(from, t) then
      game:deny(t.name .. " does not touch " .. from.name)
    elseif t.owner == ME then
      game.modal = M.send(game, "move", t, from)
      sfx.play("select")
    else
      local ok, why = Realm.canAttack(r, t)
      if not ok then return game:deny(why) end
      game.modal = M.send(game, "attack", t, from)
      sfx.play("select")
    end
    return
  end
  if t.owner == ME then
    if Realm.free(r, t) < 1 then return game:deny("No soldiers to spare here. X has recruit.") end
    m.mode, m.from = "target", t.id
    sfx.play("select")
  else
    local ok, why = Realm.canAttack(r, t)
    if not ok then return game:deny(why) end
    local d, why2 = M.send(game, "attack", t)
    if not d then return game:deny(why2) end
    game.modal = d
    sfx.play("select")
  end
end

function M.action(game, a)
  local m = game.map
  if STEP[a] then
    hop(game, STEP[a])
  elseif a == "a" then
    press(game)
  elseif a == "b" then
    if m.mode then
      m.mode, m.from = nil, nil
      sfx.play("back")
    end
  elseif a == "x" then
    sfx.play("select")
    game.modal = M.orders(game)
  elseif a == "y" then
    sfx.play("select")
    game.modal = M.details(game)
  elseif a == "l" or a == "r" then
    local z = a == "l" and 0.5 or 1
    if m.zoom ~= z then
      m.zoom = z
      clampCam(m, game.realm.atlas)
      sfx.play("move", z == 1 and 1.2 or 0.8)
    end
  elseif a == "select" then
    game:toTown()
  end
end

function M.update(game, dt)
  local m, a = game.map, game.realm.atlas
  -- As in a town: the right stick moves the view, the left a pointer that picks the land under it.
  local lx, ly = input.stick("right")
  if lx ~= 0 or ly ~= 0 then
    m.cam.x, m.cam.y = m.cam.x + lx * D.MAP_PAN * dt / m.zoom, m.cam.y + ly * D.MAP_PAN * dt / m.zoom
    m.followT = 0
  end
  local rx, ry = input.stick("left")
  if rx ~= 0 or ry ~= 0 then
    m.ptr.x = clamp(m.ptr.x + rx * D.MAP_POINTER * dt / m.zoom, 0, a.pw - 1)
    m.ptr.y = clamp(m.ptr.y + ry * D.MAP_POINTER * dt / m.zoom, 0, a.ph - 1)
    m.ptrT = 2
    local t = a:pick(m.ptr.x, m.ptr.y)
    if t then choose(game, t) end
    local k = min(1, dt * 3)
    m.cam.x, m.cam.y = m.cam.x + (m.ptr.x - m.cam.x) * k, m.cam.y + (m.ptr.y - m.cam.y) * k
    m.followT = 0
  elseif m.ptrT > 0 then
    m.ptrT = m.ptrT - dt
  end
  if m.followT > 0 then
    m.followT = m.followT - dt
    local t = a.terr[m.sel]
    local k = min(1, dt * 6)
    m.cam.x, m.cam.y = m.cam.x + (t.cx - m.cam.x) * k, m.cam.y + (t.cy - m.cam.y) * k
  end
  clampCam(m, a)
end

---------------------------------------------------------------- drawing the map

local function shield(n, x, y)
  local col = n and n.color or D.NEUTRAL_COLOR
  love.graphics.setColor(col[1], col[2], col[3], 1)
  love.graphics.draw(view.image(), view.quad("w_shield"), x, y)
  if n then
    -- A dark emblem on a pale shield, a pale one on a dark shield.
    if col[1] * 0.3 + col[2] * 0.6 + col[3] * 0.1 > 0.5 then love.graphics.setColor(0.2, 0.15, 0.12, 1) else love.graphics.setColor(1, 1, 1, 1) end
    love.graphics.draw(view.image(), view.quad("w_ch" .. n.charge), x + 2, y + 2)
  end
end
M.shield = shield

-- The army count of a land: a paper tag beside its owner's shield.
local function counter(game, t, sx, sy)
  local r, m = game.realm, game.map
  local n = r.nations[t.owner]
  local text = tostring(t.army)
  local tw = retro.width(text) + 4
  local busy = t.owner == ME and Realm.reserved(r, t) > 0
  if m.zoom == 1 then
    local x, y = floor(sx - (12 + tw) / 2), floor(sy - 6)
    retro.rect(x + 11, y + 1, tw + 1, 11, paper.ink)
    retro.rect(x + 11, y + 2, tw, 9, skin.paper)
    retro.text(text, x + 13, y + 3, { c = busy and paper.bad or paper.ink })
    shield(n, x, y)
    if n and n.capital == t.id then
      view.plain("w_star", x + 2, y - 7)
    elseif t.owner == ME and game:townAt(t.id) then
      view.plain("w_town", x + 1, y - 8)
    end
  else
    local col = n and n.color or D.NEUTRAL_COLOR
    local x, y = floor(sx - tw / 2), floor(sy - 4)
    retro.rect(x - 1, y - 1, tw + 2, 11, paper.ink)
    love.graphics.setColor(col[1] * 0.7, col[2] * 0.7, col[3] * 0.7, 1)
    love.graphics.rectangle("fill", x, y, tw, 9)
    retro.text(text, x + 2, y + 1, { c = busy and "sun" or "white" })
  end
end

-- A name in the carved face, centred on cx. One too wide for maxW is carved smaller, and one far too wide is
-- broken over two lines. Returns the height used.
local function carve(name, cx, y, maxW, color)
  local tw = retro.displayWidth("crown_head", name)
  if tw <= maxW then
    skin.head(name, cx, y, { align = "center", c = color })
    return 17
  end
  local s = maxW / tw
  if s >= 0.75 then
    skin.head(name, cx, y + 1, { align = "center", c = color, s = s })
    return floor(17 * s) + 2
  end
  local cut = math.ceil(#name / 2)
  local first, rest = name:sub(1, cut) .. "-", name:sub(cut + 1)
  s = min(1, maxW / max(retro.displayWidth("crown_head", first), retro.displayWidth("crown_head", rest)))
  local step = floor(15 * s)
  skin.head(first, cx, y, { align = "center", c = color, s = s })
  skin.head(rest, cx, y + step, { align = "center", c = color, s = s })
  return step * 2 + 2
end

-- The chosen land's sheet, hung on rods down the right-hand side.
local function drawInfo(game)
  local r, m = game.realm, game.map
  local t = r.atlas.terr[m.sel]
  local land = D.LAND[t.terrain]
  retro.rect(PANEL_X, TOP + 2, retro.W - PANEL_X, BOTTOM - TOP - 3, "bark")
  retro.rect(PANEL_X, TOP + 2, retro.W - PANEL_X, BOTTOM - TOP - 3, "black", 0.5)
  local x, y, w = PANEL_X + 8, TOP + 8, retro.W - PANEL_X - 16
  local h = BOTTOM - 7 - y
  skin.sheet(x, y, w, h)
  retro.clip(x, y, w, h)
  local ly = y + 6
  local function row(text, color)
    for _, part in ipairs(retro.wrap(text, w - 10)) do
      retro.text(part, x + 5, ly, { c = color or paper.ink })
      ly = ly + 10
    end
    ly = ly + 1
  end
  ly = ly + carve(t.name, x + w / 2, ly - 2, w - 6, paper.wax)
  skin.rule(x + w / 2, ly, w - 14, (love.timer.getTime() - (m.selT or 0)) / 0.25)
  ly = ly + 6
  local n = r.nations[t.owner]
  shield(n, x + 5, ly)
  local who = retro.wrap(n and n.name or "No ruler", w - 24)
  retro.text(who[1] or "", x + 19, ly + 3, { c = paper.ink })
  ly = ly + 17
  if t.owner == ME then
    row(t.id == r.home and "Your capital" or "Your land", paper.good)
  elseif n then
    local rec = r.dip[ME][t.owner]
    row(STATUS[rec.status] .. " " .. signed(rec.rel), paper.tone(STATUS_COLOR[rec.status]))
    if n.capital == t.id then row("A capital", paper.faded) end
  end
  row(land.name, paper.faded)
  row("Army " .. t.army)
  if t.owner == ME then row(Realm.free(r, t) .. " can march", paper.faded) end
  row("Walls " .. t.fort .. " of " .. D.FORT_MAX)
  row("Pays " .. (land.yield + t.dev * D.DEV_YIELD) .. " gold")
  if t.id ~= r.home then row("Gives " .. land.prize.text, t.owner == ME and paper.good or paper.note) end
  if t.owner == 0 and Realm.touches(r, t) then
    local cost = Realm.claimCost(t)
    row("Claim for " .. cost, cost > game.capital.gold and paper.bad or paper.note)
  end
  local shown = 0
  for _, o in ipairs(r.orders) do
    if (o.to == t.id or o.from == t.id) and shown < 3 and ly < y + h - 24 then
      if shown == 0 then
        paper.line(x + 5, ly + 1, w - 10)
        ly = ly + 5
      end
      row(Realm.orderText(r, o), paper.good)
      shown = shown + 1
    end
  end
  retro.clip()
  skin.rod(x, y - 4, w)
  skin.rod(x, y + h - 1, w)
end

-- The map sits in a dark frame with a brass piece at each corner, the same wood and brass as the bars.
local function drawFrame()
  local x, y, w, h = 0, TOP + 2, PANEL_X, BOTTOM - TOP - 3
  retro.rect(x, y, w, 2, "bark")
  retro.rect(x, y + h - 2, w, 2, "bark")
  retro.rect(x, y, 2, h, "bark")
  retro.rect(x + w - 2, y, 2, h, "bark")
  retro.rect(x + 2, y + 2, w - 4, 1, "black", 0.35)
  retro.rect(x + 2, y + 2, 1, h - 4, "black", 0.35)
  for _, c in ipairs({ { x, y, 1, 1 }, { x + w, y, -1, 1 }, { x, y + h, 1, -1 }, { x + w, y + h, -1, -1 } }) do
    local cx, cy, dx, dy = c[1], c[2], c[3], c[4]
    retro.rect(dx > 0 and cx or cx - 9, dy > 0 and cy or cy - 3, 9, 3, "gold")
    retro.rect(dx > 0 and cx or cx - 3, dy > 0 and cy or cy - 9, 3, 9, "gold")
    retro.rect(dx > 0 and cx or cx - 9, dy > 0 and cy or cy - 3, 9, 1, "sun")
    retro.rect(dx > 0 and cx + 1 or cx - 2, dy > 0 and cy + 1 or cy - 2, 1, 1, "brown")
  end
end

local function drawTop(game)
  local r, c = game.realm, game.capital
  hud.barTop(c.tick / D.TURN_TICKS)
  view.plain("i_gold", 3, 2)
  hud.count(game.goldCount, 14, 3, c.gold < 1 and "coral" or "sun")
  retro.text("Lands " .. #Realm.lands(r, ME), 58, 3, { c = "cream", shadow = true })
  retro.text("Army " .. Realm.armyOf(r, ME) .. " of " .. Realm.manpower(r, ME, c), 118, 3, { c = "cream", shadow = true })
  retro.text("T" .. c.turn .. " " .. sim.year(c.turn), retro.W - 3, 3, { c = "cream", align = "right", shadow = true })
  hud.drawAlerts(game, 226)
end

local function drawBottom(game)
  local r, m = game.realm, game.map
  hud.barBottom()
  local t = r.atlas.terr[m.sel]
  if m.mode == "target" then
    retro.text("From " .. r.atlas.terr[m.from].name, 4, BOTTOM + 3, { c = "sun", shadow = true })
    hud.hints({ { "A", t.owner == ME and "Move" or "Attack" }, { "B", "Cancel" } }, retro.W - 4, BOTTOM + 3, "right")
  else
    retro.text(#r.orders .. (#r.orders == 1 and " order" or " orders"), 4, BOTTOM + 3, { c = #r.orders > 0 and "lime" or "cream", shadow = true })
    hud.hints({ { "A", t.owner == ME and "Send" or "Attack" }, { "X", "Orders" }, { "Y", "Info" }, { "SEL", "Town" } }, retro.W - 4, BOTTOM + 3, "right")
  end
end

-- What the slip under the top bar says when nothing has just happened.
local function tip(game)
  if game.map.mode == "target" then return "Pick a neighbour: move or attack" end
  local lesson = Lessons.text(game)
  if lesson then return lesson end
  if not game.realm.acted and game.capital.turn <= 3 then return "A sends soldiers, X gives orders" end
  return nil
end

function M.draw(game)
  local r, m = game.realm, game.map
  local a, z = r.atlas, m.zoom
  local terr = a.terr
  local time = love.timer.getTime()
  if m.shownSel ~= m.sel then m.shownSel, m.selT = m.sel, time end
  love.graphics.setColor(0.58, 0.71, 0.72, 1)
  love.graphics.rectangle("fill", 0, 0, retro.W, retro.H)
  -- Kept on the half-unit grid so map pixels land on whole canvas pixels.
  local ox = floor((VCX - m.cam.x * z) * 2 + 0.5) / 2
  local oy = floor((VCY - m.cam.y * z) * 2 + 0.5) / 2
  love.graphics.push()
  love.graphics.translate(ox, oy)
  love.graphics.scale(z)
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(a.image, 0, 0)
  love.graphics.setColor(0.16, 0.2, 0.42, 0.7)
  for _, d in ipairs(m.dashes) do love.graphics.line(d[1], d[2], d[3], d[4]) end
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(m.decor, 0, 0)
  if m.mode == "target" then
    local from = terr[m.from]
    for _, id in ipairs(from.links) do
      local o = terr[id]
      if o.owner == ME then
        love.graphics.setColor(0.2, 0.5, 0.2, 0.9)
        love.graphics.draw(a:outline(o), o.x0, o.y0)
      elseif Realm.canAttack(r, o) then
        love.graphics.setColor(0.7, 0.16, 0.2, 0.9)
        love.graphics.draw(a:outline(o), o.x0, o.y0)
      end
    end
    love.graphics.setColor(0.9, 0.62, 0.16, 1)
    love.graphics.draw(a:outline(from), from.x0, from.y0)
  end
  local sel = terr[m.sel]
  love.graphics.setColor(1, 1, 1, 0.65 + 0.35 * math.sin(time * 6))
  love.graphics.draw(a:outline(sel), sel.x0, sel.y0)
  love.graphics.pop()

  -- Orders on the march: soldiers filing from the land they leave towards the land they are bound for.
  local mine = r.nations[ME].color
  for _, o in ipairs(r.orders) do
    local from, to = o.from and terr[o.from], terr[o.to]
    if from and to and (o.kind == "attack" or o.kind == "raid" or o.kind == "move") then
      local x1, y1, x2, y2 = ox + from.cx * z, oy + from.cy * z, ox + to.cx * z, oy + to.cy * z
      for j = 0, 3 do
        local p = 0.15 + ((time * 0.35 + j * 0.12) % 0.6)
        local px, py = floor(x1 + (x2 - x1) * p), floor(y1 + (y2 - y1) * p) - (floor(time * 6 + j) % 2)
        retro.rect(px - 1, py + 3, 4, 1, "black", 0.3)
        love.graphics.setColor(mine[1], mine[2], mine[3], 1)
        love.graphics.rectangle("fill", px, py, 2, 3)
        retro.rect(px, py - 2, 2, 2, "cream", 1)
        retro.rect(px + 2, py - 3, 1, 6, o.kind == "move" and "bark" or "white", 1)
      end
    end
  end
  -- A caravan plods between your capital and each one you trade with.
  local home = terr[r.home]
  for j = 2, #r.nations do
    local n = r.nations[j]
    if n.alive and r.dip[ME][j].trade >= 0 then
      local cap = terr[n.capital]
      local p = (time * 0.07 + j * 0.37) % 2
      if p > 1 then p = 2 - p end
      local px = floor(ox + (home.cx + (cap.cx - home.cx) * p) * z)
      local py = floor(oy + (home.cy + (cap.cy - home.cy) * p) * z) - (floor(time * 5 + j) % 2)
      retro.rect(px - 2, py + 2, 6, 1, "black", 0.3)
      retro.rect(px - 2, py - 1, 4, 3, "bark", 1)
      retro.rect(px - 2, py - 3, 4, 2, "cream", 1)
      retro.rect(px + 3, py, 1, 2, "gold", 1)
    end
  end
  for _, t in ipairs(terr) do
    local sx, sy = ox + t.cx * z, oy + t.cy * z
    if sx > -16 and sx < PANEL_X + 12 and sy > TOP - 4 and sy < BOTTOM + 8 then counter(game, t, sx, sy) end
  end
  -- A wax seal hangs over the chosen land and drops onto it when the choice changes.
  local bx, by = ox + sel.cx * z, oy + sel.cy * z
  local drop = math.max(0, 1 - (time - (m.selT or 0)) / 0.18)
  skin.seal(bx, by - 17 - drop * 8 + math.sin(time * 4) * 1.2, 0.6 + drop * 0.25)
  if m.ptrT > 0 then
    local px, py = floor(ox + m.ptr.x * z), floor(oy + m.ptr.y * z)
    local alpha = min(1, m.ptrT * 2)
    retro.rect(px - 5, py - 1, 4, 3, "black", alpha * 0.5)
    retro.rect(px + 2, py - 1, 4, 3, "black", alpha * 0.5)
    retro.rect(px - 1, py - 5, 3, 4, "black", alpha * 0.5)
    retro.rect(px - 1, py + 2, 3, 4, "black", alpha * 0.5)
    retro.rect(px - 4, py, 3, 1, "white", alpha)
    retro.rect(px + 2, py, 3, 1, "white", alpha)
    retro.rect(px, py - 4, 1, 3, "white", alpha)
    retro.rect(px, py + 2, 1, 3, "white", alpha)
  end
  drawFrame()
  if not game.modal and not game.ff then hud.drawBanner(game, tip(game), PANEL_X / 2, PANEL_X - 24) end
  drawInfo(game)
  drawTop(game)
  drawBottom(game)
end

---------------------------------------------------------------- drawing dialogs

local ROW_H = 13

local function listDraw(game, m)
  local n = #m.items
  local shown = min(n, m.head and ROWS - 1 or ROWS)
  if m.sel < m.top then m.top = m.sel elseif m.sel > m.top + shown - 1 then m.top = m.sel - shown + 1 end
  local x, w = 36, 248
  local headRows = m.head and retro.wrap(m.head, w - 24) or {}
  local headH = m.head and math.max(23, math.min(4, #headRows) * 10 + 3) or 0
  if #headRows > 2 then shown = min(shown, ROWS - 2) end
  local h = 33 + headH + shown * ROW_H + 8 + 30 + 18
  local y = floor((retro.H - h) / 2) + 1
  local y0 = paper.open(x, y, w, h, m.t, m.title)
  if m.nation then shield(game.realm.nations[m.nation], x + 12, y + 8) end
  if m.head then
    for k, part in ipairs(headRows) do
      if k <= 4 then retro.text(part, x + w / 2, y0 - 2 + (k - 1) * 10, { c = m.must and paper.ink or paper.faded, align = "center" }) end
    end
    y0 = y0 + headH
  end
  local my = paper.marker(m, m.sel, x + 13, y0 + (m.sel - m.top) * ROW_H, ROW_H)
  local gold = game.capital.gold
  for k = 1, shown do
    local ix = m.top + k - 1
    local item = m.items[ix]
    local ry = y0 + (k - 1) * ROW_H
    local on = ix == m.sel
    local tx = x + 26
    if item.nation then
      shield(game.realm.nations[item.nation], x + 25, ry - 1)
      tx = x + 41
    end
    retro.text(item.text, tx, ry + 2, { c = on and paper.wax or item.dim and paper.faded or paper.ink })
    if on then paper.underline(m, tx, my + ROW_H - 1, retro.width(item.text)) end
    if item.right then
      local color = paper.faded
      if item.cost and item.cost > gold then color = paper.bad elseif item.rightColor then color = paper.tone(item.rightColor) end
      retro.text(item.right, x + w - 12, ry + 2, { c = color, align = "right" })
    end
  end
  if m.top > 1 then retro.text("^", x + w - 10, y0 - 9, { c = paper.faded }) end
  if m.top + shown - 1 < n then retro.text("~", x + w - 10, y0 + shown * ROW_H - 1, { c = paper.faded }) end
  local ty = y0 + shown * ROW_H + 7
  paper.line(x + 10, ty - 4, w - 20)
  local text, color = m.foot, paper.tone(m.footColor or "coral")
  if not text then text, color = m.items[m.sel].note or "", paper.ink end
  for k, part in ipairs(retro.wrap(text, w - 24)) do
    if k <= 3 then retro.text(part, x + 12, ty + (k - 1) * 10, { c = color }) end
  end
  hud.hints(m.must and { { "A", "Decide" } } or { { "A", "Choose" }, { "B", "Back" } }, x + w - 12, y + h - 14, "right", paper.ink)
  paper.close()
end

local function linesDraw(game, m)
  local x, w = 36, 248
  local rows = {}
  for _, line in ipairs(m.rows) do
    for _, part in ipairs(retro.wrap(line[1], w - 28)) do
      if #rows < 16 then rows[#rows + 1] = { part, line[2] } end
    end
  end
  local h = 33 + #rows * 10 + 24
  local y = floor((retro.H - h) / 2) + 1
  local y0 = paper.open(x, y, w, h, m.t, m.title)
  for k, row in ipairs(rows) do
    -- News is written out a line at a time; everything else is simply there.
    local a = m.inked and clamp((m.t - 0.2 - k * 0.05) * 8, 0, 1) or 1
    retro.text(row[1], x + 14, y0 + (k - 1) * 10, { c = paper.tone(row[2]), a = a })
  end
  hud.hints({ { "A", m.hint or "Back" } }, x + w - 12, y + h - 14, "right", paper.ink)
  paper.close()
end

-- The nation ledger: the player's own sums in two columns, then one row for each rival still standing.
local function ledgerDraw(game, m)
  local x, w = 30, 260
  local n = #m.rivals
  local rowH = n > 8 and 11 or 13
  local notes = n <= 7 and retro.wrap(m.note, w - 28) or {}
  local h = 33 + 30 + 8 + 11 + n * rowH + (#notes > 0 and #notes * 10 + 6 or 0) + 24
  local y = floor((retro.H - h) / 2) + 1
  local y0 = paper.open(x, y, w, h, m.t, "Nation Ledger")
  for k, sum in ipairs(m.sums) do
    local left = k % 2 == 1
    local lx, rx = left and x + 14 or x + 138, left and x + 122 or x + w - 14
    local ly = y0 - 2 + floor((k - 1) / 2) * 10
    retro.text(sum[1], lx, ly, { c = paper.faded })
    retro.text(sum[2], rx, ly, { c = sum[3] and paper.bad or paper.ink, align = "right" })
  end
  local ty = y0 + 36
  paper.line(x + 10, ty - 5, w - 20)
  retro.text("Nation", x + 29, ty, { c = paper.faded })
  retro.text("Stance", x + 104, ty, { c = paper.faded })
  retro.text("Ties", x + 178, ty, { c = paper.faded, align = "right" })
  retro.text("Lands", x + 212, ty, { c = paper.faded, align = "right" })
  retro.text("Army", x + 246, ty, { c = paper.faded, align = "right" })
  ty = ty + 11
  for k, v in ipairs(m.rivals) do
    local ry = ty + (k - 1) * rowH
    local a = clamp((m.t - 0.2 - k * 0.04) * 8, 0, 1)
    shield(v.n, x + 14, ry - 2)
    retro.text(v.n.name, x + 29, ry + 1, { c = paper.ink, a = a })
    retro.text(STATUS[v.status], x + 104, ry + 1, { c = paper.tone(STATUS_COLOR[v.status]), a = a })
    retro.text(signed(v.rel), x + 178, ry + 1, { c = v.rel < 0 and paper.bad or paper.ink, align = "right", a = a })
    retro.text(tostring(v.lands), x + 212, ry + 1, { c = paper.ink, align = "right", a = a })
    retro.text(tostring(v.army), x + 246, ry + 1, { c = paper.ink, align = "right", a = a })
  end
  if n == 0 then retro.text("No other nation is left.", x + w / 2, ty + 1, { c = paper.faded, align = "center" }) end
  for k, part in ipairs(notes) do
    retro.text(part, x + 14, ty + n * rowH + 5 + (k - 1) * 10, { c = paper.faded })
  end
  hud.hints({ { "A", "Back" } }, x + w - 12, y + h - 14, "right", paper.ink)
  paper.close()
end

local SEND_TITLE = { move = "Move to ", attack = "Attack ", raid = "Raid " }

local function sendDraw(game, m)
  local r = game.realm
  local from = m.sources[m.si]
  local x, w, h = 50, 220, m.mode == "move" and 124 or 186
  local y = floor((retro.H - h) / 2) + 1
  local y0 = paper.open(x, y, w, h, m.t, SEND_TITLE[m.mode] .. m.to.name)
  retro.text("From " .. from.name .. (#m.sources > 1 and "  ^~" or ""), x + w / 2, y0 - 2, { c = paper.faded, align = "center" })
  paper.amount(x + w / 2, y0 + 8, m.n, 1, m.max)
  retro.text("of " .. m.max .. " who can march", x + w / 2, y0 + 40, { c = paper.faded, align = "center" })
  if m.mode ~= "move" then
    local ly = y0 + 58
    paper.line(x + 10, ly - 5, w - 20)
    shield(r.nations[m.to.owner], x + 12, ly - 2)
    retro.text("Defenders " .. m.to.army, x + 27, ly + 1, { c = paper.ink })
    if m.odds then
      local color = m.odds >= 0.6 and paper.good or m.odds >= 0.35 and paper.note or paper.bad
      retro.text("Odds " .. round(m.odds * 100) .. "%", x + w - 12, ly + 1, { c = color, align = "right" })
    else
      retro.text("One strike", x + w - 12, ly + 1, { c = paper.note, align = "right" })
    end
    ly = ly + 16
    for k, note in ipairs(m.notes) do
      if k <= 4 then
        retro.text(note, x + 12, ly, { c = paper.faded })
        ly = ly + 10
      end
    end
  end
  if m.foot then retro.text(m.foot, x + w / 2, y + h - 28, { c = paper.bad, align = "center" }) end
  hud.hints({ { "A", "Order" }, { "B", "Cancel" } }, x + w - 12, y + h - 14, "right", paper.ink)
  paper.close()
end

local function recruitDraw(game, m)
  local x, w, h = 56, 208, 128
  local y = floor((retro.H - h) / 2) + 1
  local y0 = paper.open(x, y, w, h, m.t, "Recruit at " .. m.to.name)
  paper.amount(x + w / 2, y0 - 2, m.n, 1, m.max)
  local cost = m.n * D.RECRUIT_COST
  retro.text("Costs " .. cost .. " gold", x + w / 2, y0 + 32, { c = cost > game.capital.gold and paper.bad or paper.ink, align = "center" })
  retro.text("and " .. string.format("%.1f", m.n * D.ARMY_PAY) .. " more pay a turn", x + w / 2, y0 + 43, { c = paper.faded, align = "center" })
  if m.foot then retro.text(m.foot, x + w / 2, y + h - 28, { c = paper.bad, align = "center" }) end
  hud.hints({ { "A", "Order" }, { "B", "Cancel" } }, x + w - 12, y + h - 14, "right", paper.ink)
  paper.close()
end

-- One die, 16 px, centred on cx, cy. turn spins it and lift raises it off its shadow.
local function die(face, cx, cy, col, alpha, turn, lift)
  local quad = view.quad("w_die" .. face)
  love.graphics.setColor(0, 0, 0, 0.3 * alpha)
  love.graphics.draw(view.image(), quad, cx + 1, cy + 2, turn, 1, 1, 8, 8)
  love.graphics.setColor(col[1], col[2], col[3], alpha)
  love.graphics.draw(view.image(), quad, cx, cy - lift, turn, 1, 1, 8, 8)
end

-- Where a thrown die is: it spins and bounces for the first 70% of the roll, then lies still showing its face.
local function tumble(m, k, seed)
  local p = m.phase == "roll" and 1 - m.clock / (m.rollT or 0.5) or 1
  if p >= 0.7 then return nil, 0, 0 end
  local q = 1 - p / 0.7
  local face = floor(love.timer.getTime() * 22 + k * 5 + seed) % 6 + 1
  return face, q * q * (5 + k) * (seed % 2 == 0 and 1 or -1), math.abs(math.sin(p / 0.7 * math.pi * 2 + k)) * 7 * q
end

local ATT_DIE, DEF_DIE = { 0.95, 0.6, 0.55 }, { 0.62, 0.74, 0.95 }

-- One soldier of the battle scene, five units wide and eight tall, facing dir (1 is right). down: 0 standing
-- to 1 lying where he fell.
local function soldier(x, y, col, dir, step, down)
  local g = love.graphics
  if down > 0 then
    g.setColor(col[1], col[2], col[3], 1 - down * 0.8)
    g.rectangle("fill", x - 1, y + 6, 7, 2)
    g.setColor(0.95, 0.9, 0.78, 1 - down * 0.8)
    g.rectangle("fill", x + (dir > 0 and -2 or 6), y + 6, 2, 2)
    return
  end
  g.setColor(0, 0, 0, 0.2)
  g.rectangle("fill", x, y + 8, 5, 1)
  g.setColor(0.2, 0.17, 0.15, 1)
  g.rectangle("fill", x + 1 + (step and 1 or 0), y + 6, 1, 2)
  g.rectangle("fill", x + 3 - (step and 1 or 0), y + 6, 1, 2)
  g.setColor(col[1], col[2], col[3], 1)
  g.rectangle("fill", x + 1, y + 3, 3, 3)
  g.setColor(0.95, 0.85, 0.72, 1)
  g.rectangle("fill", x + 1, y + 1, 3, 2)
  g.setColor(0.55, 0.6, 0.66, 1)
  g.rectangle("fill", x + 1, y, 3, 1)
  local sx = x + (dir > 0 and 5 or -1)
  g.setColor(0.42, 0.29, 0.19, 1)
  g.rectangle("fill", sx, y - 2, 1, 9)
  g.setColor(0.9, 0.92, 0.95, 1)
  g.rectangle("fill", sx, y - 3, 1, 2)
end

local MILITIA = { 0.36, 0.4, 0.34 }   -- the colour of a land's own defenders when it has no ruler

-- One side's ranks: up to fifteen soldiers in three rows of five, the front file nearest the middle. The men lost
-- in the last round lie where they fell for a moment. Drawn in the field's own units, twice the screen's.
local function ranks(m, n, fallen, front, col, dir, time)
  local lunge = 0
  if m.phase == "roll" then lunge = math.sin(min(1, 1 - m.clock / (m.rollT or 0.5)) * math.pi) * 4 end
  local age = m.t - (m.fallT or -9)
  for k = 1, min(15, n + (age < 0.7 and fallen or 0)) do
    local file, row = (k - 1) % 5, floor((k - 1) / 5)
    local sx, sy = front - dir * (file * 8 + row * 3), row * 7
    if k > n then
      soldier(sx - (dir > 0 and 5 or 0), sy, col, dir, false, min(1, age / 0.7))
    else
      local near = file < 2 and lunge * (1 - file * 0.4) or 0
      local hop = (math.sin(time * 4 + k * 1.7) > 0.8) and 1 or 0
      soldier(floor(sx + dir * near) - (dir > 0 and 5 or 0), sy - hop, col, dir, near > 1 and floor(time * 12) % 2 == 0, 0)
    end
  end
end

local function battleDraw(game, m)
  local r, f = game.realm, m.fight
  local x, y, w, h = 40, 8, 240, 224
  local y0 = paper.open(x, y, w, h, m.t, "Battle for " .. f.to.name)
  local time = love.timer.getTime()
  local lx, rx = x + 46, x + w - 46
  local foe = r.nations[f.foe]
  shield(r.nations[ME], lx - 5, y0 - 2)
  retro.text(r.nations[ME].name, lx, y0 + 12, { c = paper.faded, align = "center" })
  skin.big(tostring(m.att), lx, y0 + 22, { align = "center", c = paper.ink })
  shield(foe, rx - 5, y0 - 2)
  retro.text(foe and foe.name or "Defenders", rx, y0 + 12, { c = paper.faded, align = "center" })
  skin.big(tostring(max(0, m.def)), rx, y0 + 22, { align = "center", c = paper.ink })

  local na, nd = #m.a, #m.d
  local rolling = m.phase == "roll"
  if m.rolled then
    for k = 1, na do
      local face, turn, lift = tumble(m, k, 0)
      local lost = not rolling and k <= nd and m.a[k] <= m.d[k]
      die(face or m.a[k], x + w / 2 - 11, y0 + 8 + (k - 1) * 18, ATT_DIE, lost and 0.35 or 1, turn, lift)
    end
    for k = 1, nd do
      local face, turn, lift = tumble(m, k, 3)
      local lost = not rolling and k <= na and m.a[k] > m.d[k]
      die(face or m.d[k], x + w / 2 + 11, y0 + 8 + (k - 1) * 18, DEF_DIE, lost and 0.35 or 1, turn, lift)
    end
  else
    skin.head("vs", x + w / 2, y0 + 12, { align = "center", c = paper.faded })
  end

  local ly = y0 + 68
  paper.line(x + 10, ly - 5, w - 20)
  if m.phase == "over" then
    -- The outcome is sealed: green wax for a land won, red for a defeat, brass for a retreat. Under it, what was won.
    local age = m.t - (m.overT or m.t)
    local text, color, wax = "Defeat", paper.bad, nil
    if m.won then
      text, color, wax = "Victory", paper.good, retro.pal.green
    elseif m.retreat then
      text, color, wax = "Retreat", paper.note, retro.pal.gold
    end
    local ry = y0 + 66
    skin.head(text, x + w / 2 + 10, ry, { align = "center", c = color, a = clamp(age * 6, 0, 1) })
    paper.stamp(x + w / 2 - retro.displayWidth("crown_head", text) / 2 - 3, ry + 8, age, 1.3, wax)
    for k, line in ipairs(m.lines or {}) do
      retro.text(line[1], x + w / 2, ry + 9 + k * 10, { c = line[2], align = "center", a = clamp((age - 0.15 * k) * 6, 0, 1) })
    end
  else
    for k, note in ipairs(f.notes) do
      if k <= 4 then
        retro.text(note, x + w / 2, ly, { c = paper.faded, align = "center" })
        ly = ly + 10
      end
    end
  end

  -- The field: both armies drawn up at twice the size, and the land's walls before the defenders.
  local fy = y0 + 124
  retro.rect(x + 10, fy + 46, w - 20, 1, "bark", 0.4)
  love.graphics.push()
  love.graphics.translate(x + w / 2, fy)
  love.graphics.scale(2)
  ranks(m, max(0, m.att), m.fallA or 0, -12, r.nations[ME].color, 1, time)
  ranks(m, max(0, m.def), m.fallD or 0, 12, foe and foe.color or MILITIA, -1, time)
  if f.to.fort > 0 then
    -- A course of stone for each level of the walls, with a battlement on top.
    local tall = 7 + f.to.fort * 5
    local top = 23 - tall
    retro.rect(3, top, 7, tall, "steel", 1)
    retro.rect(4, top + 1, 5, tall - 1, "silver", 1)
    for k = 1, f.to.fort + 1 do
      retro.rect(4, top + 1 + (k - 1) * 5, 5, 1, "white", 0.7)
      retro.rect(4 + (k % 2) * 2, top + 4 + (k - 1) * 5, 1, 2, "steel", 0.6)
    end
    retro.rect(3, top - 2, 2, 2, "steel", 1)
    retro.rect(8, top - 2, 2, 2, "steel", 1)
  end
  love.graphics.pop()

  if m.phase == "over" then
    hud.hints({ { "A", "Go on" } }, x + w / 2, y + h - 14, "center", paper.ink)
  elseif m.phase == "ready" then
    hud.hints({ { "A", "Roll" }, { "X", "Fight on" }, { "B", "Retreat" } }, x + w / 2, y + h - 14, "center", paper.ink)
  elseif m.auto then
    hud.hints({ { "B", "Hold" } }, x + w / 2, y + h - 14, "center", paper.ink)
  end
  paper.close()
end

-- An offer or a demand from another ruler: a letter with two answers, and a seal on the one that is lit.
local function askDraw(game, m)
  local x, w = 44, 232
  local rows = retro.wrap(m.text, w - 48)
  local h = 33 + #rows * 10 + 8 + 22 + 24
  local y = floor((retro.H - h) / 2) + 1
  local tribute = m.p.kind == "tribute"
  local y0 = paper.open(x, y, w, h, m.t, tribute and "A Demand" or "An Offer")
  shield(game.realm.nations[m.p.from], x + 14, y0)
  for k, part in ipairs(rows) do
    retro.text(part, x + 34, y0 + (k - 1) * 10, { c = paper.ink })
  end
  local by = y0 + #rows * 10 + 8
  local labels = { tribute and "Pay" or "Accept", "Refuse" }
  local cx = { x + w / 2 - 44, x + w / 2 + 56 }
  local dt = min(love.timer.getDelta(), 1 / 20)
  local lw = retro.displayWidth("crown_head", labels[m.sel])
  if not m.slide then
    m.slide = juice.spring(cx[m.sel] - lw / 2 - 10, 240, 19)
    m.shownSel, m.movedT = m.sel, m.t
  end
  if m.shownSel ~= m.sel then m.shownSel, m.movedT = m.sel, m.t end
  m.slide.target = cx[m.sel] - lw / 2 - 10
  m.slide:update(dt)
  for k = 1, 2 do
    skin.head(labels[k], cx[k], by, { align = "center", c = m.sel == k and paper.wax or paper.faded })
  end
  paper.underline(m, cx[m.sel] - lw / 2, by + 18, lw)
  skin.seal(m.slide.x, by + 9, 0.8)
  hud.hints({ { "A", "Answer" } }, x + w - 12, y + h - 14, "right", paper.ink)
  paper.close()
end

-- The opening of an age: its name carved large, and a seal pressed under it.
local function eraDraw(game, m)
  local x, w = 46, 228
  local rows = retro.wrap(m.line1, w - 24)
  local h = 140 + #rows * 10
  local y = floor((retro.H - h) / 2) + 1
  local y0 = paper.open(x, y, w, h, m.t, m.title)
  local name = m.name
  local s = min(1, (w - 24) / retro.displayWidth("crown_big", name))
  local k = clamp((m.t - 0.3) * 5, 0, 1)
  skin.big(name, x + w / 2, y0 + 2 + (1 - k) * 6, { align = "center", c = paper.wax, s = s, a = k })
  paper.stamp(x + w / 2, y0 + 50, m.t - 0.45, 1.5, m.seal or retro.pal.gold)
  for k, part in ipairs(rows) do
    retro.text(part, x + w / 2, y0 + 60 + k * 10, { c = paper.ink, align = "center", a = clamp((m.t - 0.6) * 5, 0, 1) })
  end
  retro.text(m.line2, x + w / 2, y0 + 73 + #rows * 10, { c = paper.faded, align = "center", a = clamp((m.t - 0.75) * 5, 0, 1) })
  if m.t > 0.9 then hud.hints({ { "A", "Go on" } }, x + w / 2, y + h - 14, "center", paper.ink) end
  paper.close()
end

function M.modalDraw(game, m)
  if m.kind == "era" then
    eraDraw(game, m)
  elseif m.kind == "list" then
    listDraw(game, m)
  elseif m.kind == "lines" then
    linesDraw(game, m)
  elseif m.kind == "ledger" then
    ledgerDraw(game, m)
  elseif m.kind == "send" then
    sendDraw(game, m)
  elseif m.kind == "recruit" then
    recruitDraw(game, m)
  elseif m.kind == "battle" then
    battleDraw(game, m)
  elseif m.kind == "ask" then
    askDraw(game, m)
  end
end

return M
