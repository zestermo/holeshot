local retro = require("lib.retro")
local juice = require("lib.juice")

local fx = { parts = {}, pops = {}, flashes = {}, shakeAmt = 0 }

function fx.reset()
  fx.parts, fx.pops, fx.flashes, fx.shakeAmt = {}, {}, {}, 0
end

function fx.burst(x, y, color, n, speed, gravity)
  for i = 1, n do
    local a = love.math.random() * math.pi * 2
    local v = speed * (0.4 + love.math.random() * 0.6)
    local life = 0.4 + love.math.random() * 0.5
    fx.parts[#fx.parts + 1] = {
      x = x, y = y, vx = math.cos(a) * v, vy = math.sin(a) * v - speed * 0.3,
      life = life, max = life, c = color, g = gravity or 300, size = love.math.random(1, 2),
      spark = i % 3 == 0, spin = love.math.random() * 6,
    }
  end
end

function fx.popup(text, x, y, color, scale)
  fx.pops[#fx.pops + 1] = {
    text = text, x = x, y = y, t = 0, c = color or "white", s = scale or 1,
    rot = (love.math.random() - 0.5) * 0.5,
  }
end

-- fx.level scales screen shake and flashes: 1 is full, 0 turns shake off and leaves only a faint flash.
fx.level = 1

function fx.flash(color, alpha)
  fx.flashes[#fx.flashes + 1] = { c = color or "white", a = (alpha or 0.5) * (0.25 + 0.75 * fx.level), t = 0 }
end

function fx.shake(amount)
  fx.shakeAmt = math.max(fx.shakeAmt, amount * fx.level)
end

function fx.update(dt)
  for i = #fx.parts, 1, -1 do
    local p = fx.parts[i]
    p.life = p.life - dt
    if p.life <= 0 then
      table.remove(fx.parts, i)
    else
      p.vy = p.vy + p.g * dt
      p.vx = p.vx * (1 - dt * 1.5)
      p.x, p.y = p.x + p.vx * dt, p.y + p.vy * dt
    end
  end
  for i = #fx.pops, 1, -1 do
    local p = fx.pops[i]
    p.t = p.t + dt
    if p.t > 1.1 then table.remove(fx.pops, i) end
  end
  for i = #fx.flashes, 1, -1 do
    local f = fx.flashes[i]
    f.t = f.t + dt
    if f.t > 0.35 then table.remove(fx.flashes, i) end
  end
  fx.shakeAmt = math.max(0, fx.shakeAmt - dt * 16)
end

-- Smooth shake: returns dx, dy and a small rotation in radians.
function fx.offset()
  if fx.shakeAmt <= 0 then return 0, 0, 0 end
  local t = love.timer.getTime()
  local a = fx.shakeAmt
  return math.sin(t * 47) * a, math.cos(t * 59) * a * 0.8, math.sin(t * 31) * a * 0.004
end

function fx.draw()
  for _, p in ipairs(fx.parts) do
    local k = math.min(1, p.life / p.max * 2)
    if p.spark then
      local tw = 0.5 + 0.5 * math.sin(p.life * 30 + p.spin)
      local r = 1 + math.floor(tw * 2)
      retro.rect(p.x - r, p.y, r * 2 + 1, 1, p.c, k)
      retro.rect(p.x, p.y - r, 1, r * 2 + 1, p.c, k)
      retro.rect(p.x, p.y, 1, 1, "white", k)
    else
      retro.rect(p.x, p.y, p.size, p.size, p.c, k)
    end
  end
  for _, p in ipairs(fx.pops) do
    local rise = 1 - (1 - math.min(1, p.t * 1.6)) ^ 3
    local sc = p.s * (1 + juice.punch(p.t, 0.7, 22, 9)) * math.min(1, p.t * 14)
    local r = p.rot * math.exp(-p.t * 5) + math.sin(p.t * 9) * 0.04
    juice.text(p.text, p.x, p.y + 4 - rise * 22, { c = p.c, s = math.max(0.01, sc), r = r, shadow = true, a = math.min(1, (1.1 - p.t) * 3) })
  end
  for _, f in ipairs(fx.flashes) do
    retro.rect(0, 0, retro.W, retro.H, f.c, f.a * (1 - f.t / 0.35))
  end
end

return fx
