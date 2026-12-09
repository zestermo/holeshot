-- The choices made before a new game: which nation to lead, how big the world is, its shape and how hard the rivals are.
-- It is a charter to be filled in: a seal marks the line being written, and Begin closes the scroll over it.
local retro = require("lib.retro")
local sfx = require("lib.sfx")
local ambient = require("lib.ambient")
local app = require("lib.app")
local D = require("crown.data")
local hud = require("crown.hud")
local skin = require("crown.skin")
local paper = require("crown.paper")
local map = require("crown.map")

local S = {}

local ROWS = {
  { key = "nation", label = "Nation", list = D.NATIONS },
  { key = "size", label = "World", list = D.WORLD_SIZES },
  { key = "geo", label = "Land", list = D.GEOS },
  { key = "level", label = "Rivals", list = D.LEVELS },
  { key = "begin", label = "Begin" },
}
local ROW_H = 22

-- failed: the saved game could not be read, so say so. mode: "continue" or "new" shows the three saved games first,
-- to pick the one to go on with or the place to keep a new one; slots is what each holds.
function S.new(failed, mode, slots, last)
  local s = { sel = 1, nation = 1, size = 2, geo = 1, level = 2, t = 0, failed = failed, go = false }
  if mode then
    s.mode, s.slots, s.stage = mode, slots, "slots"
    s.sel = (type(last) == "number" and slots[last]) and last or 1
    if mode == "continue" and not slots[s.sel].filled then
      for k, slot in ipairs(slots) do
        if slot.filled then
          s.sel = k
          break
        end
      end
    elseif mode == "new" then
      -- A new game goes in the first empty place, if there is one.
      for k, slot in ipairs(slots) do
        if not slot.filled then
          s.sel = k
          break
        end
      end
    end
  end
  return s
end

local function slotsAction(game, s, a)
  local n = #s.slots
  if a == "up" or a == "down" then
    s.sel = a == "up" and (s.sel - 2) % n + 1 or s.sel % n + 1
    s.armed = nil
    sfx.play("card")
  elseif a == "a" then
    local slot = s.slots[s.sel]
    if s.mode == "continue" then
      if not slot.filled then return sfx.play("error") end
      s.go = true
      sfx.play("place")
      local k = s.sel
      app.wipe(function() game:resume(k) end)
    elseif slot.filled and s.armed ~= s.sel then
      s.armed = s.sel
      sfx.play("card")
    else
      game.slot = s.sel
      s.stage, s.sel, s.t, s.armed = "charter", 1, 0, nil
      s.mark, s.stamp, s.markKey = nil, nil, nil
      sfx.play("place")
    end
  end
end

function S.action(game, a)
  local s = game.setup
  if s.go then return end
  if s.stage == "slots" then return slotsAction(game, s, a) end
  if a == "b" and s.stage == "charter" then
    -- Back to the saved games, to choose another place.
    s.stage, s.sel, s.t = "slots", game.slot, 0
    s.mark, s.stamp, s.markKey = nil, nil, nil
    return sfx.play("back")
  end
  local row = ROWS[s.sel]
  if a == "up" or a == "down" then
    s.sel = a == "up" and (s.sel - 2) % #ROWS + 1 or s.sel % #ROWS + 1
    sfx.play("card")
  elseif (a == "left" or a == "right") and row.list then
    local n = #row.list
    s[row.key] = a == "left" and (s[row.key] - 2) % n + 1 or s[row.key] % n + 1
    s.changed = s.t
    sfx.play("move", 1.1)
  elseif a == "a" then
    if row.key == "begin" then
      -- Drawing the world takes a moment; it happens while the scroll is shut.
      s.go = true
      sfx.play("place")
      app.wipe(function()
        game:begin({ nation = s.nation, size = D.WORLD_SIZES[s.size].id, geo = D.GEOS[s.geo].id, level = D.LEVELS[s.level].id })
      end)
    else
      s.sel = s.sel + 1
      sfx.play("card")
    end
  end
end

function S.update(game, dt)
  game.setup.t = game.setup.t + dt
end

local function note(s, row)
  if row.key == "nation" then
    return "The colours and emblem your lands will carry."
  elseif row.key == "size" then
    local size = D.WORLD_SIZES[s.size]
    return size.lands .. " lands and " .. size.nations .. " nations, yours among them."
  elseif row.key == "geo" then
    return "The shape of the land and how much sea lies between."
  elseif row.key == "level" then
    local level = D.LEVELS[s.level]
    return "Rivals earn " .. math.floor(level.ai * 100 + 0.5) .. "% of what their lands yield. None attacks you before turn " .. level.peace .. "."
  end
  return "Draw the world and found your capital."
end

local function slotsDraw(game, s)
  local x, y, w, h = 34, 44, 252, 152
  local y0 = paper.open(x, y, w, h, s.t, s.mode == "continue" and "Continue" or "Saved Games")
  retro.text(s.mode == "continue" and "Which reign will you go on with?" or "Where will the new nation be kept?", x + w / 2, y0 - 3,
    { c = paper.faded, align = "center" })
  y0 = y0 + 13
  local rowH = 18
  local my = paper.marker(s, s.sel, x + 13, y0 + (s.sel - 1) * rowH, rowH - 4)
  for k, slot in ipairs(s.slots) do
    local ry = y0 + (k - 1) * rowH
    local on = k == s.sel
    local label = "Game " .. k
    retro.text(label, x + 26, ry + 2, { c = on and paper.wax or paper.faded })
    if on then paper.underline(s, x + 26, my + 13, retro.width(label)) end
    -- The label keeps its own column; a long line is cut short, not run into it.
    local text = slot.text
    while retro.width(text) > w - 86 and #text > 4 do text = text:sub(1, -2) end
    retro.text(text, x + 72, ry + 2, { c = slot.filled and paper.ink or paper.faded })
  end
  local ty = y0 + #s.slots * rowH + 6
  paper.line(x + 10, ty - 5, w - 20)
  local slot = s.slots[s.sel]
  local text, color = "Go on with this reign.", paper.ink
  if s.mode == "continue" then
    if not slot.filled then text, color = "Nothing is kept here.", paper.faded end
  elseif not slot.filled then
    text = "An empty place for a new nation."
  elseif s.armed == s.sel then
    text, color = "This reign will be lost when the new one is first saved. A again to go on.", paper.bad
  else
    text = "A new nation here takes the place of this one."
  end
  for k, part in ipairs(retro.wrap(text, w - 28)) do
    if k <= 2 then retro.text(part, x + 14, ty + (k - 1) * 10, { c = color }) end
  end
  hud.hints({ { "A", s.mode == "continue" and "Continue" or "Choose" } }, x + w - 12, y + h - 14, "right", paper.ink)
  paper.close()
end

function S.draw(game)
  local s = game.setup
  retro.gradient(0, 0, retro.W, retro.H, "navy", "blue", 0.55)
  ambient.clouds(5, 24, 200, 5, "ice", "slate", 0.35, 6)
  if s.stage == "slots" then return slotsDraw(game, s) end
  local x, y, w, h = 34, 14, 252, 212
  local y0 = paper.open(x, y, w, h, s.t, "A New Nation")
  if s.failed then
    retro.text("The saved game could not be read.", x + w / 2, y0 - 3, { c = paper.bad, align = "center" })
    y0 = y0 + 10
  end
  local nudge = math.sin(love.timer.getTime() * 5) * 1.5
  local my = paper.marker(s, s.sel, x + 13, y0 + (s.sel - 1) * ROW_H, ROW_H - 4)
  for k, row in ipairs(ROWS) do
    local ry = y0 + (k - 1) * ROW_H
    local on = k == s.sel
    if row.list then
      retro.text(row.label, x + 26, ry + 4, { c = on and paper.wax or paper.faded })
      if on then paper.underline(s, x + 26, my + 15, retro.width(row.label)) end
      local value = row.list[s[row.key]]
      local cx = x + w - 84
      -- A value just changed settles into place.
      local settle = on and math.max(0, 1 - (s.t - (s.changed or -1)) / 0.12) * 2 or 0
      if row.key == "nation" then map.shield(value, cx - 60, ry + 1) end
      retro.text(value.name, cx, ry + 4 - settle, { c = paper.ink, align = "center" })
      if on then
        retro.text("<", cx - 74 - nudge, ry + 4, { c = paper.wax })
        retro.text(">", cx + 68 + nudge, ry + 4, { c = paper.wax })
      end
    else
      skin.head(row.label, x + w / 2, ry - 1, { align = "center", c = on and paper.wax or paper.ink })
      if on then
        local lw = retro.displayWidth("crown_head", row.label)
        paper.underline(s, x + w / 2 - lw / 2, my + 17, lw)
      end
    end
  end
  local ty = y0 + #ROWS * ROW_H + 6
  paper.line(x + 10, ty - 5, w - 20)
  for k, part in ipairs(retro.wrap(note(s, ROWS[s.sel]), w - 28)) do
    if k <= 3 then retro.text(part, x + 14, ty + (k - 1) * 10, { c = paper.ink }) end
  end
  local hints = { { "A", ROWS[s.sel].key == "begin" and "Begin" or "Next" } }
  if s.stage == "charter" then hints[2] = { "B", "Back" } end
  hud.hints(hints, x + w - 12, y + h - 14, "right", paper.ink)
  paper.close()
end

return S
