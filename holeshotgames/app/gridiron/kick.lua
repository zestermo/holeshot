local retro = require("lib.retro")
local sfx = require("lib.sfx")
local fx = require("lib.fx")
local gui = require("gridiron.gui")
local skin = require("gridiron.skin")
local D = require("gridiron.drive")

-- The kicking meter: one press stops a sweeping marker. Field goals and extra points want it in the middle of
-- the bar; punts want it at the top of the swing. The width of the target comes from the same odds the
-- simulated games use, so a good kicker and a short kick give a wide target.
local Kick = {}
local floor, min, max, abs = math.floor, math.min, math.max, math.abs

-- Marker speed by difficulty level, as a multiple of the base sweep time.
local PACE = { 1.3, 1, 0.88, 0.78 }
local BAR_X, BAR_W = 60, 200

-- How far a kicker of this power can reach, in yards.
function Kick.range(pow)
  return floor(44 + (pow or 70) * 0.2)
end

-- Half-width of the good part of the bar, as a share of half the bar.
function Kick.window(chance, assist)
  return min(0.5, (0.04 + 0.4 * chance ^ 1.5) * (assist and 1.3 or 1))
end

-- o: kind ("fg", "pat", "punt" or "kickoff"), dist (field goals), acc and pow (the kicker's ratings), level (1..4), assist,
-- name (the kicker), g (random generator), done(result).
-- result: { good, miss = "left"|"right"|"short" } for kicks at goal, { q = 0..1, net = yards } for punts.
function Kick.open(o)
  local s = { overlay = true, t = 0, pos = 0, dir = 1, state = "aim", sweeps = 0 }
  local punt = o.kind == "punt" or o.kind == "kickoff"
  local chance = o.kind == "pat" and D.patChance(o.acc) or (punt and 1 or D.kickChance(o.dist, o.acc))
  local hw = Kick.window(chance, o.assist)
  local reach = Kick.range(o.pow)
  local sweep = (punt and 0.7 or max(0.4, 0.78 - (o.dist or 20) * 0.006)) * (PACE[o.level or 2] or 1)
  local title = o.kind == "kickoff" and "KICKOFF" or punt and "PUNT" or (o.kind == "pat" and "EXTRA POINT" or "FIELD GOAL  " .. o.dist .. " YARDS")
  s.pos = punt and 0 or -1

  local function finish()
    gui.pop()
    o.done(s.res)
  end

  local function stop()
    s.state, s.t = "fly", 0
    if punt then
      local q = s.pos
      local net = floor(27 + (o.pow or 70) * 0.12 + 12 * q - (1 - q) * 10 + (o.g and o.g:random(0, 3) or 0))
      s.res = { q = q, net = net }
      s.word = q > 0.9 and "BOOMED IT!" or (q > 0.6 and (o.kind == "kickoff" and "GOOD KICK" or "GOOD PUNT")
        or (q > 0.3 and "A SHORT ONE" or "SHANKED"))
      s.color = q > 0.6 and "lime" or (q > 0.3 and "sun" or "coral")
      sfx.play("kick")
      return
    end
    local e = s.pos
    local short = o.kind == "fg" and o.dist > reach
    local good = abs(e) <= hw and not short
    s.res = { good = good, miss = not good and (short and "short" or (e < 0 and "left" or "right")) or nil }
    s.word = good and "IT IS GOOD!" or (short and "SHORT!" or (e < 0 and "WIDE LEFT" or "WIDE RIGHT"))
    s.color = good and "lime" or "coral"
    sfx.play("kick")
  end

  function s:update(dt)
    self.t = self.t + dt
    if self.state == "aim" then
      local lo = punt and 0 or -1
      self.pos = self.pos + self.dir * dt * (1 - lo) / sweep
      if self.pos >= 1 then
        self.pos, self.dir, self.sweeps = 1, -1, self.sweeps + 1
      elseif self.pos <= lo then
        self.pos, self.dir, self.sweeps = lo, 1, self.sweeps + 1
      end
      -- Nobody is made to wait: after a few swings the kicker goes on his own.
      if self.sweeps >= 8 then stop() end
    elseif self.state == "fly" then
      if self.t >= 0.9 then
        self.state, self.t = "done", 0
        if not punt then
          sfx.play(self.res.good and "crowd" or "groan")
          if self.res.good then fx.burst(retro.W / 2, 70, "sun", 14, 70, 120) end
        end
      end
    elseif self.t >= 1.0 then
      finish()
    end
  end

  function s:action(a)
    if a ~= "a" then return end
    if self.state == "aim" then
      stop()
    elseif self.state == "done" and self.t > 0.3 then
      finish()
    end
  end

  function s:draw()
    -- Everything under the score bar is covered: the kick has the screen to itself.
    retro.rect(0, 24, retro.W, retro.H - 24, "night")
    retro.rect(0, 62, retro.W, 78, "green", 0.45)
    for i = 0, 4 do retro.rect(0, 62 + i * 19, retro.W, 1, "lime", 0.25) end
    skin.head(title, retro.W / 2, 27, { c = "sun", align = "center" })
    if o.name then retro.text(o.name, retro.W / 2, 50, { c = "cream", align = "center" }) end

    -- the posts, or the open field for a punt
    local cx, gy = retro.W / 2, 118
    if not punt then
      retro.rect(cx - 1, gy - 14, 3, 18, "gold")
      retro.rect(cx - 22, gy - 16, 45, 3, "gold")
      retro.rect(cx - 22, gy - 50, 3, 36, "gold")
      retro.rect(cx + 20, gy - 50, 3, 36, "gold")
    end
    if self.state ~= "aim" then
      local k = self.state == "fly" and min(1, self.t / 0.9) or 1
      local bx, by
      if punt then
        bx = cx - 90 + 180 * k * (0.35 + 0.65 * self.res.q)
        by = gy - 4 - math.sin(k * math.pi) * (20 + 30 * self.res.q)
      else
        local drift = self.pos * 58
        local fall = self.res.miss == "short" and k * k * 34 or 0
        bx = cx + drift * k
        by = gy + 16 - k * 62 + fall
      end
      retro.rect(floor(bx) - 3, floor(by) - 2, 7, 5, "black", 0.5)
      retro.rect(floor(bx) - 3, floor(by) - 1, 7, 3, "cream")
      retro.rect(floor(bx) - 2, floor(by) - 2, 5, 5, "cream")
      retro.rect(floor(bx) - 1, floor(by), 3, 1, "brown")
    end
    if self.state == "done" then
      skin.head(self.word, retro.W / 2, 124, { c = self.color, align = "center" })
      if o.kind == "punt" then retro.text(self.res.net .. " YARDS", retro.W / 2, 148, { c = "white", align = "center" }) end
    end

    -- the meter
    local y = 172
    retro.rect(BAR_X - 2, y - 2, BAR_W + 4, 14, "black")
    retro.rect(BAR_X, y, BAR_W, 10, "steel")
    if punt then
      for i = 0, 9 do
        retro.rect(BAR_X + i * 20, y, 19, 10, i >= 8 and "lime" or (i >= 5 and "sun" or "slate"), 0.85)
      end
      local mx = BAR_X + self.pos * (BAR_W - 3)
      retro.rect(floor(mx), y - 4, 3, 18, "white")
      retro.text("POWER", BAR_X, y + 16, { c = "silver" })
    else
      local half = BAR_W / 2
      retro.rect(BAR_X, y, BAR_W, 10, "wine", 0.8)
      retro.rect(floor(BAR_X + half - hw * half), y, floor(hw * BAR_W), 10, "lime")
      retro.rect(BAR_X + half - 1, y - 2, 2, 14, "white", 0.6)
      local mx = BAR_X + half + self.pos * (half - 2)
      retro.rect(floor(mx) - 1, y - 4, 3, 18, "white")
      retro.text("LEFT", BAR_X, y + 16, { c = "silver" })
      retro.text("RIGHT", BAR_X + BAR_W, y + 16, { c = "silver", align = "right" })
      if o.kind == "fg" then
        retro.text("REACH " .. reach .. " YARDS", retro.W / 2, y + 16, { c = o.dist > reach and "coral" or "silver", align = "center" })
      end
    end
    gui.hints(self.state == "aim" and { { "A", "KICK" } } or { { "A", "NEXT" } })
  end

  return gui.push(s)
end

return Kick
