local input = require("lib.input")
local ui = require("lib.ui")
local F = require("gridiron.field")
local S = require("gridiron.sim")
local T = require("gridiron.teams")
local K = require("gridiron.career")
local M = require("gridiron.match")
local O = require("gridiron.office")
local gui = require("gridiron.gui")

-- Gridiron Dynasty: the entry the shared app talks to. The game itself is a stack of screens (gridiron.gui):
-- the career slots, the coach's office (gridiron.office, gridiron.front) and the match (gridiron.match).
local G = {
  title = "GRIDIRON DYNASTY",
  subtitle = "COACH. OWNER. DYNASTY.",
  music = "kickoff",
  skin = "gridiron.skin",
  analog = true,
  help = {
    "You are coach, general manager and owner. You play the offence; the defence plays its own drives while you pick how it lines up.",
    "Passing: press a receiver's button to throw. Tap for a touch pass, hold for a bullet, hold L2 for a lob. R throws it away.",
    "Running: A stiff arm, B spin, X juke, Y dive, R2 sprint. On fourth down the Special page has the punt and the field goal.",
    "Kicking: one press stops the marker, in the green for goals and at the top for punts and kickoffs. Y on a result shows the play again.",
  },
}

function G:load()
  S.load()
end

function G:best()
  local slot = K.lastSlot()
  local e = slot and K.peek(slot)
  if not e then return nil end
  return "COACH " .. e.coach .. "  " .. T[e.team].abbr .. " " .. e.record
end

function G:canContinue()
  return K.lastSlot() ~= nil
end

function G:suspend()
  local C = O.career()
  if C and #gui.stack > 0 then K.save(C) end
end

function G:start(resume)
  self.navHeld, self.navT = nil, 0
  if resume then
    local C = K.load(K.lastSlot())
    if C then return O.open(C) end
  end
  O.slots(function(C) O.open(C) end)
end

-- Menus take the left stick as a D-pad, with a repeat while it is held.
function G:stickNav(dt)
  local x, y = input.stick("left")
  local d
  if y < -0.6 then d = "up" elseif y > 0.6 then d = "down" elseif x < -0.6 then d = "left" elseif x > 0.6 then d = "right" end
  if d ~= self.navHeld then
    self.navHeld, self.navT = d, 0.4
    if d then gui.action(d) end
  elseif d then
    self.navT = self.navT - dt
    if self.navT <= 0 then
      self.navT = 0.13
      gui.action(d)
    end
  end
end

function G:update(dt)
  if gui.top() ~= M then self:stickNav(dt) end
  gui.update(dt)
end

function G:action(a)
  gui.action(a)
end

function G:release(a)
  gui.release(a)
end

function G:draw()
  gui.draw()
end

function G:drawTitle()
  F.snapTo(60 + math.sin(love.timer.getTime() * 0.15) * 34, F.MID, 0)
  F.draw(T[1], T[17])
  ui.dim(0.4)
end

return G
