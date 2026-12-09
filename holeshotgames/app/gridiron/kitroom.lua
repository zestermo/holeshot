local retro = require("lib.retro")
local sfx = require("lib.sfx")
local sprites = require("lib.sprites")
local gui = require("gridiron.gui")
local skin = require("gridiron.skin")
local T = require("gridiron.teams")
local S = require("gridiron.sim")

-- The kit room: where a coach who founded his club dresses it. He chooses the home and away jerseys and
-- trousers, the helmet with its marking and trim colour, and the name of the ground. The helmet, jersey and
-- trousers on the wall are gridiron_kit.png (pixel-art/gridiron/kitshop.py), tinted here; the two players
-- under them wear the kit as it will be on the field.
local Room = {}
local floor = math.floor

Room.COLORS = {
  "white", "cream", "silver", "slate", "steel", "night", "black", "bark", "brown", "wine", "red", "coral",
  "pink", "sun", "gold", "lime", "green", "teal", "sky", "ice", "blue", "navy", "purple", "plum",
}
Room.DESIGNS = { "plain", "stripe", "spot", "flash", "half" }
local DESIGN_NAME = { plain = "PLAIN", stripe = "CROWN STRIPE", spot = "SIDE SPOT", flash = "FLASH", half = "TWO-TONE" }

local sheet, quads

local function piece(i, x, y, color)
  if not sheet then
    sheet, quads = sprites.sheet("gridiron_kit"), {}
    local m = sheet.meta
    for n = 0, 9 do quads[n] = sprites.quad(sheet, (n % 6) * m.cw, floor(n / 6) * m.ch, m.cw, m.ch) end
  end
  if color then retro.color(color) else love.graphics.setColor(1, 1, 1, 1) end
  love.graphics.draw(sheet.image, quads[i], floor(x), floor(y))
end

-- The pieces on the wall, each in a cell 56 wide and 48 high with its top-left corner at x, y.
function Room.helmet(x, y, kit)
  piece(0, x, y, kit.helmet)
  local m = sheet.meta.helmet
  if kit.design and m.design[kit.design] then piece(m.design[kit.design], x, y, kit.trim or "white") end
  piece(m.fixed, x, y)
end

function Room.jersey(x, y, color)
  piece(6, x, y, color)
  piece(7, x, y)
end

function Room.pants(x, y, color)
  piece(8, x, y, color)
  piece(9, x, y)
end

-- The kit a club starts with in the room: its own colours, plain white trousers and a white change jersey.
function Room.default(tid)
  local t = T[tid]
  return {
    jersey = t.jersey, helmet = t.helmet, pants = t.pants or "white", trim = t.trim or t.jersey, design = t.design or "plain",
    ajersey = t.away and t.away.jersey or "white", apants = t.away and t.away.pants or "white",
  }
end

local function step(list, v, d)
  local at = 1
  for i, c in ipairs(list) do if c == v then at = i end end
  return list[(at - 1 + d) % #list + 1]
end

-- Opens the room for the club in city tid. kit and ground are what it has now; done(kit, ground) is called when
-- the coach is finished, and B leaves without calling it when o.back is set (back() is called instead).
function Room.open(tid, name, kit, ground, done, back)
  local k = {}
  for key, v in pairs(kit or Room.default(tid)) do k[key] = v end
  local s = { sel = 1, t = 0, ground = ground or T[tid].stadium }
  local function color(label, key)
    return { label, key = key, change = function(d) k[key] = step(Room.COLORS, k[key], d) end }
  end
  local rows = {
    color("HOME JERSEY", "jersey"), color("HOME TROUSERS", "pants"), color("AWAY JERSEY", "ajersey"), color("AWAY TROUSERS", "apants"),
    color("HELMET", "helmet"),
    { "HELMET MARKING", text = function() return DESIGN_NAME[k.design] end, change = function(d) k.design = step(Room.DESIGNS, k.design, d) end },
    color("MARKING COLOUR", "trim"),
    { "GROUND", text = function() return s.ground end, go = function()
      gui.keyboard("NAME YOUR GROUND", "", 20, function(n) s.ground = n end)
    end },
    { "DONE", go = function() done(k, s.ground) end },
  }
  function s:update(dt) self.t = self.t + dt end
  function s:action(a)
    local r = rows[self.sel]
    if a == "up" or a == "down" then
      self.sel = (self.sel - 1 + (a == "up" and -1 or 1)) % #rows + 1
      sfx.play("move")
    elseif (a == "left" or a == "right") and r.change then
      r.change(a == "left" and -1 or 1)
      sfx.play("move")
    elseif a == "a" then
      sfx.play("select")
      if r.change then return r.change(1) end
      r.go()
    elseif a == "x" then
      sfx.play("select")
      done(k, self.ground)
    elseif a == "b" and back then
      sfx.play("back")
      back()
    end
  end
  function s:draw()
    gui.frame("KIT ROOM", T[tid].city .. " " .. name)
    local home = { jersey = k.jersey, helmet = k.helmet, pants = k.pants, trim = k.trim, design = k.design }
    local away = { jersey = k.ajersey, helmet = k.helmet, pants = k.apants, trim = k.trim, design = k.design }
    -- The wall: the helmet, then the home and the away kit.
    skin.panel(8, 27, 304, 64, 0.6)
    Room.helmet(12, 31, home)
    Room.jersey(72, 31, k.jersey)
    Room.pants(116, 31, k.pants)
    Room.jersey(190, 31, k.ajersey)
    Room.pants(234, 31, k.apants)
    retro.text("HELMET", 40, 81, { align = "center", c = "slate" })
    retro.text("HOME", 122, 81, { align = "center", c = "slate" })
    retro.text("AWAY", 240, 81, { align = "center", c = "slate" })
    -- A strip of turf with a man in each kit, as they will look on the field.
    retro.clip(212, 96, 100, 104)
    retro.rect(212, 96, 100, 104, "green")
    for i = 0, 3 do retro.rect(212 + i * 30 - floor(self.t * 20) % 30, 96, 2, 104, "white", 0.25) end
    retro.rect(212, 96, 100, 104, "black", 0.12)
    local stride = floor(self.t * 9) % 6
    S.sketch(244, 136, "run", 1, home, stride)
    S.sketch(226, 150, "run", 1, home, (stride + 3) % 6, true)
    S.sketch(280, 182, "run", 1, away, (stride + 2) % 6)
    S.sketch(262, 194, "run", 1, away, (stride + 5) % 6, true)
    retro.clip()
    retro.text("HOME", 216, 99, { c = "white", shadow = true })
    retro.text("AWAY", 308, 99, { c = "white", shadow = true, align = "right" })
    for i, r in ipairs(rows) do
      local y = 86 + i * 12
      local on = i == self.sel
      if on then
        skin.plate(8, y - 2, 200, 11, skin.colors[1])
        skin.plate(8, y - 2, 2, 11, skin.colors[2])
      end
      if r.key then
        retro.text(r[1], 14, y, { c = on and "white" or "slate" })
        retro.rect(190, y - 1, 12, 9, "black")
        retro.rect(191, y, 10, 7, k[r.key])
        retro.text(k[r.key]:upper(), 186, y, { c = on and "white" or "cream", align = "right" })
      elseif r.text then
        retro.text(r[1], 14, y, { c = on and "white" or "slate" })
        local v = r.text()
        if retro.width(v) > 124 then v = v:sub(1, 17) .. "." end
        retro.text(v, 202, y, { c = on and "white" or "cream", align = "right" })
      else
        retro.text(r[1], 108, y, { c = on and "white" or "sun", align = "center" })
      end
    end
    local hints = { { "D-PAD", "CHANGE" }, { "X", "DONE" } }
    if rows[self.sel].go and self.sel == 8 then hints[1] = { "A", "RENAME" } end
    if back then hints[#hints + 1] = { "B", "BACK" } end
    gui.hints(hints)
  end
  return gui.push(s)
end

return Room
