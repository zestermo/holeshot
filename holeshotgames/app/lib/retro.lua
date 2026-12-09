local font = require("lib.font")

-- SS: the canvas is drawn at SS× so rotated and scaled sprites stay smooth while game code works in 320×240 units.
local retro = { W = 320, H = 240, SS = 2, pal = {} }

local PALETTE = {
  black = "#0e0f17", night = "#1a1c2c", steel = "#333c57", slate = "#566c86", silver = "#94b0c2", white = "#f4f4f4",
  plum = "#5d275d", wine = "#b13e53", red = "#e43b44", coral = "#ef7d57", sun = "#ffcd75", gold = "#e6b422",
  lime = "#a7f070", green = "#38b764", teal = "#257179", navy = "#29366f", blue = "#3b5dc9", sky = "#41a6f6",
  ice = "#73eff7", pink = "#f5a0b4", purple = "#8f4aa8", brown = "#8a5a3b", bark = "#5a3a28", cream = "#f6e7c1",
}
for name, hex in pairs(PALETTE) do
  retro.pal[name] = { tonumber(hex:sub(2, 3), 16) / 255, tonumber(hex:sub(4, 5), 16) / 255, tonumber(hex:sub(6, 7), 16) / 255, 1 }
end

-- Arcade-monitor look: slight curve, glow on bright pixels, scanlines, RGB aperture mask, vignette, warm grade.
local CRT = [[
extern number rows;
extern vec2 texel;
vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc) {
  vec2 d = uv - vec2(0.5);
  vec2 cuv = uv + d * dot(d, d) * 0.05;
  if (cuv.x < 0.0 || cuv.x > 1.0 || cuv.y < 0.0 || cuv.y > 1.0) return vec4(0.0, 0.0, 0.0, 1.0);
  vec3 c = Texel(tex, cuv).rgb;
  vec3 glow = Texel(tex, cuv + vec2(texel.x, 0.0)).rgb + Texel(tex, cuv - vec2(texel.x, 0.0)).rgb
            + Texel(tex, cuv + vec2(0.0, texel.y)).rgb + Texel(tex, cuv - vec2(0.0, texel.y)).rgb;
  c += max(glow * 0.25 - vec3(0.55), vec3(0.0)) * 0.7;
  c *= mix(1.0, 0.78, mod(floor(cuv.y * rows), 2.0));
  float m = mod(floor(sc.x), 3.0);
  c *= vec3(m < 0.5 ? 1.06 : 0.97, (m > 0.5 && m < 1.5) ? 1.06 : 0.97, m > 1.5 ? 1.06 : 0.97);
  c *= 1.0 - dot(d, d) * 0.55;
  c *= vec3(1.03, 1.0, 0.95);
  return vec4(c, 1.0) * color;
}
]]

local canvas, shader, dither, ditherQuad

function retro.init()
  love.graphics.setDefaultFilter("nearest", "nearest")
  love.graphics.setLineStyle("rough")
  love.graphics.setLineWidth(1)
  canvas = love.graphics.newCanvas(retro.W * retro.SS, retro.H * retro.SS)
  retro.font = font.build()
  retro.capsFont = retro.font
  shader = love.graphics.newShader(CRT)
  shader:send("texel", { 1 / retro.W, 1 / retro.H })
  local d = love.image.newImageData(2, 2)
  d:setPixel(0, 0, 1, 1, 1, 1)
  d:setPixel(1, 1, 1, 1, 1, 1)
  dither = love.graphics.newImage(d)
  dither:setWrap("repeat", "repeat")
  ditherQuad = love.graphics.newQuad(0, 0, 2, 2, 2, 2)
end

function retro.begin()
  love.graphics.setCanvas(canvas)
  love.graphics.clear(retro.pal.black)
  love.graphics.setFont(retro.font)
  love.graphics.push()
  love.graphics.scale(retro.SS)
end

function retro.finish(crt)
  love.graphics.pop()
  love.graphics.setCanvas()
  love.graphics.clear(0, 0, 0, 1)
  local sw, sh = love.graphics.getDimensions()
  local s = math.max(1, math.floor(math.min(sw / retro.W, sh / retro.H)))
  local ox, oy = math.floor((sw - retro.W * s) / 2), math.floor((sh - retro.H * s) / 2)
  love.graphics.setColor(1, 1, 1, 1)
  if crt then
    shader:send("rows", retro.H * s)
    love.graphics.setShader(shader)
  end
  love.graphics.draw(canvas, ox, oy, 0, s / retro.SS, s / retro.SS)
  love.graphics.setShader()
end

function retro.color(c, a)
  if type(c) == "string" then c = assert(retro.pal[c], "Unknown colour: " .. c) end
  love.graphics.setColor(c[1], c[2], c[3], (a or 1) * (c[4] or 1))
end

function retro.mix(a, b, t)
  a = type(a) == "string" and retro.pal[a] or a
  b = type(b) == "string" and retro.pal[b] or b
  return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t, 1 }
end

function retro.rect(x, y, w, h, c, a)
  retro.color(c, a)
  love.graphics.rectangle("fill", math.floor(x), math.floor(y), w, h)
end

function retro.frame(x, y, w, h, c, a)
  retro.color(c, a)
  love.graphics.rectangle("line", math.floor(x) + 0.5, math.floor(y) + 0.5, w - 1, h - 1)
end

function retro.circle(x, y, r, c, a)
  retro.color(c, a)
  love.graphics.circle("fill", x, y, r, math.max(12, math.floor(r * 2)))
end

function retro.dither(x, y, w, h, c, a)
  x, y = math.floor(x), math.floor(y)
  ditherQuad:setViewport(x, y, w, h, 2, 2)
  retro.color(c, a)
  love.graphics.draw(dither, ditherQuad, x, y)
end

-- Two flat bands joined by a dithered seam: the classic 16-bit sky.
function retro.gradient(x, y, w, h, top, bottom, seam)
  seam = seam or 0.5
  local mid = math.floor(h * seam)
  retro.rect(x, y, w, mid, top)
  retro.rect(x, y + mid, w, h - mid, bottom)
  retro.dither(x, y + mid - 4, w, 8, bottom)
end

local PANELS = {
  dark = { edge = "black", fill = "steel", hi = "slate", lo = "night" },
  paper = { edge = "bark", fill = "cream", hi = "white", lo = "sun" },
  wood = { edge = "bark", fill = "brown", hi = "coral", lo = "bark" },
  night = { edge = "black", fill = "night", hi = "steel", lo = "black" },
}

function retro.panel(x, y, w, h, style)
  local p = assert(PANELS[style or "dark"], "Unknown panel style")
  x, y = math.floor(x), math.floor(y)
  retro.rect(x + 2, y + 2, w, h, "black", 0.45)
  retro.rect(x, y, w, h, p.edge)
  retro.rect(x + 1, y + 1, w - 2, h - 2, p.fill)
  retro.rect(x + 1, y + 1, w - 2, 1, p.hi)
  retro.rect(x + 1, y + 1, 1, h - 2, p.hi)
  retro.rect(x + 1, y + h - 2, w - 2, 1, p.lo)
  retro.rect(x + w - 2, y + 1, 1, h - 2, p.lo)
end

-- Text is upper-cased unless the game asked for mixed case with retro.setFace(true).
function retro.setFace(mixed)
  retro.mixed = mixed and true or false
  if mixed then retro.mixedFont = retro.mixedFont or font.build(true) end
  retro.font = mixed and retro.mixedFont or retro.capsFont
end

function retro.caps(s)
  s = tostring(s)
  return retro.mixed and s or s:upper()
end

function retro.width(s, scale)
  return retro.font:getWidth(retro.caps(s)) * (scale or 1)
end

-- Display lettering (see font.display). o: c colour, a alpha, s scale, align, r rotation about the text's centre.
local function displayString(f, s)
  s = tostring(s)
  if not f.mixed then s = s:upper() end
  return (s:gsub(".", function(ch) return f.has[ch] and ch or " " end))
end

function retro.displayWidth(face, s, scale)
  local f = font.display(face)
  return f.font:getWidth(displayString(f, s)) * (scale or 1)
end

function retro.display(face, s, x, y, o)
  o = o or {}
  local f = font.display(face)
  s = displayString(f, s)
  local sc = o.s or 1
  local w = f.font:getWidth(s)
  local ox = o.align == "center" and w / 2 or (o.align == "right" and w or 0)
  retro.color(o.c or "white", o.a)
  love.graphics.setFont(f.font)
  if o.r then
    love.graphics.print(s, x - (ox - w / 2) * sc, y + f.height * sc / 2, o.r, sc, sc, w / 2, f.height / 2)
  else
    love.graphics.print(s, math.floor(x), math.floor(y), 0, sc, sc, ox, 0)
  end
  love.graphics.setFont(retro.font)
  return w * sc
end

-- Limits drawing to a box given in 320x240 units; call with no arguments to lift it.
function retro.clip(x, y, w, h)
  if not x then return love.graphics.setScissor() end
  love.graphics.setScissor(x * retro.SS, y * retro.SS, math.max(0, w * retro.SS), math.max(0, h * retro.SS))
end

-- o: c colour, a alpha, s scale, align "left"|"center"|"right", shadow true or colour name.
function retro.text(s, x, y, o)
  o = o or {}
  s = retro.caps(s)
  local sc = o.s or 1
  local w = retro.font:getWidth(s) * sc
  if o.align == "center" then x = x - w / 2 elseif o.align == "right" then x = x - w end
  x, y = math.floor(x), math.floor(y)
  if o.shadow then
    retro.color(o.shadow == true and "black" or o.shadow, (o.a or 1) * 0.8)
    love.graphics.print(s, x + sc, y + sc, 0, sc, sc)
  end
  retro.color(o.c or "white", o.a)
  love.graphics.print(s, x, y, 0, sc, sc)
  return w
end

function retro.wrap(s, width, scale)
  local _, lines = retro.font:getWrap(retro.caps(s), width / (scale or 1))
  return lines
end

return retro
