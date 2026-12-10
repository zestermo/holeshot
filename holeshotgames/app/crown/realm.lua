-- Nations and how a world turn is settled: the player's orders, the rivals' economies and moves, diplomacy and trade.
-- The player is always nation 1. Owner 0 is a land no nation holds. Rivals run on a district model: each of their
-- lands has a development level that sets what it earns and how many soldiers it can raise.
local D = require("crown.data")
local Atlas = require("crown.atlas")
local battle = require("crown.battle")
local Tech = require("crown.tech")

local R = {}
local ME = 1
R.ME = ME

local floor, ceil, min, max = math.floor, math.ceil, math.min, math.max

local function byId(list, id)
  for _, v in ipairs(list) do
    if v.id == id then return v end
  end
end

local function say(r, text, color, mine)
  r.news[#r.news + 1] = { text = text, color = color or "night", mine = mine and true or false }
end
R.say = say

---------------------------------------------------------------- setting up

local function dress(n)
  local p = assert(D.NATIONS[n.preset], "Unknown nation")
  n.name, n.leader, n.kind, n.color, n.charge = p.name, p.leader, p.kind, p.color, p.charge
end

function R.colors(r)
  for id, n in ipairs(r.nations) do r.atlas.colors[id] = n.color end
end

-- Capitals spread as far apart as the map allows, on land worth starting from.
local function pickCapitals(atlas, count, rng)
  local good = {}
  for _, t in ipairs(atlas.terr) do
    if (t.terrain == "plains" or t.terrain == "forest" or t.terrain == "hills") and #t.links >= 2 then good[#good + 1] = t end
  end
  if #good < count then
    good = {}
    for _, t in ipairs(atlas.terr) do good[#good + 1] = t end
  end
  local sites = { good[rng:random(#good)] }
  while #sites < min(count, #good) do
    local best, bestD = nil, -1
    for _, t in ipairs(good) do
      local d = math.huge
      for _, s in ipairs(sites) do
        local dx, dy = t.cx - s.cx, t.cy - s.cy
        d = min(d, dx * dx + dy * dy)
      end
      if d > bestD then best, bestD = t, d end
    end
    sites[#sites + 1] = best
  end
  return sites
end

local function newRec(rel)
  return { rel = rel, status = "peace", truce = 0, pact = 0, war = 0, embargo = false, trade = -1 }
end

-- opts: seed, size, geo, level, nation (the player's pick from D.NATIONS).
function R.new(opts)
  local size = assert(byId(D.WORLD_SIZES, opts.size), "Unknown world size")
  assert(byId(D.LEVELS, opts.level), "Unknown difficulty")
  local atlas = Atlas.new(opts.seed, opts.size, opts.geo)
  local rng = love.math.newRandomGenerator(opts.seed + 17)
  local r = {
    atlas = atlas, seed = opts.seed, size = opts.size, geo = opts.geo, level = opts.level, rng = rng, turn = 1,
    nations = {}, dip = {}, orders = {}, inbox = {}, news = {}, loot = 0, tech = Tech.new(), goals = {}, lastEvent = 0,
    policy = {}, deals = {},   -- policy[id] = the turn it was put in force; deals[good] = "buy" or "sell"
  }
  local pool = {}
  for k = 1, #D.NATIONS do
    if k ~= opts.nation then pool[#pool + 1] = k end
  end
  for k = #pool, 2, -1 do
    local j = rng:random(k)
    pool[k], pool[j] = pool[j], pool[k]
  end
  local sites = pickCapitals(atlas, min(size.nations, #D.NATIONS), rng)
  for id, t in ipairs(sites) do
    local n = { id = id, preset = id == ME and opts.nation or pool[id - 1], gold = 60, capital = t.id, alive = true, ask = 0, asked = 0, income = 0, era = 1, lore = 0 }
    dress(n)
    r.nations[id] = n
    t.owner, t.army = id, D.START_ARMY
    if id ~= ME then t.fort, t.dev = 1, 2 end
  end
  r.home = sites[1].id
  for _, t in ipairs(atlas.terr) do
    if t.owner == 0 then
      t.army = rng:random(1, t.terrain == "mountains" and 2 or 3)
      t.dev = rng:random(0, 1)
    end
  end
  for i = 1, #r.nations do r.dip[i] = {} end
  for i = 1, #r.nations do
    for j = i + 1, #r.nations do
      local base = i == ME and D.KIND[r.nations[j].kind].base or (D.KIND[r.nations[i].kind].base + D.KIND[r.nations[j].kind].base) / 2
      local rec = newRec(floor(base + rng:random(-8, 8)))
      r.dip[i][j], r.dip[j][i] = rec, rec
    end
  end
  R.colors(r)
  return r
end

function R.pack(r)
  local lands, nations, dip, goals = {}, {}, {}, {}
  for id in pairs(r.goals) do goals[#goals + 1] = id end
  table.sort(goals)
  for id, t in ipairs(r.atlas.terr) do lands[id] = { t.owner, t.army, t.fort, t.dev } end
  for id, n in ipairs(r.nations) do
    nations[id] = { preset = n.preset, gold = n.gold, capital = n.capital, alive = n.alive, ask = n.ask, asked = n.asked, income = n.income, era = n.era, lore = n.lore }
  end
  for i = 1, #r.nations do
    for j = i + 1, #r.nations do
      local c = r.dip[i][j]
      dip[#dip + 1] = { i = i, j = j, rel = c.rel, status = c.status, truce = c.truce, pact = c.pact, war = c.war, embargo = c.embargo, trade = c.trade }
    end
  end
  return {
    seed = r.seed, size = r.size, geo = r.geo, level = r.level, home = r.home, turn = r.turn, loot = r.loot, acted = r.acted,
    lands = lands, nations = nations, dip = dip, orders = r.orders, inbox = r.inbox, rng = r.rng:getState(),
    tech = Tech.pack(r.tech), goals = goals, lastEvent = r.lastEvent, event = r.event, policy = r.policy, deals = r.deals,
  }
end

local STATUS = { peace = true, war = true, pact = true, ally = true }

function R.unpack(data)
  assert(type(data) == "table" and type(data.seed) == "number", "Crown save has no world")
  assert(byId(D.LEVELS, data.level), "Crown save has an unknown difficulty")
  local atlas = Atlas.new(data.seed, data.size, data.geo)
  local rng = love.math.newRandomGenerator(data.seed + 17)
  rng:setState(data.rng)
  local r = {
    atlas = atlas, seed = data.seed, size = data.size, geo = data.geo, level = data.level, rng = rng, turn = data.turn,
    nations = {}, dip = {}, orders = {}, inbox = {}, news = {}, loot = data.loot or 0, tech = Tech.unpack(data.tech),
    goals = {}, lastEvent = tonumber(data.lastEvent) or 0, policy = {}, deals = {},
  }
  for id, turn in pairs(type(data.policy) == "table" and data.policy or {}) do
    if byId(D.POLICIES, id) and type(turn) == "number" then r.policy[id] = turn end
  end
  for g, mode in pairs(type(data.deals) == "table" and data.deals or {}) do
    if D.DEAL[g] and (mode == "buy" or mode == "sell") then r.deals[g] = mode end
  end
  for _, id in ipairs(type(data.goals) == "table" and data.goals or {}) do
    if type(id) == "string" then r.goals[id] = true end
  end
  local ev = data.event
  if type(ev) == "table" and type(ev.id) == "string" and type(ev.land) == "number" then
    r.event = { id = ev.id, land = ev.land, line = tonumber(ev.line) or 1 }
  end
  assert(type(r.turn) == "number", "Crown save has no world turn")
  assert(#data.nations >= 1 and #data.nations <= #D.NATIONS, "Crown save has no nations")
  for id, s in ipairs(data.nations) do
    assert(type(s.gold) == "number" and type(s.capital) == "number" and atlas.terr[s.capital], "Crown save has a broken nation")
    local n = { id = id, preset = s.preset, gold = s.gold, capital = s.capital, alive = s.alive and true or false, ask = s.ask or 0, asked = s.asked or 0, income = s.income or 0,
      era = max(1, min(#Tech.ERAS, floor(tonumber(s.era) or 1))), lore = tonumber(s.lore) or 0 }
    dress(n)
    r.nations[id] = n
  end
  assert(#data.lands == #atlas.terr, "Crown save does not match its world")
  for id, t in ipairs(atlas.terr) do
    local s = data.lands[id]
    assert(type(s[1]) == "number" and s[1] >= 0 and s[1] <= #r.nations and type(s[2]) == "number", "Crown save has a broken territory")
    t.owner, t.army, t.fort, t.dev = s[1], max(0, floor(s[2])), max(0, min(D.FORT_MAX, s[3] or 0)), max(0, min(D.DEV_MAX, s[4] or 0))
  end
  assert(atlas.terr[data.home], "Crown save has no capital")
  r.home = data.home
  r.acted = data.acted and true or false
  for i = 1, #r.nations do r.dip[i] = {} end
  for i = 1, #r.nations do
    for j = i + 1, #r.nations do
      local rec = newRec(0)
      r.dip[i][j], r.dip[j][i] = rec, rec
    end
  end
  for _, s in ipairs(data.dip) do
    local rec = assert(r.dip[s.i] and r.dip[s.i][s.j], "Crown save has broken relations")
    assert(STATUS[s.status] and type(s.rel) == "number", "Crown save has broken relations")
    rec.rel, rec.status, rec.truce, rec.pact, rec.war = s.rel, s.status, s.truce or 0, s.pact or 0, s.war or 0
    rec.embargo, rec.trade = s.embargo and true or false, type(s.trade) == "number" and s.trade or -1
  end
  for _, o in ipairs(data.orders or {}) do
    if type(o.kind) == "string" and atlas.terr[o.to] and (o.from == nil or atlas.terr[o.from]) then
      r.orders[#r.orders + 1] = { kind = o.kind, from = o.from, to = o.to, n = o.n or 0, cost = o.cost or 0 }
    end
  end
  for _, p in ipairs(data.inbox or {}) do
    if r.nations[p.from] and type(p.kind) == "string" then r.inbox[#r.inbox + 1] = { from = p.from, kind = p.kind, amount = p.amount or 0 } end
  end
  R.colors(r)
  return r
end

---------------------------------------------------------------- questions

function R.lands(r, id)
  local list = {}
  for _, t in ipairs(r.atlas.terr) do
    if t.owner == id then list[#list + 1] = t end
  end
  return list
end

function R.armyOf(r, id)
  local n = 0
  for _, t in ipairs(r.atlas.terr) do
    if t.owner == id then n = n + t.army end
  end
  return n
end

function R.atWar(r, i, j)
  if i == j or i == 0 or j == 0 then return false end
  return r.dip[i][j].status == "war"
end

function R.warring(r, id)
  for j, n in ipairs(r.nations) do
    if j ~= id and n.alive and r.dip[id][j].status == "war" then return true end
  end
  return false
end

function R.borders(r, i, j)
  local terr = r.atlas.terr
  for _, t in ipairs(terr) do
    if t.owner == i then
      for _, id in ipairs(t.links) do
        if terr[id].owner == j then return true end
      end
    end
  end
  return false
end

-- Gold a turn from a nation's lands. The player's capital is left out: its money is the town's own taxes.
function R.baseIncome(r, id)
  local sum = 0
  for _, t in ipairs(r.atlas.terr) do
    if t.owner == id and not (id == ME and t.id == r.home) then
      sum = sum + D.LAND[t.terrain].yield + t.dev * D.DEV_YIELD
      if t.id == r.nations[id].capital then sum = sum + D.CAPITAL_YIELD end
    end
  end
  return sum
end

-- Everything the player's discoveries change, as one table of shares and counts (see crown.tech).
-- How many lands of each kind count towards its prize: those beyond the home land, up to the cap.
function R.prizes(r)
  local n = {}
  for _, t in ipairs(r.atlas.terr) do
    if t.owner == ME and t.id ~= r.home then n[t.terrain] = min(D.PRIZE_CAP, (n[t.terrain] or 0) + 1) end
  end
  return n
end

-- Gold carried off from a land taken in battle.
function R.plunder(r, t)
  local P = D.PLUNDER
  local gold = P.base + P.dev * t.dev + P.yield * D.LAND[t.terrain].yield
  local n = r.nations[t.owner]
  if not n then return floor(gold / 2) end
  return gold * (n.capital == t.id and P.capital or 1)
end

function R.bonus(r)
  local b = Tech.bonus(r.tech)
  for terrain, n in pairs(R.prizes(r)) do
    local prize = D.LAND[terrain].prize
    b[prize.key] = b[prize.key] + prize.per * n
  end
  for _, p in ipairs(D.POLICIES) do
    if r.policy[p.id] then
      for k, v in pairs(p.fx) do b[k] = b[k] + v end
    end
  end
  return b
end

-- Gold a turn the policies in force cost.
function R.policyCost(r)
  local cost = 0
  for _, p in ipairs(D.POLICIES) do
    if r.policy[p.id] then cost = cost + p.cost end
  end
  return cost
end

-- Puts a policy in force, paying its first turn now, or ends it. Returns true, or false and why not.
function R.setPolicy(r, city, id, on)
  local p = assert(byId(D.POLICIES, id), "Unknown policy")
  if not on then
    r.policy[id] = nil
    return true
  end
  if city.gold < p.cost then return false, "The treasury does not hold " .. p.cost .. " gold." end
  city.gold = city.gold - p.cost
  r.policy[id] = r.turn
  return true
end

-- Loads the traders of so many open routes carry in a turn.
function R.carts(r, partners, bonus)
  return floor(partners * D.DEAL_CARTS * (1 + (bonus or R.bonus(r)).carry))
end

-- How much of a good the capital holds, and how much it has room for.
function R.held(city, g)
  if g == "food" then return city.food, city.stat.storage end
  return city.stock[g], city.stat.hold
end

-- The deals are carried out: traders first bring what is bought, then take what is sold, as far as their loads go.
function R.haul(r, city, partners, bonus, ledger)
  if not next(r.deals) then return end
  local carts = R.carts(r, partners, bonus)
  if carts < 1 then
    say(r, "No trader came for your deals: no trade route is open.", "wine", true)
    return
  end
  for pass = 1, 2 do
    local buy = pass == 1
    local parts, gold = {}, 0
    for _, g in ipairs(D.DEAL_GOODS) do
      if r.deals[g] == (buy and "buy" or "sell") and carts > 0 then
        local deal = D.DEAL[g]
        local have, room = R.held(city, g)
        local n
        if buy then
          n = min(carts * deal.load, room * D.DEAL_LOW - have, (city.gold - gold) / (deal.price * D.DEAL_MARKUP))
        else
          n = min(carts * deal.load, have - room * D.DEAL_HIGH)
        end
        n = floor(n)
        if n >= 1 then
          carts = carts - ceil(n / deal.load)
          gold = gold + n * deal.price * (buy and D.DEAL_MARKUP or 1)
          if g == "food" then
            city.food = city.food + (buy and n or -n)
          else
            city.stock[g] = city.stock[g] + (buy and n or -n)
          end
          parts[#parts + 1] = n .. " " .. deal.name:lower()
        end
      end
    end
    if #parts > 0 then
      if buy then
        city.gold, ledger.bought = city.gold - gold, gold
        say(r, "Traders brought " .. table.concat(parts, ", ") .. " for " .. floor(gold + 0.5) .. " gold.", "night", true)
      else
        city.gold, ledger.sold = city.gold + gold, gold
        say(r, "Traders took " .. table.concat(parts, ", ") .. " for " .. floor(gold + 0.5) .. " gold.", "night", true)
      end
    end
  end
end

-- How good a nation's arms are. A land no nation holds fights with what its nearest neighbours had long ago.
function R.arms(r, id)
  if id == ME then return R.bonus(r).arms end
  if id == 0 then return 0 end
  return Tech.rivalArms(r.nations[id])
end

-- Whether two of the player's lands are joined by a chain of the player's own lands.
function R.joined(r, a, b)
  local terr = r.atlas.terr
  if terr[a].owner ~= ME or terr[b].owner ~= ME then return false end
  local seen, queue, head = { [a] = true }, { a }, 1
  while head <= #queue do
    local id = queue[head]
    head = head + 1
    if id == b then return true end
    for _, lid in ipairs(terr[id].links) do
      if not seen[lid] and terr[lid].owner == ME then
        seen[lid] = true
        queue[#queue + 1] = lid
      end
    end
  end
  return false
end

function R.manpower(r, id, city)
  local cap = D.MANPOWER_BASE
  for _, t in ipairs(r.atlas.terr) do
    if t.owner == id and not (id == ME and t.id == r.home) then cap = cap + 2 + t.dev * 2 end
  end
  if id == ME then cap = cap + R.bonus(r).levy end
  if id == ME and city then cap = cap + floor((city.people or city.stat.pop) * D.MANPOWER_POP) + (city.muster or 0) end
  return cap
end

function R.power(r, id, city)
  local gold = id == ME and (city and city.gold or 0) or r.nations[id].gold
  local army = R.armyOf(r, id)
  return army + min(army, gold / D.RECRUIT_COST * 0.5)
end

-- Steps between two capitals without crossing a land held by an enemy of either, or nil when there is no way.
function R.route(r, i, j)
  local terr = r.atlas.terr
  local goal = r.nations[j].capital
  local start = r.nations[i].capital
  local steps, queue, head = { [start] = 0 }, { start }, 1
  while head <= #queue do
    local id = queue[head]
    head = head + 1
    if id == goal then return steps[id] end
    for _, lid in ipairs(terr[id].links) do
      if not steps[lid] then
        local o = terr[lid].owner
        if not (o > 0 and o ~= i and o ~= j and (R.atWar(r, o, i) or R.atWar(r, o, j))) then
          steps[lid] = steps[id] + 1
          queue[#queue + 1] = lid
        end
      end
    end
  end
  return nil
end

-- Whether a land can be reached from its owner's capital through that owner's lands.
function R.supplied(r, t)
  local terr, id = r.atlas.terr, t.owner
  if id == 0 then return true end
  local start = r.nations[id].capital
  if terr[start].owner ~= id then return true end
  local seen, queue, head = { [start] = true }, { start }, 1
  while head <= #queue do
    local cur = queue[head]
    head = head + 1
    if cur == t.id then return true end
    for _, lid in ipairs(terr[cur].links) do
      if not seen[lid] and terr[lid].owner == id then
        seen[lid] = true
        queue[#queue + 1] = lid
      end
    end
  end
  return false
end

-- The dice rules for an attack from one land on another, and the reasons, for the player to read.
function R.mods(r, from, to)
  local land = D.LAND[to.terrain]
  local m = { att = 0, def = land.def, reroll = land.reroll }
  local notes = {}
  if land.def > 0 and land.reroll > 0 then
    notes[#notes + 1] = land.name .. ": defender +1 and a reroll"
  elseif land.def > 0 then
    notes[#notes + 1] = land.name .. ": defender +1"
  elseif land.reroll > 0 then
    notes[#notes + 1] = land.name .. ": defender rerolls 1"
  end
  if to.fort > 0 then
    m.reroll = m.reroll + 1
    if to.fort >= 2 then m.def = m.def + 1 end
    if to.fort >= 3 then m.reroll = m.reroll + 1 end
    notes[#notes + 1] = "Walls " .. to.fort .. ": harder to take"
  end
  m.def = min(2, m.def)
  local mine, theirs = R.arms(r, from.owner), R.arms(r, to.owner)
  if mine > theirs then
    m.att = m.att + 1
    notes[#notes + 1] = "Better arms: attacker +1"
  elseif theirs > mine then
    m.def = m.def + 1
    notes[#notes + 1] = "Better arms: defender +1"
  end
  if r.atlas:bySea(from, to) and not (from.owner == ME and R.bonus(r).sea > 0) then
    m.att = m.att - 1
    notes[#notes + 1] = "By sea: attacker -1"
  elseif not R.supplied(r, from) then
    m.att = m.att - 1
    notes[#notes + 1] = "Cut off: attacker -1"
  end
  return m, notes
end

---------------------------------------------------------------- the player's orders

local MOVES = { move = true, attack = true, raid = true }

-- Soldiers already promised to orders from this land.
function R.reserved(r, t)
  local n = 0
  for _, o in ipairs(r.orders) do
    if o.from == t.id and MOVES[o.kind] then n = n + o.n end
  end
  return n
end

-- Soldiers that can still be sent from this land: one always stays behind.
function R.free(r, t)
  return max(0, t.army - R.reserved(r, t) - 1)
end

function R.recruits(r)
  local n = 0
  for _, o in ipairs(r.orders) do
    if o.kind == "recruit" then n = n + o.n end
  end
  return n
end

function R.hasOrder(r, kind, to)
  for _, o in ipairs(r.orders) do
    if o.kind == kind and o.to == to.id then return true end
  end
  return false
end

function R.claimCost(t)
  return D.CLAIM_BASE + D.CLAIM_PER * t.army
end

-- r is given when the player is paying, so what the player knows about building walls counts.
function R.fortCost(t, r)
  local cost = D.FORT_COST * (t.fort + 1)
  if r then cost = floor(cost * (1 - R.bonus(r).walls) + 0.5) end
  return cost
end

function R.price(t)
  return 60 + 25 * t.dev + 15 * t.army + D.LAND[t.terrain].yield * 8
end

-- The player's lands next to this one that still have soldiers to send, most first.
function R.sources(r, to)
  local list = {}
  for _, id in ipairs(to.links) do
    local t = r.atlas.terr[id]
    if t.owner == ME and R.free(r, t) > 0 then list[#list + 1] = t end
  end
  table.sort(list, function(p, q)
    local fp, fq = R.free(r, p), R.free(r, q)
    if fp ~= fq then return fp > fq end
    return p.id < q.id
  end)
  return list
end

function R.touches(r, to)
  for _, id in ipairs(to.links) do
    if r.atlas.terr[id].owner == ME then return true end
  end
  return false
end

-- Whether the player may march on this land, and if not, why.
function R.canAttack(r, to)
  if to.owner == ME then return false, "That land is yours" end
  if not R.touches(r, to) then return false, "None of your lands touch it" end
  if to.owner > 0 and not R.atWar(r, ME, to.owner) then
    return false, "You are at peace with " .. r.nations[to.owner].name
  end
  return true
end

-- Adds an order and takes its gold. Returns true, or false and the reason.
function R.order(r, city, o)
  local terr = r.atlas.terr
  local to, from = terr[o.to], o.from and terr[o.from]
  o.cost = o.cost or 0
  if o.kind == "move" or o.kind == "attack" or o.kind == "raid" then
    if not from or from.owner ~= ME or not r.atlas:linked(from, to) then return false, "Those lands do not touch" end
    if o.n < 1 or o.n > R.free(r, from) then return false, "Not enough soldiers there" end
    if o.kind == "move" then
      if to.owner ~= ME then return false, "That land is not yours" end
    else
      local ok, why = R.canAttack(r, to)
      if not ok then return false, why end
    end
  elseif o.kind == "siege" then
    local ok, why = R.canAttack(r, to)
    if not ok then return false, why end
    if to.fort <= 0 then return false, "It has no walls" end
    if R.hasOrder(r, "siege", to) then return false, "A siege is already ordered" end
    local strong = false
    for _, id in ipairs(to.links) do
      if terr[id].owner == ME and terr[id].army >= D.SIEGE_MIN then strong = true end
    end
    if not strong then return false, "A siege needs " .. D.SIEGE_MIN .. " soldiers next door" end
    o.cost = D.SIEGE_COST
  elseif o.kind == "recruit" then
    if to.owner ~= ME then return false, "That land is not yours" end
    local room = R.manpower(r, ME, city) - R.armyOf(r, ME) - R.recruits(r)
    if o.n < 1 or o.n > room then return false, "No more people will serve" end
    o.cost = o.n * D.RECRUIT_COST
  elseif o.kind == "fort" then
    if to.owner ~= ME then return false, "That land is not yours" end
    if to.fort >= D.FORT_MAX then return false, "Its walls are as high as they go" end
    if R.hasOrder(r, "fort", to) then return false, "Walls are already ordered" end
    o.cost = R.fortCost(to, r)
  elseif o.kind == "claim" then
    if to.owner ~= 0 then return false, "That land has an owner" end
    if not R.touches(r, to) then return false, "None of your lands touch it" end
    if R.hasOrder(r, "claim", to) then return false, "A claim is already ordered" end
    o.cost = R.claimCost(to)
  else
    return false, "Unknown order"
  end
  if o.cost > city.gold then return false, "Not enough gold: that needs " .. o.cost end
  city.gold = city.gold - o.cost
  r.orders[#r.orders + 1] = { kind = o.kind, from = o.from, to = o.to, n = o.n or 0, cost = o.cost }
  r.acted = true
  return true
end

function R.cancel(r, city, k)
  local o = table.remove(r.orders, k)
  if o then city.gold = city.gold + o.cost end
end

local VERB = { move = "Move", attack = "Attack", raid = "Raid", siege = "Siege", recruit = "Recruit", fort = "Walls", claim = "Claim" }

function R.orderText(r, o)
  local terr = r.atlas.terr
  local text = VERB[o.kind] .. " " .. terr[o.to].name
  if o.kind == "move" or o.kind == "attack" or o.kind == "raid" then
    text = VERB[o.kind] .. " " .. o.n .. " > " .. terr[o.to].name
  elseif o.kind == "recruit" then
    text = "Recruit " .. o.n .. " at " .. terr[o.to].name
  end
  return text
end

---------------------------------------------------------------- changing hands

local function makePeace(r, i, j)
  local rec = r.dip[i][j]
  rec.status, rec.truce, rec.war = "peace", D.TRUCE_TURNS, 0
end

local function declare(r, i, j)
  local rec = r.dip[i][j]
  rec.status, rec.war, rec.pact, rec.trade = "war", 0, 0, -1
  rec.rel = max(-100, rec.rel - 40)
  local a, b = r.nations[i], r.nations[j]
  if i == ME then
    say(r, "You declared war on " .. b.name .. ".", "wine", true)
  elseif j == ME then
    say(r, a.name .. " has declared war on you!", "wine", true)
  else
    say(r, a.name .. " declared war on " .. b.name .. ".")
  end
  -- Rival allies of the nation attacked come to its side.
  for k, n in ipairs(r.nations) do
    if k ~= i and k ~= j and k ~= ME and n.alive and r.dip[j][k].status == "ally" and r.dip[i][k].status ~= "war" then
      local side = r.dip[i][k]
      side.status, side.war, side.pact, side.trade = "war", 0, 0, -1
      side.rel = max(-100, side.rel - 30)
      say(r, n.name .. " joins its ally against " .. (i == ME and "you" or a.name) .. ".", i == ME and "wine" or "night", i == ME)
    end
  end
end

-- A land changes owner. Its old owner moves its capital if it has to, or falls if it has nowhere left.
function R.capture(r, t, owner, army)
  local old = t.owner
  t.owner, t.army, t.fort = owner, army, max(0, t.fort - 1)
  r.atlas:paint(t)
  for k = #r.orders, 1, -1 do
    local o = r.orders[k]
    if old == ME and (o.to == t.id or o.from == t.id) then table.remove(r.orders, k) end
  end
  if old <= 0 or old == ME then return end
  local n = r.nations[old]
  if n.capital ~= t.id then return end
  local best
  for _, land in ipairs(r.atlas.terr) do
    if land.owner == old and (not best or land.dev > best.dev or (land.dev == best.dev and land.army > best.army)) then best = land end
  end
  if best then
    n.capital = best.id
    say(r, n.name .. " moves its capital to " .. best.name .. ".", "night", owner == ME)
  else
    n.alive = false
    for j = 1, #r.nations do
      if j ~= old then
        local rec = r.dip[old][j]
        rec.status, rec.trade, rec.truce, rec.pact, rec.war = "peace", -1, 0, 0, 0
      end
    end
    say(r, n.name .. " has fallen. Its last land is taken.", "wine", true)
  end
end

---------------------------------------------------------------- settling the player's orders

-- First half of a world turn: everything the player ordered except attacks happens at once. Returns the attacks,
-- whose soldiers have already left home, for the game to play out one by one.
function R.open(r, city)
  local terr = r.atlas.terr
  r.news, r.loot = {}, 0
  r.turn = city.turn
  local battles, later = {}, {}
  for _, o in ipairs(r.orders) do
    local to, from = terr[o.to], o.from and terr[o.from]
    if o.kind == "move" then
      if from.owner == ME and to.owner == ME then
        local n = min(o.n, from.army - 1)
        if n > 0 then from.army, to.army = from.army - n, to.army + n end
      end
    elseif o.kind == "claim" then
      if to.owner == 0 then
        R.capture(r, to, ME, to.army)
        to.fort = 0
        say(r, to.name .. " accepts your rule.", "night", true)
      else
        city.gold = city.gold + o.cost
      end
    elseif o.kind == "siege" then
      if R.canAttack(r, to) and to.fort > 0 then
        to.fort = max(0, to.fort - 1 - R.bonus(r).siege)
        say(r, "Your siege broke down the walls of " .. to.name .. ".", "night", true)
      else
        city.gold = city.gold + o.cost
      end
    elseif o.kind == "raid" then
      if from.owner == ME and R.canAttack(r, to) then
        local n = min(o.n, from.army - 1, 3)
        if n > 0 then
          local mods = R.mods(r, from, to)
          local lostA, lostD = battle.round(r.rng, n, to.army, mods)
          from.army = from.army - lostA
          to.army = max(1, to.army - lostD)
          local loot = lostD * D.RAID_GOLD
          if to.owner > 0 then
            loot = min(loot, floor(r.nations[to.owner].gold))
            r.nations[to.owner].gold = r.nations[to.owner].gold - loot
          end
          r.loot = r.loot + loot
          city.gold = city.gold + loot
          say(r, "Your raid on " .. to.name .. (loot > 0 and (" came back with " .. loot .. " gold.") or " came back empty-handed."), "night", true)
        end
      end
    elseif o.kind == "attack" then
      if from.owner == ME and R.canAttack(r, to) then
        local n = min(o.n, from.army - 1)
        if n > 0 then
          from.army = from.army - n
          battles[#battles + 1] = { from = from.id, to = to.id, n = n }
        end
      end
    else
      later[#later + 1] = o
    end
  end
  r.orders = later
  return battles
end

-- A battle that is about to start: nil when its target fell to an earlier battle, in which case the soldiers walk in.
function R.battle(r, b)
  local terr = r.atlas.terr
  local from, to = terr[b.from], terr[b.to]
  if to.owner == ME then
    to.army = to.army + b.n
    return nil
  end
  local mods, notes = R.mods(r, from, to)
  return { from = from, to = to, foe = to.owner, att = b.n, def = to.army, sent = b.n, mods = mods, notes = notes }
end

-- Ends a battle with att soldiers left to the player and def to the defender.
function R.settle(r, fight, att, def)
  local from, to = fight.from, fight.to
  if def <= 0 and att > 0 then
    local old = to.owner
    -- Plunder is banked with the raids' loot when the turn is closed.
    fight.plunder = R.plunder(r, to)
    r.loot = r.loot + fight.plunder
    R.capture(r, to, ME, att)
    say(r, "You took " .. to.name .. (old > 0 and (" from " .. r.nations[old].name) or "") .. " and " .. fight.plunder .. " gold in plunder.", "night", true)
    return true
  end
  to.army = max(def, 0)
  if from.owner == ME then from.army = from.army + att end
  say(r, "Your attack on " .. to.name .. " failed.", "wine", true)
  return false
end

-- Plays a battle out with no one watching, by the rule the rivals use.
function R.autoBattle(r, fight)
  local att, def = battle.fight(r.rng, fight.att, fight.def, fight.mods, 0)
  return R.settle(r, fight, att, def)
end

---------------------------------------------------------------- the rivals

local function frontier(r, t, id)
  for _, lid in ipairs(t.links) do
    if r.atlas.terr[lid].owner ~= id then return true end
  end
  return false
end

local function threat(r, t, id)
  local sum = 0
  for _, lid in ipairs(t.links) do
    local o = r.atlas.terr[lid]
    if o.owner > 0 and o.owner ~= id and R.atWar(r, id, o.owner) then sum = sum + o.army end
  end
  return sum
end

local function aiDiplomacy(r, n, city, level)
  local kind = D.KIND[n.kind]
  local mine = R.power(r, n.id, city)
  for m, other in ipairs(r.nations) do
    if m ~= n.id and other.alive then
      local rec = r.dip[n.id][m]
      local theirs = R.power(r, m, city)
      if rec.status == "war" then
        if rec.war >= 4 and (mine < theirs * 0.8 or rec.war >= 12) then
          if m == ME then
            if r.turn - n.ask >= 3 then
              n.ask = r.turn
              r.inbox[#r.inbox + 1] = { from = n.id, kind = "peace", amount = 0 }
            end
          elseif theirs < mine * 1.5 or rec.war >= 8 then
            makePeace(r, n.id, m)
            say(r, n.name .. " and " .. other.name .. " made peace.")
          end
        end
      elseif rec.status == "peace" and rec.truce <= 0 and not R.warring(r, n.id) and R.borders(r, n.id, m)
        and not (m == ME and r.turn < level.peace) then
        local score = kind.war + (mine / max(1, theirs) - 1) * 25 - rec.rel * 0.5
        if score > 40 and r.rng:random() < 0.35 then declare(r, n.id, m) end
      end
      if m == ME and rec.status ~= "war" and r.turn - n.ask >= 5 then
        local ask
        if rec.trade < 0 and not rec.embargo and rec.rel >= 0 and (n.kind == "merchant" or r.rng:random() < 0.3) and R.route(r, n.id, ME) then
          ask = { from = n.id, kind = "trade", amount = 0 }
        elseif rec.status == "peace" and rec.rel >= 15 and (n.kind == "diplomat" or n.kind == "scholar") then
          ask = { from = n.id, kind = "pact", amount = 0 }
        elseif rec.status == "pact" and rec.rel >= 60 then
          ask = { from = n.id, kind = "ally", amount = 0 }
        elseif n.kind == "conqueror" and rec.status == "peace" and rec.rel < 20 and r.turn >= level.peace and mine > theirs * 1.5
          and R.borders(r, n.id, ME) and city.gold >= 40 then
          ask = { from = n.id, kind = "tribute", amount = min(60, floor(city.gold * 0.2)) }
        end
        if ask then
          n.ask = r.turn
          r.inbox[#r.inbox + 1] = ask
        end
      end
    end
  end
end

local function aiSpend(r, n, lands)
  local id = n.id
  local cap = R.manpower(r, id)
  local army = R.armyOf(r, id)
  local war = R.warring(r, id)
  local home = r.atlas.terr[n.capital]
  for _ = 1, 8 do
    local want = war and cap or min(cap, #lands * 2 + (n.kind == "conqueror" and 6 or 4))
    if army < want and n.gold >= D.RECRUIT_COST then
      local best, bestScore = nil, -math.huge
      for _, t in ipairs(lands) do
        local score = threat(r, t, id) * 3 + (frontier(r, t, id) and 2 or 0) + (t.id == n.capital and 1 or 0) + (t.army < 2 and 2 or t.army * 0.3)
        if score > bestScore then best, bestScore = t, score end
      end
      best.army, army = best.army + 1, army + 1
      n.gold = n.gold - D.RECRUIT_COST
    else
      local pick, cost = nil, math.huge
      for _, t in ipairs(lands) do
        local c = D.DEV_COST * (t.dev + 1)
        if t.dev < D.DEV_MAX and c < cost then pick, cost = t, c end
      end
      local walls = R.fortCost(home)
      if war and home.fort < D.FORT_MAX and n.gold >= walls + 10 and threat(r, home, id) > 0 then
        home.fort = home.fort + 1
        n.gold = n.gold - walls
      elseif pick and n.gold >= cost + 15 then
        pick.dev = pick.dev + 1
        n.gold = n.gold - cost
      else
        break
      end
    end
  end
end

-- A rival with its borders manned and gold to spare talks one free neighbour into joining it, as the player can.
local function aiClaim(r, n, lands, level)
  local terr, id = r.atlas.terr, n.id
  if R.armyOf(r, id) < #lands * 2 then return end
  local best, bestCost
  for _, t in ipairs(lands) do
    for _, lid in ipairs(t.links) do
      local o = terr[lid]
      if o.owner == 0 then
        local cost = floor(R.claimCost(o) / level.ai)
        if not best or cost < bestCost or (cost == bestCost and o.id < best.id) then best, bestCost = o, cost end
      end
    end
  end
  if best and n.gold >= bestCost + (R.warring(r, id) and 40 or 10) then
    n.gold = n.gold - bestCost
    R.capture(r, best, id, best.army)
    best.fort = 0
    lands[#lands + 1] = best
    for _, lid in ipairs(best.links) do
      if terr[lid].owner == ME then
        say(r, best.name .. " has joined " .. n.name .. ".", "night", true)
        break
      end
    end
  end
end

-- The capital is never annexed: it is sacked, the raiders go home and a truce follows.
local function sack(r, n, city, from, left)
  local home = r.atlas.terr[r.home]
  local taken = floor(city.gold * D.SACK_SHARE)
  city.gold = city.gold - taken
  n.gold = n.gold + taken
  city.happy = max(0.1, city.happy - 0.15)
  home.army = 1
  from.army = from.army + left
  makePeace(r, ME, n.id)
  say(r, n.name .. " sacked your capital and carried off " .. taken .. " gold. A truce holds for " .. D.TRUCE_TURNS .. " turns.", "wine", true)
end

local function aiMarch(r, n, lands, city)
  local terr, id, rng = r.atlas.terr, n.id, r.rng
  local kind = D.KIND[n.kind]
  -- Soldiers deep inside walk one land closer to a border.
  local depth, queue, head = {}, {}, 1
  for _, t in ipairs(lands) do
    if frontier(r, t, id) then
      depth[t.id] = 0
      queue[#queue + 1] = t
    end
  end
  while head <= #queue do
    local t = queue[head]
    head = head + 1
    for _, lid in ipairs(t.links) do
      local o = terr[lid]
      if o.owner == id and not depth[lid] then
        depth[lid] = depth[t.id] + 1
        queue[#queue + 1] = o
      end
    end
  end
  for _, t in ipairs(lands) do
    local spare = t.army - (t.id == n.capital and 2 or 1)
    if (depth[t.id] or 0) > 0 and spare > 0 then
      for _, lid in ipairs(t.links) do
        local o = terr[lid]
        if o.owner == id and depth[lid] and depth[lid] < depth[t.id] then
          o.army, t.army = o.army + spare, t.army - spare
          break
        end
      end
    end
  end

  -- Then the best two attacks it can find at the odds its leader likes.
  local options = {}
  for _, t in ipairs(lands) do
    local send = t.army - (t.id == n.capital and 2 or 1)
    if t.owner == id and send >= 2 then
      for _, lid in ipairs(t.links) do
        local o = terr[lid]
        if o.owner ~= id and (o.owner == 0 or R.atWar(r, id, o.owner)) then
          local land = D.LAND[o.terrain]
          local ratio = send / max(1, o.army + land.def + o.fort)
          if ratio >= kind.odds then
            options[#options + 1] = { from = t, to = o, score = ratio + (o.owner > 0 and 1 or 0) + land.yield * 0.05 }
          end
        end
      end
    end
  end
  table.sort(options, function(p, q)
    if p.score ~= q.score then return p.score > q.score end
    if p.from.id ~= q.from.id then return p.from.id < q.from.id end
    return p.to.id < q.to.id
  end)
  local made = 0
  for _, opt in ipairs(options) do
    local from, to = opt.from, opt.to
    local send = from.army - (from.id == n.capital and 2 or 1)
    if made < 2 and from.owner == id and to.owner ~= id and send >= 2 and (to.owner == 0 or R.atWar(r, id, to.owner)) then
      made = made + 1
      local victim = to.owner
      from.army = from.army - send
      local left, stood = battle.fight(rng, send, to.army, R.mods(r, from, to), floor(send * 0.34))
      if stood > 0 then
        to.army = stood
        from.army = from.army + left
        if victim == ME then say(r, to.name .. " held against " .. n.name .. ".", "night", true) end
      elseif victim == ME and to.id == r.home then
        sack(r, n, city, from, left)
      else
        R.capture(r, to, id, left)
        if victim == ME then
          say(r, n.name .. " took " .. to.name .. " from you.", "wine", true)
        elseif victim > 0 then
          say(r, n.name .. " took " .. to.name .. " from " .. r.nations[victim].name .. ".")
        end
      end
    end
  end
end

---------------------------------------------------------------- closing the turn

-- Second half of a world turn, after the player's battles: recruits and walls arrive, every rival takes its turn,
-- treaties and trade move on, and the player's lands and army are paid for. Returns the turn's ledger.
function R.close(r, city)
  local terr = r.atlas.terr
  local level = byId(D.LEVELS, r.level)
  local ledger = { tribute = 0, trade = 0, army = 0, loot = r.loot, deserted = 0, study = 0, policy = 0, bought = 0, sold = 0 }
  local bonus = R.bonus(r)
  for _, o in ipairs(r.orders) do
    local to = terr[o.to]
    if to.owner ~= ME then
      city.gold = city.gold + o.cost
    elseif o.kind == "recruit" then
      to.army = to.army + o.n
    elseif o.kind == "fort" then
      to.fort = min(D.FORT_MAX, to.fort + 1)
    end
  end
  r.orders = {}

  for id = 2, #r.nations do
    local n = r.nations[id]
    if n.alive then
      local lands = R.lands(r, id)
      if #lands == 0 then
        n.alive = false
      else
        n.income = R.baseIncome(r, id) * level.ai
        local age = Tech.rival(n, lands, level)
        if age then say(r, n.name .. " enters the " .. Tech.ERAS[age].name .. " age.") end
        n.gold = max(0, n.gold + n.income - R.armyOf(r, id) * D.ARMY_UPKEEP)
        aiDiplomacy(r, n, city, level)
        aiClaim(r, n, lands, level)
        aiSpend(r, n, lands)
        aiMarch(r, n, lands, city)
      end
    end
  end

  local partners = 0
  local mine = R.baseIncome(r, ME) + (city.people or city.stat.pop) * 0.3
  for i = 1, #r.nations do
    for j = i + 1, #r.nations do
      local a, b = r.nations[i], r.nations[j]
      if a.alive and b.alive then
        local rec = r.dip[i][j]
        if rec.status == "war" then
          rec.war = rec.war + 1
        else
          local base = i == ME and D.KIND[b.kind].base + bonus.envoy or (D.KIND[a.kind].base + D.KIND[b.kind].base) / 2
          if rec.trade >= 0 then base = base + 25 end
          if rec.rel < base then rec.rel = min(100, rec.rel + 1) elseif rec.rel > base then rec.rel = rec.rel - 1 end
        end
        if rec.truce > 0 then rec.truce = rec.truce - 1 end
        if rec.status == "pact" then
          rec.pact = rec.pact - 1
          if rec.pact <= 0 then
            rec.status = "peace"
            if i == ME then say(r, "Your pact with " .. b.name .. " has run out.", "night", true) end
          end
        end
        if rec.trade >= 0 then
          if rec.status == "war" or rec.embargo then
            rec.trade = -1
          elseif not R.route(r, i, j) then
            if i == ME then say(r, "The way to " .. b.name .. " is cut: no trade this turn.", "wine", true) end
          elseif rec.trade > 0 then
            rec.trade = rec.trade - 1
          else
            local forA = min(D.TRADE_MAX, D.TRADE_BASE + D.TRADE_SHARE * R.baseIncome(r, j))
            local forB = min(D.TRADE_MAX, D.TRADE_BASE + D.TRADE_SHARE * (i == ME and mine or R.baseIncome(r, i)))
            if i == ME then
              ledger.trade = ledger.trade + forA * (1 + bonus.trade)
              partners = partners + 1
            else
              a.gold = a.gold + forA
            end
            b.gold = b.gold + forB
          end
        elseif i ~= ME and rec.status ~= "war" and not rec.embargo and rec.rel >= 20 and r.rng:random() < 0.15 then
          rec.trade = 1
        end
      end
    end
  end

  ledger.trade = min(ledger.trade, R.tradeCap(city))
  ledger.tribute = R.baseIncome(r, ME)
  ledger.army = R.armyOf(r, ME) * D.ARMY_PAY * (1 - bonus.pay)
  local purse = city.gold + ledger.tribute + ledger.trade
  if purse < ledger.army then
    -- No pay, so a soldier walks away from the biggest camp.
    local big
    for _, t in ipairs(terr) do
      if t.owner == ME and t.army > 1 and (not big or t.army > big.army) then big = t end
    end
    if big then
      big.army = big.army - 1
      ledger.deserted = 1
      say(r, "Unpaid, a soldier deserted at " .. big.name .. ".", "wine", true)
    end
    ledger.army = purse
  end
  city.gold = max(0, purse - ledger.army)
  -- Policies are paid for, but not one put in force (and paid) this very turn. One the treasury cannot keep is ended.
  for _, p in ipairs(D.POLICIES) do
    local since = r.policy[p.id]
    if since and since ~= r.turn and p.cost > 0 then
      if city.gold >= p.cost then
        city.gold, ledger.policy = city.gold - p.cost, ledger.policy + p.cost
      else
        r.policy[p.id] = nil
        say(r, "The treasury cannot pay for " .. p.name .. ": it is ended.", "wine", true)
      end
    end
  end
  R.haul(r, city, partners, bonus, ledger)
  city.market = 1 + min(4, partners) * D.TRADE_FOOD

  -- A turn of study.
  local tech = r.tech
  local gain, learned, opened = Tech.study(tech, city.people or city.stat.pop, #R.lands(r, ME), city.study, R.bonus(r))
  ledger.study = gain
  for _, name in ipairs(learned) do say(r, "Your scholars have mastered " .. name .. ".", "lime", true) end
  if opened then
    ledger.era = opened
    city.happy = min(1, city.happy + 0.05)
  elseif not tech.active and #learned > 0 then
    say(r, "Your scholars wait to be told what to study next.", "sun", true)
  end
  r.turn = r.turn + 1
  r.atlas:flush()
  return ledger
end

-- The most that trade can pay in a turn: merchants come for the people of the player's towns.
function R.tradeCap(city)
  return (city.people or city.stat.pop) * D.TRADE_PER_HEAD + (city.halls or 0) * D.BUILD.exchange.trade
end

-- What the next turn's world ledger should look like, for the nation screen.
function R.forecast(r, city)
  local trade, partners = 0, 0
  for j = 2, #r.nations do
    local rec = r.dip[ME][j]
    if r.nations[j].alive and rec.trade == 0 then
      trade = trade + min(D.TRADE_MAX, D.TRADE_BASE + D.TRADE_SHARE * R.baseIncome(r, j))
      partners = partners + 1
    end
  end
  local bonus = R.bonus(r)
  return {
    tribute = R.baseIncome(r, ME), trade = min(trade * (1 + bonus.trade), R.tradeCap(city)), army = R.armyOf(r, ME) * D.ARMY_PAY * (1 - bonus.pay),
    partners = partners, study = Tech.rate(r.tech, city.people or city.stat.pop, #R.lands(r, ME), city.study, bonus),
    policy = R.policyCost(r), carts = R.carts(r, partners, bonus),
  }
end

---------------------------------------------------------------- diplomacy by the player

local function nudge(rec, by)
  rec.rel = max(-100, min(100, rec.rel + by))
end

-- The player's offer or act toward nation j. t is the land in question for a purchase. Returns done, then the reply.
function R.propose(r, city, j, act, t)
  local n, rec = r.nations[j], r.dip[ME][j]
  local mine, theirs = R.power(r, ME, city), R.power(r, j, city)
  if act == "gift" then
    if city.gold < D.GIFT then return false, "A gift costs " .. D.GIFT .. " gold." end
    city.gold, n.gold = city.gold - D.GIFT, n.gold + D.GIFT
    nudge(rec, 12)
    return true, n.leader .. " thanks you for the gift."
  elseif act == "trade" then
    if rec.status == "war" then return false, "There is no trade in war." end
    if rec.trade >= 0 then return false, "You already trade with " .. n.name .. "." end
    if city.gold < D.TRADE_SETUP then return false, "A trade route costs " .. D.TRADE_SETUP .. " gold." end
    local hops = R.route(r, ME, j)
    if not hops then return false, "There is no open way to " .. n.name .. "." end
    if rec.rel < (n.kind == "merchant" and -20 or 0) then return false, n.leader .. " will not trade with you." end
    city.gold = city.gold - D.TRADE_SETUP
    rec.embargo, rec.trade = false, max(1, ceil(hops / 4))
    nudge(rec, 5)
    return true, "Trade agreed. The first goods come in " .. rec.trade .. (rec.trade == 1 and " turn." or " turns.")
  elseif act == "pact" then
    if rec.status ~= "peace" then return false, "That needs plain peace first." end
    local need = n.kind == "diplomat" and 5 or n.kind == "conqueror" and 40 or 20
    if rec.rel < need then return false, n.leader .. " does not trust you yet." end
    rec.status, rec.pact = "pact", D.PACT_TURNS
    nudge(rec, 10)
    return true, "A pact is sworn for " .. D.PACT_TURNS .. " turns."
  elseif act == "ally" then
    if rec.status == "war" then return false, "You are at war." end
    if rec.status == "ally" then return false, "You are already allies." end
    if rec.rel < (n.kind == "diplomat" and 45 or 60) then return false, n.leader .. " is not yet that close a friend." end
    rec.status, rec.pact = "ally", 0
    nudge(rec, 10)
    return true, n.name .. " is now your ally."
  elseif act == "embargo" then
    if rec.embargo then
      rec.embargo = false
      return true, "The embargo is lifted."
    end
    rec.embargo, rec.trade = true, -1
    nudge(rec, -20)
    return true, "No goods will pass between you and " .. n.name .. "."
  elseif act == "demand" then
    if rec.status == "war" or rec.status == "ally" then return false, "Not from an enemy or an ally." end
    if n.asked == r.turn then return false, "You have asked once this turn." end
    n.asked = r.turn
    local amount = min(40, floor(n.gold * 0.25))
    if amount >= 1 and mine >= theirs * (n.kind == "conqueror" and 3 or 2) then
      n.gold, city.gold = n.gold - amount, city.gold + amount
      nudge(rec, -15)
      return true, n.leader .. " pays " .. amount .. " gold, and will remember it."
    end
    nudge(rec, -10)
    return false, n.leader .. " laughs at your demand."
  elseif act == "buy" then
    if not t or t.owner ~= j then return false, "Pick one of their lands on the map first." end
    if rec.status == "war" then return false, "Not while at war." end
    if t.id == n.capital then return false, "A capital is not for sale." end
    if not R.touches(r, t) then return false, "None of your lands touch it." end
    if #R.lands(r, j) <= 2 then return false, n.leader .. " has too little land to sell." end
    if rec.rel < 0 then return false, n.leader .. " will not sell to you." end
    local price = R.price(t)
    if city.gold < price then return false, "The price is " .. price .. " gold." end
    city.gold, n.gold = city.gold - price, n.gold + price
    local home = r.atlas.terr[n.capital]
    home.army = home.army + max(0, t.army - 1)
    R.capture(r, t, ME, 1)
    t.fort = min(D.FORT_MAX, t.fort + 1)   -- a sale does not knock walls down
    r.atlas:flush()
    nudge(rec, 3)
    return true, t.name .. " is yours for " .. price .. " gold."
  elseif act == "war" then
    if rec.status == "war" then return false, "You are already at war." end
    if rec.truce > 0 then return false, "A truce holds for " .. rec.truce .. " more turns." end
    local broke = rec.status == "pact" or rec.status == "ally"
    for k, other in ipairs(r.nations) do
      if k ~= ME and k ~= j and other.alive then nudge(r.dip[ME][k], broke and -20 or -5) end
    end
    declare(r, ME, j)
    return true, "War is declared on " .. n.name .. "."
  elseif act == "peace" then
    if rec.status ~= "war" then return false, "You are not at war." end
    if rec.war >= 2 and (theirs < mine * 1.2 or rec.war >= 8) then
      makePeace(r, ME, j)
      return true, "Peace. A truce holds for " .. D.TRUCE_TURNS .. " turns."
    end
    return false, n.leader .. " means to fight on."
  end
  return false, "Nothing happened."
end

-- What a rival is asking, in words.
function R.askText(r, p)
  local n = r.nations[p.from]
  if p.kind == "trade" then
    return n.leader .. " of " .. n.name .. " offers to trade. It costs you nothing and pays gold every turn."
  elseif p.kind == "pact" then
    return n.leader .. " of " .. n.name .. " offers a pact: neither of you attacks the other for " .. D.PACT_TURNS .. " turns."
  elseif p.kind == "ally" then
    return n.leader .. " of " .. n.name .. " asks for an alliance."
  elseif p.kind == "peace" then
    return n.leader .. " of " .. n.name .. " asks for peace."
  end
  return n.leader .. " of " .. n.name .. " demands " .. p.amount .. " gold, or else."
end

function R.answer(r, city, p, yes)
  local n, rec = r.nations[p.from], r.dip[ME][p.from]
  if not n.alive then return end
  if p.kind == "trade" then
    if yes and rec.status ~= "war" then
      rec.embargo, rec.trade = false, 1
      nudge(rec, 5)
    elseif not yes then
      nudge(rec, -3)
    end
  elseif p.kind == "pact" then
    if yes and rec.status == "peace" then
      rec.status, rec.pact = "pact", D.PACT_TURNS
      nudge(rec, 10)
    elseif not yes then
      nudge(rec, -5)
    end
  elseif p.kind == "ally" then
    if yes and rec.status ~= "war" then
      rec.status, rec.pact = "ally", 0
      nudge(rec, 10)
    elseif not yes then
      nudge(rec, -5)
    end
  elseif p.kind == "peace" then
    if yes and rec.status == "war" then makePeace(r, ME, p.from) end
  elseif p.kind == "tribute" then
    if yes then
      local amount = min(p.amount, floor(city.gold))
      city.gold, n.gold = city.gold - amount, n.gold + amount
      nudge(rec, 10)
    else
      nudge(rec, -20)
    end
  end
end

return R
