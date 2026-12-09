-- Momentum and the hot hand. Both live in the match's own table (m.mo and m.heat) so a saved match keeps them.
--
-- m.mo runs from -100 (all with the other side) to 100 (all with the coach's side) and drifts back to nothing
-- as plays go by. Past Mo.EDGE either way a side is "on a roll": its passes are a little straighter, its
-- tackles a little surer, and the home crowd gets behind it.
--
-- m.heat is a list of { id, n, ttl, mine }: a player's big plays in a row (n) and how many more snaps
-- the run lasts (ttl). With two or more he is redlining: quicker and better at his job until it runs out.
local Mo = { EDGE = 40, LAST = 8 }

local max, min = math.max, math.min

function Mo.start(m)
  m.mo, m.heat = m.mo or 0, m.heat or {}
end

-- 1 when the coach's side is on a roll, -1 when the other side is, else 0. edge: the mark to pass (Mo.EDGE).
function Mo.side(m, edge)
  edge = edge or Mo.EDGE
  return m.mo >= edge and 1 or (m.mo <= -edge and -1 or 0)
end

-- Moves the needle. Returns the side that has just got on a roll (1 or -1), or nil.
function Mo.swing(m, v)
  m.mo = max(-100, min(100, m.mo + v))
  local now = Mo.side(m)
  -- Said once for each run: a needle hovering at the mark does not announce itself every snap.
  if now == 0 then
    if math.abs(m.mo) < Mo.EDGE / 2 then m.said = nil end
  elseif now ~= m.said then
    m.said = now
    return now
  end
end

-- One snap goes by: the needle drifts back and every hot hand burns a little.
function Mo.play(m)
  m.mo = m.mo * 0.93
  for i = #m.heat, 1, -1 do
    local e = m.heat[i]
    e.ttl = e.ttl - 1
    if e.ttl <= 0 then table.remove(m.heat, i) end
  end
end

local function find(m, id)
  for i, e in ipairs(m.heat) do
    if e.id == id then return e, i end
  end
end

-- A big play by this player. Returns true when it is the one that sets him off.
function Mo.big(m, p, mine)
  if not p then return false end
  local e = find(m, p.id)
  if not e then
    e = { id = p.id, n = 0, mine = mine }
    m.heat[#m.heat + 1] = e
  end
  e.n, e.ttl = e.n + 1, Mo.LAST
  return e.n == 2
end

-- A bad play by this player puts his fire out.
function Mo.cold(m, p)
  if not p then return end
  local _, i = find(m, p.id)
  if i then table.remove(m.heat, i) end
end

-- The players who are redlining now, as a set of ids.
function Mo.hot(m)
  local set = {}
  for _, e in ipairs(m.heat) do
    if e.n >= 2 then set[e.id] = true end
  end
  return set
end

-- The id of one redlining player on that side (the hottest), or nil.
function Mo.star(m, mine)
  local best
  for _, e in ipairs(m.heat) do
    if e.n >= 2 and e.mine == mine and (not best or e.n > best.n) then best = e end
  end
  return best and best.id
end

return Mo
