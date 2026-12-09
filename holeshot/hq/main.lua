local config = require("config")
local library = require("games")
local fontMeta = require("fonts.meta")
local iconMeta = require("icons")

local W, H = 640, 480
local CW, CH, GAP = 132, 176, 16
local LEFT, CLIP_Y, CARDS_Y, SHELF_H, FOOT_Y = 32, 88, 134, 232, 456
local FAVS, ORIGINALS, ALL = "Favourites", "Holeshot Originals", "All Games"
local SHELF_ICON = {
  [FAVS] = "star", [ORIGINALS] = "flag", [ALL] = "grid", Strategy = "crown", Sports = "ball", Action = "bolt",
  Puzzle = "puzzle", Cards = "spade", Board = "pawn", Simulation = "gear",
}
local iconSheet, iconQuads, glowMesh = nil, {}, nil

local colors, fonts, sounds = {}, {}, {}
local byId, covers, tints = {}, {}, {}
local store = { last = nil, favs = {} }
local shelves = {}
local sel = { row = 1 }
local anim = { row = 1, pop = 0, lean = 0, change = 1, intro = 0, glow = { 1, 0.7, 0 } }
local held = { dir = nil, t = 0 }
local launchPath, photo, battery, logo
local onPC, screen -- onPC: started by pc/play; screen: the canvas used when the window is not 640x480
local batteryTimer = 0
local toast = { text = nil, t = 0 }
local launching, confirmExit, splash

local function hex(h)
  return { tonumber(h:sub(2, 3), 16) / 255, tonumber(h:sub(4, 5), 16) / 255, tonumber(h:sub(6, 7), 16) / 255, 1 }
end

local function with(c, a)
  return c[1], c[2], c[3], a
end

local function ease(t, speed)
  return 1 - math.exp(-t * (speed or 10))
end

local function tone(freq, dur, vol, slide, noise)
  local rate = 22050
  local n = math.floor(rate * dur)
  local data = love.sound.newSoundData(n, rate, 16, 1)
  local phase = 0
  for i = 0, n - 1 do
    local k = i / n
    phase = phase + (freq + (slide or 0) * k) / rate
    local s = (phase % 1 < 0.5) and 1 or -1
    if noise then s = s * 0.6 + (love.math.random() * 2 - 1) * noise end
    local env = math.min(1, i / 60) * (1 - k) ^ 1.5
    data:setSample(i, s * env * vol)
  end
  return love.audio.newSource(data, "static")
end

local function play(name)
  if not config.sounds then return end
  sounds[name]:stop()
  sounds[name]:play()
end

local function loadCover(g)
  local file = "covers/" .. g.id .. ".png"
  assert(love.filesystem.getInfo(file), "Missing box art: holeshot/hq/" .. file)
  local data = love.image.newImageData(file)
  local r, gr, b = 0, 0, 0
  for y = 0, 7 do
    for x = 0, 7 do
      local pr, pg, pb = data:getPixel(math.floor((x + 0.5) * data:getWidth() / 8), math.floor((y + 0.5) * data:getHeight() / 8))
      r, gr, b = r + pr, gr + pg, b + pb
    end
  end
  local m = math.max(r, gr, b)
  tints[g.id] = { r / m, gr / m, b / m }
  covers[g.id] = love.graphics.newImage(data)
end

local function indexGames()
  local known = {}
  for _, name in ipairs(library.genres) do known[name] = true end
  for _, g in ipairs(library.games) do
    assert(g.id and g.title and g.genre, "Every game needs an id, a title and a genre")
    assert(known[g.genre], g.id .. ": genre '" .. g.genre .. "' is not in the genres list")
    assert(not byId[g.id], "Duplicate game id: " .. g.id)
    assert((g.port ~= nil) ~= (g.rom ~= nil), g.id .. " needs exactly one of port or rom")
    if g.rom then assert(g.rom.system and g.rom.path, g.id .. ": rom needs system and path") end
    byId[g.id] = g
    loadCover(g)
  end
end

local function loadStore()
  if not love.filesystem.getInfo("store.txt") then return end
  for line in love.filesystem.lines("store.txt") do
    local k, v = line:match("^(%a+)\t(.+)$")
    if k == "last" then store.last = v elseif k == "fav" then store.favs[v] = true end
  end
end

local function saveStore()
  local out = {}
  if store.last then out[#out + 1] = "last\t" .. store.last end
  for id in pairs(store.favs) do out[#out + 1] = "fav\t" .. id end
  assert(love.filesystem.write("store.txt", table.concat(out, "\n")))
end

local function pickPhoto()
  local files = {}
  for _, f in ipairs(love.filesystem.getDirectoryItems("photos")) do
    local l = f:lower()
    if l:match("%.jpe?g$") or l:match("%.png$") then files[#files + 1] = f end
  end
  if #files == 0 then return nil end
  table.sort(files)
  local day = math.floor(os.time() / 86400)
  return love.graphics.newImage("photos/" .. files[day % #files + 1])
end

local function readBattery()
  local f = io.open(config.battery_path, "r")
  if not f then return nil end
  local v = tonumber(f:read("*l"))
  f:close()
  return v
end

local function buildShelves()
  local keep = shelves[sel.row] and shelves[sel.row].title
  local old = {}
  for _, s in ipairs(shelves) do old[s.title] = s end
  shelves = {}
  local function add(title, pick)
    local games = {}
    for _, g in ipairs(library.games) do
      -- A PC has only the original games; the rest are ports that live on the console.
      if pick(g) and (g.original or not onPC) then games[#games + 1] = g end
    end
    if #games == 0 then return end
    local was = old[title]
    shelves[#shelves + 1] = { title = title, games = games, col = math.min(was and was.col or 1, #games), scroll = was and was.scroll or 0 }
  end
  add(FAVS, function(g) return store.favs[g.id] end)
  add(ORIGINALS, function(g) return g.original end)
  for _, genre in ipairs(library.genres) do
    add(genre, function(g) return g.genre == genre end)
  end
  add(ALL, function() return true end)
  table.sort(shelves[#shelves].games, function(a, b) return a.title:lower() < b.title:lower() end)
  sel.row = math.min(sel.row, #shelves)
  for i, s in ipairs(shelves) do
    if s.title == keep then sel.row = i end
  end
end

local function icon(name, x, y, size)
  love.graphics.draw(iconSheet, iconQuads[name], x, y, 0, size / iconMeta.cell, size / iconMeta.cell)
end

local function current()
  local s = shelves[sel.row]
  return s.games[s.col], s
end

local function say(text)
  toast.text, toast.t = text, 2.5
end

local function changed(lean)
  anim.pop, anim.change, anim.lean = 1, 0, lean or 0
end

local function launch(g)
  store.last = g.id
  saveStore()
  local line = g.port and ("port\t" .. g.port) or ("rom\t" .. g.rom.system .. "\t" .. g.rom.path)
  if not launchPath then
    say("PC preview: would launch " .. g.title)
    return
  end
  local f = assert(io.open(launchPath, "w"))
  f:write(line, "\n")
  f:close()
  love.event.quit()
end

local function toggleFav()
  local g = current()
  store.favs[g.id] = not store.favs[g.id] or nil
  saveStore()
  say(store.favs[g.id] and (g.title .. " added to favourites") or (g.title .. " removed from favourites"))
  buildShelves()
  changed()
  play("fav")
end

local function act(a)
  if splash then
    splash = nil
    return
  end
  if launching then return end
  if confirmExit then
    if a == "accept" then love.event.quit() elseif a == "back" then confirmExit = false; play("back") end
    return
  end
  local s = shelves[sel.row]
  if a == "up" and sel.row > 1 then
    sel.row = sel.row - 1
    changed()
    play("row")
  elseif a == "down" and sel.row < #shelves then
    sel.row = sel.row + 1
    changed()
    play("row")
  elseif a == "left" and s.col > 1 then
    s.col = s.col - 1
    changed(1)
    play("move")
  elseif a == "right" and s.col < #s.games then
    s.col = s.col + 1
    changed(-1)
    play("move")
  elseif a == "accept" then
    launching = { game = current(), t = 0, stage = 0 }
  elseif a == "back" then
    confirmExit = true
    play("back")
  elseif a == "fav" then
    toggleFav()
  end
end

local padMap = config.nintendo_layout
  and { b = "accept", a = "back", x = "fav", y = "fav", start = "accept" }
  or { a = "accept", b = "back", x = "fav", y = "fav", start = "accept" }
local keyMap = { ["return"] = "accept", z = "accept", escape = "back", backspace = "back", x = "back", f = "fav" }

function love.load(args)
  launchPath = args[1]
  onPC = args[3] == "pc"
  if launchPath and args[4] ~= "window" then love.window.setFullscreen(true) end
  love.mouse.setVisible(false)
  for k, v in pairs(config.colors) do colors[k] = hex(v) end
  for name, spacing in pairs(fontMeta.spacing) do
    fonts[name] = love.graphics.newImageFont("fonts/" .. name .. ".png", fontMeta.glyphs, spacing)
  end
  sounds.move = tone(660, 0.045, 0.14)
  sounds.row = tone(440, 0.07, 0.14, 160)
  sounds.fav = tone(880, 0.16, 0.14, 700)
  sounds.back = tone(300, 0.08, 0.14, -120)
  sounds.amber = tone(523, 0.1, 0.2)
  sounds.green = tone(1046, 0.4, 0.22)
  sounds.rev = tone(70, 1.0, 0.22, 260, 0.35)
  logo = love.graphics.newImage("logo.png")
  iconSheet = love.graphics.newImage("icons.png")
  for i, name in ipairs(iconMeta.names) do
    iconQuads[name] = love.graphics.newQuad((i - 1) * iconMeta.cell, 0, iconMeta.cell, iconMeta.cell, iconSheet:getDimensions())
  end
  glowMesh = love.graphics.newMesh({ { 0, 0 }, { W, 0 }, { W, 300 }, { 0, 300 } }, "fan")
  indexGames()
  loadStore()
  photo = pickPhoto()
  battery = readBattery()
  buildShelves()
  local g = current()
  anim.glow = { tints[g.id][1], tints[g.id][2], tints[g.id][3] }
  if args[2] ~= "resume" then
    splash = { t = 0 }
    play("rev")
  end
end

local function heldDir()
  for _, d in ipairs({ "up", "down", "left", "right" }) do
    if love.keyboard.isDown(d) then return d end
  end
  for _, j in ipairs(love.joystick.getJoysticks()) do
    if j:isGamepad() then
      local x, y = j:getGamepadAxis("leftx"), j:getGamepadAxis("lefty")
      if j:isGamepadDown("dpup") or y < -0.6 then return "up" end
      if j:isGamepadDown("dpdown") or y > 0.6 then return "down" end
      if j:isGamepadDown("dpleft") or x < -0.6 then return "left" end
      if j:isGamepadDown("dpright") or x > 0.6 then return "right" end
    end
  end
end

function love.update(dt)
  dt = math.min(dt, 1 / 20)
  if splash then
    splash.t = splash.t + dt
    if splash.t > 1.7 then splash = nil end
    return
  end
  local dir = heldDir()
  if dir ~= held.dir then
    held.dir, held.t = dir, 0.35
    if dir then act(dir) end
  elseif dir then
    held.t = held.t - dt
    if held.t <= 0 then
      held.t = 0.11
      act(dir)
    end
  end

  local k = 1 - math.exp(-dt * 14)
  anim.row = anim.row + (sel.row - anim.row) * k
  anim.pop = anim.pop * math.exp(-dt * 9)
  anim.lean = anim.lean * math.exp(-dt * 8)
  anim.change = anim.change + dt
  anim.intro = anim.intro + dt
  for _, s in ipairs(shelves) do
    local target = math.max(0, math.min(s.col - 2, #s.games - 4))
    s.scroll = s.scroll + (target - s.scroll) * k
  end
  local g = current()
  for i = 1, 3 do anim.glow[i] = anim.glow[i] + (tints[g.id][i] - anim.glow[i]) * (1 - math.exp(-dt * 5)) end

  if launching then
    launching.t = launching.t + dt
    local stage = math.min(4, math.floor((launching.t - 0.15) / 0.16) + 1)
    if stage > launching.stage and stage >= 1 then
      launching.stage = stage
      play(stage == 4 and "green" or "amber")
    end
    if launching.t > 1.15 then
      local game = launching.game
      launching = nil
      launch(game)
    end
  end
  if toast.t > 0 then toast.t = toast.t - dt end
  batteryTimer = batteryTimer + dt
  if batteryTimer > 30 then
    batteryTimer = 0
    battery = readBattery()
  end
end

function love.gamepadpressed(_, button)
  if padMap[button] then act(padMap[button]) end
end

function love.keypressed(key)
  if keyMap[key] then act(keyMap[key]) end
end

local function clock()
  local t = os.date("*t")
  local h = t.hour % 12
  if h == 0 then h = 12 end
  return string.format("%d:%02d %s", h, t.min, t.hour < 12 and "AM" or "PM")
end

local function drawBackground(t)
  love.graphics.clear(colors.asphalt)
  if photo then
    local s = math.max(W / photo:getWidth(), H / photo:getHeight())
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(photo, (W - photo:getWidth() * s) / 2, (H - photo:getHeight() * s) / 2, 0, s, s)
    love.graphics.setColor(with(colors.asphalt, 0.82))
    love.graphics.rectangle("fill", 0, 0, W, H)
  end
  local r, g, b = anim.glow[1], anim.glow[2], anim.glow[3]
  local pulse = 0.26 + 0.03 * math.sin(t * 0.8)
  glowMesh:setVertex(1, 0, 0, 0, 0, r, g, b, pulse)
  glowMesh:setVertex(2, W, 0, 0, 0, r, g, b, pulse * 0.6)
  glowMesh:setVertex(3, W, 300, 0, 0, r, g, b, 0)
  glowMesh:setVertex(4, 0, 300, 0, 0, r, g, b, 0)
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(glowMesh)
end

local function drawHeader()
  local drop = (1 - ease(anim.intro, 8)) * -40
  local s = 20 / logo:getHeight()
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(logo, 12, 4 + drop, 0, s, s)
  love.graphics.setFont(fonts.small)
  love.graphics.setColor(colors.text)
  local x = W - 14
  if battery then
    local label = battery .. "%"
    x = x - fonts.small:getWidth(label)
    love.graphics.print(label, x, 7 + drop)
    x = x - 26
    icon("battery", x, 3 + drop, 22)
    love.graphics.setColor(battery > 20 and colors.green or colors.red)
    love.graphics.rectangle("fill", x + 3, 11 + drop, 14 * battery / 100, 6)
    love.graphics.setColor(colors.text)
    x = x - 16
  end
  love.graphics.print(clock(), x - fonts.small:getWidth(clock()), 7 + drop)
end

local function drawHero()
  local g = current()
  local k = ease(anim.change, 12)
  local x = LEFT + (1 - k) * 20
  local title = g.title:upper()
  love.graphics.setFont(fonts.title)
  local fit = math.min(1, (W - LEFT * 2) / fonts.title:getWidth(title))
  love.graphics.setColor(with(colors.text, k))
  love.graphics.print(title, x, 30, 0, fit, fit)
  love.graphics.setFont(fonts.ui)
  love.graphics.setColor(with(colors.dim, k))
  love.graphics.print(g.note or "", x, 65)
end

local function drawCard(g, cx, cy, scale, on, bright, t, rot)
  love.graphics.push()
  love.graphics.translate(cx, cy)
  love.graphics.rotate(rot or 0)
  love.graphics.scale(scale)
  for i = 1, 3 do
    love.graphics.setColor(0, 0, 0, 0.16)
    love.graphics.rectangle("fill", -CW / 2 - i + 1, -CH / 2 + i * 2, CW + i * 2 - 2, CH + i, 6, 6)
  end
  local img = covers[g.id]
  love.graphics.setColor(bright, bright, bright, 1)
  love.graphics.draw(img, -CW / 2, -CH / 2, 0, CW / img:getWidth(), CH / img:getHeight())
  if store.favs[g.id] then
    love.graphics.setColor(with(colors.asphalt, 0.85))
    love.graphics.circle("fill", CW / 2 - 13, -CH / 2 + 13, 10)
    love.graphics.setColor(colors.amber)
    icon("star", CW / 2 - 20, -CH / 2 + 5, 14)
  end
  if on then
    love.graphics.setLineWidth(2)
    love.graphics.setColor(colors.text)
    love.graphics.rectangle("line", -CW / 2 - 3, -CH / 2 - 3, CW + 6, CH + 6, 5, 5)
  end
  love.graphics.pop()

  if on then
    local w, h = CW * scale, CH * scale
    local top = math.max(CLIP_Y, cy - h / 2)
    love.graphics.setScissor(cx - w / 2, top, w, math.max(0, cy + h / 2 - top))
    local gx = cx - w + ((t % 3.2) / 0.7) * w * 2.4
    love.graphics.setColor(1, 1, 1, 0.16)
    love.graphics.polygon("fill", gx, cy + h / 2, gx + 22, cy + h / 2, gx + 22 + h * 0.4, cy - h / 2, gx + h * 0.4, cy - h / 2)
    love.graphics.setScissor(0, CLIP_Y, W, FOOT_Y - CLIP_Y)
  end
end

local function drawShelves(t)
  love.graphics.setScissor(0, CLIP_Y, W, FOOT_Y - CLIP_Y)
  local rise = (1 - ease(anim.intro, 6)) * 140
  for i, s in ipairs(shelves) do
    local d = i - anim.row
    local y = CARDS_Y + d * SHELF_H + rise
    if y > CLIP_Y - SHELF_H and y < H then
      local focus = math.max(0, 1 - math.abs(d))
      local c = i == sel.row and colors.text or colors.dim
      love.graphics.setColor(with(i == sel.row and colors.amber or colors.dim, 0.55 + 0.45 * focus))
      icon(SHELF_ICON[s.title], LEFT, y - 35, 20)
      love.graphics.setFont(fonts.heading)
      love.graphics.setColor(with(c, 0.55 + 0.45 * focus))
      love.graphics.print(s.title:upper(), LEFT + 28, y - 34)
      if i == sel.row then
        love.graphics.setFont(fonts.small)
        love.graphics.setColor(with(colors.dim, focus))
        love.graphics.printf(s.col .. " / " .. #s.games, 0, y - 31, W - LEFT, "right")
      end
      local late
      for j, g in ipairs(s.games) do
        local cx = LEFT + CW / 2 + (j - 1 - s.scroll) * (CW + GAP)
        if cx > -CW and cx < W + CW then
          if i == sel.row and j == s.col then
            late = { g, cx }
          else
            drawCard(g, cx, y + CH / 2, 1, false, 0.4 + 0.5 * focus, t)
          end
        end
      end
      if late then
        local scale = 1.06 + anim.pop * 0.05 * math.cos(anim.change * 22)
        drawCard(late[1], late[2], y + CH / 2, scale, true, 1, t, anim.lean * 0.05)
      end
    end
  end
  love.graphics.setScissor()
end

local function chip(x, y, letter, label)
  love.graphics.setLineWidth(1.5)
  love.graphics.setColor(colors.text)
  love.graphics.circle("line", x + 8, y + 8, 8)
  love.graphics.setFont(fonts.small)
  love.graphics.printf(letter, x, y + 8 - fonts.small:getHeight() / 2, 17, "center")
  love.graphics.setColor(colors.dim)
  love.graphics.print(label, x + 22, y + 8 - fonts.small:getHeight() / 2)
  return x + 22 + fonts.small:getWidth(label) + 18
end

local function chipsWidth(list)
  local w = -18
  for _, c in ipairs(list) do w = w + 22 + fonts.small:getWidth(c[2]) + 18 end
  return w
end

local function drawFooter()
  love.graphics.setColor(colors.asphalt)
  love.graphics.rectangle("fill", 0, FOOT_Y, W, H - FOOT_Y)
  local list = { { "A", "PLAY" }, { "X", "FAVOURITE" }, { "B", "EXIT" } }
  local x = W - 16 - chipsWidth(list)
  for _, c in ipairs(list) do x = chip(x, FOOT_Y + 4, c[1], c[2]) end
  if toast.t > 0 then
    local tw = fonts.small:getWidth(toast.text) + 36
    local x0, y0 = (W - tw) / 2, FOOT_Y - 40
    love.graphics.setColor(colors.green)
    love.graphics.polygon("fill", x0 + 8, y0, x0 + tw + 8, y0, x0 + tw, y0 + 28, x0, y0 + 28)
    love.graphics.setFont(fonts.small)
    love.graphics.setColor(colors.asphalt)
    love.graphics.print(toast.text, x0 + 20, y0 + 14 - fonts.small:getHeight() / 2)
  end
end

local function bulb(x, y, c, lit)
  if lit then
    love.graphics.setColor(with(c, 0.25))
    love.graphics.circle("fill", x, y, 24)
    love.graphics.setColor(c)
  else
    love.graphics.setColor(with(c, 0.14))
  end
  love.graphics.circle("fill", x, y, 14)
  if lit then
    love.graphics.setColor(1, 1, 1, 0.7)
    love.graphics.circle("fill", x - 4, y - 4, 4)
  end
end

local function drawLaunch()
  local t = launching.t
  love.graphics.setColor(with(colors.asphalt, 0.92 * math.min(1, t / 0.12)))
  love.graphics.rectangle("fill", 0, 0, W, H)

  local tx, top = 150, 110
  love.graphics.setColor(0.06, 0.06, 0.08, 1)
  love.graphics.rectangle("fill", tx - 52, top - 28, 104, 236, 8, 8)
  love.graphics.rectangle("fill", tx - 5, top + 208, 10, H)
  love.graphics.setColor(with(colors.dim, 0.5))
  love.graphics.setLineWidth(2)
  love.graphics.rectangle("line", tx - 52, top - 28, 104, 236, 8, 8)
  for i = 1, 4 do
    local c = i == 4 and colors.green or colors.amber
    local lit = (i == 4 and launching.stage == 4) or (i < 4 and launching.stage >= i and launching.stage < 4)
    bulb(tx - 24, top + (i - 1) * 52, c, lit)
    bulb(tx + 24, top + (i - 1) * 52, c, lit)
  end

  local img = covers[launching.game.id]
  local slide = (1 - ease(t, 9)) * 260
  local go = launching.stage == 4 and (t - 0.63) or 0
  local scale = 1.55 + (go > 0 and 0.12 * math.exp(-go * 8) * math.cos(go * 20) or 0)
  local cx, cy = 410 + slide, 240
  love.graphics.push()
  love.graphics.translate(cx, cy)
  love.graphics.rotate(-0.03)
  love.graphics.scale(scale)
  love.graphics.setColor(0, 0, 0, 0.6)
  love.graphics.rectangle("fill", -CW / 2 + 5, -CH / 2 + 8, CW, CH, 3, 3)
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(img, -CW / 2, -CH / 2, 0, CW / img:getWidth(), CH / img:getHeight())
  love.graphics.setLineWidth(2)
  love.graphics.setColor(launching.stage == 4 and colors.green or colors.amber)
  love.graphics.rectangle("line", -CW / 2 - 2, -CH / 2 - 2, CW + 4, CH + 4, 3, 3)
  love.graphics.pop()
  if go > 0 then
    love.graphics.setColor(with(colors.green, 0.3 * math.exp(-go * 7)))
    love.graphics.rectangle("fill", 0, 0, W, H)
  end
end

local function drawConfirm()
  love.graphics.setColor(with(colors.asphalt, 0.88))
  love.graphics.rectangle("fill", 0, 0, W, H)
  love.graphics.setColor(colors.panel)
  love.graphics.polygon("fill", 150, 180, 510, 180, 490, 300, 130, 300)
  love.graphics.setColor(colors.amber)
  love.graphics.polygon("fill", 150, 180, 510, 180, 509, 186, 149, 186)
  love.graphics.setColor(colors.text)
  love.graphics.setFont(fonts.heading)
  love.graphics.printf("LEAVE HOLESHOT?", 130, 210, 380, "center")
  local x = chip(244, 262, "A", "LEAVE")
  chip(x, 262, "B", "STAY")
end

local function drawSplash()
  local t = splash.t
  love.graphics.clear(colors.asphalt)
  local fade = t > 1.4 and math.max(0, 1 - (t - 1.4) / 0.3) or 1
  for i = 0, 2 do
    local w = math.max(0, math.min(1, (t - 0.1 - i * 0.12) / 0.35)) ^ 0.5 * W
    love.graphics.setColor(with(i == 0 and colors.red or colors.amber, 0.9 * fade))
    love.graphics.polygon("fill", 0, 300 + i * 14, w, 300 + i * 14, w - 8, 308 + i * 14, 0, 308 + i * 14)
  end
  local k = math.max(0, t - 0.25)
  local s = (W * 0.8 / logo:getWidth()) * (1 - math.exp(-k * 10) * math.cos(k * 16))
  love.graphics.setColor(1, 1, 1, fade)
  love.graphics.draw(logo, W / 2, 220, 0, s, s, logo:getWidth() / 2, logo:getHeight() / 2)
end

local function drawAll()
  if splash then return drawSplash() end
  local t = love.timer.getTime()
  drawBackground(t)
  drawShelves(t)
  drawHeader()
  drawHero()
  drawFooter()
  if launching then drawLaunch() end
  if confirmExit then drawConfirm() end
end

function love.draw()
  local sw, sh = love.graphics.getDimensions()
  if sw == W and sh == H then return drawAll() end
  -- Any other screen (a PC monitor): draw at 640x480 and enlarge by a whole number, centred.
  screen = screen or love.graphics.newCanvas(W, H)
  screen:setFilter("nearest", "nearest")
  love.graphics.setCanvas(screen)
  love.graphics.clear(0, 0, 0, 1)
  drawAll()
  love.graphics.setCanvas()
  love.graphics.clear(0, 0, 0, 1)
  local s = math.max(1, math.floor(math.min(sw / W, sh / H)))
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.setBlendMode("replace")
  love.graphics.draw(screen, math.floor((sw - W * s) / 2), math.floor((sh - H * s) / 2), 0, s, s)
  love.graphics.setBlendMode("alpha")
end
