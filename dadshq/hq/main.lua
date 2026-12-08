local config = require("config")
local collections = require("games")

local TOP, FOOT = 136, 42
local colors, fonts = {}, {}
local byId = {}
local store = { last = nil, favs = {} }
local state = {}
local held = { dir = nil, t = 0 }
local launchPath, photo, battery, emblem
local batteryTimer = 0
local toast = { text = nil, t = 0 }
local rowH, visible

local function hex(h, a)
  return { tonumber(h:sub(2, 3), 16) / 255, tonumber(h:sub(4, 5), 16) / 255, tonumber(h:sub(6, 7), 16) / 255, a or 1 }
end

local function font(size)
  size = math.floor(size * config.text_scale)
  if config.font then return love.graphics.newFont(config.font, size) end
  return love.graphics.newFont(size)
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

local function favouriteGames()
  local list = {}
  for _, c in ipairs(collections) do
    for _, g in ipairs(c.games) do
      if store.favs[g.id] then list[#list + 1] = g end
    end
  end
  return list
end

local function gameItems(games)
  local items = {}
  for _, g in ipairs(games) do items[#items + 1] = { kind = "game", game = g, label = g.title } end
  return items
end

local function homeItems()
  local items = {}
  local last = store.last and byId[store.last]
  if last then items[#items + 1] = { kind = "game", game = last, label = "Continue: " .. last.title } end
  local favs = favouriteGames()
  if #favs > 0 then items[#items + 1] = { kind = "list", label = "Favourites", games = favs } end
  for _, c in ipairs(collections) do items[#items + 1] = { kind = "list", label = c.name, games = c.games } end
  items[#items + 1] = { kind = "exit", label = "Back to the main menu" }
  return items
end

local function keepInView()
  if state.sel <= state.scroll then state.scroll = state.sel - 1 end
  if state.sel > state.scroll + visible then state.scroll = state.sel - visible end
end

local function openHome(sel)
  state = { screen = "home", items = homeItems(), sel = sel or 1, scroll = 0 }
  state.sel = math.min(state.sel, #state.items)
  keepInView()
end

local function openList(item)
  state = { screen = "list", title = item.label, items = gameItems(item.games), sel = 1, scroll = 0, homeSel = state.sel }
end

local function say(text)
  toast.text, toast.t = text, 2.5
end

local function launch(g)
  store.last = g.id
  saveStore()
  local line = g.port and ("port\t" .. g.port) or ("rom\t" .. g.rom.system .. "\t" .. g.rom.path)
  if not launchPath then
    say("PC preview: would launch " .. g.title)
    if state.screen == "home" then openHome(state.sel) end
    return
  end
  local f = assert(io.open(launchPath, "w"))
  f:write(line, "\n")
  f:close()
  love.event.quit()
end

local function toggleFav(item)
  if item.kind ~= "game" then return end
  local id = item.game.id
  store.favs[id] = not store.favs[id] or nil
  saveStore()
  say(store.favs[id] and (item.game.title .. " added to favourites") or (item.game.title .. " removed from favourites"))
  if state.screen == "home" then
    openHome(state.sel)
  elseif state.title == "Favourites" then
    local favs = favouriteGames()
    if #favs == 0 then return openHome(state.homeSel) end
    state.items = gameItems(favs)
    state.sel = math.min(state.sel, #state.items)
    keepInView()
  end
end

local function act(a)
  local items = state.items
  if a == "up" then
    state.sel = (state.sel - 2) % #items + 1
  elseif a == "down" then
    state.sel = state.sel % #items + 1
  elseif a == "accept" then
    local item = items[state.sel]
    if item.kind == "list" then openList(item)
    elseif item.kind == "game" then launch(item.game)
    elseif item.kind == "exit" then love.event.quit() end
  elseif a == "back" then
    if state.screen == "list" then openHome(state.homeSel) end
  elseif a == "fav" then
    toggleFav(items[state.sel])
  end
  keepInView()
end

local padMap = config.nintendo_layout
  and { b = "accept", a = "back", x = "fav", y = "fav" }
  or { a = "accept", b = "back", x = "fav", y = "fav" }
local keyMap = { ["return"] = "accept", z = "accept", escape = "back", backspace = "back", x = "back", f = "fav" }

function love.load(args)
  launchPath = args[1]
  if launchPath then love.window.setFullscreen(true) end
  love.mouse.setVisible(false)
  for k, v in pairs(config.colors) do colors[k] = hex(v) end
  fonts.big = font(34)
  fonts.row = font(24)
  fonts.small = font(16)
  rowH = math.floor(56 * config.text_scale)
  visible = math.floor((480 - TOP - FOOT) / rowH)
  indexGames()
  loadStore()
  emblem = love.graphics.newImage("monkey.png")
  emblem:setFilter("nearest", "nearest")
  photo = pickPhoto()
  battery = readBattery()
  openHome(1)
end

local function heldDir()
  if love.keyboard.isDown("up") then return "up" end
  if love.keyboard.isDown("down") then return "down" end
  for _, j in ipairs(love.joystick.getJoysticks()) do
    if j:isGamepad() then
      local y = j:getGamepadAxis("lefty")
      if j:isGamepadDown("dpup") or y < -0.6 then return "up" end
      if j:isGamepadDown("dpdown") or y > 0.6 then return "down" end
    end
  end
end

function love.update(dt)
  local dir = heldDir()
  if dir ~= held.dir then
    held.dir, held.t = dir, 0.4
    if dir then act(dir) end
  elseif dir then
    held.t = held.t - dt
    if held.t <= 0 then
      held.t = 0.12
      act(dir)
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

local function drawBackground(W, H)
  love.graphics.clear(colors.ink)
  if not photo then return end
  local s = math.max(W / photo:getWidth(), H / photo:getHeight())
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(photo, (W - photo:getWidth() * s) / 2, (H - photo:getHeight() * s) / 2, 0, s, s)
  love.graphics.setColor(colors.ink[1], colors.ink[2], colors.ink[3], 0.78)
  love.graphics.rectangle("fill", 0, 0, W, H)
end

local function drawHeader(W)
  love.graphics.setFont(fonts.small)
  love.graphics.setColor(colors.teal)
  love.graphics.print(config.title, 24, 16)
  love.graphics.setColor(colors.dim)
  local right = clock() .. (battery and ("   " .. battery .. "%") or "")
  love.graphics.printf(right, 24, 16, W - 48, "right")
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(emblem, W - 24 - emblem:getWidth() * 2, 42, 0, 2, 2)

  local sub
  love.graphics.setFont(fonts.big)
  love.graphics.setColor(colors.text)
  if state.screen == "home" then
    love.graphics.print(greeting(), 24, 46)
    sub = os.date("%A, %B ") .. tonumber(os.date("%d"))
  else
    love.graphics.print(state.title, 24, 46)
    local item = state.items[state.sel]
    sub = item.game.note or (#state.items .. " games")
  end
  love.graphics.setFont(fonts.small)
  love.graphics.setColor(colors.dim)
  love.graphics.print(sub, 24, 46 + fonts.big:getHeight() + 4)
end

local function drawRows(W)
  local items = state.items
  for i = state.scroll + 1, math.min(#items, state.scroll + visible) do
    local item = items[i]
    local y = TOP + (i - state.scroll - 1) * rowH
    local h = rowH - 8
    local on = i == state.sel
    love.graphics.setColor(on and colors.accent or { colors.panel[1], colors.panel[2], colors.panel[3], 0.85 })
    love.graphics.rectangle("fill", 16, y, W - 32, h, 10, 10)

    love.graphics.setFont(fonts.row)
    love.graphics.setColor(colors.text)
    love.graphics.print(item.label, 32, y + (h - fonts.row:getHeight()) / 2)

    love.graphics.setFont(fonts.small)
    love.graphics.setColor(on and colors.text or colors.dim)
    local ty = y + (h - fonts.small:getHeight()) / 2
    if item.kind == "list" then
      love.graphics.printf(#item.games .. (#item.games == 1 and " game" or " games"), 32, ty, W - 64, "right")
    elseif item.kind == "game" and store.favs[item.game.id] then
      star(W - 44, y + h / 2, 9, on and colors.text or colors.teal)
    end
  end

  love.graphics.setColor(colors.dim)
  if state.scroll > 0 then
    love.graphics.polygon("fill", W / 2 - 8, TOP - 6, W / 2 + 8, TOP - 6, W / 2, TOP - 14)
  end
  if state.scroll + visible < #items then
    local y = TOP + visible * rowH - 4
    love.graphics.polygon("fill", W / 2 - 8, y, W / 2 + 8, y, W / 2, y + 8)
  end
end

local function drawFooter(W, H)
  love.graphics.setFont(fonts.small)
  love.graphics.setColor(colors.dim)
  local hint = state.screen == "home" and "A  Choose        X  Favourite" or "A  Play        B  Back        X  Favourite"
  love.graphics.print(hint, 24, H - FOOT + 10)
  if toast.t > 0 then
    local tw = fonts.small:getWidth(toast.text) + 32
    local th = fonts.small:getHeight() + 16
    local x, y = (W - tw) / 2, H - FOOT - th - 8
    love.graphics.setColor(colors.teal)
    love.graphics.rectangle("fill", x, y, tw, th, 8, 8)
    love.graphics.setColor(colors.ink)
    love.graphics.print(toast.text, x + 16, y + 8)
  end
end

function love.draw()
  local W, H = love.graphics.getDimensions()
  drawBackground(W, H)
  drawHeader(W)
  drawRows(W)
  drawFooter(W, H)
end
