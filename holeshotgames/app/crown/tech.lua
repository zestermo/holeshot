-- What a nation knows: six ages of discoveries, each of which changes a rule of the town or the world.
-- The player studies one at a time with a queue behind it; rivals climb the same ages on a simpler count.
local D = require("crown.data")

local T = {}

local floor, min, max = math.floor, math.min, math.max

-- An age opens when enough of the age before is known and the capital is big enough to carry it.
T.ERAS = {
  { name = "Ancient", cost = 20, pop = 0 },
  { name = "Classical", cost = 50, pop = 30 },
  { name = "Medieval", cost = 110, pop = 60 },
  { name = "Renaissance", cost = 220, pop = 100 },
  { name = "Industrial", cost = 380, pop = 150 },
  { name = "Modern", cost = 600, pop = 220 },
}
T.NEED = 4   -- discoveries of an age that must be known before the next one opens

-- Each discovery belongs to one of six fields and usually builds on the one before it in that field.
-- fx is what it changes; the keys are listed with T.NONE below.
T.LIST = {
  -- Ancient
  { id = "farming", era = 1, name = "Tilled Fields", fx = { farm = 0.1 }, text = "Fields grow a tenth more food." },
  { id = "masonry", era = 1, name = "Masonry", fx = { store = 60 }, text = "Stone stores keep 60 more food." },
  { id = "herbs", era = 1, name = "Herb Lore", fx = { growth = 0.01 }, text = "Healthier people: the town grows faster." },
  { id = "barter", era = 1, name = "Weights and Measures", fx = { tax = 0.1 }, text = "Fair dealing brings a tenth more tax." },
  { id = "stories", era = 1, name = "Storytelling", fx = { happy = 0.03 }, text = "Tales by the fire lift the town's mood." },
  { id = "bronze", era = 1, name = "Bronze", fx = { arms = 1 }, text = "Bronze blades. Better arms than a foe add 1 to your best die." },
  -- Classical
  { id = "irrigation", era = 2, name = "Irrigation", needs = { "farming" }, fx = { farm = 0.15 }, text = "Channels water the fields: 15% more food." },
  { id = "engineering", era = 2, name = "Engineering", needs = { "masonry" }, fx = { upkeep = 0.15 }, text = "Roads and buildings cost 15% less to keep." },
  { id = "writing", era = 2, name = "Writing", needs = { "stories" }, fx = { lore = 0.25 }, text = "Records kept: a quarter more study each turn." },
  { id = "currency", era = 2, name = "Currency", needs = { "barter" }, fx = { trade = 0.25 }, text = "Coin in every market: trade pays a quarter more." },
  { id = "drama", era = 2, name = "Drama", needs = { "stories" }, fx = { happy = 0.03, envoy = 5 }, text = "Theatre lifts the mood, and rulers warm to you." },
  { id = "iron", era = 2, name = "Ironworking", needs = { "bronze" }, fx = { arms = 1, levy = 2 }, text = "Iron arms, and 2 more soldiers will serve." },
  -- Medieval
  { id = "rotation", era = 3, name = "Crop Rotation", needs = { "irrigation" }, fx = { farm = 0.15 }, text = "Rested soil: 15% more food." },
  { id = "fortress", era = 3, name = "Fortification", needs = { "engineering" }, fx = { walls = 0.3 }, text = "Walls cost 30% less to raise." },
  { id = "medicine", era = 3, name = "Medicine", needs = { "herbs" }, fx = { growth = 0.01, happy = 0.02 }, text = "Fewer die young. The town grows and is glad of it." },
  { id = "guilds", era = 3, name = "Guilds", needs = { "currency" }, fx = { tax = 0.15 }, text = "Organised trades pay 15% more tax." },
  { id = "schools", era = 3, name = "Universities", needs = { "writing" }, fx = { lore = 0.3 }, text = "Scholars gather: 30% more study each turn." },
  { id = "stirrup", era = 3, name = "Heavy Horse", needs = { "iron" }, fx = { arms = 1, pay = 0.1 }, text = "Mounted arms, and the army costs a tenth less." },
  -- Renaissance
  { id = "breeding", era = 4, name = "Stock Breeding", needs = { "rotation" }, fx = { farm = 0.15, store = 100 }, text = "Better herds and barns: more food grown and kept." },
  { id = "navigation", era = 4, name = "Navigation", needs = { "engineering" }, fx = { sea = 1 }, text = "Landings from the sea no longer fight at a loss." },
  { id = "printing", era = 4, name = "Printing", needs = { "schools" }, fx = { lore = 0.3 }, text = "Books for all: 30% more study each turn." },
  { id = "banking", era = 4, name = "Banking", needs = { "guilds" }, fx = { tax = 0.15, trade = 0.25 }, text = "Credit swells both taxes and trade." },
  { id = "patronage", era = 4, name = "Patronage", needs = { "drama" }, fx = { happy = 0.04, envoy = 5 }, text = "Art fills the town, and its fame travels." },
  { id = "gunpowder", era = 4, name = "Gunpowder", needs = { "stirrup" }, fx = { arms = 1, siege = 1 }, text = "Guns. A siege now breaks two levels of walls." },
  -- Industrial
  { id = "fertiliser", era = 5, name = "Fertiliser", needs = { "breeding" }, fx = { farm = 0.2 }, text = "A fifth more food from every field." },
  { id = "steel", era = 5, name = "Steelmaking", needs = { "fortress" }, fx = { upkeep = 0.15, walls = 0.2 }, text = "Steel frames: cheaper upkeep and cheaper walls." },
  { id = "sanitation", era = 5, name = "Sanitation", needs = { "medicine" }, fx = { growth = 0.02, happy = 0.03 }, text = "Clean water and drains. The town thrives." },
  { id = "industry", era = 5, name = "Steam Power", needs = { "banking" }, fx = { tax = 0.2 }, text = "Mills and engines: a fifth more tax." },
  { id = "press", era = 5, name = "Newspapers", needs = { "printing" }, fx = { lore = 0.25, envoy = 5 }, text = "News for all: more study, warmer rulers." },
  { id = "rail", era = 5, name = "Railways", needs = { "gunpowder" }, fx = { arms = 1, levy = 4, trade = 0.25 }, text = "Rails carry goods and 4 more soldiers." },
  -- Modern
  { id = "machines", era = 6, name = "Farm Machines", needs = { "fertiliser" }, fx = { farm = 0.25 }, text = "A quarter more food from every field." },
  { id = "power", era = 6, name = "Electric Power", needs = { "steel" }, fx = { upkeep = 0.2, happy = 0.03 }, text = "Lit streets and cheaper upkeep." },
  { id = "vaccines", era = 6, name = "Vaccines", needs = { "sanitation" }, fx = { growth = 0.02 }, text = "Old plagues end. The town grows faster still." },
  { id = "finance", era = 6, name = "Stock Exchange", needs = { "industry" }, fx = { tax = 0.2, trade = 0.5 }, text = "Capital flows: more tax, and trade pays half again." },
  { id = "broadcast", era = 6, name = "Broadcasting", needs = { "press" }, fx = { happy = 0.04, lore = 0.3 }, text = "A voice in every home." },
  { id = "engines", era = 6, name = "Engines of War", needs = { "rail" }, fx = { arms = 1, pay = 0.15, levy = 4 }, text = "Motors: stronger arms and a leaner army." },
}
T.BY = {}
for k, t in ipairs(T.LIST) do
  t.ix = k
  T.BY[t.id] = t
end

-- Every rule a discovery can bend. Shares are added up: farm 0.25 means a quarter more food.
T.NONE = { farm = 0, store = 0, growth = 0, tax = 0, happy = 0, arms = 0, upkeep = 0, lore = 0, trade = 0, envoy = 0, levy = 0,
  walls = 0, pay = 0, sea = 0, siege = 0,
  eat = 0, smoke = 0, craft = 0, build = 0, learn = 0, carry = 0 }   -- these six only policies change

function T.new()
  return { done = {}, active = nil, points = 0, queue = {}, era = 1 }
end

function T.pack(t)
  local done = {}
  for _, tech in ipairs(T.LIST) do
    if t.done[tech.id] then done[#done + 1] = tech.id end
  end
  return { done = done, active = t.active or "", points = t.points, queue = t.queue, era = t.era }
end

function T.unpack(data)
  local t = T.new()
  if type(data) ~= "table" then return t end
  for _, id in ipairs(data.done or {}) do
    if T.BY[id] then t.done[id] = true end
  end
  t.active = T.BY[data.active] and not t.done[data.active] and data.active or nil
  t.points = type(data.points) == "number" and max(0, data.points) or 0
  for _, id in ipairs(data.queue or {}) do
    if T.BY[id] and not t.done[id] then t.queue[#t.queue + 1] = id end
  end
  t.era = max(1, min(#T.ERAS, floor(tonumber(data.era) or 1)))
  return t
end

-- The sum of everything known, as a fresh table shaped like T.NONE.
function T.bonus(t)
  local b = {}
  for k, v in pairs(T.NONE) do b[k] = v end
  for id in pairs(t.done) do
    for k, v in pairs(T.BY[id].fx) do b[k] = b[k] + v end
  end
  b.upkeep, b.pay, b.walls = min(0.6, b.upkeep), min(0.5, b.pay), min(0.6, b.walls)
  return b
end

function T.cost(tech)
  return T.ERAS[tech.era].cost
end

-- How many discoveries of an age are known.
function T.known(t, era)
  local n = 0
  for _, tech in ipairs(T.LIST) do
    if tech.era == era and t.done[tech.id] then n = n + 1 end
  end
  return n
end

-- Whether a discovery can be studied now, and if not, why.
function T.can(t, tech)
  if t.done[tech.id] then return false, "That is already known." end
  if tech.era > t.era then return false, "That belongs to the " .. T.ERAS[tech.era].name .. " age." end
  for _, id in ipairs(tech.needs or {}) do
    if not t.done[id] then return false, "Needs " .. T.BY[id].name .. " first." end
  end
  return true
end

-- Study a turn earns: a little from the court, more from the people and the lands, and more again from learning.
-- extra: study from schools.
function T.rate(t, pop, lands, extra, bonus)
  return (3 + pop * 0.1 + max(0, lands - 1) * 0.5 + (extra or 0)) * (1 + (bonus or T.bonus(t)).lore)
end

-- A press on a discovery in the list: it becomes the one studied, or joins or leaves the queue behind it.
function T.pick(t, id)
  local tech = T.BY[id]
  local ok, why = T.can(t, tech)
  if not ok then
    -- Something that only waits on a discovery already being studied or queued may wait in line.
    local waiting = not t.done[id] and tech.era <= t.era
    if waiting then
      for _, need in ipairs(tech.needs or {}) do
        local lined = need == t.active
        for _, q in ipairs(t.queue) do lined = lined or q == need end
        if not t.done[need] and not lined then waiting = false end
      end
    end
    if not waiting then return false, why end
  end
  if t.active == id then return false, "That is being studied now." end
  for k, q in ipairs(t.queue) do
    if q == id then
      table.remove(t.queue, k)
      return true, tech.name .. " leaves the queue."
    end
  end
  if not t.active and ok then
    t.active = id
    return true, "Your scholars turn to " .. tech.name .. "."
  end
  if #t.queue >= 4 then return false, "Four are waiting already." end
  t.queue[#t.queue + 1] = id
  return true, tech.name .. " will follow."
end

-- One turn of study. Returns the points earned, the names learned and the new age's number if one opened.
function T.study(t, pop, lands, extra, bonus)
  local gain = T.rate(t, pop, lands, extra, bonus)
  local learned, opened = {}, nil
  t.points = t.points + gain
  while true do
    if not t.active then
      -- The next in line that can be studied; ones still waiting on something keep their place.
      for k, id in ipairs(t.queue) do
        if T.can(t, T.BY[id]) then
          t.active = table.remove(t.queue, k)
          break
        end
      end
    end
    local tech = t.active and T.BY[t.active]
    if not tech or t.points < T.cost(tech) then break end
    t.points = t.points - T.cost(tech)
    t.done[tech.id] = true
    t.active = nil
    learned[#learned + 1] = tech.name
  end
  -- Study with nothing chosen is not lost, but only a turn's worth is kept.
  if not t.active then t.points = min(t.points, gain) end
  if t.era < #T.ERAS and T.known(t, t.era) >= T.NEED and pop >= T.ERAS[t.era + 1].pop then
    t.era = t.era + 1
    opened = t.era
  end
  return gain, learned, opened
end

---------------------------------------------------------------- rivals

-- Study a rival must gather in all before it leaves each age.
T.RIVAL_AGE = { 170, 500, 1100, 2200, 4000 }

-- A rival's turn of study from its lands. Returns the new age's number if it reached one.
function T.rival(n, lands, level)
  local gain = 2
  for _, land in ipairs(lands) do gain = gain + 0.8 + land.dev * 0.3 end
  n.lore = (n.lore or 0) + gain * level.ai * (n.kind == "scholar" and 1.4 or 1)
  local era = n.era or 1
  if era < #T.ERAS and n.lore >= T.RIVAL_AGE[era] then
    n.era = era + 1
    return n.era
  end
  return nil
end

-- A rival's arms: one step for each age behind it, and one more once it is halfway through its own.
function T.rivalArms(n)
  local era = n.era or 1
  local from, to = T.RIVAL_AGE[era - 1] or 0, T.RIVAL_AGE[era]
  local half = to and (n.lore or 0) >= (from + to) / 2
  return era - 1 + (half and 1 or 0)
end

return T
