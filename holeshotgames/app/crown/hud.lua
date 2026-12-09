-- The carved wooden bars along the top and bottom of both views, the advisor's slip of paper, and button hints.
local retro = require("lib.retro")
local ui = require("lib.ui")
local juice = require("lib.juice")
local D = require("crown.data")
local World = require("crown.world")
local sim = require("crown.sim")
local view = require("crown.view")
local skin = require("crown.skin")
local paper = require("crown.paper")
local Alerts = require("crown.alerts")
local Lessons = require("crown.lessons")

local H = {}

local TOP, BOTTOM = 13, 227
local floor, min, max = math.floor, math.min, math.max

local function hash(i)
  local v = math.sin(i * 127.1) * 43758.5453
  return v - floor(v)
end

-- Seal-style button hints. Pass an ink colour when they sit on parchment.
function H.hints(list, x, y, align, ink)
  skin.hints(list, x, y, align, ink)
end

---------------------------------------------------------------- the bars

-- Dark carved wood: grain that stays put, a lit top edge and a shadowed bottom one.
local function wood(y, h)
  retro.rect(0, y, retro.W, h, "bark")
  retro.rect(0, y, retro.W, h, "black", 0.45)
  for i = 1, 10 do
    retro.rect(floor(hash(i * 3 + y) * retro.W), y + 2 + (i * 5) % (h - 3), 20 + floor(hash(i + y) * 64), 1, "brown", 0.2)
  end
  retro.rect(0, y, retro.W, 1, "brown", 0.45)
  retro.rect(0, y + h - 1, retro.W, 1, "black", 0.5)
end
H.wood = wood

-- The top bar. k is how far through the turn it is: a brass inlay under the bar fills up with it.
function H.barTop(k)
  wood(0, TOP)
  retro.rect(0, TOP, retro.W, 2, "black", 0.8)
  local w = floor(retro.W * max(0, min(1, k)))
  retro.rect(0, TOP, w, 2, "gold")
  retro.rect(0, TOP, w, 1, "sun")
  if w > 1 and w < retro.W then retro.rect(w - 1, TOP, 1, 2, "white", 0.7) end
end

function H.barBottom()
  wood(BOTTOM, retro.H - BOTTOM)
  retro.rect(0, BOTTOM - 1, retro.W, 1, "black", 0.6)
  retro.rect(0, BOTTOM, retro.W, 1, "gold", 0.85)
end

function H.count(counter, x, y, color)
  local text = counter:text()
  juice.text(text, x + retro.width(text) / 2, y + 3.5, { c = color, s = counter:scale(), shadow = true })
end

-- One thing the player should do next, or nil when the town is ticking along.
function H.tip(game)
  local c, s = game.city, game.city.stat
  local lesson = Lessons.text(game)
  if lesson then return lesson end
  if s.zonedRes == 0 and s.homes == 0 then return "Press X, pick Housing, paint by the road" end
  if s.zonedFarm == 0 and s.farms == 0 then return "Press X and paint Farmland near a road" end
  if c.turn == 1 and c.phase == "plan" then return "R2 runs time. X has Finish Turn." end
  if c.turn == 2 and c.phase == "plan" then return "Select opens the world map" end
  if s.fed < 1 then return "Food is short: paint more Farmland" end
  local tech = game.realm.tech
  if c.turn >= 3 and not tech.active and #tech.queue == 0 then return "X has Research: choose what to study" end
  if s.homes >= 4 and s.wells == 0 then return "Build a Well so homes can grow" end
  if s.plotsRes == 0 and s.wantHomes > (s.cap - s.pop) + s.pendingCap then return "Settlers want homes: paint more Housing" end
  if s.workforce - s.employed >= 3 and s.plotsFarm == 0 then return "People need work: paint Farmland" end
  if s.wantsStock and s.zonedInd == 0 then return "Cottages want timber and stone: X, Works" end
  if s.short then return "Workshops lack timber or ore" end
  if s.pop >= 2 * D.SHOP_PEOPLE and s.zonedCom == 0 and s.count.works > 0 then return "Wares need a shop: X, Market" end
  if s.pop >= 60 and s.tended < 0.3 then return "Few have a healer. Y shows who" end
  if s.pop >= 80 and s.guarded < 0.5 then return "Thieves are about: X, Watch post" end
  return nil
end

-- A red seal and a count in the top bar while anything needs the player.
function H.drawAlerts(game, x)
  local n, urgent = Alerts.count(game)
  if n == 0 then return end
  local beat = urgent > 0 and (0.75 + 0.25 * math.sin(love.timer.getTime() * 5)) or 1
  view.plain("i_alert", x, 2, beat)
  retro.text(tostring(n), x + 11, 3, { c = urgent > 0 and "coral" or "sun", shadow = true })
end

local function speedLabel(game)
  local speed = D.SPEEDS[game.speedIx]
  if speed == 0 then return game.city.phase == "plan" and "Plan" or "Pause", "sun" end
  return speed .. "x", "lime"
end

function H.drawTop(game)
  local c, s = game.city, game.city.stat
  H.barTop(c.tick / D.TURN_TICKS)
  view.plain("i_gold", 3, 2)
  H.count(game.goldCount, 14, 3, c.gold < 1 and "coral" or "sun")
  view.plain("i_pop", 50, 2)
  local people = game.popCount:text() .. "/" .. s.cap
  juice.text(people, 61 + retro.width(people) / 2, 6.5, { c = "white", s = game.popCount:scale(), shadow = true })
  view.plain("i_food", 108, 2)
  local trend = s.grown - s.need
  retro.text(floor(c.food) .. (trend > 0.001 and "^" or trend < -0.001 and "~" or ""), 119, 3,
    { c = s.fed < 1 and "coral" or "cream", shadow = true })
  view.plain("i_happy", 154, 2)
  retro.text(floor(c.happy * 100 + 0.5) .. "%", 165, 3, { c = c.happy < 0.45 and "coral" or "cream", shadow = true })
  local label, color = speedLabel(game)
  retro.text(label, 196, 3, { c = color, shadow = true })
  retro.text("T" .. c.turn .. " " .. sim.year(c.turn), retro.W - 3, 3, { c = "cream", align = "right", shadow = true })
  H.drawAlerts(game, 230)
end

local function toolLine(game)
  local d, w = game.drag, game.world
  if d then
    return D.TOOL[d.tool].name .. ": " .. d.count .. (d.count == 1 and " tile, " or " tiles, ") .. d.cost .. " gold"
  end
  local tool = game.tool and D.TOOL[game.tool]
  if tool then
    if tool.price then return tool.name .. ": " .. tool.price .. " gold" .. (tool.per and " a tile" or "") end
    return tool.name
  end
  return w:describe(World.idx(game.cur.x, game.cur.y))
end

function H.drawBottom(game)
  H.barBottom()
  local d = game.drag
  retro.text(toolLine(game), 4, BOTTOM + 3, { c = (d and d.cost > game.city.gold) and "coral" or "cream", shadow = true })
  local hints
  if d and d.state == "confirm" then
    hints = { { "A", "Confirm" }, { "B", "Cancel" } }
  elseif d then
    hints = { { "B", "Cancel" } }
  elseif game.tool then
    hints = { { "A", D.PLACE[game.tool] and "Place" or "Paint" }, { "B", "Done" }, { "X", "List" } }
  else
    hints = { { "A", "Look" }, { "X", "Build" }, { "Y", game.overlay and D.MAPS[game.overlay].name or "Maps" }, { "SEL", "World" } }
  end
  H.hints(hints, retro.W - 4, BOTTOM + 3, "right")
end

---------------------------------------------------------------- slips of paper

-- A strip of parchment with a line or two of ink on it, centred on cx. seal puts a wax seal at its left end.
function H.slip(text, cx, y, maxW, seal)
  local rows = retro.wrap(text, maxW)
  local w = 0
  for _, row in ipairs(rows) do w = max(w, retro.width(row)) end
  w = w + (seal and 30 or 16)
  local h = #rows * 10 + 4
  local x = floor(cx - w / 2)
  skin.sheet(x, y, w, h)
  if seal then skin.seal(x + 9, y + h / 2, 0.62) end
  for k, row in ipairs(rows) do
    retro.text(row, cx + (seal and 7 or 0), y + 3 + (k - 1) * 10, { c = seal and paper.wax or paper.ink, align = "center" })
  end
end

-- The slip under the top bar. A message just said slides down from behind the bar and back up; the standing tip
-- simply hangs there. Draw it before the top bar so the bar covers it as it slides.
function H.drawBanner(game, text, cx, maxW)
  local toast = game.toast
  if toast then
    local k = min(1, (toast.life - toast.t) / 0.18, toast.t / 0.18)
    k = 1 - (1 - max(0, k)) ^ 3
    H.slip(toast.text, cx or retro.W / 2, TOP + 4 - floor((1 - k) * 28), maxW or 280, true)
  elseif text then
    H.slip(text, cx or retro.W / 2, TOP + 4, maxW or 280, false)
  end
end

-- The note shown while the rest of a turn is run at once.
function H.drawFinishing(game)
  local c = game.city
  ui.dim(0.45)
  local w, h = 184, 46
  local x, y = (retro.W - w) / 2, (retro.H - h) / 2
  skin.sheet(x, y, w, h)
  skin.rod(x, y - 4, w)
  skin.rod(x, y + h - 1, w)
  retro.text("Turn " .. c.turn .. " is under way", retro.W / 2, y + 9, { c = paper.ink, align = "center" })
  retro.rect(x + 14, y + 26, w - 28, 7, "bark")
  retro.rect(x + 15, y + 27, w - 30, 5, "black", 0.55)
  local fill = floor((w - 30) * c.tick / D.TURN_TICKS)
  retro.rect(x + 15, y + 27, fill, 5, "gold")
  retro.rect(x + 15, y + 27, fill, 1, "sun")
end

return H
