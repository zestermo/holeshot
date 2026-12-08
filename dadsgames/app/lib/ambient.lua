local retro = require("lib.retro")

-- Stateless background life: everything is derived from the clock, so games just call these in draw().
local A = {}

local function hash(i)
  local x = math.sin(i * 127.1) * 43758.5453
  return x - math.floor(x)
end

function A.cloud(x, y, s, body, shade, alpha)
  x, y = math.floor(x), math.floor(y)
  local puffs = { { 6, -5, 6 }, { 15, -9, 9 }, { 25, -5, 6 }, { 11, -3, 5 } }
  for _, p in ipairs(puffs) do retro.circle(x + p[1] * s, y + p[2] * s + 2, p[3] * s, shade, alpha) end
  for _, p in ipairs(puffs) do retro.circle(x + p[1] * s, y + p[2] * s, p[3] * s, body, alpha) end
  retro.rect(x + 2 * s, y - 2 * s, 27 * s, 2 * s + 1, shade, alpha)
  retro.circle(x + 12 * s, y - 13 * s, 3 * s, "white", (alpha or 1) * 0.8)
end

function A.clouds(n, y0, y1, speed, body, shade, alpha, seed)
  local t = love.timer.getTime()
  local span = retro.W + 90
  for i = 1, n do
    local k = i + (seed or 0) * 17
    local s = 0.6 + hash(k * 3.7) * 0.8
    local x = (hash(k) * span + t * speed * (0.5 + s * 0.5)) % span - 45
    A.cloud(x, y0 + hash(k * 9.1) * (y1 - y0), s, body, shade, alpha)
  end
end

function A.fireflies(n, x, y, w, h, color)
  local t = love.timer.getTime()
  for i = 1, n do
    local px = x + (hash(i) * w + math.sin(t * 0.7 + i) * 10) % w
    local py = y + (hash(i * 2.3) * h + math.cos(t * 0.5 + i * 1.7) * 8) % h
    local glow = (math.sin(t * 3 + i * 2.1) + 1) / 2
    retro.rect(px - 1, py - 1, 3, 3, color, 0.25 * glow)
    retro.rect(px, py, 1, 1, color, 0.6 + 0.4 * glow)
  end
end

function A.leaves(n, colors, speed)
  local t = love.timer.getTime()
  for i = 1, n do
    local fall = (hash(i * 5.3) * (retro.H + 20) + t * speed * (0.7 + hash(i) * 0.6)) % (retro.H + 20) - 10
    local x = (hash(i * 7.7) * retro.W + math.sin(t * 1.3 + i) * 12 + t * 6) % retro.W
    local flip = math.sin(t * 4 + i) > 0
    retro.rect(x, fall, flip and 2 or 1, flip and 1 or 2, colors[i % #colors + 1])
  end
end

function A.sparkles(n, x, y, w, h, color)
  local t = love.timer.getTime()
  for i = 1, n do
    local cycle = t * 0.8 + hash(i * 4.1)
    local phase = cycle % 1
    if phase < 0.3 then
      local k = i + math.floor(cycle) * 31
      local px, py = x + hash(k) * w, y + hash(k * 1.9) * h
      local a = math.sin(phase / 0.3 * math.pi)
      retro.rect(px, py - 1, 1, 3, color, a)
      retro.rect(px - 1, py, 3, 1, color, a)
    end
  end
end

function A.shimmer(x, y, w, h, color, density)
  local t = love.timer.getTime()
  for i = 1, math.floor(w * h / (density or 900)) do
    local px, py = x + hash(i) * w, y + hash(i * 2.9) * h
    local len = 1 + math.floor((math.sin(t * 2 + i) + 1) * 1.5)
    retro.rect(px + math.sin(t + i) * 2, py, len, 1, color, 0.55)
  end
end

return A
