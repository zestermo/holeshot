-- What needs the ruler's eye, read off the nation and its towns as they stand. Nothing here is stored: the list
-- is made afresh each time it is asked for, so an alert is gone the moment its cause is.
local D = require("crown.data")
local Realm = require("crown.realm")
local Tech = require("crown.tech")
local World = require("crown.world")

local A = {}

-- The first home with nothing of this map in reach, for the cursor to be put on.
local function homeOut(town, id)
  local map = town.world.reach and town.world.reach[id]
  if not map then return nil end
  for _, b in ipairs(town.world.list) do
    if b.kind == "house" and b.level >= 1 and map[World.idx(b.x, b.y)] == 0 then return { x = b.x, y = b.y } end
  end
  return nil
end

-- Every alert: { town = its number or nil for the whole nation, text, note, color = "coral" when it cannot wait
-- or "sun", map = which of D.MAPS to lay over the town, spot = a tile to look at, open = a dialog to open }.
function A.list(game)
  local out = {}
  local many = #game.towns > 1
  local function add(k, color, text, note, extra)
    local a = { town = k, color = color, text = (k and many) and (game.towns[k].name .. ": " .. text) or text, note = note }
    for key, v in pairs(extra or {}) do a[key] = v end
    out[#out + 1] = a
  end
  local r, capital = game.realm, game.capital
  if capital.gold < 1 then
    add(nil, "coral", "The treasury is empty", "Nothing can be built or bought. Raise taxes a little, cut upkeep or sell a surplus.")
  end
  for j, n in ipairs(r.nations) do
    if j ~= Realm.ME and n.alive and Realm.atWar(r, Realm.ME, j) then
      add(nil, "coral", "At war with " .. n.name, "Keep soldiers on the lands that touch theirs, or talk peace under Diplomacy.", { open = "world" })
    end
  end
  local tech, known = r.tech, 0
  for _ in pairs(tech.done) do known = known + 1 end
  if capital.turn >= 3 and not tech.active and #tech.queue == 0 and known < #Tech.LIST then
    add(nil, "sun", "Your scholars have nothing to study", "A opens Research.", { open = "research" })
  end
  if next(r.deals) and Realm.forecast(r, capital).partners == 0 then
    add(nil, "sun", "No route for your trade deals", "No nation trades with you, so no trader comes. Offer trade to one under Diplomacy.", { open = "world" })
  end
  local turn = D.TURN_TICKS
  for k, t in ipairs(game.towns) do
    local c, s = t.city, t.city.stat
    if s.fed < 1 then
      add(k, "coral", "People are going hungry", "Paint more farmland by a road, build a port, or join it to a town with food to spare.")
    elseif s.pop > 0 and s.grown < s.need and c.food < s.need * turn then
      add(k, "sun", "Eats more than it grows", "The stores will not last the turn. More farmland, or fewer hands in the works.")
    end
    if s.pop >= 10 and c.happy < 0.45 then
      add(k, "coral", "The people are angry", "Mood " .. math.floor(c.happy * 100 + 0.5) .. "%. Work, water, food and light taxes mend it; unrest follows if not.")
    end
    local dry = s.homes - s.coveredHomes
    if s.homes >= 4 and dry > 0 then
      add(k, dry * 2 > s.homes and "coral" or "sun", dry .. (dry == 1 and " home has no well" or " homes have no well"),
        "A home with no well in reach cannot grow. X, Well.", { map = 1, spot = homeOut(t, "water") })
    end
    if s.pop > 0 and s.pop >= s.cap and s.pendingCap == 0 and s.plotsRes == 0 then
      add(k, "sun", "Every bed is taken", "Settlers have nowhere to build. X, Housing, by a road.")
    end
    if s.workforce - s.employed >= 5 then
      add(k, "sun", (s.workforce - s.employed) .. " people have no work", "Paint farmland or works plots, or build something that needs staff.")
    end
    if s.short then
      add(k, "sun", "Workshops lack timber or ore", "A lumber camp needs woods near its plot, a mine needs rock. Convoys bring some from joined towns.")
    end
    for _, kind in ipairs(D.SERVICES_LIST) do
      local def = D.BUILD[kind]
      if def.uses and s.count[kind] > 0 and s.supply[kind] < 0.95 then
        add(k, "sun", "The " .. def.name:lower() .. " is short of " .. D.GOOD[def.uses[1]].name:lower(), "It works at half strength until the stores hold some.")
      end
    end
    if s.pop >= 60 and s.tended < 0.3 then
      add(k, "sun", "Few have a healer", "A healer tends " .. D.BUILD.healer.serves .. " people within " .. D.BUILD.healer.radius .. " tiles. X, Healer.",
        { map = 2, spot = homeOut(t, "care") })
    end
    if s.pop >= 40 and s.smoked >= 0.25 then
      add(k, "sun", "Homes stand in smoke", "Quarries, mines and workshops foul the air around them. Keep works plots away from housing.",
        { map = 5 })
    end
    if s.pop >= 80 and s.guarded < 0.5 then
      add(k, "sun", "Thieves are about", "A watch post guards " .. D.BUILD.watch.guards .. " people within " .. D.BUILD.watch.radius .. " tiles. X, Watch post.",
        { map = 4, spot = homeOut(t, "guard") })
    end
  end
  return out
end

-- How many alerts there are and how many cannot wait. Counted at most twice a second: the bars ask every frame.
local at, total, urgent = -1, 0, 0
function A.count(game)
  local now = love.timer.getTime()
  if now - at > 0.5 or now < at then
    at, total, urgent = now, 0, 0
    for _, a in ipairs(A.list(game)) do
      total = total + 1
      if a.color == "coral" then urgent = urgent + 1 end
    end
  end
  return total, urgent
end

return A
