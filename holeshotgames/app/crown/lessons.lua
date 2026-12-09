-- The advisor's lessons: nine things to do in the first turns, one at a time, each done by doing it.
local sfx = require("lib.sfx")

local L = {}

local function stat(g) return g.towns[1].city.stat end

L.STEPS = {
  -- A town begins with a stretch of road, so the first lesson counts from what was there when it began.
  { text = "X, Road: hold A and move away from the hall", done = function(g)
    local n = g.towns[1].world.roadCount
    g.lessonRoads = g.lessonRoads or n
    return n >= g.lessonRoads + 3
  end },
  { text = "X, Housing: paint plots beside the road", done = function(g) return stat(g).zonedRes + stat(g).homes >= 4 end },
  { text = "X, Farmland: paint fields beside the road", done = function(g) return stat(g).zonedFarm + stat(g).farms >= 4 end },
  { text = "R2 runs time. Or X, Finish turn", done = function(g) return g.capital.turn >= 2 end },
  { text = "X, Well: place it among the homes", done = function(g) return stat(g).count.well + stat(g).pending.well >= 1 end },
  { text = "Y shows who the well reaches", done = function(g) return g.overlay ~= nil end },
  { text = "X, Town ledger: taxes and mood. A turns pages", done = function(g) return g.modal ~= nil and g.modal.kind == "ledger" end },
  { text = "Select opens the world map", done = function(g) return g.screen == "world" end },
  { text = "X on the world map gives orders", done = function(g) return g.modal ~= nil and g.modal.title == "Orders" end },
}

-- Begins the lessons from the first.
function L.start(game)
  game.lesson, game.lessonRoads = 1, nil
end

-- The line for the slip under the top bar, or nil when no lesson is running.
function L.text(game)
  local s = game.lesson and L.STEPS[game.lesson]
  return s and ("Lesson " .. game.lesson .. " of " .. #L.STEPS .. ". " .. s.text) or nil
end

-- Called every frame. Moves past every lesson already done, with one word of praise for the lot.
function L.update(game)
  local s = game.lesson and L.STEPS[game.lesson]
  if not s or not s.done(game) then return end
  while s and s.done(game) do
    game.lesson = game.lesson + 1
    s = L.STEPS[game.lesson]
  end
  if s then
    sfx.play("pop", 1.2)
    game:say("Well done.")
  else
    sfx.play("win")
    game.lesson = nil
    game:say("The lessons are over. X, Alerts shows what needs you.")
  end
end

return L
