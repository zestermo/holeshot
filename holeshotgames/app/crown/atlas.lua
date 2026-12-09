-- The world: land, sea, territories and the links between them, all grown from one seed, and the parchment map of it.
-- Only who owns what, armies, walls and development are saved; the land itself is rebuilt from the seed on loading.
local D = require("crown.data")

local A = {}
A.__index = A

local PX = 4                     -- map units across one cell
A.PX = PX

local floor, min, max, abs = math.floor, math.min, math.max, math.abs
local noise = love.math.noise

local PRE = { "VAL", "BRAN", "COR", "DUN", "EL", "FAR", "GAL", "HAR", "IS", "KEL", "LOR", "MAR", "NOR", "OS", "PEL", "QUIN", "RAV",
  "SOL", "TAR", "UL", "VEN", "WES", "YAR", "ZAN", "ASH", "BEL", "CAER", "DRA", "ESK", "FEN" }
local MID = { "A", "E", "I", "O", "U", "AN", "EN", "OR", "AR", "IL", "", "" }
local SUF = { "MOOR", "DALE", "FORD", "HOLM", "MERE", "WICK", "GARD", "TON", "STEAD", "VALE", "MARK", "HAVEN", "REACH", "FELL", "WOLD",
  "BURY", "CREST", "SHIRE" }

local function byId(list, id)
  for _, v in ipairs(list) do
    if v.id == id then return v end
  end
end

local function fbm(x, y, ox, oy)
  return noise(x + ox, y + oy) * 0.55 + noise(x * 2.1 + oy, y * 2.1 + ox) * 0.3 + noise(x * 4.3 + ox * 0.5, y * 4.3 + oy * 0.5) * 0.15
end

---------------------------------------------------------------- generation

-- Which cells are land: noise, pulled toward a few centres for continents, with open sea all round the edge.
local function raiseLand(a, geo, rng)
  local cw, ch = a.cw, a.ch
  local ox, oy = rng:random() * 500, rng:random() * 500
  local blobs = {}
  if geo.id == "pangaea" then
    blobs[1] = { 0.5, 0.5, 0.6 }
  elseif geo.id == "continents" then
    for _, b in ipairs({ { 0.22, 0.36, 0.3 }, { 0.55, 0.72, 0.3 }, { 0.8, 0.3, 0.28 } }) do
      blobs[#blobs + 1] = { b[1] + rng:random() * 0.08 - 0.04, b[2] + rng:random() * 0.08 - 0.04, b[3] }
    end
  end
  local h, sorted = {}, {}
  for y = 0, ch - 1 do
    for x = 0, cw - 1 do
      local v = fbm(x * geo.freq, y * geo.freq, ox, oy)
      if #blobs > 0 then
        local best = math.huge
        for _, b in ipairs(blobs) do
          local dx, dy = (x / cw - b[1]) / b[3], (y / ch - b[2]) / b[3]
          best = min(best, dx * dx + dy * dy)
        end
        v = v - geo.pull * best
      end
      local e = min(x, y, cw - 1 - x, ch - 1 - y)
      if e < 7 then v = v - (7 - e) * 0.06 end
      local i = y * cw + x + 1
      h[i], sorted[i] = v, v
    end
  end
  table.sort(sorted)
  local level = sorted[max(1, floor(#sorted * (1 - geo.land)))]
  local land = {}
  for y = 0, ch - 1 do
    for x = 0, cw - 1 do
      local i = y * cw + x + 1
      land[i] = h[i] > level and x >= 2 and y >= 2 and x < cw - 2 and y < ch - 2
    end
  end
  return land
end

-- Groups land cells into landmasses, biggest first, and sinks the ones too small to hold a territory.
local function landmasses(a, land, most)
  local cw, ch = a.cw, a.ch
  local comp, comps, stack = {}, {}, {}
  for i = 1, cw * ch do comp[i] = 0 end
  for i = 1, cw * ch do
    if land[i] and comp[i] == 0 then
      local id = #comps + 1
      local cells, top = {}, 1
      stack[1], comp[i] = i, id
      while top > 0 do
        local c = stack[top]
        top = top - 1
        cells[#cells + 1] = c
        -- Land never touches the map edge, so the four neighbours always exist.
        if land[c - 1] and comp[c - 1] == 0 then comp[c - 1] = id; top = top + 1; stack[top] = c - 1 end
        if land[c + 1] and comp[c + 1] == 0 then comp[c + 1] = id; top = top + 1; stack[top] = c + 1 end
        if land[c - cw] and comp[c - cw] == 0 then comp[c - cw] = id; top = top + 1; stack[top] = c - cw end
        if land[c + cw] and comp[c + cw] == 0 then comp[c + cw] = id; top = top + 1; stack[top] = c + cw end
      end
      comps[id] = { id = id, cells = cells }
    end
  end
  table.sort(comps, function(p, q)
    if #p.cells ~= #q.cells then return #p.cells > #q.cells end
    return p.id < q.id
  end)
  local kept = {}
  for k, c in ipairs(comps) do
    if k <= most and #c.cells >= D.MIN_ISLE then
      kept[#kept + 1] = c
    else
      for _, i in ipairs(c.cells) do land[i] = false end
    end
  end
  return kept
end

-- Shares the territories out between landmasses by size, drops a seed for each and grows them until the land is full.
local function growTerritories(a, land, kept, count, rng)
  local cw = a.cw
  local total = 0
  for _, c in ipairs(kept) do total = total + #c.cells end
  local spare, given = count - #kept, 0
  for _, c in ipairs(kept) do
    local share = spare * #c.cells / total
    c.n, c.frac = 1 + floor(share), share - floor(share)
    given = given + floor(share)
  end
  local order = {}
  for k, c in ipairs(kept) do order[k] = c end
  table.sort(order, function(p, q)
    if p.frac ~= q.frac then return p.frac > q.frac end
    return p.id < q.id
  end)
  for k = 1, spare - given do
    local c = order[(k - 1) % #order + 1]
    c.n = c.n + 1
  end

  local cell, dist, terr = {}, {}, {}
  for i = 1, cw * a.ch do cell[i] = 0 end
  local buckets = { [0] = {} }
  for _, c in ipairs(kept) do
    local seeds = {}
    for k = 1, c.n do
      -- The best of a handful of random cells: the one farthest from the seeds already down.
      local pick, bestD = nil, -1
      for _ = 1, k == 1 and 1 or 20 do
        local cand = c.cells[rng:random(#c.cells)]
        local x, y = (cand - 1) % cw, floor((cand - 1) / cw)
        local d = math.huge
        for _, s in ipairs(seeds) do
          local dx, dy = x - s[1], y - s[2]
          d = min(d, dx * dx + dy * dy)
        end
        if d > bestD then pick, bestD = cand, d end
      end
      if cell[pick] == 0 then
        local t = { id = #terr + 1, mass = c.id, cells = 0, adj = {}, sea = {}, links = {}, owner = 0, army = 0, fort = 0, dev = 0 }
        terr[t.id] = t
        cell[pick], dist[pick] = t.id, 0
        buckets[0][#buckets[0] + 1] = pick
        seeds[#seeds + 1] = { (pick - 1) % cw, floor((pick - 1) / cw) }
      end
    end
  end

  -- Shortest-path growth with uneven step costs, so borders wander instead of running straight.
  local level, top = 0, 0
  local curD, curId = 0, 0
  local function relax(n)
    if not land[n] then return end
    local nd = curD + rng:random(2, 4)
    local od = dist[n]
    if od == nil or nd < od then
      dist[n], cell[n] = nd, curId
      local b = buckets[nd]
      if not b then
        b = {}
        buckets[nd] = b
      end
      b[#b + 1] = n
      if nd > top then top = nd end
    end
  end
  while level <= top do
    local b = buckets[level]
    if b then
      for k = 1, #b do
        local c = b[k]
        if dist[c] == level then
          curD, curId = level, cell[c]
          relax(c - 1)
          relax(c + 1)
          relax(c - cw)
          relax(c + cw)
        end
      end
      buckets[level] = nil
    end
    level = level + 1
  end
  return cell, terr
end

-- Land borders, and sea routes where two landmasses face each other across the water.
local function linkTerritories(a, rng)
  local cw, ch, cell, terr = a.cw, a.ch, a.cell, a.terr
  local adj = {}
  for id = 1, #terr do adj[id] = {} end
  for i = 1, cw * ch do
    local id = cell[i]
    if id > 0 then
      local t = terr[id]
      local x, y = (i - 1) % cw, floor((i - 1) / cw)
      t.cells = t.cells + 1
      t.sumX, t.sumY = (t.sumX or 0) + x, (t.sumY or 0) + y
      local r, d = cell[i + 1], cell[i + cw]
      if r == 0 or d == 0 or cell[i - 1] == 0 or cell[i - cw] == 0 then t.coastal = true end
      if r > 0 and r ~= id then adj[id][r], adj[r][id] = true, true end
      if d > 0 and d ~= id then adj[id][d], adj[d][id] = true, true end
    end
  end

  -- Flood the sea from every shore at once. Where two floods meet, those two territories face each other.
  local label, source, depth, queue, head = {}, {}, {}, {}, 1
  for i = 1, cw * ch do
    if cell[i] == 0 then
      local x, y = (i - 1) % cw, floor((i - 1) / cw)
      local src
      if x > 0 and cell[i - 1] > 0 then src = i - 1
      elseif x < cw - 1 and cell[i + 1] > 0 then src = i + 1
      elseif y > 0 and cell[i - cw] > 0 then src = i - cw
      elseif y < ch - 1 and cell[i + cw] > 0 then src = i + cw end
      if src then
        label[i], source[i], depth[i] = cell[src], src, 1
        queue[#queue + 1] = i
      end
    end
  end
  local found = {}
  local function spread(i, n)
    if cell[n] ~= 0 then return end
    if not label[n] then
      label[n], source[n], depth[n] = label[i], source[i], depth[i] + 1
      queue[#queue + 1] = n
    elseif label[n] ~= label[i] then
      local lo, hi = min(label[i], label[n]), max(label[i], label[n])
      local key = lo * 1000 + hi
      local len = depth[i] + depth[n]
      if not found[key] or len < found[key].len then
        found[key] = { key = key, a = label[i], b = label[n], len = len, ca = source[i], cb = source[n] }
      end
    end
  end
  while head <= #queue do
    local i = queue[head]
    head = head + 1
    local x, y = (i - 1) % cw, floor((i - 1) / cw)
    if x > 0 then spread(i, i - 1) end
    if x < cw - 1 then spread(i, i + 1) end
    if y > 0 then spread(i, i - cw) end
    if y < ch - 1 then spread(i, i + cw) end
  end
  local cands = {}
  for _, c in pairs(found) do
    if terr[c.a].mass ~= terr[c.b].mass then cands[#cands + 1] = c end
  end
  table.sort(cands, function(p, q)
    if p.len ~= q.len then return p.len < q.len end
    return p.key < q.key
  end)

  local group = {}
  for id = 1, #terr do group[id] = id end
  local function root(id)
    while group[id] ~= id do
      group[id] = group[group[id]]
      id = group[id]
    end
    return id
  end
  for id = 1, #terr do
    for other in pairs(adj[id]) do group[root(id)] = root(other) end
  end
  local routes, perLand, perPair = {}, {}, {}
  local function addRoute(c)
    c.used = true
    routes[#routes + 1] = c
    perLand[c.a], perLand[c.b] = (perLand[c.a] or 0) + 1, (perLand[c.b] or 0) + 1
    group[root(c.a)] = root(c.b)
  end
  -- Short crossings first, a couple per pair of landmasses; then whatever it takes to leave no land cut off.
  local range = floor(cw * 0.22)
  for _, c in ipairs(cands) do
    local ma, mb = terr[c.a].mass, terr[c.b].mass
    local pair = min(ma, mb) * 100000 + max(ma, mb)
    if c.len <= range and (perLand[c.a] or 0) < 2 and (perLand[c.b] or 0) < 2 and (perPair[pair] or 0) < 2 then
      perPair[pair] = (perPair[pair] or 0) + 1
      addRoute(c)
    end
  end
  for _, c in ipairs(cands) do
    if not c.used and root(c.a) ~= root(c.b) then addRoute(c) end
  end

  a.routes = {}
  for _, c in ipairs(routes) do
    local ta, tb = terr[c.a], terr[c.b]
    ta.sea[#ta.sea + 1], tb.sea[#tb.sea + 1] = c.b, c.a
    a.routes[#a.routes + 1] = {
      a = c.a, b = c.b,
      x1 = ((c.ca - 1) % cw + 0.5) * PX, y1 = (floor((c.ca - 1) / cw) + 0.5) * PX,
      x2 = ((c.cb - 1) % cw + 0.5) * PX, y2 = (floor((c.cb - 1) / cw) + 0.5) * PX,
    }
  end
  for id, t in ipairs(terr) do
    for other in pairs(adj[id]) do t.adj[#t.adj + 1] = other end
    table.sort(t.adj)
    table.sort(t.sea)
    for _, other in ipairs(t.adj) do t.links[#t.links + 1] = other end
    for _, other in ipairs(t.sea) do t.links[#t.links + 1] = other end
  end
end

-- The spot deepest inside each territory, for its counter; scattered spots for terrain marks; terrain itself; names.
local function describeTerritories(a, rng)
  local cw, ch, cell, terr = a.cw, a.ch, a.cell, a.terr
  local deep, queue, head = {}, {}, 1
  for i = 1, cw * ch do
    local id = cell[i]
    if id > 0 and (cell[i - 1] ~= id or cell[i + 1] ~= id or cell[i - cw] ~= id or cell[i + cw] ~= id) then
      deep[i] = 1
      queue[#queue + 1] = i
    end
  end
  local function sink(i, n)
    if cell[n] == cell[i] and not deep[n] then
      deep[n] = deep[i] + 1
      queue[#queue + 1] = n
    end
  end
  while head <= #queue do
    local i = queue[head]
    head = head + 1
    sink(i, i - 1)
    sink(i, i + 1)
    sink(i, i - cw)
    sink(i, i + cw)
  end
  for _, t in ipairs(terr) do
    t.midX, t.midY, t.best = t.sumX / t.cells, t.sumY / t.cells, -math.huge
  end
  for i = 1, cw * ch do
    local id = cell[i]
    if id > 0 then
      local t = terr[id]
      local x, y = (i - 1) % cw, floor((i - 1) / cw)
      local dx, dy = x - t.midX, y - t.midY
      local score = deep[i] * 1000 - dx * dx - dy * dy
      if score > t.best then t.best, t.spot = score, i end
    end
  end

  local ex, ey = rng:random() * 500, rng:random() * 500
  local n = #terr
  for _, t in ipairs(terr) do
    local x, y = (t.spot - 1) % cw, floor((t.spot - 1) / cw)
    t.cx, t.cy = (x + 0.5) * PX, (y + 0.5) * PX
    t.elev = fbm(x * 0.06, y * 0.06, ex, ey)
    t.wet = fbm(x * 0.05, y * 0.05, ey + 90, ex + 40)
    t.lat = abs(y / ch - 0.5) * 2
  end
  local order = {}
  for k, t in ipairs(terr) do order[k] = t end
  table.sort(order, function(p, q)
    if p.elev ~= q.elev then return p.elev > q.elev end
    return p.id < q.id
  end)
  for k, t in ipairs(order) do
    if k <= n * 0.1 then t.terrain = "mountains" elseif k <= n * 0.25 then t.terrain = "hills" end
  end
  local rest = {}
  for _, t in ipairs(terr) do
    if not t.terrain then
      if t.lat > 0.78 then t.terrain = "tundra" else rest[#rest + 1] = t end
    end
  end
  table.sort(rest, function(p, q)
    if p.wet ~= q.wet then return p.wet > q.wet end
    return p.id < q.id
  end)
  for k, t in ipairs(rest) do
    if k <= #rest * 0.35 then
      t.terrain = "forest"
    elseif k > #rest * 0.85 and t.lat < 0.5 then
      t.terrain = "desert"
    else
      t.terrain = "plains"
    end
  end

  local taken = {}
  for _, t in ipairs(terr) do
    local name
    repeat
      name = PRE[rng:random(#PRE)] .. MID[rng:random(#MID)] .. SUF[rng:random(#SUF)]
    until not taken[name]
    taken[name] = true
    t.name = name:sub(1, 1) .. name:sub(2):lower()
    t.sumX, t.sumY, t.midX, t.midY, t.best, t.elev, t.wet = nil, nil, nil, nil, nil, nil, nil
  end

  -- A few terrain marks inside each territory, clear of its counter.
  a.decor = {}
  local spots = {}
  for i = 1, cw * ch do
    local id = cell[i]
    if id > 0 and deep[i] >= 2 and D.LAND[terr[id].terrain].glyph then
      spots[id] = spots[id] or {}
      spots[id][#spots[id] + 1] = i
    end
  end
  for id, t in ipairs(terr) do
    local list = spots[id]
    if list then
      local placed = {}
      for _ = 1, max(1, min(5, floor(t.cells / 14))) * 4 do
        local i = list[rng:random(#list)]
        local x, y = ((i - 1) % cw + 0.5) * PX, (floor((i - 1) / cw) + 0.5) * PX
        local ok = abs(x - t.cx) > 10 or abs(y - t.cy) > 11
        for _, p in ipairs(placed) do
          if abs(x - p[1]) < 9 and abs(y - p[2]) < 7 then ok = false end
        end
        if ok and #placed < 5 then
          placed[#placed + 1] = { x, y }
          a.decor[#a.decor + 1] = { D.LAND[t.terrain].glyph, x, y }
        end
      end
    end
  end
end

-- Turns the cell grid into map pixels: wobbling the lookups rounds off the square cells.
local function raster(a)
  local cw, ch, pw, ph, cell, terr = a.cw, a.ch, a.pw, a.ph, a.cell, a.terr
  local pid, pcl = {}, {}
  local o1, o2 = (a.seed % 97) * 3.1 + 13, (a.seed % 89) * 2.3 + 29
  for _, t in ipairs(terr) do t.x0, t.y0, t.x1, t.y1 = pw, ph, 0, 0 end
  local p = 0
  for py = 0, ph - 1 do
    for px = 0, pw - 1 do
      p = p + 1
      local cx = floor((px + 0.5 + (noise(px * 0.045 + o1, py * 0.045) - 0.5) * 7) / PX)
      local cy = floor((py + 0.5 + (noise(px * 0.045, py * 0.045 + o2) - 0.5) * 7) / PX)
      if cx < 0 then cx = 0 elseif cx >= cw then cx = cw - 1 end
      if cy < 0 then cy = 0 elseif cy >= ch then cy = ch - 1 end
      local id = cell[cy * cw + cx + 1]
      pid[p] = id
      if id > 0 then
        local t = terr[id]
        if px < t.x0 then t.x0 = px end
        if px > t.x1 then t.x1 = px end
        if py < t.y0 then t.y0 = py end
        if py > t.y1 then t.y1 = py end
      end
    end
  end
  -- 0 open sea, 5 shallows, 1 inland, 2 the coloured band inside a border, 3 a border line, 4 the coast line.
  local w3 = pw * 3
  local w2 = pw * 2
  p = 0
  for py = 0, ph - 1 do
    for px = 0, pw - 1 do
      p = p + 1
      local id, cl = pid[p], 0
      if px >= 3 and py >= 3 and px < pw - 3 and py < ph - 3 then
        local l, r, u, d = pid[p - 1], pid[p + 1], pid[p - pw], pid[p + pw]
        if id > 0 then
          if l == 0 or r == 0 or u == 0 or d == 0 then
            cl = 4
          elseif l > id or r > id or u > id or d > id then
            cl = 3
          elseif l ~= id or r ~= id or u ~= id or d ~= id or pid[p - 3] ~= id or pid[p + 3] ~= id or pid[p - w3] ~= id
            or pid[p + w3] ~= id or pid[p - 2 - w2] ~= id or pid[p + 2 - w2] ~= id or pid[p - 2 + w2] ~= id or pid[p + 2 + w2] ~= id then
            cl = 2
          else
            cl = 1
          end
        elseif l > 0 or r > 0 or u > 0 or d > 0 or pid[p - 2] > 0 or pid[p + 2] > 0 or pid[p - w2] > 0 or pid[p + w2] > 0 then
          cl = 5
        end
      elseif id > 0 then
        cl = 4
      end
      pcl[p] = cl
    end
  end
  a.pid, a.pcl = pid, pcl
end

function A.new(seed, sizeId, geoId)
  local size = assert(byId(D.WORLD_SIZES, sizeId), "Unknown world size")
  local geo = assert(byId(D.GEOS, geoId), "Unknown geography")
  local rng = love.math.newRandomGenerator(seed)
  local a = setmetatable({ seed = seed, size = sizeId, geo = geoId, cw = size.cw, ch = size.ch, pw = size.cw * PX, ph = size.ch * PX }, A)
  local land = raiseLand(a, geo, rng)
  local kept = landmasses(a, land, size.lands)
  assert(#kept > 0, "The world came out with no land")
  a.cell, a.terr = growTerritories(a, land, kept, size.lands, rng)
  linkTerritories(a, rng)
  describeTerritories(a, rng)
  raster(a)
  a.colors = { [0] = D.NEUTRAL_COLOR }
  return a
end

---------------------------------------------------------------- the map picture

local function clamp01(v)
  return v < 0 and 0 or v > 1 and 1 or v
end

local function colorAt(a, p, px, py)
  local cl = a.pcl[p]
  local grain = (noise(px * 0.09 + 11, py * 0.09 + 5) - 0.5) * 0.1
  if noise(px * 0.83 + 3, py * 0.83 + 9) > 0.78 then grain = grain - 0.03 end
  if cl == 0 or cl == 5 then
    local r, g, b = 0.58, 0.71, 0.72
    if cl == 5 then
      r, g, b = 0.72, 0.82, 0.78
    elseif py % 6 == 2 and (px + floor(noise(floor(py / 6) * 0.7 + 2, floor(px / 14) * 0.9) * 14)) % 14 < 5 then
      r, g, b = r + 0.07, g + 0.06, b + 0.05
    end
    grain = grain * 0.6
    return clamp01(r + grain), clamp01(g + grain), clamp01(b + grain)
  end
  if cl == 4 then return clamp01(0.24 + grain), clamp01(0.17 + grain), clamp01(0.13 + grain) end
  if cl == 3 then return clamp01(0.4 + grain), clamp01(0.28 + grain), clamp01(0.2 + grain) end
  local owner = a.terr[a.pid[p]].owner
  local col = a.colors[owner] or D.NEUTRAL_COLOR
  local k
  if owner == 0 then k = cl == 2 and 0.32 or 0.08 else k = cl == 2 and 0.66 or 0.26 end
  return clamp01(0.93 + (col[1] - 0.93) * k + grain), clamp01(0.86 + (col[2] - 0.86) * k + grain), clamp01(0.7 + (col[3] - 0.7) * k + grain)
end

-- Paints the whole map. Needs a.colors[owner] for every nation first.
function A:bake()
  local pw, ph = self.pw, self.ph
  local data = love.image.newImageData(pw, ph)
  local p = 0
  for py = 0, ph - 1 do
    for px = 0, pw - 1 do
      p = p + 1
      local r, g, b = colorAt(self, p, px, py)
      data:setPixel(px, py, r, g, b, 1)
    end
  end
  self.data = data
  self.image = love.graphics.newImage(data)
  self.image:setFilter("nearest", "nearest")
  self.stale = false
end

-- Repaints one territory after it changes hands. The picture is sent to the screen once, by flush.
function A:paint(t)
  if not self.data then return end
  local pw, pid, data = self.pw, self.pid, self.data
  for py = t.y0, t.y1 do
    for px = t.x0, t.x1 do
      local p = py * pw + px + 1
      if pid[p] == t.id then
        local r, g, b = colorAt(self, p, px, py)
        data:setPixel(px, py, r, g, b, 1)
      end
    end
  end
  self.stale = true
end

function A:flush()
  if self.stale then
    self.image:replacePixels(self.data)
    self.stale = false
  end
end

-- A white picture of one territory's edge, to draw over the map in any colour. Made the first time it is asked for.
function A:outline(t)
  if t.edge then return t.edge end
  local pw, ph, pid, id = self.pw, self.ph, self.pid, t.id
  local data = love.image.newImageData(t.x1 - t.x0 + 1, t.y1 - t.y0 + 1)
  for py = max(2, t.y0), min(ph - 3, t.y1) do
    for px = max(2, t.x0), min(pw - 3, t.x1) do
      local p = py * pw + px + 1
      if pid[p] == id and (pid[p - 1] ~= id or pid[p + 1] ~= id or pid[p - pw] ~= id or pid[p + pw] ~= id
        or pid[p - 2] ~= id or pid[p + 2] ~= id or pid[p - 2 * pw] ~= id or pid[p + 2 * pw] ~= id) then
        data:setPixel(px - t.x0, py - t.y0, 1, 1, 1, 1)
      end
    end
  end
  t.edge = love.graphics.newImage(data)
  t.edge:setFilter("nearest", "nearest")
  return t.edge
end

-- The territory under a map point, or nil over the sea.
function A:pick(x, y)
  x, y = floor(x), floor(y)
  if x < 0 or y < 0 or x >= self.pw or y >= self.ph then return nil end
  return self.terr[self.pid[y * self.pw + x + 1]]
end

function A:linked(t, other)
  for _, id in ipairs(t.links) do
    if id == other.id then return true end
  end
  return false
end

function A:bySea(t, other)
  for _, id in ipairs(t.sea) do
    if id == other.id then return true end
  end
  return false
end

return A
