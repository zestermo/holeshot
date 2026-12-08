local config = require("config")
local collections = require("games")

local CW, CH, GAP = 120, 160, 18
local LEFT, SHELF_Y, SHELF_H, HORIZON = 44, 232, 222, 196
local JUMP = "Jump back in"

local colors, fonts = {}, {}
local byId, covers, tints = {}, {}, {}
local store = { last = nil, favs = {} }
local shelves = {}
local sel = { row = 1 }
local anim = { row = 1, pop = 0, change = 1, intro = 0, glow = { 1, 0.7, 0 } }
local held = { dir = nil, t = 0 }
local launchPath, photo, battery, emblem
local batteryTimer = 0
local toast = { text = nil, t = 0 }
local launching, confirmExit

local function hex(h, a)
  return { tonumber(h:sub(2, 3), 16) / 255, tonumber(h:sub(4, 5), 16) / 255, tonumber(h:sub(6, 7), 16) / 255, a or 1 }
end

local function with(c, a)
  return c[1], c[2], c[3], a
end

local function hsv(h, s, v)
  local i = math.floor(h * 6)
  local f = h * 6 - i
  local p, q, t = v * (1 - s), v * (1 - f * s), v * (1 - (1 - f) * s)
  i = i % 6
  if i == 0 then return { v, t, p } elseif i == 1 then return { q, v, p } elseif i == 2 then return { p, v, t }
  elseif i == 3 then return { p, q, v } elseif i == 4 then return { t, p, v } end
  return { v, p, q }
end

local function ease(t, speed)
  return 1 - math.exp(-t * (speed or 10))
end

local function font(size)
  size = math.floor(size * config.text_scale)
  if config.font then return love.graphics.newFont(config.font, size) end
  return love.graphics.newFont(size)
end

local function hue(id)
  local n = 0
  for i = 1, #id do n = (n * 31 + id:byte(i)) % 360 end
  return n / 360
end

local function loadCover(g)
  local file = "covers/" .. g.id .. ".png"
  if not love.filesystem.getInfo(file) then
    tints[g.id] = hsv(hue(g.id), 0.7, 1)
    return
  end
  local data = love.image.newImageData(file)
  local r, gr, b, n = 0, 0, 0, 0
  for y = 0, 7 do
    for x = 0, 7 do
      local pr, pg, pb = data:getPixel(math.floor((x + 0.5) * data:getWidth() / 8), math.floor((y + 0.5) * data:getHeight() / 8))
      r, gr, b, n = r + pr, gr + pg, b + pb, n + 1
    end
  end
  local m = math.max(r, gr, b)
  tints[g.id] = { r / m, gr / m, b / m }
  covers[g.id] = love.graphics.newImage(data)
end

local function indexGames()
  for _, c in ipairs(collections) do
    assert(c.name and c.games, "Each collection needs a name and a games list")
    for _, g in ipairs(c.games) do
      assert(g.id and g.title, "Every game needs an id and a title")
      assert(not byId[g.id], "Duplicate game id: " .. g.id)
      assert((g.port ~= nil) ~= (g.rom ~= nil), g.id .. " needs exactly one of port or rom")
      if g.rom then assert(g.rom.system and g.rom.path, g.id .. ": rom needs system and path") end
      byId[g.id] = g
      loadCover(g)
    end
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
  local was = shelves[sel.row]
  local keep = was and was.title
  local cols = {}
  for _, s in ipairs(shelves) do cols[s.title] = s end
  shelves = {}
  local function add(title, games)
    local old = cols[title]
    local col = math.min(old and old.col or 1, #games)
    shelves[#shelves + 1] = { title = title, games = games, col = col, scroll = old and old.scroll or 0 }
  end
  local jump = {}
  local last = store.last and byId[store.last]
  if last then jump[1] = last end
  for _, c in ipairs(collections) do
    for _, g in ipairs(c.games) do
      if store.favs[g.id] and g ~= last then jump[#jump + 1] = g end
    end
  end
  if #jump > 0 then add(JUMP, jump) end
  for _, c in ipairs(collections) do add(c.name, c.games) end
  sel.row = math.min(sel.row, #shelves)
  for i, s in ipairs(shelves) do
    if s.title == keep then sel.row = i end
  end
end

local function current()
  local s = shelves[sel.row]
  return s.games[s.col], s
end

local function say(text)
  toast.text, toast.t = text, 2.5
end

local function changed()
  anim.pop, anim.change = 1, 0
end

local function launch(g)
  store.last = g.id
  saveStore()
  local line = g.port and ("port\t" .. g.port) or ("rom\t" .. g.rom.system .. "\t" .. g.rom.path)
  if not launchPath then
    say("PC preview: would launch " .. g.title)
    buildShelves()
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
end

local function act(a)
  if launching then return end
  if confirmExit then
    if a == "accept" then love.event.quit() elseif a == "back" then confirmExit = false end
    return
  end
  local s = shelves[sel.row]
  if a == "up" and sel.row > 1 then
    sel.row = sel.row - 1
    changed()
  elseif a == "down" and sel.row < #shelves then
    sel.row = sel.row + 1
    changed()
  elseif a == "left" and s.col > 1 then
    s.col = s.col - 1
    changed()
  elseif a == "right" and s.col < #s.games then
    s.col = s.col + 1
    changed()
  elseif a == "accept" then
    launching = { game = current(), t = 0 }
  elseif a == "back" then
    confirmExit = true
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
  if launchPath then love.window.setFullscreen(true) end
  love.mouse.setVisible(false)
  for k, v in pairs(config.colors) do colors[k] = hex(v) end
  fonts.huge = font(96)
  fonts.big = font(38)
  fonts.mid = font(20)
  fonts.row = font(17)
  fonts.small = font(14)
  indexGames()
  loadStore()
  emblem = love.graphics.newImage("monkey.png")
  emblem:setFilter("nearest", "nearest")
  photo = pickPhoto()
  battery = readBattery()
  buildShelves()
  local g = current()
  anim.glow = { tints[g.id][1], tints[g.id][2], tints[g.id][3] }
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
    if launching.t > 0.85 then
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
  return string.format("%d:%02d %s", h, t.min, t.hour < 12 and "am" or "pm")
end

local function greeting()
  local h = os.date("*t").hour
  local part = h < 12 and "morning" or h < 17 and "afternoon" or "evening"
  return "Good " .. part .. ", " .. config.name
end

local function star(x, y, r, c)
  local pts = {}
  for i = 0, 9 do
    local a = -math.pi / 2 + i * math.pi / 5
    local d = i % 2 == 0 and r or r * 0.45
    pts[#pts + 1] = x + math.cos(a) * d
    pts[#pts + 1] = y + math.sin(a) * d
  end
  love.graphics.setColor(c)
  for _, tri in ipairs(love.math.triangulate(pts)) do love.graphics.polygon("fill", tri) end
end

local function slanted(text, f, x, y, shear)
  love.graphics.push()
  love.graphics.translate(x, y)
  love.graphics.shear(shear or -0.2, 0)
  love.graphics.setFont(f)
  love.graphics.print(text, 0, 0)
  love.graphics.pop()
end

local function drawBackground(W, H, t)
  love.graphics.clear(colors.asphalt)
  if photo then
    local s = math.max(W / photo:getWidth(), H / photo:getHeight())
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(photo, (W - photo:getWidth() * s) / 2, (H - photo:getHeight() * s) / 2, 0, s, s)
    love.graphics.setColor(with(colors.asphalt, 0.8))
    love.graphics.rectangle("fill", 0, 0, W, H)
  end
  for i = 0, 11 do
    love.graphics.setColor(with(anim.glow, 0.035 * (12 - i) / 12 * (1 + i * 0.25)))
    love.graphics.rectangle("fill", 0, HORIZON - 16 - i * 15, W, 16)
  end
  love.graphics.setColor(with(anim.glow, 0.5))
  love.graphics.rectangle("fill", 0, HORIZON, W, 1)

  local vx = W / 2
  love.graphics.setColor(with(colors.text, 0.07))
  love.graphics.setLineWidth(2)
  love.graphics.line(vx - 6, HORIZON, -160, H)
  love.graphics.line(vx + 6, HORIZON, W + 160, H)
  for i = 0, 7 do
    local u = ((i + t * 1.6) % 8) / 8
    local a, b = u * u, math.min(1, (u + 0.05)) ^ 2
    local y0, y1 = HORIZON + (H - HORIZON) * a, HORIZON + (H - HORIZON) * b
    local w0, w1 = 1 + 7 * a, 1 + 7 * b
    love.graphics.setColor(with(colors.amber, 0.05 + 0.12 * u))
    love.graphics.polygon("fill", vx - w0, y0, vx + w0, y0, vx + w1, y1, vx - w1, y1)
  end
end

local function drawHeader(W, t)
  local drop = (1 - ease(anim.intro, 8)) * -40
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(emblem, 20, 8 + drop + math.sin(t * 2) * 1.2, 0, 1, 1)
  for i = 0, 2 do
    love.graphics.setColor(i == 0 and colors.red or colors.amber)
    love.graphics.polygon("fill", 70 + i * 9, 34 + drop, 76 + i * 9, 34 + drop, 82 + i * 9, 16 + drop, 76 + i * 9, 16 + drop)
  end
  love.graphics.setColor(colors.text)
  slanted(config.title, fonts.mid, 106, 14 + drop, -0.25)
  love.graphics.setFont(fonts.small)
  love.graphics.setColor(colors.dim)
  local right = greeting() .. "      " .. clock() .. (battery and ("      " .. battery .. "%") or "")
  love.graphics.printf(right, 0, 19 + drop, W - 24, "right")
end

local function drawHero(W)
  local g, s = current()
  local k = ease(anim.change, 12)
  local x = LEFT + (1 - k) * 28
  love.graphics.setFont(fonts.small)
  love.graphics.setColor(with(colors.amber, k))
  love.graphics.print(s.title:upper() .. "    " .. s.col .. " / " .. #s.games, x, 70)
  love.graphics.setColor(with(colors.asphalt, 0.8 * k))
  slanted(g.title, fonts.big, x + 3, 91)
  love.graphics.setColor(with(colors.text, k))
  slanted(g.title, fonts.big, x, 88)
  local tw = math.min(fonts.big:getWidth(g.title), W - LEFT * 2)
  love.graphics.setColor(with(colors.amber, k))
  love.graphics.polygon("fill", x - 4, 140, x - 4 + tw * 0.6 * k, 140, x - 1 + tw * 0.6 * k, 136, x - 1, 136)
  love.graphics.setColor(with(colors.red, k))
  love.graphics.polygon("fill", x + tw * 0.6 * k + 2, 140, x + tw * 0.75 * k + 2, 140, x + tw * 0.75 * k + 5, 136, x + tw * 0.6 * k + 5, 136)
  love.graphics.setFont(fonts.mid)
  love.graphics.setColor(with(colors.dim, k))
  love.graphics.print(g.note or "", x, 150)
  if store.favs[g.id] then star(W - LEFT - 6, 104, 11, { with(colors.amber, k) }) end
end

local function drawFallback(g)
  local c = hsv(hue(g.id), 0.55, 0.5)
  love.graphics.setColor(c)
  love.graphics.rectangle("fill", -CW / 2, -CH / 2, CW, CH)
  love.graphics.setColor(0, 0, 0, 0.28)
  love.graphics.rectangle("fill", -CW / 2, 0, CW, CH / 2)
  love.graphics.setColor(1, 1, 1, 0.07)
  for i = -3, 3 do
    love.graphics.polygon("fill", i * 44 - 10, CH / 2, i * 44 + 10, CH / 2, i * 44 + 90, -CH / 2, i * 44 + 70, -CH / 2)
  end
  love.graphics.setFont(fonts.huge)
  love.graphics.setColor(1, 1, 1, 0.16)
  love.graphics.printf(g.title:sub(1, 1), -CW / 2, -CH / 2 - 6, CW, "center")
  love.graphics.setFont(fonts.row)
  local _, lines = fonts.row:getWrap(g.title, CW - 16)
  local y = CH / 2 - 14 - #lines * fonts.row:getHeight()
  love.graphics.setColor(0, 0, 0, 0.6)
  love.graphics.printf(g.title, -CW / 2 + 9, y + 1, CW - 16, "left")
  love.graphics.setColor(colors.text)
  love.graphics.printf(g.title, -CW / 2 + 8, y, CW - 16, "left")
  love.graphics.setColor(with(colors.amber, 1))
  love.graphics.rectangle("fill", -CW / 2 + 8, y - 6, 22, 3)
end

local function drawCard(g, cx, cy, scale, on, alpha, t, clipY)
  love.graphics.push()
  love.graphics.translate(cx, cy)
  love.graphics.scale(scale)
  love.graphics.setColor(0, 0, 0, 0.45 * alpha)
  love.graphics.rectangle("fill", -CW / 2 + 4, -CH / 2 + 7, CW, CH, 4, 4)
  if covers[g.id] then
    local img = covers[g.id]
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(img, -CW / 2, -CH / 2, 0, CW / img:getWidth(), CH / img:getHeight())
  else
    drawFallback(g)
  end
  if store.favs[g.id] then
    love.graphics.setColor(with(colors.asphalt, 0.85))
    love.graphics.circle("fill", CW / 2 - 13, -CH / 2 + 13, 10)
    star(CW / 2 - 13, -CH / 2 + 13, 7, colors.amber)
  end
  if on then
    love.graphics.setLineWidth(3)
    love.graphics.setColor(colors.amber)
    love.graphics.rectangle("line", -CW / 2 - 3, -CH / 2 - 3, CW + 6, CH + 6, 5, 5)
    love.graphics.setColor(with(colors.amber, 0.25 + 0.15 * math.sin(t * 5)))
    love.graphics.rectangle("line", -CW / 2 - 7, -CH / 2 - 7, CW + 14, CH + 14, 8, 8)
  else
    love.graphics.setColor(with(colors.asphalt, 1 - alpha))
    love.graphics.rectangle("fill", -CW / 2, -CH / 2, CW, CH)
  end
  love.graphics.pop()

  if on then
    local w, h = CW * scale, CH * scale
    local top = math.max(clipY, cy - h / 2)
    love.graphics.setScissor(cx - w / 2, top, w, math.max(0, cy + h / 2 - top))
    local u = (t % 2.8) / 0.75
    local gx = cx - w + u * w * 2.4
    love.graphics.setColor(1, 1, 1, 0.2)
    love.graphics.polygon("fill", gx, cy + h / 2, gx + 26, cy + h / 2, gx + 26 + h * 0.4, cy - h / 2, gx + h * 0.4, cy - h / 2)
    love.graphics.setScissor(0, clipY, 640, 480 - clipY)
  end
end

local function drawShelves(W, H, t)
  local clipY = HORIZON + 4
  love.graphics.setScissor(0, clipY, W, H - clipY)
  local rise = (1 - ease(anim.intro, 6)) * 120
  for i, s in ipairs(shelves) do
    local d = i - anim.row
    local y = SHELF_Y + d * SHELF_H + rise
    if y > clipY - SHELF_H and y < H + 20 then
      local focus = math.max(0, 1 - math.abs(d))
      love.graphics.setFont(fonts.mid)
      love.graphics.setColor(with(i == sel.row and colors.text or colors.dim, 0.5 + 0.5 * focus))
      slanted(s.title, fonts.mid, LEFT, y - 26, -0.2)
      local late
      for j, g in ipairs(s.games) do
        local cx = LEFT + CW / 2 + (j - 1 - s.scroll) * (CW + GAP) + 6
        if cx > -CW and cx < W + CW then
          local on = i == sel.row and j == s.col
          if on then
            late = { g, cx }
          else
            drawCard(g, cx, y + CH / 2 + 8, 1, false, 0.45 + 0.4 * focus, t, clipY)
          end
        end
      end
      if late then
        local scale = 1.13 + anim.pop * 0.1 * math.cos(anim.change * 22)
        drawCard(late[1], late[2], y + CH / 2 + 8 - 4, scale, true, 1, t, clipY)
      end
    end
  end
  love.graphics.setScissor()
end

local function chip(x, y, letter, label)
  love.graphics.setColor(colors.amber)
  love.graphics.circle("fill", x + 10, y + 9, 10)
  love.graphics.setFont(fonts.small)
  love.graphics.setColor(colors.asphalt)
  love.graphics.printf(letter, x, y + 9 - fonts.small:getHeight() / 2, 20, "center")
  love.graphics.setColor(colors.text)
  love.graphics.print(label, x + 26, y + 9 - fonts.small:getHeight() / 2)
  return x + 26 + fonts.small:getWidth(label) + 22
end

local function drawFooter(W, H)
  love.graphics.setColor(with(colors.asphalt, 0.88))
  love.graphics.rectangle("fill", 0, H - 34, W, 34)
  for i = 0, W / 6 do
    love.graphics.setColor(with(colors.text, (i % 2 == 0) and 0.22 or 0.06))
    love.graphics.rectangle("fill", i * 6, H - 36, 6, 3)
  end
  local x = chip(24, H - 26, "A", "Play")
  x = chip(x, H - 26, "X", "Favourite")
  chip(x, H - 26, "B", "Exit")
  if toast.t > 0 then
    local tw = fonts.small:getWidth(toast.text) + 36
    local x0, y0 = (W - tw) / 2, H - 78
    love.graphics.setColor(colors.green)
    love.graphics.polygon("fill", x0 + 10, y0, x0 + tw + 10, y0, x0 + tw, y0 + 30, x0, y0 + 30)
    love.graphics.setFont(fonts.small)
    love.graphics.setColor(colors.asphalt)
    love.graphics.print(toast.text, x0 + 22, y0 + 15 - fonts.small:getHeight() / 2)
  end
end

local function bulb(x, y, c, lit)
  if lit then
    love.graphics.setColor(with(c, 0.25))
    love.graphics.circle("fill", x, y, 22)
    love.graphics.setColor(c)
  else
    love.graphics.setColor(with(c, 0.16))
  end
  love.graphics.circle("fill", x, y, 13)
  if lit then
    love.graphics.setColor(1, 1, 1, 0.7)
    love.graphics.circle("fill", x - 4, y - 4, 4)
  end
end

local function drawLaunch(W, H)
  local t = launching.t
  love.graphics.setColor(with(colors.asphalt, 0.86 * math.min(1, t / 0.12)))
  love.graphics.rectangle("fill", 0, 0, W, H)
  local cx, top = W / 2, 96
  love.graphics.setColor(0.07, 0.07, 0.09, 1)
  love.graphics.rectangle("fill", cx - 48, top - 20, 96, 208, 8, 8)
  love.graphics.setColor(with(colors.dim, 0.5))
  love.graphics.setLineWidth(2)
  love.graphics.rectangle("line", cx - 48, top - 20, 96, 208, 8, 8)
  for i = 1, 4 do
    local c = i == 4 and colors.green or colors.amber
    local lit = i == 4 and t > 0.55 or (i < 4 and t > 0.1 + (i - 1) * 0.15 and t <= 0.55)
    bulb(cx - 22, top + (i - 1) * 46 + 8, c, lit)
    bulb(cx + 22, top + (i - 1) * 46 + 8, c, lit)
  end
  love.graphics.setColor(colors.text)
  love.graphics.setFont(fonts.big)
  love.graphics.printf(launching.game.title, 0, top + 210, W, "center")
end

local function drawConfirm(W, H)
  love.graphics.setColor(with(colors.asphalt, 0.85))
  love.graphics.rectangle("fill", 0, 0, W, H)
  love.graphics.setColor(colors.panel)
  love.graphics.polygon("fill", 150, 180, 510, 180, 490, 300, 130, 300)
  love.graphics.setColor(colors.amber)
  love.graphics.polygon("fill", 150, 180, 510, 180, 509, 186, 149, 186)
  love.graphics.setColor(colors.text)
  love.graphics.setFont(fonts.mid)
  love.graphics.printf("Leave " .. config.title .. "?", 130, 214, 380, "center")
  local x = chip(232, 258, "A", "Leave")
  chip(x, 258, "B", "Stay")
end

function love.draw()
  local W, H = love.graphics.getDimensions()
  local t = love.timer.getTime()
  drawBackground(W, H, t)
  drawShelves(W, H, t)
  drawHeader(W, t)
  drawHero(W)
  drawFooter(W, H)
  if launching then drawLaunch(W, H) end
  if confirmExit then drawConfirm(W, H) end
end
