local retro = require("lib.retro")

local juice = {}

local GLINT = [[
extern number pos;
vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc) {
  vec4 t = Texel(tex, uv);
  float d = (sc.x + sc.y * 0.6) - pos;
  float band = 1.0 - smoothstep(0.0, 12.0, abs(d));
  float thin = 1.0 - smoothstep(0.0, 3.0, abs(d - 20.0));
  float k = floor((band * 0.5 + thin * 0.4) * 4.0) / 4.0;
  return vec4(1.0, 0.98, 0.88, t.a * color.a * k);
}
]]

local SWIRL = [[
extern number time;
extern number px;
extern vec2 res;
extern vec2 offset;
extern vec3 c1;
extern vec3 c2;
extern vec3 c3;
vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc) {
  vec2 cell = floor(sc / px);
  vec2 p = (cell + offset) / res.y;
  vec2 d = p - vec2(res.x / res.y * 0.5, 0.5);
  float r = length(d);
  float a = atan(d.y, d.x) + time * 0.12 + r * (2.5 + sin(time * 0.17) * 1.2);
  vec2 q = vec2(cos(a), sin(a)) * r * 7.0;
  vec2 w = q + vec2(sin(q.y * 1.3 + time * 0.5), cos(q.x * 1.1 - time * 0.4));
  float v = sin(w.x * 1.4 + time * 0.3) + sin(w.y * 1.2 - time * 0.25) + sin((w.x + w.y) * 0.8);
  v = clamp(v * 0.18 + 0.5, 0.0, 0.999);
  vec2 b = mod(cell, 2.0);
  float bayer = mod(b.x * 2.0 + b.y * 3.0, 4.0) / 4.0;
  float lv = floor(v * 4.0 + bayer * 0.8 - 0.4);
  vec3 col = lv < 1.0 ? c1 : (lv < 2.0 ? mix(c1, c2, 0.55) : (lv < 3.0 ? c2 : c3));
  return vec4(col, 1.0) * color;
}
]]

local glint, swirl, mesh

local function shaders()
  if glint then return end
  glint = love.graphics.newShader(GLINT)
  swirl = love.graphics.newShader(SWIRL)
  mesh = love.graphics.newMesh(4, "fan", "stream")
end

local Spring = {}
Spring.__index = Spring

-- k: stiffness, d: damping. Low damping overshoots for a wobble.
function juice.spring(x, k, d)
  return setmetatable({ x = x, v = 0, target = x, k = k or 220, d = d or 14 }, Spring)
end

function Spring:update(dt)
  self.v = self.v + ((self.target - self.x) * self.k - self.v * self.d) * dt
  self.x = self.x + self.v * dt
  return self.x
end

function Spring:kick(v)
  self.v = self.v + v
end

function Spring:set(x)
  self.x, self.v, self.target = x, 0, x
end

local Counter = {}
Counter.__index = Counter

function juice.counter(v)
  return setmetatable({ value = v, shown = v, punch = juice.spring(1, 320, 13) }, Counter)
end

function Counter:update(dt, value)
  if value ~= self.value then
    self.punch:kick(value > self.value and 9 or -6)
    self.value = value
  end
  self.shown = self.shown + (self.value - self.shown) * math.min(1, dt * 9)
  if math.abs(self.value - self.shown) < 0.5 then self.shown = self.value end
  self.punch:update(dt)
end

function Counter:text()
  return tostring(math.floor(self.shown + 0.5))
end

function Counter:scale()
  return self.punch.x
end

-- Damped wobble from 0 at t = 0 back to rest: handy for one-shot punches without a spring object.
function juice.punch(t, amount, freq, decay)
  return amount * math.exp(-t * (decay or 7)) * math.cos(t * (freq or 20))
end

function juice.glintPos(seed)
  local p = (love.timer.getTime() * 0.28 + (seed or 0) * 0.02) % 1
  return p * 2800 - 500
end

-- Draws a sprite as a 4-corner mesh: centred at cx, cy, with tilt tx/ty (-1..1) faking a 3D lean.
-- o: r, s, sx, tx, ty, lift, a, glint, seed, sway (default true), shadow (default true), tint.
function juice.card(image, quad, cx, cy, o)
  shaders()
  o = o or {}
  local t = love.timer.getTime()
  local seed = o.seed or 0
  local qx, qy, w, h = quad:getViewport()
  local iw, ih = image:getDimensions()
  local r, tx, ty = o.r or 0, o.tx or 0, o.ty or 0
  if o.sway ~= false then
    r = r + math.sin(t * 1.3 + seed * 1.7) * 0.018
    cy = cy + math.sin(t * 1.9 + seed * 2.3) * 0.8
    tx = tx + math.sin(t * 0.9 + seed) * 0.35
    ty = ty + math.cos(t * 0.7 + seed * 1.3) * 0.3
  end
  local s, sx = o.s or 1, (o.s or 1) * (o.sx or 1)
  local lift = o.lift or 0
  local cr, sr = math.cos(r), math.sin(r)
  local u0, v0, u1, v1 = qx / iw, qy / ih, (qx + w) / iw, (qy + h) / ih
  local corners = { { -1, -1, u0, v0 }, { 1, -1, u1, v0 }, { 1, 1, u1, v1 }, { -1, 1, u0, v1 } }
  local verts = {}
  for i, c in ipairs(corners) do
    local z = 1 + c[1] * tx * 0.09 + c[2] * ty * 0.09
    local lx, ly = c[1] * w / 2 * z * sx, c[2] * h / 2 * z * s
    verts[i] = { cx + lx * cr - ly * sr, cy - lift + lx * sr + ly * cr, c[3], c[4] }
  end
  mesh:setVertices(verts)
  mesh:setTexture(image)
  local a = o.a or 1
  if o.shadow ~= false then
    love.graphics.setColor(0, 0, 0, 0.38 * a)
    love.graphics.draw(mesh, 2 + lift * 0.4 + tx, 3 + lift * 0.8)
  end
  local tint = o.tint or { 1, 1, 1 }
  love.graphics.setColor(tint[1], tint[2], tint[3], a)
  love.graphics.draw(mesh)
  if o.glint then
    love.graphics.setShader(glint)
    glint:send("pos", juice.glintPos(seed))
    love.graphics.setColor(1, 1, 1, a)
    love.graphics.draw(mesh)
    love.graphics.setShader()
  end
  if o.decorate then
    love.graphics.push()
    love.graphics.translate(cx, cy - lift)
    love.graphics.rotate(r)
    love.graphics.scale(sx, s)
    love.graphics.translate(-w / 2, -h / 2)
    o.decorate(w, h)
    love.graphics.pop()
  end
end

-- Redraws a quad through the glint shader; same arguments as love.graphics.draw after the seed.
function juice.shine(seed, image, quad, ...)
  shaders()
  love.graphics.setShader(glint)
  glint:send("pos", juice.glintPos(seed))
  love.graphics.draw(image, quad, ...)
  love.graphics.setShader()
end

-- Sprite centred at cx, cy with rotation and scale, plus an optional glint.
function juice.sprite(sheet, quad, cx, cy, r, s, a, shine)
  local _, _, w, h = quad:getViewport()
  love.graphics.setColor(1, 1, 1, a or 1)
  love.graphics.draw(sheet.image, quad, cx, cy, r or 0, s or 1, s or 1, w / 2, h / 2)
  if shine then juice.shine(shine, sheet.image, quad, cx, cy, r or 0, s or 1, s or 1, w / 2, h / 2) end
end

-- Centred text with rotation and any scale. o: s, r, c, a, shadow, glint (seed).
function juice.text(s, cx, cy, o)
  o = o or {}
  s = tostring(s):upper()
  local sc = o.s or 1
  local w, h = retro.font:getWidth(s), retro.font:getHeight()
  if o.shadow then
    retro.color(o.shadow == true and "black" or o.shadow, (o.a or 1) * 0.8)
    love.graphics.print(s, cx + sc * 0.75, cy + sc * 0.75, o.r or 0, sc, sc, w / 2, h / 2)
  end
  retro.color(o.c or "white", o.a)
  love.graphics.print(s, cx, cy, o.r or 0, sc, sc, w / 2, h / 2)
  if o.glint then
    shaders()
    love.graphics.setShader(glint)
    glint:send("pos", juice.glintPos(o.glint))
    love.graphics.print(s, cx, cy, o.r or 0, sc, sc, w / 2, h / 2)
    love.graphics.setShader()
  end
end

-- Each letter bobs and rocks on its own phase. cx is the centre, y the top. o: s, c, a, shadow, amp, rot, speed, glint.
function juice.wave(s, cx, y, o)
  o = o or {}
  s = tostring(s):upper()
  local sc = o.s or 1
  local t = love.timer.getTime() * (o.speed or 3)
  local x = cx - retro.font:getWidth(s) * sc / 2
  local h = retro.font:getHeight()
  for i = 1, #s do
    local ch = s:sub(i, i)
    local cw = retro.font:getWidth(ch) * sc
    local opt = { s = sc, c = o.c, a = o.a, shadow = o.shadow, glint = o.glint, r = math.sin(t * 0.7 + i * 0.9) * (o.rot or 0.05) }
    juice.text(ch, x + cw / 2, y + h * sc / 2 + math.sin(t + i * 0.55) * (o.amp or 1.5), opt)
    x = x + cw
  end
end

-- Animated, palette-banded paint swirl for backdrops. colors: three palette names, dark to light.
function juice.swirl(x, y, w, h, colors, ox, oy)
  shaders()
  local c1, c2, c3 = retro.pal[colors[1]], retro.pal[colors[2]], retro.pal[colors[3]]
  swirl:send("time", love.timer.getTime())
  swirl:send("px", retro.SS)
  swirl:send("res", { retro.W, retro.H })
  swirl:send("offset", { ox or 0, oy or 0 })
  swirl:send("c1", { c1[1], c1[2], c1[3] })
  swirl:send("c2", { c2[1], c2[2], c2[3] })
  swirl:send("c3", { c3[1], c3[2], c3[3] })
  love.graphics.setShader(swirl)
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.rectangle("fill", x, y, w, h)
  love.graphics.setShader()
end

-- A felt table in perspective: the far edge is narrower, with a lit rim and a soft inner glow.
function juice.table(top, bottom, farInset, felt, rim, glow)
  local W = retro.W
  local verts = { farInset, top, W - farInset, top, W + 6, bottom, -6, bottom }
  retro.color(rim)
  love.graphics.polygon("fill", farInset - 4, top - 4, W - farInset + 4, top - 4, W + 12, bottom, -12, bottom)
  retro.color(felt)
  love.graphics.polygon("fill", verts)
  retro.color(glow, 0.18)
  love.graphics.polygon("fill", farInset + 30, top + 10, W - farInset - 30, top + 10, W - 50, bottom - 8, 50, bottom - 8)
  retro.color("white", 0.12)
  love.graphics.line(farInset - 4, top - 4, W - farInset + 4, top - 4)
end

return juice
