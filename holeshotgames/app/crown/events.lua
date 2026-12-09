-- Things that happen to a town: droughts, fires, festivals and the rest. Each comes as a letter with two answers.
-- An event never destroys anything outright: it costs gold, stores or mood, or weighs on the town for a few turns.
local D = require("crown.data")

local E = {}

local floor, min, max = math.floor, math.min, math.max

E.FIRST_TURN = 5     -- nothing happens before this turn
E.REST = 3           -- turns of quiet after an event
E.CHANCE = 0.45      -- chance of one on a turn when one may come

-- Something that weighs on (or lifts) a town for a number of turns. fx uses the keys of crown.tech's NONE table.
function E.effect(town, name, turns, fx)
  town.effects[#town.effects + 1] = { name = name, turns = turns, fx = fx }
end

local function mood(town, by)
  town.city.happy = max(0.05, min(1, town.city.happy + by))
end

local function turnFood(town)
  return town.city.stat.need * D.TURN_TICKS
end

-- weight(town, game): how likely the event is in that town, 0 for never. Each option: label, note, optional
-- cost(town) in gold, and run(town, game).
E.LIST = {
  {
    id = "drought", name = "Drought",
    weight = function(t) return t.city.stat.farms > 0 and 1 or 0 end,
    lines = {
      "The rains have failed at %s. The fields are cracked and the streams run thin.",
      "A hot wind has blown over %s for a month. The crops stand yellow in the rows.",
      "No cloud has crossed %s since the sowing. The farmers ask what is to be done.",
    },
    options = {
      { label = "Buy grain abroad", cost = function(t) return 30 + floor(t.city.stat.pop * 0.4) end,
        note = "The fields still give 40% less for 2 turns, but a turn's food arrives now.",
        run = function(t)
          E.effect(t, "Drought", 2, { farm = -0.4 })
          t.city.food = min(max(t.city.stat.storage, t.city.food), t.city.food + turnFood(t))
        end },
      { label = "Ration the stores", note = "The fields give 40% less for 2 turns and the town's mood drops.",
        run = function(t)
          E.effect(t, "Drought", 2, { farm = -0.4 })
          mood(t, -0.06)
        end },
    },
  },
  {
    id = "flood", name = "Flood",
    weight = function(t) return t.city.food > 20 and 0.8 or 0 end,
    lines = {
      "The river at %s has left its banks. Water stands in the lower stores.",
      "Three days of rain have swollen every stream around %s.",
    },
    options = {
      { label = "Raise the banks", cost = function() return 50 end, note = "Men and timber hold the water back. Nothing is lost.",
        run = function() end },
      { label = "Let it pass", note = "A third of the stored food is spoiled and the fields give 20% less next turn.",
        run = function(t)
          t.city.food = t.city.food * 0.67
          E.effect(t, "Flooded fields", 1, { farm = -0.2 })
        end },
    },
  },
  {
    id = "fire", name = "Fire",
    weight = function(t) return t.city.stat.homes >= 4 and 0.8 * (1.6 - t.city.stat.safety) or 0 end,
    lines = {
      "Fire took a row of homes at %s in the night. No one died, but families stand in the road.",
      "A cooking fire spread through a street of %s before it was put out.",
    },
    options = {
      { label = "Rebuild at the crown's cost", cost = function(t) return 40 + t.city.stat.homes * 2 end,
        note = "The street is raised again and the town remembers it kindly.",
        run = function(t) mood(t, 0.04) end },
      { label = "Leave them to rebuild", note = "The mood drops and the town grows more slowly for 2 turns.",
        run = function(t)
          mood(t, -0.08)
          E.effect(t, "After the fire", 2, { growth = -0.02 })
        end },
    },
  },
  {
    id = "sickness", name = "Sickness",
    -- Wells in reach of every home, and what the nation knows of medicine, keep it away.
    weight = function(t, game)
      if t.city.stat.pop < 30 then return 0 end
      return max(0.1, 1.2 - t.city.stat.waterScore * 0.6 - game.capital.bonus.growth * 15) * (1 - 0.7 * t.city.stat.tended)
    end,
    lines = {
      "A fever is going from house to house at %s.",
      "The healers of %s report a coughing sickness in the crowded streets.",
    },
    options = {
      { label = "Close the gates", note = "Trade stops while it burns out: 30% less tax for 2 turns.",
        run = function(t) E.effect(t, "Gates closed", 2, { tax = -0.3 }) end },
      { label = "Carry on", note = "About one in twelve will leave or die, and the mood drops.",
        run = function(t)
          t.city.popAcc = t.city.popAcc - max(2, floor(t.city.stat.pop / 12))
          mood(t, -0.08)
        end },
    },
  },
  {
    id = "slump", name = "Hard Times",
    weight = function(t) return t.city.stat.pop >= 40 and 0.7 or 0 end,
    lines = {
      "Trade is slow at %s. Stalls stand empty and wages go unpaid.",
      "The merchants of %s say there is no coin about this season.",
    },
    options = {
      { label = "Ease the taxes", note = "40% less tax for 2 turns, and the town is grateful.",
        run = function(t)
          E.effect(t, "Taxes eased", 2, { tax = -0.4 })
          mood(t, 0.05)
        end },
      { label = "Hold firm", note = "20% less tax for 3 turns, and the mood drops.",
        run = function(t)
          E.effect(t, "Hard times", 3, { tax = -0.2 })
          mood(t, -0.05)
        end },
    },
  },
  {
    id = "scholar", name = "A Discovery",
    weight = function() return 0.8 end,
    lines = {
      "A traveller at %s claims to know a thing your scholars do not.",
      "A craftsman of %s has made something new and asks for your ear.",
    },
    options = {
      { label = "Fund the work", cost = function() return 40 end, note = "Your scholars gain 25 study.",
        run = function(_, game) game.realm.tech.points = game.realm.tech.points + 25 end },
      { label = "Hear them out", note = "Your scholars gain 8 study.",
        run = function(_, game) game.realm.tech.points = game.realm.tech.points + 8 end },
    },
  },
  {
    id = "settlers", name = "Newcomers",
    weight = function(t) return t.city.stat.cap > t.city.stat.pop and 0.8 or 0 end,
    lines = {
      "Families from beyond the border stand at the gate of %s and ask to stay.",
      "A band of settlers has come down the road to %s with all they own.",
    },
    options = {
      { label = "Welcome them", note = "Eight people move in where there are beds. Some grumble.",
        run = function(t)
          t.city.popAcc = t.city.popAcc + 8
          mood(t, -0.03)
        end },
      { label = "Send them on", note = "Nothing changes, and the town is quietly pleased.",
        run = function(t) mood(t, 0.02) end },
    },
  },
  {
    id = "unrest", name = "Unrest",
    weight = function(t)
      local s = t.city.stat
      -- An unhappy town is restless whoever guards it; an unguarded one can be restless though it is content.
      if s.pop < 20 then return 0 end
      return (t.city.happy < 0.45 and 2 or 0) + (s.pop >= 80 and s.safety < 0.6 and 0.8 or 0)
    end,
    lines = {
      "There is shouting in the market of %s, and stones have been thrown at the hall.",
      "The people of %s gather at night and speak against the crown.",
    },
    options = {
      { label = "Hold a feast", cost = function(t) return 30 + floor(t.city.stat.pop / 3) end, note = "Bread and song. The mood rises a good deal.",
        run = function(t) mood(t, 0.12) end },
      { label = "Send the watch", note = "The streets are quiet, but 20% less tax comes in next turn and the mood drops.",
        run = function(t)
          E.effect(t, "Under watch", 1, { tax = -0.2 })
          mood(t, -0.04)
        end },
    },
  },
  {
    id = "festival", name = "Festival",
    weight = function(t) return (t.city.stat.pop >= 20 and t.city.happy > 0.6) and 1 or 0 end,
    lines = {
      "The harvest was good at %s and the town wants a festival.",
      "The guilds of %s ask leave to hold a fair.",
    },
    options = {
      { label = "Pay for it", cost = function() return 30 end, note = "The mood rises and the town grows faster for 2 turns.",
        run = function(t)
          mood(t, 0.08)
          E.effect(t, "Festival", 2, { growth = 0.01 })
        end },
      { label = "A modest one", note = "The mood rises a little.",
        run = function(t) mood(t, 0.02) end },
    },
  },
  {
    id = "golden", name = "Golden Age",
    weight = function(t) return (t.city.stat.pop >= 60 and t.city.happy > 0.75) and 0.6 or 0 end,
    lines = {
      "Everything prospers at %s. The years will be remembered.",
      "Poets say %s has never been so fair or so busy.",
    },
    options = {
      { label = "Fill the treasury", note = "30% more tax for 3 turns.",
        run = function(t) E.effect(t, "Golden age", 3, { tax = 0.3 }) end },
      { label = "Endow the schools", note = "Your scholars gain 40 study.",
        run = function(_, game) game.realm.tech.points = game.realm.tech.points + 40 end },
    },
  },
}
E.BY = {}
for _, e in ipairs(E.LIST) do E.BY[e.id] = e end

-- Counts down what weighs on a town and drops what has run out.
function E.pass(town)
  for k = #town.effects, 1, -1 do
    local e = town.effects[k]
    e.turns = e.turns - 1
    if e.turns <= 0 then table.remove(town.effects, k) end
  end
end

-- Whether something happens this turn. Returns the event and the town, or nil. Uses the realm's dice.
function E.roll(game)
  local r = game.realm
  if r.turn < E.FIRST_TURN or r.turn - (r.lastEvent or 0) < E.REST then return nil end
  if r.rng:random() >= E.CHANCE then return nil end
  local picks, total = {}, 0
  for _, town in ipairs(game.towns) do
    for _, e in ipairs(E.LIST) do
      local w = e.weight(town, game) * (town.city.stat.pop + 5)
      if w > 0 then
        total = total + w
        picks[#picks + 1] = { e = e, town = town, upto = total }
      end
    end
  end
  if total <= 0 then return nil end
  local at = r.rng:random() * total
  for _, p in ipairs(picks) do
    if at < p.upto then
      r.lastEvent = r.turn
      return p.e, p.town, r.rng:random(#p.e.lines)
    end
  end
  return nil
end

return E
