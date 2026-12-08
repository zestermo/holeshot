local retro = require("lib.retro")
local input = require("lib.input")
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
}

local game, mode, menu, prefs, overInfo, helpBack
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

local function applyAudio()
  sfx.setEnabled(prefs.sfx)
  sfx.music(prefs.music and game.music or nil)
end

local function toggles()
  return {
    { label = function() return "MUSIC: " .. (prefs.music and "ON" or "OFF") end, toggle = true,
      run = function() prefs.music = not prefs.music; savePrefs(); applyAudio() end },
    { label = function() return "SOUNDS: " .. (prefs.sfx and "ON" or "OFF") end, toggle = true,
      run = function() prefs.sfx = not prefs.sfx; savePrefs(); applyAudio() end },
    { label = function() return "SCREEN: " .. (prefs.crt and "CRT" or "CRISP") end, toggle = true,
      run = function() prefs.crt = not prefs.crt; savePrefs() end },
  }
end

local function leave()
  if game.suspend then game:suspend() end
end

local function startGame(resume)
  fx.reset()
  game:start(resume)
  mode = "play"
end

local openTitle, openPause

local function showHelp(back)
  helpBack = back
  mode = "help"
end

openTitle = function()
  local items = {}
  if game.canContinue and game:canContinue() then
    items[#items + 1] = { label = "CONTINUE", run = function() startGame(true) end }
  end
  items[#items + 1] = { label = "NEW GAME", run = function() startGame(false) end }
  items[#items + 1] = { label = "HOW TO PLAY", run = function() showHelp(openTitle) end }
  for _, t in ipairs(toggles()) do items[#items + 1] = t end
  items[#items + 1] = { label = "BACK TO MENU", run = function() love.event.quit() end }
  menu = ui.menu(items)
  mode = "title"
end

openPause = function()
  local items = {
    { label = "RESUME", run = function() mode = "play" end },
    { label = "RESTART", run = function() startGame(false) end },
    { label = "HOW TO PLAY", run = function() showHelp(openPause) end },
  }
  for _, t in ipairs(toggles()) do items[#items + 1] = t end
  items[#items + 1] = { label = "QUIT TO TITLE", run = function() leave(); openTitle() end }
  items[#items + 1] = { label = "BACK TO MENU", run = function() leave(); love.event.quit() end }
  menu = ui.menu(items)
  mode = "pause"
end

app.gameOver = function(info)
  overInfo = info
  mode = "over"
  sfx.play(info.win and "win" or "lose")
end

local function onAction(a)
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
    end
  elseif mode == "over" then
    if a == "a" then
      sfx.play("select")
      startGame(false)
    elseif a == "b" then
      sfx.play("back")
      openTitle()
    end
  end
end

local function onRelease(a)
  if mode == "play" and game.release then game:release(a) end
end

function love.load(args)
  local id = args[1]
  assert(GAMES[id], "Usage: love app <merge|conquest|solitaire|tiles|blocks|lasthand|heist|showdown> [fullscreen]")
  if args[2] == "fullscreen" then love.window.setFullscreen(true) end
  love.mouse.setVisible(false)
  retro.init()
  sfx.init()
  emblem = sprites.sheet("monkey")
  local m = emblem.meta.small
  emblemQ = sprites.quad(emblem, m.x, m.y, m.size, m.size)
  prefs = save.load("prefs")
  if prefs.music == nil then prefs = { music = true, sfx = true, crt = true } end
  game = require(GAMES[id])
  if game.load then game:load() end
  applyAudio()
  input.init(onAction, onRelease)
  openTitle()
end

function love.update(dt)
  dt = math.min(dt, 1 / 20)
  if mode ~= shownMode then shownMode, modeT = mode, 0 end
  modeT = modeT + dt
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
  local drop = (1 - ease(modeT, 7)) * -40
  juice.wave(game.title, retro.W / 2, 16 + drop, { s = 3, c = "sun", shadow = "bark", amp = 2, rot = 0.07, glint = 1 })
  if game.subtitle then juice.wave(game.subtitle, retro.W / 2, 44 + drop * 0.5, { c = "cream", shadow = true, amp = 0.8, rot = 0.02, speed = 2 }) end
  menu:draw(retro.W / 2, 68 + (1 - ease(modeT, 8)) * 60)
  local m = emblem.meta.small
  juice.sprite(emblem, emblemQ, 4 + m.size / 2, retro.H - 4 - m.size / 2 + math.sin(t * 2) * 1.5, math.sin(t * 1.3) * 0.12, 1 + math.sin(t * 2.6) * 0.04, 1, 3)
  local best = game.best and game:best()
  if best then juice.text(best, retro.W / 2, 231, { c = "sun", shadow = true, s = 1 + math.sin(t * 2.4) * 0.04 }) end
end

local function drawHelp()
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
  if mode == "pause" then
    ui.dim(0.65 * ease(modeT, 12))
    juice.wave("PAUSED", retro.W / 2, 14 + (1 - ease(modeT, 9)) * -40, { s = 3, c = "sun", shadow = true, amp = 2, rot = 0.06, glint = 1 })
    menu:draw(retro.W / 2, 50 + (1 - ease(modeT, 10)) * 80)
  elseif mode == "help" then
    drawHelp()
  elseif mode == "over" then
    drawOver()
  end
  retro.finish(prefs.crt)
end
