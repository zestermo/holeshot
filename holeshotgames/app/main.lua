local retro = require("lib.retro")
local input = require("lib.input")
local settings = require("settings")
local sfx = require("lib.sfx")
local save = require("lib.save")
local fx = require("lib.fx")
local ui = require("lib.ui")
local app = require("lib.app")
local sprites = require("lib.sprites")
local juice = require("lib.juice")

local GAMES = {
  merge = "games.merge",
  conquest = "games.conquest",
  solitaire = "games.solitaire",
  tiles = "games.tiles",
  blocks = "games.blocks",
  lasthand = "games.lasthand",
  heist = "games.heist",
  showdown = "games.showdown",
  gridiron = "games.gridiron",
  crown = "games.crown",
}

local game, mode, menu, prefs, overInfo, helpBack, helpPage
local emblem, emblemQ
local shownMode, modeT = nil, 0

local function ease(t, speed)
  return 1 - math.exp(-t * (speed or 10))
end

-- Scales everything drawn by fn around (cx, cy) with a springy pop that starts at modeT = 0.
local function popIn(cx, cy, fn)
  local k = math.max(0.01, 1 - math.exp(-modeT * 9) * math.cos(modeT * 17))
  love.graphics.push()
  love.graphics.translate(cx, cy)
  love.graphics.scale(k)
  love.graphics.rotate(juice.punch(modeT, 0.06, 15, 6))
  love.graphics.translate(-cx, -cy)
  fn()
  love.graphics.pop()
end

local function savePrefs()
  save.store("prefs", prefs)
end

local SHAKE = { { name = "FULL", level = 1 }, { name = "SOFT", level = 0.4 }, { name = "OFF", level = 0 } }
-- How far a stick must move before it counts.
local STICKS = { { name = "NORMAL", zone = 0.2 }, { name = "LIGHT", zone = 0.12 }, { name = "FIRM", zone = 0.32 } }

local function layout()
  if prefs.layout == nil then return settings.nintendo_layout end
  return prefs.layout
end

-- Volume steps. prefs.music and prefs.sfx stay as on/off flags so older saved settings still read correctly.
local VOLUME = { { name = "FULL", level = 1 }, { name = "MID", level = 0.6 }, { name = "LOW", level = 0.3 }, { name = "OFF", level = 0 } }

local function volume(key, on)
  return VOLUME[prefs[key] or (on and 1 or #VOLUME)]
end

local function applyAudio()
  sfx.setEnabled(prefs.sfx)
  sfx.setVolume(volume("svol", prefs.sfx).level)
  sfx.setMusicVolume(volume("mvol", prefs.music).level)
  sfx.music(prefs.music and game.music or nil)
end

local function stepVolume(key, flag)
  local i = prefs[key] or (prefs[flag] and 1 or #VOLUME)
  i = i % #VOLUME + 1
  prefs[key], prefs[flag] = i, VOLUME[i].level > 0
  savePrefs()
  applyAudio()
end

local function toggles()
  return {
    { label = function() return "MUSIC: " .. volume("mvol", prefs.music).name end, toggle = true,
      run = function() stepVolume("mvol", "music") end },
    { label = function() return "SOUNDS: " .. volume("svol", prefs.sfx).name end, toggle = true,
      run = function() stepVolume("svol", "sfx"); sfx.play("select") end },
    { label = function() return "SCREEN: " .. (prefs.crt and "CRT" or "CRISP") end, toggle = true,
      run = function() prefs.crt = not prefs.crt; savePrefs() end },
    { label = function() return "STICKS: " .. STICKS[prefs.sticks or 1].name end, toggle = true,
      run = function()
        prefs.sticks = (prefs.sticks or 1) % #STICKS + 1
        input.deadzone = STICKS[prefs.sticks].zone
        savePrefs()
      end },
    { label = function() return "BUTTONS: " .. (layout() and "AS PRINTED" or "SWAPPED") end, toggle = true,
      run = function()
        prefs.layout = not layout()
        input.setLayout(prefs.layout)
        savePrefs()
      end },
    { label = function() return "SHAKE: " .. SHAKE[prefs.shake or 1].name end, toggle = true,
      run = function()
        prefs.shake = (prefs.shake or 1) % #SHAKE + 1
        fx.level = SHAKE[prefs.shake].level
        savePrefs()
        fx.shake(4)
      end },
  }
end

-- A game may name a skin module (G.skin = "gridiron.skin"). A skin can replace the menus, the title lettering,
-- the pause, help and game-over screens, the button hints and the wipe between screens; anything it leaves out
-- keeps the shared look. See holeshotgames/README.md.
local skin = {}
local wipe

-- Runs fn behind the skin's wipe: the screen is covered, fn runs unseen, then the screen is uncovered.
local function go(fn)
  local w = skin.wipe
  if not w then return fn() end
  if wipe then return end
  wipe = { t = 0, dur = w.dur or 0.7, fn = fn }
  if w.sound then sfx.play(w.sound) end
end
app.wipe = go

local function newMenu(items)
  return skin.menu and skin.menu(items) or ui.menu(items)
end

-- Sound, screen and shake live on their own page so the title and pause menus stay short.
local function openOptions(back)
  local items = toggles()
  items[#items + 1] = { label = "DONE", run = back }
  menu = newMenu(items)
end

local function leave()
  if game.suspend then game:suspend() end
end

local function startNow(resume)
  fx.reset()
  game:start(resume)
  mode = "play"
end

local function startGame(resume)
  go(function() startNow(resume) end)
end

local openTitle, openPause

local function showHelp(back)
  helpBack = back
  helpPage = 1
  mode = "help"
end

openTitle = function()
  local items = {}
  if game.canContinue and game:canContinue() then
    items[#items + 1] = { label = "CONTINUE", run = function() startGame(true) end }
  end
  items[#items + 1] = { label = "NEW GAME", run = function() startGame(false) end }
  items[#items + 1] = { label = "HOW TO PLAY", run = function() showHelp(openTitle) end }
  items[#items + 1] = { label = "OPTIONS", run = function() openOptions(openTitle) end }
  items[#items + 1] = { label = "BACK TO MENU", run = function() love.event.quit() end }
  menu = newMenu(items)
  mode = "title"
end

openPause = function()
  local items = {
    { label = "RESUME", run = function() mode = "play" end },
    { label = "RESTART", run = function() startGame(false) end },
    { label = "HOW TO PLAY", run = function() showHelp(openPause) end },
    { label = "OPTIONS", run = function() openOptions(openPause) end },
  }
  items[#items + 1] = { label = "QUIT TO TITLE", run = function() go(function() leave(); openTitle() end) end }
  items[#items + 1] = { label = "BACK TO MENU", run = function() leave(); love.event.quit() end }
  menu = newMenu(items)
  mode = "pause"
end

app.gameOver = function(info)
  overInfo = info
  mode = "over"
  sfx.play(info.win and "win" or "lose")
end

-- For games that keep their own menus: saves and goes back to the title screen.
app.title = function()
  go(function()
    leave()
    openTitle()
  end)
end

local function onAction(a)
  if wipe then return end
  if mode == "play" then
    if a == "start" then
      sfx.play("select")
      openPause()
    else
      game:action(a)
    end
  elseif mode == "pause" and (a == "start" or a == "b") then
    sfx.play("back")
    mode = "play"
  elseif mode == "title" or mode == "pause" then
    menu:action(a)
  elseif mode == "help" then
    if a == "a" or a == "b" or a == "start" then
      sfx.play("back")
      helpBack()
    elseif (a == "left" or a == "right" or a == "l" or a == "r") and game.helpPages then
      -- A game whose help runs to more than one page turns them with left and right.
      helpPage = (helpPage - 1 + ((a == "left" or a == "l") and -1 or 1)) % game.helpPages + 1
      sfx.play("move")
    end
  elseif mode == "over" then
    if a == "a" then
      sfx.play("select")
      startGame(false)
    elseif a == "b" then
      sfx.play("back")
      go(openTitle)
    end
  end
end

local function onRelease(a)
  if mode == "play" and game.release then game:release(a) end
end

function love.load(args)
  local id = args[1]
  assert(GAMES[id], "Usage: love app <merge|conquest|solitaire|tiles|blocks|lasthand|heist|showdown|gridiron|crown> [fullscreen]")
  if args[2] == "fullscreen" then love.window.setFullscreen(true) end
  love.mouse.setVisible(false)
  retro.init()
  sfx.init()
  emblem = sprites.sheet("monkey")
  local m = emblem.meta.small
  emblemQ = sprites.quad(emblem, m.x, m.y, m.size, m.size)
  prefs = save.load("prefs")
  if prefs.music == nil then prefs = { music = true, sfx = true, crt = true } end
  fx.level = SHAKE[prefs.shake or 1].level
  input.deadzone = STICKS[prefs.sticks or 1].zone
  input.setLayout(layout())
  game = require(GAMES[id])
  if game.skin then skin = require(game.skin) end
  ui.skin = skin
  retro.setFace(skin.mixed)
  if game.load then game:load() end
  applyAudio()
  input.init(onAction, onRelease)
  openTitle()
end

function love.update(dt)
  dt = math.min(dt, 1 / 20)
  if mode ~= shownMode then shownMode, modeT = mode, 0 end
  modeT = modeT + dt
  if wipe then
    wipe.t = wipe.t + dt
    if not wipe.fired and wipe.t >= wipe.dur / 2 then
      wipe.fired = true
      wipe.fn()
    end
    if wipe.t >= wipe.dur then wipe = nil end
  end
  input.stickDirs = not (mode == "play" and game.analog)
  input.update(dt)
  if mode == "play" then game:update(dt) end
  if mode == "title" and game.updateTitle then game:updateTitle(dt) end
  if mode == "play" or mode == "over" then fx.update(dt) end
end

function love.keypressed(k)
  input.keypressed(k)
end

function love.gamepadpressed(_, b)
  input.gamepadpressed(b)
end

function love.keyreleased(k)
  input.keyreleased(k)
end

function love.gamepadreleased(_, b)
  input.gamepadreleased(b)
end

function love.quit()
  leave()
end

local function drawTitle()
  if game.drawTitle then
    game:drawTitle()
  else
    retro.gradient(0, 0, retro.W, retro.H, "navy", "night")
  end
  local t = love.timer.getTime()
  local best = game.best and game:best()
  if skin.drawTitle then
    skin.drawTitle(game, menu, modeT, best)
  else
    local drop = (1 - ease(modeT, 7)) * -40
    juice.wave(game.title, retro.W / 2, 16 + drop, { s = 3, c = "sun", shadow = "bark", amp = 2, rot = 0.07, glint = 1 })
    if game.subtitle then juice.wave(game.subtitle, retro.W / 2, 44 + drop * 0.5, { c = "cream", shadow = true, amp = 0.8, rot = 0.02, speed = 2 }) end
    menu:draw(retro.W / 2, 68 + (1 - ease(modeT, 8)) * 60)
    if best then juice.text(best, retro.W / 2, 231, { c = "sun", shadow = true, s = 1 + math.sin(t * 2.4) * 0.04 }) end
  end
  -- Every title screen carries the emblem, whatever the skin.
  local m = emblem.meta.small
  juice.sprite(emblem, emblemQ, 4 + m.size / 2, retro.H - 4 - m.size / 2 + math.sin(t * 2) * 1.5, math.sin(t * 1.3) * 0.12, 1 + math.sin(t * 2.6) * 0.04, 1, 3)
end

local function drawHelp()
  if skin.drawHelp then return skin.drawHelp(game, modeT, helpPage) end
  ui.dim(0.7 * ease(modeT, 12))
  love.graphics.push()
  love.graphics.translate(0, (1 - ease(modeT, 11)) * retro.H)
  love.graphics.rotate(juice.punch(modeT, 0.025, 12, 5))
  retro.panel(14, 12, retro.W - 28, retro.H - 24, "paper")
  juice.wave("HOW TO PLAY", retro.W / 2, 20, { s = 2, c = "bark", amp = 1, rot = 0.03 })
  local y = 46
  for _, para in ipairs(game.help) do
    for _, line in ipairs(retro.wrap(para, retro.W - 52)) do
      retro.text(line, 26, y, { c = "night" })
      y = y + 10
    end
    y = y + 4
  end
  ui.hints({ { "A", "BACK" } }, retro.W / 2, retro.H - 26, "center")
  love.graphics.pop()
end

local function drawOver()
  if skin.drawOver then return skin.drawOver(overInfo, modeT) end
  ui.dim(0.55 * ease(modeT, 8))
  local h = 70 + #overInfo.lines * 18
  local y = math.floor((retro.H - h) / 2)
  popIn(retro.W / 2, retro.H / 2, function()
    retro.panel(40, y, retro.W - 80, h, "dark")
    juice.wave(overInfo.title or "GAME OVER", retro.W / 2, y + 10, { s = 3, c = overInfo.win and "lime" or "sun", shadow = true, amp = 2.5, rot = 0.08, glint = 2 })
    for i, line in ipairs(overInfo.lines) do
      local k = ease(math.max(0, modeT - 0.25 - i * 0.12), 14)
      if k > 0.01 then juice.text(line, retro.W / 2 + (1 - k) * 30, y + 37 + i * 18, { s = 2 * (0.6 + 0.4 * k), c = "white", a = k }) end
    end
    ui.hints({ { "A", "PLAY AGAIN" }, { "B", "TITLE" } }, retro.W / 2, y + h - 16, "center")
  end)
  if overInfo.win and modeT < 0.05 then fx.burst(retro.W / 2, y, "sun", 30, 140) end
end

function love.draw()
  retro.begin()
  local dx, dy, rot = fx.offset()
  love.graphics.push()
  love.graphics.translate(retro.W / 2 + dx, retro.H / 2 + dy)
  love.graphics.rotate(rot)
  love.graphics.translate(-retro.W / 2, -retro.H / 2)
  if mode == "title" or (mode == "help" and helpBack == openTitle) then
    drawTitle()
  else
    game:draw()
    fx.draw()
  end
  love.graphics.pop()
  if mode == "pause" and skin.drawPause then
    skin.drawPause(menu, modeT)
  elseif mode == "pause" then
    ui.dim(0.65 * ease(modeT, 12))
    juice.wave("PAUSED", retro.W / 2, 14 + (1 - ease(modeT, 9)) * -40, { s = 3, c = "sun", shadow = true, amp = 2, rot = 0.06, glint = 1 })
    menu:draw(retro.W / 2, 50 + (1 - ease(modeT, 10)) * 80)
  elseif mode == "help" then
    drawHelp()
  elseif mode == "over" then
    drawOver()
  end
  if wipe and skin.wipe then skin.wipe.draw(wipe.t / wipe.dur) end
  retro.finish(prefs.crt)
end
