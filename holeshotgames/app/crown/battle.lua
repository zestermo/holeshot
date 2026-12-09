-- The dice. Every fight in the game, the player's and the rivals', and the odds shown beforehand, runs through B.round.
local B = {}

local function desc(a, b)
  return a > b
end

-- One exchange. The attacker throws up to three dice and the defender up to two; the best are paired off, a tie
-- goes to the defender, and each pair costs the loser one strength.
-- mods: att is added to the attacker's best die, def to the defender's best, and the defender throws again up to
-- reroll dice that came up 1 or 2. Returns the attacker's and defender's losses, then the dice as they ended.
function B.round(rng, att, def, mods, a, d)
  a, d = a or {}, d or {}
  local na, nd = math.min(3, att), math.min(2, def)
  for k = #a, 1, -1 do a[k] = nil end
  for k = #d, 1, -1 do d[k] = nil end
  for k = 1, na do a[k] = rng:random(6) end
  local again = mods.reroll or 0
  for k = 1, nd do
    local v = rng:random(6)
    if v <= 2 and again > 0 then
      again = again - 1
      v = rng:random(6)
    end
    d[k] = v
  end
  table.sort(a, desc)
  table.sort(d, desc)
  if na > 0 then a[1] = math.max(1, math.min(6, a[1] + (mods.att or 0))) end
  if nd > 0 then d[1] = math.min(6, d[1] + (mods.def or 0)) end
  table.sort(a, desc)
  local lostA, lostD = 0, 0
  for k = 1, math.min(na, nd) do
    if a[k] > d[k] then lostD = lostD + 1 else lostA = lostA + 1 end
  end
  return lostA, lostD, a, d
end

-- Fights on until the defender is gone or the attacker is down to stop. Returns what each side has left.
function B.fight(rng, att, def, mods, stop)
  stop = stop or 0
  local a, d = {}, {}
  while def > 0 and att > stop do
    local lostA, lostD = B.round(rng, att, def, mods, a, d)
    att, def = att - lostA, def - lostD
  end
  return att, def
end

-- The chance that att beats def outright, found by playing the fight many times with the same rules.
local trial
function B.odds(att, def, mods)
  if att <= 0 then return 0 end
  if def <= 0 then return 1 end
  trial = trial or love.math.newRandomGenerator(7)
  trial:setSeed(att * 977 + def * 131 + (mods.att or 0) * 17 + (mods.def or 0) * 5 + (mods.reroll or 0))
  local wins, runs = 0, 240
  for _ = 1, runs do
    local _, left = B.fight(trial, att, def, mods, 0)
    if left == 0 then wins = wins + 1 end
  end
  return wins / runs
end

return B
