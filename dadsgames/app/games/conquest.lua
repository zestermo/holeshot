local retro = require("lib.retro")
local fx = require("lib.fx")
local sfx = require("lib.sfx")
local save = require("lib.save")
local ui = require("lib.ui")
local app = require("lib.app")
local settings = require("settings")
local ambient = require("lib.ambient")
local sprites = require("lib.sprites")

local G = {
  title = settings.player:upper() .. "'S CONQUEST",
  subtitle = "A WAR FOR THE CONTINENT",
  music = "march",
  help = {
    "Take every territory to win. Each turn: reinforce, attack, fortify.",
    "REINFORCE: A adds an army, R adds five, L undoes. Holding a whole region earns bonus armies.",
    "ATTACK: A on a territory with 2+ armies, pick a neighbour, then A rolls once or Y keeps rolling. Ties go to the defender. X ends attacks.",
    "FORTIFY: move armies once between neighbouring lands you own, or X to end the turn.",
    "Taking land earns a crate; cash three with X. Cream lines mark regions, dots are sea routes. Saves at the start of each of your turns.",
  },
}

local MX, MY, MW, MH = 0, 12, 232, 216
local C = 4
local GW, GH = MW / C, MH / C
local NTERR, NREG = 24, 5
local CASH = { 4, 6, 8, 10, 12, 15, 20, 25, 30 }
local COLORS = { { "red", "wine" }, { "sky", "blue" }, { "lime", "green" }, { "sun", "gold" } }
local PERSONAS = { "aggressive", "balanced", "cautious" }
local RATIO = { aggressive = 0.9, balanced = 1.25, cautious = 1.7 }
local START_EXTRA = { [2] = 20, [3] = 16, [4] = 13 }
local PRE = { "ASH", "BRIGHT", "CROW", "DUN", "ELM", "FAIR", "GLEN", "HOLL", "IRON", "KING", "LARK", "MARSH", "NORTH", "OAK", "PINE", "RED", "STONE", "THORN", "WEST", "WOLF", "BRAM", "COLD", "DEER", "FERN", "MILL" }
local SUF = { "FORD", "WICK", "MOOR", "DALE", "HOLM", "GATE", "MERE", "TON", "FIELD", "BURY", "CREST", "HAVEN", "WOOD", "REACH", "STEAD" }
local REGION_NAMES = { "NORTHMARK", "EASTMARCH", "SUNREACH", "IRONHILLS", "GREENVALE", "FROSTLANDS", "DRYCOAST", "STORMCAPE" }
local L, M, R = 3, 5, 7
local PIPS = {
  { { M, M } },
  { { L, L }, { R, R } },
  { { L, L }, { M, M }, { R, R } },
  { { L, L }, { R, L }, { L, R }, { R, R } },
  { { L, L }, { R, L }, { M, M }, { L, R }, { R, R } },
  { { L, L }, { R, L }, { L, M }, { R, M }, { L, R }, { R, R } },
}
local DIRV = { up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } }

local stats
local gen, faceQ, crateQ

local function shuffle(list, rng)
  for i = #list, 2, -1 do
    local j = rng and rng:random(1, i) or love.math.random(1, i)
    list[i], list[j] = list[j], list[i]
  end
  return list
end

local function neighbours4(c)
  local gx, gy = c % GW, math.floor(c / GW)
  return { gx > 0 and c - 1, gx < GW - 1 and c + 1, gy > 0 and c - GW, gy < GH - 1 and c + GW }
end

-- Everything here draws from rng (never love.math.random) so a saved seed rebuilds the same map.
local function tryGenerate(seed)
  local rng = love.math.newRandomGenerator(seed)
  local ox, oy = rng:random() * 1000, rng:random() * 1000
  local landCells = {}
  for gy = 0, GH - 1 do
    for gx = 0, GW - 1 do
      local nx, ny = (gx - GW / 2) / (GW / 2), (gy - GH / 2) / (GH / 2)
      local d = math.sqrt(nx * nx + ny * ny)
      local v = love.math.noise(gx * 0.09 + ox, gy * 0.09 + oy) * 0.6 + (1 - d) * 0.9
      if v > 0.55 and gx > 0 and gy > 0 and gx < GW - 1 and gy < GH - 1 then landCells[#landCells + 1] = gy * GW + gx end
    end
  end
  local frac = #landCells / (GW * GH)
  if frac < 0.35 or frac > 0.75 then return nil end

  local seeds, tries = {}, 0
  while #seeds < NTERR and tries < 5000 do
    tries = tries + 1
    local idx = landCells[rng:random(1, #landCells)]
    local gx, gy = idx % GW, math.floor(idx / GW)
    local ok = true
    for _, s in ipairs(seeds) do
      if (s.x - gx) ^ 2 + (s.y - gy) ^ 2 < 36 then
        ok = false
        break
      end
    end
    if ok then seeds[#seeds + 1] = { x = gx, y = gy } end
  end
  if #seeds < NTERR then return nil end

  local cellT, members = {}, {}
  for i = 1, NTERR do members[i] = {} end
  for _, idx in ipairs(landCells) do
    local gx, gy = idx % GW, math.floor(idx / GW)
    local best, bd = nil, math.huge
    for i, s in ipairs(seeds) do
      local d = math.sqrt((s.x - gx) ^ 2 + (s.y - gy) ^ 2) + love.math.noise(gx * 0.25 + i * 13.7, gy * 0.25 + oy) * 2.5
      if d < bd then best, bd = i, d end
    end
    cellT[idx] = best
    table.insert(members[best], idx)
  end

  for t = 1, NTERR do
    local seen, bestComp = {}, {}
    for _, start in ipairs(members[t]) do
      if not seen[start] then
        local comp, stack = {}, { start }
        seen[start] = true
        while #stack > 0 do
          local c = table.remove(stack)
          comp[#comp + 1] = c
          for _, n in ipairs(neighbours4(c)) do
            if n and not seen[n] and cellT[n] == t then
              seen[n] = true
              stack[#stack + 1] = n
            end
          end
        end
        if #comp > #bestComp then bestComp = comp end
      end
    end
    for _, c in ipairs(members[t]) do cellT[c] = nil end
    for _, c in ipairs(bestComp) do cellT[c] = t end
    members[t] = bestComp
    if #bestComp < 18 then return nil end
  end

  local terr = {}
  for t = 1, NTERR do
    local sx, sy = 0, 0
    for _, c in ipairs(members[t]) do sx, sy = sx + c % GW, sy + math.floor(c / GW) end
    local cx, cy = sx / #members[t], sy / #members[t]
    local anchor, ad = nil, math.huge
    for _, c in ipairs(members[t]) do
      local d = (c % GW - cx) ^ 2 + (math.floor(c / GW) - cy) ^ 2
      if d < ad then anchor, ad = c, d end
    end
    terr[t] = {
      id = t, cells = members[t], nb = {}, nbSet = {}, owner = 0, armies = 0,
      ax = MX + (anchor % GW) * C + 2, ay = MY + math.floor(anchor / GW) * C + 2,
    }
  end

  local function link(a, b)
    if a == b or terr[a].nbSet[b] then return end
    terr[a].nbSet[b], terr[b].nbSet[a] = true, true
    table.insert(terr[a].nb, b)
    table.insert(terr[b].nb, a)
  end
  for _, c in ipairs(landCells) do
    local t = cellT[c]
    if t then
      local gx, gy = c % GW, math.floor(c / GW)
      if gx < GW - 1 and cellT[c + 1] and cellT[c + 1] ~= t then link(t, cellT[c + 1]) end
      if gy < GH - 1 and cellT[c + GW] and cellT[c + GW] ~= t then link(t, cellT[c + GW]) end
    end
  end

  local lanes = {}
  while true do
    local inside, stack = { [1] = true }, { 1 }
    while #stack > 0 do
      local t = table.remove(stack)
      for _, n in ipairs(terr[t].nb) do
        if not inside[n] then
          inside[n] = true
          stack[#stack + 1] = n
        end
      end
    end
    local ba, bb, bd = nil, nil, math.huge
    for a = 1, NTERR do
      if inside[a] then
        for b = 1, NTERR do
          if not inside[b] then
            local d = (terr[a].ax - terr[b].ax) ^ 2 + (terr[a].ay - terr[b].ay) ^ 2
            if d < bd then ba, bb, bd = a, b, d end
          end
        end
      end
    end
    if not ba then break end
    link(ba, bb)
    lanes[#lanes + 1] = { ba, bb }
  end

  local rseeds = { rng:random(1, NTERR) }
  while #rseeds < NREG do
    local best, bd = nil, -1
    for t = 1, NTERR do
      local md = math.huge
      for _, s in ipairs(rseeds) do md = math.min(md, (terr[t].ax - terr[s].ax) ^ 2 + (terr[t].ay - terr[s].ay) ^ 2) end
      if md > bd then best, bd = t, md end
    end
    rseeds[#rseeds + 1] = best
  end
  for r, s in ipairs(rseeds) do terr[s].region = r end
  local assigned = NREG
  while assigned < NTERR do
    local grew = false
    for r = 1, NREG do
      local s = terr[rseeds[r]]
      local pick, pd = nil, math.huge
      for t = 1, NTERR do
        if terr[t].region == r then
          for _, n in ipairs(terr[t].nb) do
            if not terr[n].region then
              local d = (terr[n].ax - s.ax) ^ 2 + (terr[n].ay - s.ay) ^ 2
              if d < pd then pick, pd = n, d end
            end
          end
        end
      end
      if pick then
        terr[pick].region = r
        assigned = assigned + 1
        grew = true
      end
    end
    assert(grew, "Region growth stalled")
  end

  local names = {}
  for i, n in ipairs(REGION_NAMES) do names[i] = n end
  shuffle(names, rng)
  local regions = {}
  for r = 1, NREG do regions[r] = { name = names[r], members = {} } end
  for t = 1, NTERR do table.insert(regions[terr[t].region].members, t) end
  for r = 1, NREG do regions[r].bonus = math.max(1, math.floor(#regions[r].members * 0.6)) end

  local used = {}
  for t = 1, NTERR do
    local name
    repeat name = PRE[rng:random(1, #PRE)] .. SUF[rng:random(1, #SUF)] until not used[name]
    used[name] = true
    terr[t].name = name
  end

  return { seed = seed, cellT = cellT, terr = terr, regions = regions, lanes = lanes }
end

local function generateMap(seed)
  for attempt = 0, 60 do
    local m = tryGenerate(seed + attempt * 7919)
    if m then return m end
  end
  error("Couldn't generate a map from seed " .. seed)
end

local function renderMap(map, players, canvas)
  love.graphics.setCanvas(canvas)
  love.graphics.clear(retro.pal.navy)
  retro.dither(0, 0, MW, MH, "blue", 0.35)
  local cellT, terr = map.cellT, map.terr
  for gy = 0, GH - 1 do
    for gx = 0, GW - 1 do
      local c = gy * GW + gx
      local t = cellT[c]
      local x, y = gx * C, gy * C
      if not t then
        if (gx > 0 and cellT[c - 1]) or (gx < GW - 1 and cellT[c + 1]) or (gy > 0 and cellT[c - GW]) or (gy < GH - 1 and cellT[c + GW]) then
          retro.rect(x, y, C, C, "blue")
          retro.dither(x, y, C, C, "ice", 0.35)
        end
      else
        local T = terr[t]
        local P = players[T.owner]
        retro.rect(x, y, C, C, P.color)
        retro.dither(x, y, C, C, P.dark, 0.3)
        local r = gx < GW - 1 and cellT[c + 1]
        if r and r ~= t then retro.rect(x + C - 1, y, 1, C, terr[r].region ~= T.region and "cream" or P.dark) end
        local b = gy < GH - 1 and cellT[c + GW]
        if b and b ~= t then retro.rect(x, y + C - 1, C, 1, terr[b].region ~= T.region and "cream" or P.dark) end
        if not b then retro.rect(x, y + C - 1, C, 1, "black", 0.6) end
      end
    end
  end
  for _, l in ipairs(map.lanes) do
    local a, b = terr[l[1]], terr[l[2]]
    local x1, y1, x2, y2 = a.ax - MX, a.ay - MY, b.ax - MX, b.ay - MY
    local len = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
    for s = 0, len, 4 do
      local k = s / len
      retro.rect(x1 + (x2 - x1) * k, y1 + (y2 - y1) * k, 2, 1, "ice")
    end
  end
  love.graphics.setCanvas()
end

local function buildPlayers(names)
  local list = {}
  for i, name in ipairs(names) do
    list[i] = {
      name = name:upper(), human = i == 1, color = COLORS[i][1], dark = COLORS[i][2],
      persona = i > 1 and PERSONAS[i - 1] or nil, alive = true, crates = 0,
    }
  end
  return list
end

local function owned(p)
  local n = 0
  for _, t in ipairs(G.map.terr) do
    if t.owner == p then n = n + 1 end
  end
  return n
end

local function armiesOf(p)
  local n = 0
  for _, t in ipairs(G.map.terr) do
    if t.owner == p then n = n + t.armies end
  end
  return n
end

local function enemyNb(t)
  local list = {}
  for _, j in ipairs(t.nb) do
    if G.map.terr[j].owner ~= t.owner then list[#list + 1] = G.map.terr[j] end
  end
  return list
end

local function ownNb(t)
  local list = {}
  for _, j in ipairs(t.nb) do
    if G.map.terr[j].owner == t.owner then list[#list + 1] = G.map.terr[j] end
  end
  return list
end

local function regionHeld(p, r)
  local n = 0
  for _, id in ipairs(G.map.regions[r].members) do
    if G.map.terr[id].owner == p then n = n + 1 end
  end
  return n
end

local function reinforcements(p)
  local n = math.max(3, math.floor(owned(p) / 3))
  for r, reg in ipairs(G.map.regions) do
    if regionHeld(p, r) == #reg.members then n = n + reg.bonus end
  end
  return n
end

local function cashValue()
  return CASH[math.min(G.cashCount + 1, #CASH)]
end

local function cash(p)
  local P = G.players[p]
  assert(P.crates >= 3, "Not enough crates to cash")
  P.crates = P.crates - 3
  local v = cashValue()
  G.cashCount = G.cashCount + 1
  return v
end

local function banner(text)
  G.banner = { text = text, t = 0 }
end

local function saveGame()
  local s = { active = true, seed = G.map.seed, names = {}, owners = {}, armies = {}, alive = {}, crates = {}, cashCount = G.cashCount, round = G.round }
  for i, P in ipairs(G.players) do
    s.names[i], s.alive[i], s.crates[i] = P.name, P.alive, P.crates
  end
  for i, t in ipairs(G.map.terr) do s.owners[i], s.armies[i] = t.owner, t.armies end
  save.store("conquest_game", s)
end

local function finishGame(win)
  G.finished = true
  save.remove("conquest_game")
  if win then
    stats.wins = stats.wins + 1
    if not stats.fastest or G.round < stats.fastest then stats.fastest = G.round end
  end
  save.store("conquest", stats)
  app.gameOver({
    title = win and "VICTORY!" or "DEFEATED",
    win = win,
    lines = {
      "ROUNDS " .. G.round,
      "WINS " .. stats.wins .. " OF " .. stats.games,
      win and ("FASTEST " .. stats.fastest .. " ROUNDS") or ("BY " .. G.lastConqueror),
    },
  })
end

local function conquer(src, dst)
  local prev = dst.owner
  dst.owner, dst.armies = src.owner, 0
  G.conquered = true
  G.dirty = true
  G.lastConqueror = G.players[src.owner].name
  fx.burst(dst.ax, dst.ay, G.players[src.owner].color, 18, 70)
  sfx.play("clear")
  if owned(prev) == 0 then
    local P = G.players[prev]
    P.alive = false
    G.players[src.owner].crates = G.players[src.owner].crates + P.crates
    P.crates = 0
    banner(P.name .. " FALLS")
    if P.human then return finishGame(false) end
  end
  if owned(src.owner) == #G.map.terr then return finishGame(src.owner == 1) end
end

local function roll(src, dst)
  local an, dn = math.min(3, src.armies - 1), math.min(2, dst.armies)
  local a, d = {}, {}
  for i = 1, an do a[i] = love.math.random(1, 6) end
  for i = 1, dn do d[i] = love.math.random(1, 6) end
  table.sort(a, function(x, y) return x > y end)
  table.sort(d, function(x, y) return x > y end)
  local al, dl = 0, 0
  for i = 1, math.min(an, dn) do
    if a[i] > d[i] then dl = dl + 1 else al = al + 1 end
  end
  src.armies, dst.armies = src.armies - al, dst.armies - dl
  G.battle = { a = a, d = d, t = 0, atk = src.owner, def = dst.owner }
  G.lastDice = an
  sfx.play("dice")
  if al > 0 then fx.popup("-" .. al, src.ax, src.ay - 8, "red") end
  if dl > 0 then
    fx.popup("-" .. dl, dst.ax, dst.ay - 8, "red")
    sfx.play("hit")
  end
  if dst.armies == 0 then
    conquer(src, dst)
    return true
  end
  return false
end

local function wait(s)
  coroutine.yield(s)
end

local function aiReinforce(p)
  local P = G.players[p]
  local n = reinforcements(p)
  if P.crates >= 3 then n = n + cash(p) end
  local best, bs, threat, ts
  for _, t in ipairs(G.map.terr) do
    if t.owner == p then
      local enemies = enemyNb(t)
      local around = 0
      for _, e in ipairs(enemies) do
        around = around + e.armies
        local s = (t.armies - e.armies) + regionHeld(p, e.region) / #G.map.regions[e.region].members * 6 + (e.armies == 1 and 2 or 0)
        if not bs or s > bs then best, bs = t, s end
      end
      if #enemies > 0 and (not ts or around - t.armies > ts) then threat, ts = t, around - t.armies end
    end
  end
  assert(best and threat, "AI has no border territory")
  local onBest = P.persona == "aggressive" and n or P.persona == "cautious" and 0 or math.ceil(n * 0.6)
  best.armies = best.armies + onBest
  threat.armies = threat.armies + (n - onBest)
  if onBest > 0 then fx.popup("+" .. onBest, best.ax, best.ay - 8, "lime") end
  if n - onBest > 0 then fx.popup("+" .. (n - onBest), threat.ax, threat.ay - 8, "lime") end
  G.log = P.name .. " MUSTERS " .. n .. " ARMIES"
  sfx.play("place")
  wait(0.8)
end

local function aiAttack(p)
  local P = G.players[p]
  local ratio = RATIO[P.persona]
  for _ = 1, 30 do
    local src, dst, bs
    for _, t in ipairs(G.map.terr) do
      if t.owner == p and t.armies >= 2 then
        for _, e in ipairs(enemyNb(t)) do
          if t.armies - 1 >= e.armies * ratio then
            local s = (t.armies - e.armies) + regionHeld(p, e.region) / #G.map.regions[e.region].members * 5 + (G.players[e.owner].human and 1 or 0)
            if not bs or s > bs then src, dst, bs = t, e, s end
          end
        end
      end
    end
    if not src then return end
    G.aiArrow = { src, dst }
    G.log = P.name .. " ATTACKS " .. dst.name
    wait(0.5)
    while true do
      local won = roll(src, dst)
      wait(0.35)
      if G.finished then return end
      if won then
        local n = #enemyNb(src) > 0 and math.max(G.lastDice, math.floor((src.armies - 1) / 2)) or src.armies - 1
        dst.armies, src.armies = n, src.armies - n
        G.log = P.name .. " TAKES " .. dst.name
        break
      end
      if src.armies < 2 or src.armies - 1 < dst.armies * 0.7 then break end
    end
    G.aiArrow = nil
  end
end

local function aiFortify(p)
  local dist, queue = {}, {}
  for _, t in ipairs(G.map.terr) do
    if t.owner == p and #enemyNb(t) > 0 then
      dist[t.id] = 0
      queue[#queue + 1] = t
    end
  end
  local qi = 1
  while qi <= #queue do
    local t = queue[qi]
    qi = qi + 1
    for _, n in ipairs(ownNb(t)) do
      if not dist[n.id] then
        dist[n.id] = dist[t.id] + 1
        queue[#queue + 1] = n
      end
    end
  end
  local src
  for _, t in ipairs(G.map.terr) do
    if t.owner == p and dist[t.id] and dist[t.id] > 0 and t.armies > 1 and (not src or t.armies > src.armies) then src = t end
  end
  if not src then return end
  for _, n in ipairs(ownNb(src)) do
    if dist[n.id] == dist[src.id] - 1 then
      local k = src.armies - 1
      n.armies, src.armies = n.armies + k, 1
      G.aiArrow = { src, n }
      G.log = G.players[p].name .. " MOVES " .. k .. " TO " .. n.name
      sfx.play("drum")
      wait(0.6)
      G.aiArrow = nil
      return
    end
  end
end

local function aiTurn(p)
  aiReinforce(p)
  aiAttack(p)
  if G.finished then return end
  G.aiArrow = nil
  aiFortify(p)
end

local function beginHumanTurn()
  saveGame()
  G.phase = "reinforce"
  G.src, G.fsrc, G.moveCtx, G.undo = nil, nil, nil, {}
  G.toPlace = reinforcements(1)
  if G.players[1].crates >= 5 then
    local v = cash(1)
    G.toPlace = G.toPlace + v
    fx.popup("CRATES CASHED +" .. v, MX + MW / 2, MY + 80, "sun")
  end
  banner("YOUR TURN")
  sfx.play("select")
end

local endTurn

local function nextTurn()
  repeat
    G.turn = G.turn % #G.players + 1
    if G.turn == 1 then G.round = G.round + 1 end
  until G.players[G.turn].alive
  G.conquered = false
  G.src, G.fsrc, G.moveCtx = nil, nil, nil
  if G.turn == 1 then return beginHumanTurn() end
  local p = G.turn
  G.phase = "ai"
  G.log = G.players[p].name .. " IS PLANNING"
  banner(G.players[p].name .. "'S TURN")
  G.aiCo = coroutine.create(function() aiTurn(p) end)
  G.aiWait = 1.0
end

endTurn = function()
  local P = G.players[G.turn]
  if G.conquered and P.crates < 5 then
    P.crates = P.crates + 1
    if P.human then fx.popup("SUPPLY CRATE!", MX + MW / 2, MY + 90, "sun") end
  end
  nextTurn()
end

local function deal()
  local ids = {}
  for i = 1, #G.map.terr do ids[i] = i end
  shuffle(ids)
  for k, id in ipairs(ids) do
    local t = G.map.terr[id]
    t.owner, t.armies = (k - 1) % #G.players + 1, 1
  end
  for p = 1, #G.players do
    local mine = {}
    for _, t in ipairs(G.map.terr) do
      if t.owner == p then mine[#mine + 1] = t end
    end
    for _ = 1, START_EXTRA[#G.players] do
      local t = mine[love.math.random(1, #mine)]
      t.armies = t.armies + 1
    end
  end
end

local function candidates()
  if G.phase == "attack" and G.src then return enemyNb(G.src) end
  if G.phase == "fortify" and G.fsrc then return ownNb(G.fsrc) end
  return G.map.terr
end

local function moveCursor(dir)
  local cur = G.map.terr[G.cursor]
  local dx, dy = DIRV[dir][1], DIRV[dir][2]
  local best, bs
  for _, c in ipairs(candidates()) do
    if c ~= cur then
      local vx, vy = c.ax - cur.ax, c.ay - cur.ay
      local along = vx * dx + vy * dy
      if along > 0 then
        local s = along + math.abs(vx * dy - vy * dx) * 2
        if not bs or s < bs then best, bs = c, s end
      end
    end
  end
  if best then
    G.cursor = best.id
    sfx.play("move")
  end
end

local function snapCursor(list, from)
  local best, bd
  for _, c in ipairs(list) do
    local d = (c.ax - from.ax) ^ 2 + (c.ay - from.ay) ^ 2
    if not bd or d < bd then best, bd = c, d end
  end
  G.cursor = best.id
end

local function afterRoll(won, dst)
  if G.finished then return end
  local src = G.src
  if won then
    G.moveCtx = { kind = "conquer", src = src, dst = dst, min = G.lastDice, max = src.armies - 1, n = src.armies - 1 }
  elseif src.armies < 2 then
    G.cursor, G.src = src.id, nil
  end
end

local function moveAction(a)
  local m = G.moveCtx
  if a == "left" or a == "down" then
    m.n = math.max(m.min, m.n - (a == "down" and 5 or 1))
    sfx.play("move")
  elseif a == "right" or a == "up" then
    m.n = math.min(m.max, m.n + (a == "up" and 5 or 1))
    sfx.play("move")
  elseif a == "a" then
    m.src.armies, m.dst.armies = m.src.armies - m.n, m.dst.armies + m.n
    G.moveCtx = nil
    sfx.play("place")
    if m.kind == "conquer" then
      G.cursor, G.src = m.dst.id, nil
    else
      G.fsrc = nil
      endTurn()
    end
  elseif a == "b" and m.kind == "fortify" then
    G.moveCtx = nil
    sfx.play("back")
  end
end

local function reinforceAction(a, t)
  if a == "a" or a == "r" then
    if t.owner ~= 1 then return sfx.play("error") end
    local k = math.min(G.toPlace, a == "r" and 5 or 1)
    t.armies, G.toPlace = t.armies + k, G.toPlace - k
    G.undo[#G.undo + 1] = { t, k }
    sfx.play("place")
    fx.popup("+" .. k, t.ax, t.ay - 8, "lime")
    if G.toPlace == 0 then
      G.phase = "attack"
      banner("ATTACK!")
    end
  elseif a == "l" then
    local u = table.remove(G.undo)
    if not u then return sfx.play("error") end
    u[1].armies, G.toPlace = u[1].armies - u[2], G.toPlace + u[2]
    sfx.play("back")
  elseif a == "x" then
    if G.players[1].crates < 3 then return sfx.play("error") end
    local v = cash(1)
    G.toPlace = G.toPlace + v
    fx.popup("CRATES +" .. v, MX + MW / 2, MY + 90, "sun", 2)
    sfx.play("clear")
  end
end

local function attackAction(a, t)
  if a == "a" then
    if not G.src then
      if t.owner ~= 1 or t.armies < 2 or #enemyNb(t) == 0 then return sfx.play("error") end
      G.src = t
      sfx.play("select")
      snapCursor(enemyNb(t), t)
    else
      afterRoll(roll(G.src, t), t)
    end
  elseif a == "y" and G.src then
    local won
    repeat won = roll(G.src, t) until won or G.src.armies < 2
    afterRoll(won, t)
  elseif a == "b" and G.src then
    G.cursor, G.src = G.src.id, nil
    sfx.play("back")
  elseif a == "x" and not G.src then
    G.phase, G.fsrc = "fortify", nil
    banner("FORTIFY")
    sfx.play("select")
  end
end

local function fortifyAction(a, t)
  if a == "a" then
    if not G.fsrc then
      if t.owner ~= 1 or t.armies < 2 or #ownNb(t) == 0 then return sfx.play("error") end
      G.fsrc = t
      sfx.play("select")
      snapCursor(ownNb(t), t)
    else
      G.moveCtx = { kind = "fortify", src = G.fsrc, dst = t, min = 1, max = G.fsrc.armies - 1, n = G.fsrc.armies - 1 }
    end
  elseif a == "b" and G.fsrc then
    G.cursor, G.fsrc = G.fsrc.id, nil
    sfx.play("back")
  elseif a == "x" and not G.fsrc then
    sfx.play("select")
    endTurn()
  end
end

function G:load()
  gen = sprites.sheet("generals")
  local m = gen.meta
  faceQ = {}
  for i = 1, 4 do faceQ[i] = sprites.quad(gen, (i - 1) * m.size, 0, m.size, m.size) end
  crateQ = sprites.quad(gen, m.crate.x, 0, m.crate.size, m.crate.size)
  stats = save.load("conquest")
  if not stats.games then stats = { games = 0, wins = 0 } end
  self.canvas = love.graphics.newCanvas(MW, MH)
  self.titleCanvas = love.graphics.newCanvas(MW, MH)
  local m = generateMap(1987)
  for _, t in ipairs(m.terr) do t.owner = love.math.random(1, 4) end
  renderMap(m, buildPlayers({ "A", "B", "C", "D" }), self.titleCanvas)
end

function G:canContinue()
  return save.load("conquest_game").active == true
end

function G:start(resume)
  self.finished, self.aiCo, self.aiArrow, self.banner, self.battle = false, nil, nil, nil, nil
  self.src, self.fsrc, self.moveCtx, self.log, self.fast, self.dirty = nil, nil, nil, "", false, false
  if resume then
    local s = save.load("conquest_game")
    assert(s.active, "No campaign to continue")
    self.map = assert(tryGenerate(s.seed), "Saved map could not be rebuilt")
    self.players = buildPlayers(s.names)
    for i, P in ipairs(self.players) do P.alive, P.crates = s.alive[i], s.crates[i] end
    for i, t in ipairs(self.map.terr) do t.owner, t.armies = s.owners[i], s.armies[i] end
    self.cashCount, self.round = s.cashCount, s.round
  else
    assert(#settings.rivals >= 1 and #settings.rivals <= 3, "settings.rivals needs 1 to 3 names")
    local names = { settings.player }
    for _, r in ipairs(settings.rivals) do names[#names + 1] = r end
    self.map = generateMap(love.math.random(1, 1000000))
    self.players = buildPlayers(names)
    deal()
    self.cashCount, self.round = 0, 1
    stats.games = stats.games + 1
    save.store("conquest", stats)
  end
  renderMap(self.map, self.players, self.canvas)
  self.turn = 1
  for _, t in ipairs(self.map.terr) do
    if t.owner == 1 then
      self.cursor = t.id
      break
    end
  end
  beginHumanTurn()
end

function G:update(dt)
  if self.dirty then
    renderMap(self.map, self.players, self.canvas)
    self.dirty = false
  end
  if self.banner then
    self.banner.t = self.banner.t + dt
    if self.banner.t > 1.3 then self.banner = nil end
  end
  if self.battle then self.battle.t = self.battle.t + dt end
  if self.aiCo then
    self.aiWait = self.aiWait - dt * (self.fast and 4 or 1)
    if self.aiWait <= 0 then
      local co = self.aiCo
      local ok, w = coroutine.resume(co)
      if not ok then error(debug.traceback(co, w)) end
      if self.finished then return end
      if coroutine.status(co) == "dead" then
        self.aiCo = nil
        endTurn()
      else
        self.aiWait = w
      end
    end
  end
end

function G:action(a)
  if self.finished then return end
  if self.phase == "ai" then
    if a == "a" then
      self.fast = not self.fast
      sfx.play("select")
    end
    return
  end
  if self.moveCtx then return moveAction(a) end
  if DIRV[a] then return moveCursor(a) end
  local t = self.map.terr[self.cursor]
  if self.phase == "reinforce" then
    reinforceAction(a, t)
  elseif self.phase == "attack" then
    attackAction(a, t)
  elseif self.phase == "fortify" then
    fortifyAction(a, t)
  end
end

local function shade(t, c, a)
  for _, cell in ipairs(t.cells) do
    retro.rect(MX + (cell % GW) * C, MY + math.floor(cell / GW) * C, C, C, c, a)
  end
end

local function badge(t, hot)
  local P = G.players[t.owner]
  local s = tostring(t.armies)
  local w = #s * 6 + 3
  local x, y = math.floor(t.ax - w / 2), t.ay - 4
  retro.rect(x - 1, y - 1, w + 2, 11, hot and "white" or "black")
  retro.rect(x, y, w, 9, P.dark)
  retro.text(s, x + 2, y + 1, { c = "white" })
end

-- Seat 1 is always the player; rivals take the fox, bear and owl in order whatever they're named.
local function portrait(i, x, y)
  local P = G.players[i]
  local s = gen.meta.size
  retro.rect(x, y, s, s, P.alive and P.color or "slate")
  retro.rect(x, y + s - 6, s, 6, P.alive and P.dark or "steel")
  sprites.draw(gen, faceQ[i], x, y, P.alive and 1 or 0.45)
end

local function drawDie(x, y, v, fill)
  retro.rect(x, y, 12, 12, "black")
  retro.rect(x + 1, y + 1, 10, 10, fill)
  for _, p in ipairs(PIPS[v]) do retro.rect(x + p[1], y + p[2], 2, 2, "black") end
end

local function instructions()
  if G.phase == "ai" then return { G.fast and "FAST MODE" or "", G.fast and "A: SLOW DOWN" or "A: SPEED UP" } end
  if G.moveCtx then return { "< > CHANGE", "^ ~ BY FIVE", "A: CONFIRM" } end
  if G.phase == "reinforce" then
    return { "PLACE " .. G.toPlace, "ARMIES ON", "YOUR LAND", G.players[1].crates >= 3 and ("X: CASH +" .. cashValue()) or "" }
  end
  if G.phase == "attack" then
    if G.src then return { "PICK TARGET", "A: ROLL ONCE", "Y: BLITZ" } end
    return { "PICK WHERE", "TO ATTACK", "FROM" }
  end
  if G.fsrc then return { "PICK WHERE", "TO MOVE THEM" } end
  return { "MOVE ARMIES", "ONCE, OR", "X: END TURN" }
end

local function hints()
  if G.moveCtx then
    local h = { { "<>", "AMOUNT" }, { "A", "MOVE" } }
    if G.moveCtx.kind == "fortify" then h[3] = { "B", "BACK" } end
    return h
  end
  if G.phase == "reinforce" then
    local h = { { "A", "+1" }, { "R", "+5" }, { "L", "UNDO" } }
    if G.players[1].crates >= 3 then h[4] = { "X", "CASH CRATES" } end
    return h
  end
  if G.phase == "attack" then
    if G.src then return { { "A", "ROLL" }, { "Y", "BLITZ" }, { "B", "CANCEL" } } end
    return { { "A", "ATTACK FROM" }, { "X", "END ATTACKS" } }
  end
  if G.fsrc then return { { "A", "MOVE TO" }, { "B", "CANCEL" } } end
  return { { "A", "MOVE FROM" }, { "X", "END TURN" } }
end

local PHASE_NAMES = { reinforce = "REINFORCE", attack = "ATTACK", fortify = "FORTIFY", ai = "MARCHING" }

local function drawPanel()
  local terr = G.map.terr
  local px = 234
  retro.panel(px - 1, 12, retro.W - px + 1, 216, "dark")
  local t = terr[G.cursor]
  local O = G.players[t.owner]
  local reg = G.map.regions[t.region]
  retro.text(t.name, px + 4, 17, { c = "cream" })
  retro.text(O.name, px + 4, 27, { c = O.color })
  retro.text("ARMIES " .. t.armies, px + 4, 37)
  retro.text(reg.name, px + 4, 49, { c = "silver" })
  retro.text(("YOURS %d/%d +%d"):format(regionHeld(1, t.region), #reg.members, reg.bonus), px + 4, 59, { c = "silver" })
  retro.rect(px + 2, 69, 82, 1, "slate")
  for i, P in ipairs(G.players) do
    local y = 72 + (i - 1) * 24
    portrait(i, px + 3, y)
    retro.text(P.name:sub(1, 9), px + 30, y + 1, { c = P.alive and "white" or "slate" })
    if P.alive then
      retro.text("T" .. owned(i) .. " A" .. armiesOf(i), px + 30, y + 9, { c = "silver" })
      if P.crates > 0 then
        for k = 1, P.crates do sprites.draw(gen, crateQ, px + 30 + (k - 1) * 9, y + 16) end
      end
    else
      retro.text("FALLEN", px + 30, y + 9, { c = "slate" })
    end
  end
  retro.rect(px + 2, 169, 82, 1, "slate")
  for i, line in ipairs(instructions()) do retro.text(line, px + 4, 174 + (i - 1) * 10, { c = "sun" }) end
end

function G:draw()
  local terr = self.map.terr
  retro.rect(0, 0, retro.W, retro.H, "night")
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(self.canvas, MX, MY)
  ambient.clouds(3, 50, 220, 4, "black", "black", 0.12, 2)
  local blink = math.floor(love.timer.getTime() * 4) % 2 == 0
  if self.src then shade(self.src, "sun", 0.35) end
  if self.fsrc then shade(self.fsrc, "ice", 0.35) end
  if self.phase ~= "ai" and blink then shade(terr[self.cursor], "white", 0.3) end

  local arrow = self.aiArrow
    or (self.moveCtx and { self.moveCtx.src, self.moveCtx.dst })
    or (self.src and { self.src, terr[self.cursor] })
    or (self.fsrc and { self.fsrc, terr[self.cursor] })
  if arrow and arrow[1] ~= arrow[2] then
    retro.color("sun")
    love.graphics.setLineWidth(2)
    love.graphics.line(arrow[1].ax, arrow[1].ay, arrow[2].ax, arrow[2].ay)
    love.graphics.setLineWidth(1)
  end
  for _, t in ipairs(terr) do badge(t, self.phase ~= "ai" and t.id == self.cursor) end

  local b = self.battle
  if b and b.t < 1.4 then
    local bw, bh = 156, 30
    local bx, by = MX + MW / 2 - bw / 2, MY + MH - bh - 4
    retro.panel(bx, by, bw, bh, "night")
    portrait(b.atk, bx + 3, by + 3)
    for i, v in ipairs(b.a) do drawDie(bx + 30 + (i - 1) * 13, by + 9, v, self.players[b.atk].color) end
    retro.text("VS", bx + bw / 2, by + 12, { align = "center", c = "silver" })
    for i, v in ipairs(b.d) do drawDie(bx + bw - 42 - (i - 1) * 13, by + 9, v, self.players[b.def].color) end
    portrait(b.def, bx + bw - 27, by + 3)
  end

  if self.banner then
    local a = math.min(1, (1.3 - self.banner.t) * 4)
    retro.rect(MX, MY + MH / 2 - 14, MW, 26, "black", 0.6 * a)
    retro.text(self.banner.text, MX + MW / 2, MY + MH / 2 - 7, { s = 2, align = "center", c = "sun", shadow = true, a = a })
  end

  if self.moveCtx then
    local m = self.moveCtx
    local x, y = MX + MW / 2 - 70, MY + MH / 2 - 26
    retro.panel(x, y, 140, 52, "paper")
    retro.text(m.kind == "conquer" and "MOVE IN" or "FORTIFY", x + 70, y + 6, { align = "center", c = "bark" })
    retro.text("< " .. m.n .. " >", x + 70, y + 18, { s = 2, align = "center", c = "night" })
    retro.text("TO " .. m.dst.name, x + 70, y + 38, { align = "center", c = "bark" })
  end

  retro.rect(0, 0, retro.W, 12, "black")
  retro.text("ROUND " .. self.round, 4, 3, { c = "silver" })
  local P = self.players[self.turn]
  retro.text(P.name .. ": " .. PHASE_NAMES[self.phase], 160, 3, { c = P.color, align = "center" })
  drawPanel()
  retro.rect(0, 228, retro.W, 12, "black")
  if self.phase == "ai" then
    retro.text(self.log, 4, 231, { c = "cream" })
  else
    ui.hints(hints(), 4, 231)
  end
end

function G:drawTitle()
  retro.rect(0, 0, retro.W, retro.H, "navy")
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(self.titleCanvas, (retro.W - MW) / 2, 12)
  ambient.shimmer(0, 0, retro.W, retro.H, "ice", 700)
  retro.rect(0, 0, retro.W, retro.H, "black", 0.35)
  ambient.clouds(5, 40, 230, 5, "white", "silver", 0.85, 3)
end

function G:best()
  if stats.games == 0 then return nil end
  local s = "WINS " .. stats.wins .. " OF " .. stats.games
  if stats.fastest then s = s .. "   FASTEST " .. stats.fastest .. " ROUNDS" end
  return s
end

return G
