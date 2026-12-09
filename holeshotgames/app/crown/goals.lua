-- Milestones of a reign, and the four that count as victories. Earning one is recorded and announced; the game
-- always goes on afterwards.
local Realm = require("crown.realm")
local Tech = require("crown.tech")

local G = {}

local ME = Realm.ME

local function people(game)
  return game.capital.people or game.capital.stat.pop
end

local function lands(game)
  return #Realm.lands(game.realm, ME)
end

local function known(game)
  local n = 0
  for _ in pairs(game.realm.tech.done) do n = n + 1 end
  return n
end

local function standing(game, status)
  local r, n = game.realm, 0
  for j = 2, #r.nations do
    if r.nations[j].alive and r.dip[ME][j].status == status then n = n + 1 end
  end
  return n
end

local function partners(game)
  local r, n = game.realm, 0
  for j = 2, #r.nations do
    if r.nations[j].alive and r.dip[ME][j].trade >= 0 then n = n + 1 end
  end
  return n
end

local function every(game, list)
  for _, id in ipairs(list) do
    if not game.realm.tech.done[id] then return false end
  end
  return true
end

-- now(game) gives the count shown beside a milestone not yet earned; need is what it takes.
G.LIST = {
  { id = "pop50", name = "A Proper Town", text = "50 people live under your rule.", need = 50, now = people },
  { id = "pop150", name = "Thriving Realm", text = "150 people live under your rule.", need = 150, now = people },
  { id = "pop400", name = "A Great Nation", text = "400 people live under your rule.", need = 400, now = people },
  { id = "towns3", name = "Three Halls", text = "You rule three towns yourself.", need = 3, now = function(g) return #g.towns end },
  { id = "lands5", name = "Wider Borders", text = "Five lands fly your colours.", need = 5, now = lands },
  { id = "lands15", name = "World Power", text = "Fifteen lands fly your colours.", need = 15, now = lands },
  { id = "trade3", name = "Open Roads", text = "You trade with three nations at once.", need = 3, now = partners },
  { id = "allies2", name = "Friends at Court", text = "Two nations are your allies.", need = 2, now = function(g) return standing(g, "ally") end },
  { id = "lore12", name = "A Learned People", text = "Your scholars have made 12 discoveries.", need = 12, now = known },
  { id = "gold1000", name = "A Full Treasury", text = "The treasury holds 1,000 gold.", need = 1000, now = function(g) return math.floor(g.capital.gold) end },
  { id = "age6", name = "The Modern Age", text = "Your people have come through all six ages.", need = 6, now = function(g) return g.realm.tech.era end },
  -- The four victories.
  { id = "winArms", victory = "arms", name = "Conqueror", text = "Three lands in every five are yours.",
    need = function(g) return math.ceil(#g.realm.atlas.terr * 0.6) end, now = lands },
  { id = "winGold", victory = "gold", name = "Merchant Prince", text = "5,000 gold in the treasury, and trade with four nations.",
    need = 1, now = function(g) return (g.capital.gold >= 5000 and partners(g) >= 4) and 1 or 0 end },
  { id = "winLore", victory = "lore", name = "Age of Reason", text = "Your scholars know everything there is to know.",
    need = #Tech.LIST, now = known },
  { id = "winArts", victory = "arts", name = "Beloved Crown", text = "300 people, every town glad at heart, and the arts in full flower.",
    need = 1, now = function(g)
      if people(g) < 300 or not every(g, { "stories", "drama", "patronage", "press", "broadcast" }) then return 0 end
      for _, t in ipairs(g.towns) do
        if t.city.happy < 0.75 then return 0 end
      end
      return 1
    end },
}

function G.need(goal, game)
  return type(goal.need) == "function" and goal.need(game) or goal.need
end

-- Marks what has just been earned and returns those milestones, in list order.
function G.check(game)
  local got, earned = game.realm.goals, {}
  for _, goal in ipairs(G.LIST) do
    if not got[goal.id] and goal.now(game) >= G.need(goal, game) then
      got[goal.id] = true
      earned[#earned + 1] = goal
    end
  end
  return earned
end

return G
