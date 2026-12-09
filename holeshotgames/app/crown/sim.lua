-- The economy. Everything that changes gold, food, goods or people happens in S.tick, so a paused town never moves.
local D = require("crown.data")
local W = require("crown.world")
local Tech = require("crown.tech")

local N = D.N
local GOODS = D.GOODS
local min, max, floor = math.min, math.max, math.floor

local S = {}

local function newLog(gold, pop)
  return { gold0 = gold, pop0 = pop, taxes = 0, upkeep = 0, exports = 0, grown = 0, eaten = 0, homes = 0, farms = 0, upgrades = 0, hungry = 0,
    works = 0, trade = 0 }
end
-- Log entries newer than the first saves; a save without them reads as none.
local LATER = { works = true, trade = true }

local function goods()
  local t = {}
  for _, g in ipairs(GOODS) do t[g] = 0 end
  return t
end

-- A table with an entry for every kind of building but homes and fields.
local function kinds(v)
  local t = {}
  for kind in pairs(D.BUILD) do
    if kind ~= "house" and kind ~= "farm" then t[kind] = v end
  end
  return t
end

local function newStat()
  return {
    pop = 0, cap = 0, pendingCap = 0, jobs = 0, fert = 0, storage = 0, upkeep = 0, covered = 0, homes = 0, coveredHomes = 0,
    farms = 0, pendingFarms = 0, wells = 0, zonedRes = 0, zonedFarm = 0, plotsRes = 0, plotsFarm = 0, workforce = 0, employed = 0,
    grown = 0, need = 0, fed = 1, jobScore = 1, waterScore = 0.5, taxScore = 0.5, target = 0.6, wantHomes = 0, wantFarms = false,
    -- Industry and trade.
    farmJobs = 0, otherJobs = 0, farmLabor = 1, labor = 0, spare = 0, hold = D.STOCK_BASE,
    zonedInd = 0, zonedCom = 0, plotsInd = 0, plotsCom = 0, waresScore = 0, short = false, wantsStock = false,
    count = kinds(0), pending = kinds(0),    -- finished and still being built, by kind
    made = goods(), used = goods(),          -- per tick, as of the last one
    supply = kinds(1),                       -- how much of the good each kind of service wanted it got, 0 to 1
    study = 0, muster = 0, fish = 0, lift = 1, halls = 0, pride = 0,   -- what the services give
    -- Residents with a healer, a school and a guard in reach; the share each can take; and what that makes the town.
    nearCare = 0, nearSchool = 0, nearGuard = 0, tended = 0, taught = 0, guarded = 1,
    health = D.HEALTH_BASE + D.HEALTH_WATER * 0.5, learning = 0, safety = 1, taxes = 0, theft = 0,
    value = 0.5, smoked = 0,   -- the average land value where people live, and the share of them living in smoke
  }
end

function S.new()
  return {
    gold = D.START_GOLD, food = D.START_FOOD, happy = 0.6, tax = D.TAX_START, taxShop = D.TAX_START, taxWorks = D.TAX_START, turn = 1, tick = 0, phase = "plan", popAcc = 0, market = 1,
    stock = goods(),
    stat = newStat(), log = newLog(D.START_GOLD, 0),
    bonus = Tech.NONE,   -- what the nation's discoveries change; the game keeps it current, it is not saved
  }
end

function S.pack(c)
  return { gold = c.gold, food = c.food, happy = c.happy, tax = c.tax, taxShop = c.taxShop, taxWorks = c.taxWorks, turn = c.turn, tick = c.tick, phase = c.phase, popAcc = c.popAcc, market = c.market,
    log = c.log, stock = c.stock }
end

function S.unpack(data)
  local c = S.new()
  for _, k in ipairs({ "gold", "food", "happy", "tax", "turn", "tick", "popAcc" }) do
    assert(type(data[k]) == "number", "Crown save is missing " .. k)
    c[k] = data[k]
  end
  -- A save from before there were three rates has the one.
  c.taxShop = type(data.taxShop) == "number" and data.taxShop or c.tax
  c.taxWorks = type(data.taxWorks) == "number" and data.taxWorks or c.tax
  assert(data.phase == "plan" or data.phase == "dev", "Crown save has an unknown phase")
  c.phase = data.phase
  if type(data.market) == "number" then c.market = max(1, min(2, data.market)) end
  for k in pairs(c.log) do
    local v = data.log[k]
    if v == nil and LATER[k] then v = 0 end
    assert(type(v) == "number", "Crown save is missing its turn log")
    c.log[k] = v
  end
  if type(data.stock) == "table" then
    for _, g in ipairs(GOODS) do
      if type(data.stock[g]) == "number" then c.stock[g] = max(0, data.stock[g]) end
    end
  end
  return c
end

function S.year(turn)
  local y = D.START_YEAR + (turn - 1) * D.YEARS_PER_TURN
  return math.abs(y) .. (y < 0 and "BC" or "AD")
end

-- Tax for one tick from homes, shops and works, before thieves and whatever lifts or cuts all taxes.
function S.taxParts(c)
  local s = c.stat
  local count, B = s.count, D.BUILD
  local shop = count.shop * B.shop.jobs * s.labor
  local works = (count.camp * B.camp.jobs + count.quarry * B.quarry.jobs + count.mine * B.mine.jobs + count.works * B.works.jobs) * s.labor
  local home = max(0, s.employed - shop - works)
  local k = D.TAX_PER_WORKER
  return home * c.tax * k, shop * c.taxShop * k, works * c.taxWorks * k
end

-- How keen shopkeepers or works are under a tax rate: 1 at the starting rate, more below it and less above.
function S.keen(rate)
  return 1 + D.TAX_DRAG * (D.TAX_START - rate) / D.TAX_START
end

-- Who works where. The fields are staffed first, as far as it takes to feed the town with a margin; then every other
-- job; and whoever is left goes back to the fields to grow a surplus.
local function staff(c)
  local s = c.stat
  local wf = s.workforce
  local potential = D.FARM_RATE * (1 + c.bonus.farm) * s.fert
  local need = s.pop * D.FOOD_NEED * (1 + c.bonus.eat) * D.STAFF_MARGIN
  local share = potential > 0 and min(1, need / potential) or 1
  local fields = min(wf, s.farmJobs * share)
  local others = min(wf - fields, s.otherJobs)
  local extra = min(wf - fields - others, s.farmJobs - fields)
  s.farmLabor = s.farmJobs > 0 and (fields + extra) / s.farmJobs or 0
  s.labor = s.otherJobs > 0 and others / s.otherJobs or 0
  s.spare = wf - fields - others   -- hands the town could put to new work without going hungry
end

-- What the services give, from how many stand, how well they are staffed and whether they have what they use.
local function serve(c)
  local s = c.stat
  local count, supply, labor = s.count, s.supply, s.labor
  local function power(kind)
    return count[kind] * labor * (0.5 + 0.5 * supply[kind])
  end
  s.study = power("school") * D.BUILD.school.study
  -- A healer, a school and the watch each take so many people, and only people who live within reach.
  local pop = s.pop
  local water = 0.5
  if pop > 0 then water = s.covered / pop elseif s.homes > 0 then water = s.coveredHomes / s.homes end
  local guards = D.BUILD.hall.guards + power("watch") * D.BUILD.watch.guards + power("barracks") * D.BUILD.barracks.guards
  s.tended = pop > 0 and min(1, min(s.nearCare, power("healer") * D.BUILD.healer.serves) / pop) or 0
  s.taught = pop > 0 and min(1, min(s.nearSchool, power("school") * D.BUILD.school.serves * (1 + c.bonus.learn)) / pop) or 0
  s.guarded = pop > 0 and min(1, min(s.nearGuard, guards) / pop) or 1
  s.health = max(0, D.HEALTH_BASE + D.HEALTH_WATER * water + D.HEALTH_CARE * s.tended - D.HEALTH_SMOKE * (1 + c.bonus.smoke) * s.smoked)
  s.learning = s.taught
  s.safety = D.SAFE_BASE + (1 - D.SAFE_BASE) * s.guarded
  s.muster = floor(power("barracks") * D.BUILD.barracks.muster + 0.01)
  s.fish = power("port") * D.BUILD.port.fish
  s.lift = 1 + D.BUILD.exchange.lift * min(1, count.exchange) * labor
  s.halls = count.exchange
  s.pride = D.BUILD.monument.mood * min(1, count.monument) * (0.5 + 0.5 * supply.monument)
end

-- Illness keeps some of the workforce at home.
local function workers(pop, health)
  return floor(pop * D.WORKFORCE * (1 - D.HEALTH_WORK * (1 - health)))
end

-- Counts what the town has right now. Called every tick and after every edit, so the HUD never shows stale numbers.
function S.survey(w, c)
  w:refresh()
  local s = c.stat
  local pop, cap, pendingCap, farmJobs, otherJobs, fert, storage, upkeep = 0, 0, 0, 0, 0, 0, 0, 0
  local covered, homes, coveredHomes, farms, pendingFarms, wells = 0, 0, 0, 0, 0, 0
  local count, pending = s.count, s.pending
  for k in pairs(count) do count[k], pending[k] = 0, 0 end
  local cover = w.cover
  local care, school, guard, smoke = w.reach.care, w.reach.school, w.reach.guard, w.reach.smoke
  local nearCare, nearSchool, nearGuard = 0, 0, 0
  local inSmoke, worth, worthHomes = 0, 0, 0
  for _, b in ipairs(w.list) do
    local def = D.BUILD[b.kind]
    if b.kind == "house" then
      if b.level >= 1 then
        homes = homes + 1
        pop = pop + b.pop
        cap = cap + D.HOUSE[b.level].cap
        local i = W.idx(b.x, b.y)
        if cover[i] > 0 then
          covered = covered + b.pop
          coveredHomes = coveredHomes + 1
        end
        if care[i] > 0 then nearCare = nearCare + b.pop end
        if school[i] > 0 then nearSchool = nearSchool + b.pop end
        if guard[i] > 0 then nearGuard = nearGuard + b.pop end
        if smoke[i] > 0 then inSmoke = inSmoke + b.pop end
        local v = w:value(i)
        worth, worthHomes = worth + v * b.pop, worthHomes + v
      else
        pendingCap = pendingCap + D.HOUSE[1].cap
      end
    elseif b.kind == "farm" then
      if b.level >= 1 then
        farms = farms + 1
        farmJobs = farmJobs + def.jobs
        fert = fert + b.fert
      else
        pendingFarms = pendingFarms + 1
      end
    elseif b.level >= 1 then
      otherJobs = otherJobs + def.jobs
      storage = storage + (def.storage or 0)
      upkeep = upkeep + (def.upkeep or 0)
      if b.kind == "well" then wells = wells + 1 end
      if count[b.kind] then count[b.kind] = count[b.kind] + 1 end
    elseif pending[b.kind] then
      pending[b.kind] = pending[b.kind] + 1
    end
  end
  local zonedRes, zonedFarm, plotsRes, plotsFarm = 0, 0, 0, 0
  local zonedInd, zonedCom, plotsInd, plotsCom = 0, 0, 0, 0
  local zone, at, access = w.zone, w.at, w.access
  for i = 1, N * N do
    local z = zone[i]
    if z == D.RES then
      zonedRes = zonedRes + 1
      if not at[i] and access[i] <= D.RES_REACH then plotsRes = plotsRes + 1 end
    elseif z == D.FARM then
      zonedFarm = zonedFarm + 1
      if not at[i] and access[i] <= D.FARM_REACH then plotsFarm = plotsFarm + 1 end
    elseif z == D.IND then
      zonedInd = zonedInd + 1
      if not at[i] and access[i] <= D.IND_REACH then plotsInd = plotsInd + 1 end
    elseif z == D.COM then
      zonedCom = zonedCom + 1
      if not at[i] and access[i] <= D.COM_REACH then plotsCom = plotsCom + 1 end
    end
  end
  local bonus = c.bonus
  local jobs = farmJobs + otherJobs
  s.pop, s.cap, s.pendingCap, s.jobs, s.fert, s.storage = pop, cap, pendingCap, jobs, fert, storage + bonus.store
  s.farmJobs, s.otherJobs = farmJobs, otherJobs
  s.covered, s.homes, s.coveredHomes, s.farms, s.pendingFarms, s.wells = covered, homes, coveredHomes, farms, pendingFarms, wells
  s.zonedRes, s.zonedFarm, s.plotsRes, s.plotsFarm = zonedRes, zonedFarm, plotsRes, plotsFarm
  s.zonedInd, s.zonedCom, s.plotsInd, s.plotsCom = zonedInd, zonedCom, plotsInd, plotsCom
  s.hold = D.STOCK_BASE + count.store * D.BUILD.store.holds
  s.upkeep = (upkeep + w.roadCount * D.ROAD_UPKEEP) * (1 - bonus.upkeep) + pop * D.SERVICES
  if c.governed then s.upkeep = s.upkeep + D.GOV_WAGE + pop * D.GOV_WAGE_HEAD end
  s.nearCare, s.nearSchool, s.nearGuard = nearCare, nearSchool, nearGuard
  s.smoked = pop > 0 and inSmoke / pop or 0
  s.value = pop > 0 and worth / pop or homes > 0 and worthHomes / homes or 0.5
  s.taxScore = 1 - c.tax / D.TAX_MAX
  -- Health decides who can work, and who works decides how well the healers are staffed: so it is worked out
  -- twice, first as if everyone were well. The same town always comes to the same numbers.
  s.workforce = workers(pop, 1)
  staff(c)
  serve(c)
  s.workforce = workers(pop, s.health)
  s.employed = min(s.workforce, jobs)
  staff(c)
  serve(c)
end

-- Moves one resident into (delta 1) or out of (delta -1) a home picked evenly at random.
local function settle(w, rng, delta)
  local pick, count = nil, 0
  for _, b in ipairs(w.list) do
    if b.kind == "house" and b.level >= 1 then
      local ok
      if delta > 0 then ok = b.pop < D.HOUSE[b.level].cap else ok = b.pop > 0 end
      if ok then
        count = count + 1
        if rng:random(count) == 1 then pick = b end
      end
    end
  end
  if pick then pick.pop = pick.pop + delta end
  return pick ~= nil
end

-- A free plot of the zone within reach of a linked road, weighted toward the best spots. ok, if given, says
-- whether a plot will do at all.
local function pickPlot(w, rng, z, reach, ok)
  local zone, at, access, cover, wd = w.zone, w.at, w.access, w.cover, w.waterDist
  local pick, total = nil, 0
  for i = 1, N * N do
    if zone[i] == z and not at[i] and access[i] <= reach and (not ok or ok(i)) then
      local weight = 1 + (reach - access[i]) * 2
      if z == D.RES then
        -- Settlers take the best land first.
        if cover[i] > 0 then weight = weight + 2 end
        weight = weight + w:value(i) * 4
      elseif z == D.FARM then
        weight = weight + max(0, 6 - wd[i]) * 0.5
      end
      total = total + weight
      if rng:random() * total < weight then pick = i end
    end
  end
  return pick
end

-- How many of each works a town wants beside the others: three camps for every two mines, quarries and workshops.
local WORKS = { "camp", "mine", "quarry", "works" }
local SHARE = { camp = 1.5, mine = 1, quarry = 1, works = 1 }

-- Craftsmen raise what the town has least of, on a works plot that suits it: a camp by woods, a quarry or a mine
-- by rock, a workshop anywhere once timber and ore are coming in.
local function raiseWorks(w, c, rng)
  local s = c.stat
  local order = {}
  for k, kind in ipairs(WORKS) do
    order[k] = { kind = kind, have = (s.count[kind] + s.pending[kind]) / SHARE[kind] }
  end
  table.sort(order, function(a, b)
    if a.have ~= b.have then return a.have < b.have end
    return a.kind < b.kind
  end)
  for _, e in ipairs(order) do
    local kind = e.kind
    local i
    if kind == "works" then
      -- No more workshops than the camps and mines can keep supplied.
      -- Or than what convoys have brought into the stores would feed.
      local have = s.count.works + s.pending.works
      if have < min(s.count.camp, s.count.mine) or have < floor(min(c.stock.timber, c.stock.ore) / 15) then
        i = pickPlot(w, rng, D.IND, D.IND_REACH)
      end
    else
      local t = kind == "camp" and D.FOREST or D.ROCK
      i = pickPlot(w, rng, D.IND, D.IND_REACH, function(j) return w:near(j, t, D.NEAR) end)
    end
    if i then
      local x, y = W.xy(i)
      w:add(kind, x, y, D.BUILD[kind].ticks)
      return true
    end
  end
  return false
end

-- Private building: settlers raise homes when beds are short, fields when food is short, shops and works when
-- there are hands to spare, and full homes grow.
local function develop(w, c, rng)
  local s, log = c.stat, c.log
  local open = max(0, s.jobs - s.workforce)
  s.wantHomes = open / D.WORKFORCE + (c.happy > 0.5 and D.SPARE_HOMES or 0)
  if s.fed >= 0.8 and (s.cap - s.pop) + s.pendingCap < s.wantHomes then
    local i = pickPlot(w, rng, D.RES, D.RES_REACH)
    if i then
      local x, y = W.xy(i)
      w:add("house", x, y, D.BUILD.house.ticks)
      log.homes = log.homes + 1
    end
  end
  local idle = s.workforce - s.employed
  local foodShort = D.FARM_RATE * (1 + c.bonus.farm) * (s.fert + s.pendingFarms) < s.need * D.FOOD_MARGIN
  local raised = false
  if not foodShort and s.spare >= 2 then
    local pend = s.pending
    if s.count.shop + pend.shop < floor(s.pop / D.SHOP_PEOPLE * S.keen(c.taxShop)) then
      local i = pickPlot(w, rng, D.COM, D.COM_REACH)
      if i then
        local x, y = W.xy(i)
        w:add("shop", x, y, D.BUILD.shop.ticks)
        raised = true
      end
    end
    if not raised and pend.camp + pend.quarry + pend.mine + pend.works < 2 then
      raised = raiseWorks(w, c, rng)
    end
    if raised then log.works = log.works + 1 end
  end
  s.wantFarms = foodShort or (idle >= 1 and not raised)
  if s.wantFarms and s.pendingFarms < 2 then
    local i = pickPlot(w, rng, D.FARM, D.FARM_REACH)
    if i then
      local x, y = W.xy(i)
      w:add("farm", x, y, D.BUILD.farm.ticks)
      log.farms = log.farms + 1
    end
  end
  -- A cottage grows into a house only with timber and stone in the stores.
  local stock, needs = c.stock, D.HOUSE_NEEDS
  local supplied = stock.timber >= needs.timber and stock.stone >= needs.stone
  -- A house grows into a townhouse only on good land, with stone and wares in the stores.
  local fine = D.TOWNHOUSE_NEEDS
  local furnished = stock.stone >= fine.stone and stock.wares >= fine.wares
  s.wantsStock = false
  local pick, count = nil, 0
  for _, b in ipairs(w.list) do
    if b.kind == "house" and b.build == 0 and b.level >= 1 and b.level < #D.HOUSE
      and b.pop >= D.HOUSE[b.level].cap and c.happy >= D.UPGRADE_HAPPY[b.level] and w.cover[W.idx(b.x, b.y)] > 0 then
      if b.level == 2 and not supplied then
        s.wantsStock = true
      elseif b.level == 3 and (not furnished or w:value(W.idx(b.x, b.y)) < D.TOWNHOUSE_VALUE) then
        -- waits
      else
        count = count + 1
        if rng:random(count) == 1 then pick = b end
      end
    end
  end
  if pick then
    if pick.level == 2 then
      stock.timber, stock.stone = stock.timber - needs.timber, stock.stone - needs.stone
    elseif pick.level == 3 then
      stock.stone, stock.wares = stock.stone - fine.stone, stock.wares - fine.wares
    end
    pick.build = D.UPGRADE_TICKS
    log.upgrades = log.upgrades + 1
  end
end

-- One economic tick. done, if given, collects the buildings that finished so the game can celebrate them.
function S.tick(w, c, rng, done)
  c.tick = c.tick + 1
  c.phase = "dev"
  local log = c.log
  for _, b in ipairs(w.list) do
    if b.build > 0 then
      b.build = max(0, b.build - 1 - c.bonus.build)
      if b.build == 0 then
        b.level = b.level + 1
        if b.level > 1 then b.look = w.look or 1 end   -- a home that grows is rebuilt in the look of the age
        w.gfx = true
        if D.BUILD[b.kind].radius then w.cov = true end
        if done then done[#done + 1] = b end
      end
    end
  end
  if c.tick % D.CROP_TICKS == 0 then w.gfx = true end
  S.survey(w, c)
  local s = c.stat

  -- Work, then food: fields grow by how well staffed they are, and people eat before anything is stored.
  local bonus = c.bonus
  local grown = D.FARM_RATE * (1 + bonus.farm) * s.farmLabor * s.fert + s.fish
  local need = s.pop * D.FOOD_NEED * (1 + c.bonus.eat)
  local have = c.food + grown
  local eaten = min(need, have)
  local fed = need > 0 and eaten / need or 1
  local food, sold = have - eaten, 0
  if food > s.storage then
    sold = food - s.storage
    food = s.storage
  end
  c.food = food

  -- Goods. Everything is worked out from what was in the stores when the tick began, so the order the works are
  -- counted in can never make something from nothing.
  local stock, made, used, count, labor = c.stock, s.made, s.used, s.count, s.labor
  local craft = labor * (1 + c.bonus.craft) * S.keen(c.taxWorks)
  made.timber = count.camp * D.BUILD.camp.rate * craft
  made.stone = count.quarry * D.BUILD.quarry.rate * craft
  made.ore = count.mine * D.BUILD.mine.rate * craft
  local want = count.works * D.BUILD.works.rate * craft * (1 + D.LEARN_WORKS * s.learning)
  local wrought = min(want, stock.timber, stock.ore)
  made.wares = wrought
  used.timber, used.ore, used.stone = wrought, wrought, 0
  used.wares = 0
  -- The services take theirs from what the workshops left, and the shops sell what the services left.
  local supply = s.supply
  for _, kind in ipairs(D.SERVICES_LIST) do
    local uses = D.BUILD[kind].uses
    if uses then
      local g = uses[1]
      local wanted = count[kind] * uses[2] / D.TURN_TICKS
      local got = min(wanted, max(0, stock[g] - used[g]))
      used[g] = used[g] + got
      supply[kind] = wanted > 0 and got / wanted or 1
    end
  end
  local demand = s.pop * D.WARES_NEED
  local bought = min(demand, count.shop * D.BUILD.shop.sells * labor * S.keen(c.taxShop), stock.wares - used.wares)
  used.wares = used.wares + bought
  local over = 0
  for _, g in ipairs(GOODS) do
    local v = stock[g] + made[g] - used[g]
    if v > s.hold then
      over = over + (v - s.hold) * D.GOOD[g].price * c.market * s.lift
      v = s.hold
    end
    stock[g] = v
  end
  s.waresScore = demand > 0 and bought / demand or 0
  s.short = want > 0 and wrought < want * 0.5

  -- Gold: wage taxes, shop sales and sold surplus in, upkeep out. The treasury never goes below zero.
  local fromHomes, fromShops, fromWorks = S.taxParts(c)
  local due = (fromHomes + fromShops + fromWorks) * (1 + bonus.tax) * (1 + D.VALUE_TAX * (s.value - 0.5))
  local taxes = due * (1 - D.THEFT * (1 - s.safety))   -- thieves take their share where no one keeps watch
  s.taxes, s.theft = taxes, due - taxes
  local upkeep = s.upkeep / D.TURN_TICKS
  local price = D.EXPORT_PRICE * c.market * s.lift   -- trade partners and a trade hall pay more for surplus food
  local sales = bought * D.WARES_PRICE
  c.gold = max(0, c.gold + taxes + sales + sold * price + over - upkeep)
  log.taxes, log.upkeep, log.exports = log.taxes + taxes, log.upkeep + upkeep, log.exports + sold * price + over
  log.trade = log.trade + sales
  log.grown, log.eaten = log.grown + grown, log.eaten + eaten
  if fed < 1 then log.hungry = log.hungry + 1 end

  -- Mood drifts toward what work, water, taxes and full shops earn it, and hunger drags all of it down.
  local jobScore = s.workforce > 0 and s.employed / s.workforce or 1
  local waterScore = 0.5
  if s.pop > 0 then waterScore = s.covered / s.pop elseif s.homes > 0 then waterScore = s.coveredHomes / s.homes end
  local M = D.MOOD
  local target = min(1, (M.base + M.jobs * jobScore + M.water * waterScore + M.tax * s.taxScore + M.wares * s.waresScore
    + M.health * s.health + M.learning * s.learning + M.safety * s.safety + s.pride + bonus.happy) * (0.35 + 0.65 * fed))
  c.happy = c.happy + (target - c.happy) * 0.06
  s.grown, s.need, s.fed, s.jobScore, s.waterScore, s.target = grown, need, fed, jobScore, waterScore, target

  -- People: natural growth by mood, newcomers while there are beds, and an exodus when food runs out.
  local vacant = s.cap - s.pop
  local g = max(0, min(1, (c.happy - 0.35) / 0.4))
  local change = s.pop * (D.GROW_MIN + (D.GROW_MAX + bonus.growth + D.BUILD.healer.growth * s.tended - D.GROW_MIN) * g) / D.TURN_TICKS
  if fed < 0.5 then
    change = change - 0.12
  elseif c.happy > 0.45 and vacant > 0 then
    local open = max(0, s.jobs - s.workforce)
    change = change + min(D.MOVE_IN_MAX, D.MOVE_IN_BASE + 0.3 * (c.happy - 0.45) + open * 0.02)
  end
  c.popAcc = c.popAcc + change
  while c.popAcc >= 1 do
    if not settle(w, rng, 1) then
      c.popAcc = 0.99
      break
    end
    c.popAcc = c.popAcc - 1
    s.pop = s.pop + 1
  end
  while c.popAcc <= -1 do
    if not settle(w, rng, -1) then
      c.popAcc = 0
      break
    end
    c.popAcc = c.popAcc + 1
    s.pop = s.pop - 1
  end
  s.workforce = workers(s.pop, s.health)
  s.employed = min(s.workforce, s.jobs)

  if c.tick % D.DEV_EVERY == 0 then
    develop(w, c, rng)
    S.survey(w, c)
  end
end

-- Closes the turn: returns the report for the player and leaves the town in the next turn's planning phase.
function S.finishTurn(w, c)
  -- The town renews itself: each turn some of what stands from an older age is rebuilt in the look of this one.
  local look = w.look or 1
  for _, b in ipairs(w.list) do
    if (b.look or 1) < look and (b.x * 7 + b.y * 13 + c.turn) % 6 == 0 then b.look, w.gfx = look, true end
  end
  S.survey(w, c)
  local s, log = c.stat, c.log
  local r = {
    turn = c.turn, year = S.year(c.turn), pop0 = log.pop0, pop = s.pop, gold0 = floor(log.gold0), gold = floor(c.gold),
    taxes = log.taxes, upkeep = log.upkeep, exports = log.exports, grown = log.grown, eaten = log.eaten,
    homes = log.homes, farms = log.farms, upgrades = log.upgrades, works = log.works, trade = log.trade, notes = {},
  }
  local idle = s.workforce - s.employed
  if log.hungry > 0 then
    r.notes[#r.notes + 1] = "Food ran short. Zone more farmland."
  elseif idle >= 3 then
    r.notes[#r.notes + 1] = idle .. " people have no work. Zone farmland or works."
  end
  if s.plotsRes == 0 and s.wantHomes > (s.cap - s.pop) + s.pendingCap then
    r.notes[#r.notes + 1] = "Settlers want homes. Zone housing by a road."
  elseif s.homes >= 4 and s.coveredHomes < s.homes then
    r.notes[#r.notes + 1] = (s.homes - s.coveredHomes) .. " homes have no well in reach."
  end
  if c.gold < 1 and log.taxes < log.upkeep then
    r.notes[#r.notes + 1] = "The treasury is empty. Upkeep is more than taxes."
  end
  if s.short then
    r.notes[#r.notes + 1] = "Workshops stand idle. They want timber and ore."
  elseif s.count.shop > 0 and s.waresScore < 0.5 then
    r.notes[#r.notes + 1] = "The shops have few wares to sell."
  elseif s.wantsStock then
    r.notes[#r.notes + 1] = "Cottages want " .. D.HOUSE_NEEDS.timber .. " timber and " .. D.HOUSE_NEEDS.stone .. " stone to grow."
  end
  c.turn, c.tick, c.phase = c.turn + 1, 0, "plan"
  c.log = newLog(c.gold, s.pop)
  w.gfx = true   -- the fields go back to their first growth stage
  return r
end

return S
