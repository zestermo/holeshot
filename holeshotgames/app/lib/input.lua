local settings = require("settings")

local input = { deadzone = 0.2, stickDirs = true }
local fire, release
local DIRS = { "up", "down", "left", "right" }
local TRIGGERS = { l2 = "triggerleft", r2 = "triggerright" }
local hold, was, trigWas = {}, {}, {}
local pads = {}

local keyMap = {
  z = "a", x = "b", s = "x", a = "y", q = "l", w = "r", e = "l2", r = "r2",
  ["return"] = "start", escape = "start", rshift = "select", backspace = "select",
}
local keyDir = { up = true, down = true, left = true, right = true }
local keyStick = {
  left = { left = "f", right = "h", up = "t", down = "g" },
  right = { left = "j", right = "l", up = "i", down = "k" },
}

-- SDL names buttons by position (Xbox layout); Anbernic labels them Nintendo-style, so A sits where SDL says "b".
local padMap = settings.nintendo_layout
  and { b = "a", a = "b", y = "x", x = "y" }
  or { a = "a", b = "b", x = "x", y = "y" }
padMap.leftshoulder, padMap.rightshoulder, padMap.start, padMap.back = "l", "r", "start", "select"
local padDir = { dpup = "up", dpdown = "down", dpleft = "left", dpright = "right" }

local keysFor, buttonsFor = {}, {}
for k, a in pairs(keyMap) do
  keysFor[a] = keysFor[a] or {}
  table.insert(keysFor[a], k)
end
for b, a in pairs(padMap) do buttonsFor[a] = b end
for b, a in pairs(padDir) do buttonsFor[a] = b end

local SPOTS = {
  [true] = { a = "right", b = "down", x = "up", y = "left" },
  [false] = { a = "down", b = "right", x = "left", y = "up" },
}
local printedLayout = settings.nintendo_layout and true or false

-- Where face button a sits in the diamond of four: "up", "down", "left" or "right".
function input.spot(a)
  return SPOTS[printedLayout][a]
end

-- Which face buttons mean A, B, X and Y: by the letters printed on the console (true) or by position (false).
function input.setLayout(printed)
  printedLayout = printed and true or false
  local m = printed and { b = "a", a = "b", y = "x", x = "y" } or { a = "a", b = "b", x = "x", y = "y" }
  for b, a in pairs(m) do
    padMap[b] = a
    buttonsFor[a] = b
  end
end

local function refresh()
  pads = {}
  for _, j in ipairs(love.joystick.getJoysticks()) do
    if j:isGamepad() then pads[#pads + 1] = j end
  end
end

function input.init(onPress, onRelease)
  fire, release = onPress, onRelease
  refresh()
end

local function digital(a)
  if keyDir[a] and love.keyboard.isDown(a) then return true end
  if keysFor[a] and love.keyboard.isDown(unpack(keysFor[a])) then return true end
  for _, j in ipairs(pads) do
    if buttonsFor[a] and j:isGamepadDown(buttonsFor[a]) then return true end
    if TRIGGERS[a] and j:getGamepadAxis(TRIGGERS[a]) > 0.5 then return true end
  end
  return false
end

local function stickDir(d)
  for _, j in ipairs(pads) do
    local x, y = j:getGamepadAxis("leftx"), j:getGamepadAxis("lefty")
    if d == "left" and x < -0.5 or d == "right" and x > 0.5 or d == "up" and y < -0.5 or d == "down" and y > 0.5 then
      return true
    end
  end
  return false
end

function input.down(a)
  return digital(a) or (input.stickDirs and keyDir[a] and stickDir(a)) or false
end

-- x, y in -1..1 for "left" or "right"; radial deadzone, rescaled so movement starts from zero at its edge.
function input.stick(side)
  local x, y = 0, 0
  for _, j in ipairs(pads) do
    local ax, ay = j:getGamepadAxis(side .. "x"), j:getGamepadAxis(side .. "y")
    if ax * ax + ay * ay > x * x + y * y then x, y = ax, ay end
  end
  local m = math.sqrt(x * x + y * y)
  if m > input.deadzone then
    local k = math.min(1, (m - input.deadzone) / (1 - input.deadzone)) / m
    return x * k, y * k
  end
  local keys = keyStick[side]
  x = (love.keyboard.isDown(keys.right) and 1 or 0) - (love.keyboard.isDown(keys.left) and 1 or 0)
  y = (love.keyboard.isDown(keys.down) and 1 or 0) - (love.keyboard.isDown(keys.up) and 1 or 0)
  if x ~= 0 and y ~= 0 then return x * 0.7071, y * 0.7071 end
  return x, y
end

-- Left stick, or the D-pad and arrow keys when the stick is at rest.
function input.move()
  local x, y = input.stick("left")
  if x ~= 0 or y ~= 0 then return x, y end
  x = (digital("right") and 1 or 0) - (digital("left") and 1 or 0)
  y = (digital("down") and 1 or 0) - (digital("up") and 1 or 0)
  if x ~= 0 and y ~= 0 then return x * 0.7071, y * 0.7071 end
  return x, y
end

function input.axisX()
  return (input.move())
end

function input.update(dt)
  refresh()
  for _, d in ipairs(DIRS) do
    if input.down(d) then
      if not was[d] then
        fire(d)
        hold[d] = 0.28
      else
        hold[d] = hold[d] - dt
        if hold[d] <= 0 then
          hold[d] = 0.07
          fire(d)
        end
      end
      was[d] = true
    else
      if was[d] and release then release(d) end
      was[d] = false
    end
  end
  -- Triggers reach LÖVE as axes, so their press and release are edge-detected here; e and r are handled as keys.
  for a, axis in pairs(TRIGGERS) do
    local on = false
    for _, j in ipairs(pads) do
      if j:getGamepadAxis(axis) > 0.5 then on = true end
    end
    if on and not trigWas[a] then fire(a) end
    if not on and trigWas[a] and release then release(a) end
    trigWas[a] = on
  end
end

function input.keypressed(k)
  if keyMap[k] then fire(keyMap[k]) end
end

function input.keyreleased(k)
  if keyMap[k] and release then release(keyMap[k]) end
end

function input.gamepadpressed(b)
  if padMap[b] then fire(padMap[b]) end
end

function input.gamepadreleased(b)
  if padMap[b] and release then release(padMap[b]) end
end

return input
