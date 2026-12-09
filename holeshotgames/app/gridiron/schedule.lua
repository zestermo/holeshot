-- Builds a 17-week season in which all 32 teams play every week:
-- 6 games in the division, 4 against another division of the same conference, 4 against a division of the other
-- conference, 2 against the teams that finished in the same place in the two other divisions of the conference,
-- and 1 more against the other conference. rank[d] lists the four team ids of division d in the order they
-- finished the season before.
local Sch = {}

local INTRA = { { { 1, 2 }, { 3, 4 } }, { { 1, 3 }, { 2, 4 } }, { { 1, 4 }, { 2, 3 } } }
local ROUNDS = { { { 1, 2 }, { 3, 4 } }, { { 1, 3 }, { 2, 4 } }, { { 1, 4 }, { 2, 3 } } }

function Sch.build(rank, year, g)
  local weeks = {}
  local function week()
    local w = {}
    weeks[#weeks + 1] = w
    return w
  end
  local function game(w, h, a)
    w[#w + 1] = { h = h, a = a }
  end

  for pass = 1, 2 do
    for _, round in ipairs(ROUNDS) do
      local w = week()
      for d = 1, 8 do
        for _, m in ipairs(round) do
          local x, y = rank[d][m[1]], rank[d][m[2]]
          if pass == 1 then game(w, x, y) else game(w, y, x) end
        end
      end
    end
  end

  local pairing = INTRA[year % 3 + 1]
  for s = 0, 3 do
    local w = week()
    for conf = 0, 1 do
      for _, pr in ipairs(pairing) do
        local A, B = rank[conf * 4 + pr[1]], rank[conf * 4 + pr[2]]
        for i = 1, 4 do
          local x, y = A[i], B[(i - 1 + s) % 4 + 1]
          if s % 2 == 0 then game(w, x, y) else game(w, y, x) end
        end
      end
    end
  end

  for s = 0, 3 do
    local w = week()
    for d = 1, 4 do
      local A, B = rank[d], rank[5 + (d - 1 + year) % 4]
      for i = 1, 4 do
        local x, y = A[i], B[(i - 1 + s) % 4 + 1]
        if s % 2 == 0 then game(w, x, y) else game(w, y, x) end
      end
    end
  end

  local wx, wy = week(), week()
  for conf = 0, 1 do
    local p1, p2 = pairing[1], pairing[2]
    local A, B, C, D = rank[conf * 4 + p1[1]], rank[conf * 4 + p1[2]], rank[conf * 4 + p2[1]], rank[conf * 4 + p2[2]]
    for i = 1, 4 do
      game(wx, A[i], C[i])
      game(wx, B[i], D[i])
      game(wy, D[i], A[i])
      game(wy, C[i], B[i])
    end
  end

  local w = week()
  for d = 1, 4 do
    local A, B = rank[d], rank[5 + (d - 1 + year + 2) % 4]
    for i = 1, 4 do
      if year % 2 == 0 then game(w, A[i], B[i]) else game(w, B[i], A[i]) end
    end
  end

  for i = #weeks, 2, -1 do
    local j = g:random(i)
    weeks[i], weeks[j] = weeks[j], weeks[i]
  end
  return weeks
end

-- Returns nil when every team plays exactly once a week and 17 times in all, else what is wrong.
function Sch.check(weeks)
  local total, home = {}, {}
  for wi, w in ipairs(weeks) do
    local seen = {}
    for _, gm in ipairs(w) do
      if gm.h == gm.a or seen[gm.h] or seen[gm.a] then return "week " .. wi .. " uses a team twice" end
      seen[gm.h], seen[gm.a] = true, true
      total[gm.h], total[gm.a] = (total[gm.h] or 0) + 1, (total[gm.a] or 0) + 1
      home[gm.h] = (home[gm.h] or 0) + 1
    end
    if #w ~= 16 then return "week " .. wi .. " has " .. #w .. " games" end
  end
  for t = 1, 32 do
    if total[t] ~= 17 then return "team " .. t .. " plays " .. tostring(total[t]) end
    if home[t] < 8 or home[t] > 9 then return "team " .. t .. " has " .. home[t] .. " home games" end
  end
  return nil
end

return Sch
