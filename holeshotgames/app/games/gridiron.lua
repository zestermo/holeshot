local input = require("lib.input")
local ui = require("lib.ui")
local F = require("gridiron.field")
local S = require("gridiron.sim")
local T = require("gridiron.teams")
local K = require("gridiron.career")
local sfx = require("lib.sfx")
local M = require("gridiron.match")
local O = require("gridiron.office")
local gui = require("gridiron.gui")

-- Gridiron Dynasty: the entry the shared app talks to. The game itself is a stack of screens (gridiron.gui):
-- the career slots, the coach's office (gridiron.office, gridiron.front) and the match (gridiron.match).
local G = {
  title = "GRIDIRON DYNASTY",
  subtitle = "COACH. OWNER. DYNASTY.",
  music = "fightsong",
  skin = "gridiron.skin",
  analog = true,
  helpPages = 3,
  help = {
    {
      title = "THE GAME",
      "You are coach, general manager and owner: you run the club between games and play its matches. Exhibition, on the careers screen, is one game between any two clubs.",
      "On offence you pick a play in the huddle and run it. Fourth down: the Special page has the punt and the field goal.",
      "Kicking: the D-pad aims against the wind, then A three times: start the meter, set the power, strike in the green. You run back their kickoffs and punts yourself.",
      "Big plays are replayed; Y on a result shows it again. Select changes the run camera.",
    },
    {
      title = "OFFENCE",
      "Passing: hold a receiver's button to wind up, longer for more zip. The D-pad leads him, L2 lobs, R2 pump fakes, R throws it away. Press A as the ring closes to catch.",
      "Running: A stiff arm, B spin, X juke, Y dive, R2 sprint. The moves share a short rest, so pick the one the tackler in front of you calls for.",
      "Past the line the quarterback is a runner like any other.",
    },
    {
      title = "DEFENCE",
      "Pick a call for each play (balanced, blitz, run stop or deep) and press A to snap. X simulates the rest of the drive.",
      "L and R in the huddle choose a man to play yourself: linebacker, safety, corner or pass rusher, or nobody to watch. Settings says which you start with.",
      "Your man does his job until you move him. A dives at the runner, or fights off a block when he is held. B takes the man nearest the ball. R2 sprints.",
      "With a pass in the air, X swats it down and Y goes for the interception: the pick wins the ball more often but breaks up fewer, and a miss leaves you on the ground.",
    },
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
  -- An exhibition's league has no slot and is never saved.
  if C and C.slot and #gui.stack > 0 then K.save(C) end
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

-- The band changes its tune with the place: the fight song on the title, an easy one in the office, and the
-- match's own by quarter. The app plays self.music, so it is kept current for when music is switched back on.
function G:tune()
  local track = "fightsong"
  for _, s in ipairs(gui.stack) do
    if s == M then track = M.tune() break end
    track = "frontoffice"
  end
  if self.music ~= track then
    self.music = track
    sfx.retune(track)
  end
end

function G:update(dt)
  if gui.top() ~= M then self:stickNav(dt) end
  gui.update(dt)
  self:tune()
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
  F.setZoom(1, true)
  F.snapTo(60 + math.sin(love.timer.getTime() * 0.15) * 34, F.MID, 0)
  F.draw(T[1], T[17])
  ui.dim(0.4)
end

return G
