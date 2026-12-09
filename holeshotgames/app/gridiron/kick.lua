local retro = require("lib.retro")
local sfx = require("lib.sfx")
local fx = require("lib.fx")
local input = require("lib.input")
local gui = require("gridiron.gui")
local skin = require("gridiron.skin")
local D = require("gridiron.drive")
local F = require("gridiron.field")
local S = require("gridiron.sim")

-- Kicks are played on the field. Both sides line up, the kicker aims against the wind with the D-pad, one press
-- sets the power and a second the strike, and the ball flies: through the posts or wide of them, or down the
-- field to where a punt lands and rolls. The computer's kicks are shown the same way with no meter.
-- The width of the strike's target comes from the same odds the simulated games use, so a good kicker and a
-- short kick give a wide target.
local Kick = {}
local floor, min, max, abs, sqrt, sin, cos = math.floor, math.min, math.max, math.abs, math.sqrt, math.sin, math.cos
local MID, WID, LEN = F.MID, F.WID, F.LEN

-- Marker speed by difficulty level, as a multiple of the base sweep time.
local PACE = { 1.3, 1, 0.88, 0.78 }
local BAR_X, BAR_W = 60, 200
-- Yards and seconds: gravity, the crossbar's height and half the gap between the uprights, the pixels a yard of
-- height lifts the ball (the posts are drawn with the bar 12 pixels up), and the push of one mile an hour of wind.
local GRAV, BAR, GAP, LIFT, PUSH = 10.7, 3.33, 3.08, 3.6, 0.085
local GOAL = LEN
local STEP = 1 / 120

-- How far a kicker of this power can reach, in yards.
function Kick.range(pow)
  -- The day's scene stretches it in thin air and shortens it with a frozen ball.
  return floor((44 + (pow or 70) * 0.2) * (F.scene.kick or 1))
end

-- Half-width of the good part of the bar, as a share of half the bar.
function Kick.window(chance, assist)
  return min(0.5, (0.04 + 0.4 * chance ^ 1.5) * (assist and 1.3 or 1))
end

-- The wind in whole miles an hour.
function Kick.windSpeed(w)
  return w and floor(sqrt(w.x * w.x + w.y * w.y) + 0.5) or 0
end

local function man(pos, dx, dy)
  return { pos = pos, dx = dx, dy = dy, role = "block" }
end

-- How each kick lines up. The man in the quarterback's place is the holder or the punter.
local FORM = {
  fg = {
    name = "FIELD GOAL", kind = "run", qb = { -7, 0.7 }, call = "run",
    slots = { man("TE", -0.7, -4.5), man("TE", -0.7, 4.5), man("FB", -1.6, -6), man("WR", -1.6, 6), man("RB", -8.7, -1.2) },
  },
  punt = {
    name = "PUNT", kind = "run", qb = { -12, 0 }, call = "man2",
    slots = { man("WR", -0.7, -17), man("WR", -0.7, 17), man("TE", -0.7, 4.5), man("FB", -4, -2.5), man("RB", -4, 2.5) },
  },
}

local function put(p, x, y)
  p.x, p.y, p.hx, p.hy = x, y, x, y
end

-- Lines both sides up for a kick from o.los and returns where the ball starts and the man who waits for it.
local function lineUp(o, kind)
  local form = (kind == "fg" or kind == "pat") and FORM.fg or FORM.punt
  S.setup(form, o.los, {
    diff = o.diff, kits = o.kits, down = 4, togo = 10, off = o.off, def = o.def, ai = true, flip = o.flip, call = form.call,
  })
  local x0, catcher = o.los + form.qb[1] + 0.4, nil
  if kind == "punt" then
    for _, d in ipairs(S.def) do
      if d.pos == "S" then
        catcher = d
        put(d, min(116, o.los + 44), MID)
        break
      end
    end
  elseif kind == "kickoff" then
    -- The kicking side stands across the field behind the ball; the other side waits in three ranks.
    S.returning = true
    local n = 0
    for _, p in ipairs(S.off) do
      if p == S.qb then
        put(p, o.los - 4, MID - 1)
      else
        put(p, o.los - 1.5, 4 + n * (WID - 8) / 9)
        n = n + 1
      end
    end
    for i, d in ipairs(S.def) do
      if i <= 5 then
        put(d, o.los + 15, 6 + (i - 1) * (WID - 12) / 4)
      elseif i <= 9 then
        put(d, o.los + 30, 9 + (i - 6) * (WID - 18) / 3)
      else
        put(d, min(114, o.los + 55 + (i - 10) * 6), MID + (i == 10 and -7 or 7))
        if i == 11 then catcher = d end
      end
    end
    x0 = o.los
  end
  -- The play's own ball is put out of sight: the kick draws the ball itself.
  S.ball = { state = "dead", x = -60, y = MID, z = 0 }
  return x0, catcher
end

-- o: kind ("fg", "pat", "punt" or "kickoff"), dist (kicks at goal: yards from the spot to the posts), acc and pow
-- (the kicker's ratings), level (1..4), assist, name (the kicker), g (random generator), done(result);
-- los (the line of scrimmage, or the tee for a kickoff, as a field x with the kicking side going toward +x),
-- off and def (the two line-ups), kits, diff, flip (true when the kicking side is drawn going left), wind
-- ({ x, y } in miles an hour as the screen shows it), title, and auto for a kick the computer takes:
-- { good, miss } for a kick at goal, { land = field x, touchback } for a punt.
-- result: { good, miss = "left"|"right"|"short" } for kicks at goal; { q = 0..1, net = yards, oob, touchback }
-- for punts and kickoffs.
function Kick.open(o)
  local kind = o.kind
  local punt = kind == "punt" or kind == "kickoff"
  local s = { overlay = true, t = 0, state = o.auto and "set" or "aim", aim = 0, power = 0, strike = -1, dir = 1, sweeps = 0 }
  local chance = kind == "pat" and D.patChance(o.acc) or (punt and 1 or D.kickChance(o.dist / (F.scene.kick or 1), o.acc))
  local hw = Kick.window(chance, o.assist)
  local reach = Kick.range(o.pow)
  local pace = PACE[o.level or 2] or 1
  local title = o.title or (kind == "kickoff" and "KICKOFF" or kind == "punt" and "PUNT"
    or (kind == "pat" and "EXTRA POINT" or "FIELD GOAL  " .. o.dist .. " YARDS"))
  local flip = o.flip or false
  -- The wind as the kicker feels it: +x is behind him, +y pushes toward the near sideline.
  local wind = { x = (o.wind and o.wind.x or 0) * (flip and -1 or 1), y = o.wind and o.wind.y or 0 }
  local mph = Kick.windSpeed(o.wind)
  local rnd = function() return o.g and o.g:random() or love.math.random() end

  F.setZoom(1, true)
  local x0, catcher = lineUp(o, kind)
  local y0 = MID
  local far = punt and (kind == "kickoff" and 56 + (o.pow or 70) * 0.14 or 36 + (o.pow or 70) * 0.12) or GOAL - x0
  local ball = { x = x0, y = y0, z = 0 }
  local trail = {}

  local function sx(x)
    return F.sx(flip and LEN - x or x)
  end

  -- The ball's speed and heading as it leaves the foot. power and strike are the two presses (0..1 and -1..1).
  local function launch(aim, power, strike)
    local th, v, ang
    if punt then
      th = kind == "kickoff" and 0.77 or 0.87
      v = sqrt(far * GRAV / sin(2 * th)) * (0.7 + 0.3 * power) * (1 - 0.3 * strike * strike)
      ang = math.atan2(aim, far) + strike * 0.2
    else
      th = 0.6
      local c = cos(th)
      v = sqrt(GRAV * reach * reach / (2 * c * c * (reach * math.tan(th) - BAR - 0.5))) * (0.74 + 0.26 * power)
      ang = math.atan2(aim, far) + strike / hw * math.atan(GAP / far) * 0.92
    end
    local h = v * cos(th)
    return { x = x0, y = y0, z = 0.1, vx = h * cos(ang), vy = h * sin(ang), vz = v * sin(th) }
  end

  local function advance(b, w)
    b.vx, b.vy, b.vz = b.vx + w.x * PUSH * STEP, b.vy + w.y * PUSH * STEP, b.vz - GRAV * STEP
    b.x, b.y, b.z = b.x + b.vx * STEP, b.y + b.vy * STEP, b.z + b.vz * STEP
  end

  -- Flies a kick to its end without drawing it: where it crosses the goal (cy, cz) or comes down (x, y).
  local function trace(aim, power, strike, w, dots)
    local b = launch(aim, power, strike)
    local n = 0
    while b.z > 0 and n < 2400 do
      local px, py, pz = b.x, b.y, b.z
      advance(b, w)
      n = n + 1
      if dots and n % 14 == 0 then dots[#dots + 1] = { b.x, b.y, b.z } end
      if not punt and b.x >= GOAL then
        local k = (GOAL - px) / max(0.001, b.x - px)
        return { cross = true, cy = py + (b.y - py) * k, cz = pz + (b.z - pz) * k }
      end
    end
    return { x = b.x, y = b.y }
  end

  -- The computer's kick: aim and power are searched for until the kick does what the drive model decided.
  local function plan()
    local a = o.auto
    local aim, power = 0, 1
    if punt then
      local want = a.touchback and 113 or a.land - 4
      local lo, hi = 0, 1
      for _ = 1, 12 do
        power = (lo + hi) / 2
        local r = trace(aim, power, 0, wind)
        if r.x < want then lo = power else hi = power end
        aim = aim - (r.y - MID) * 0.7
      end
      s.rollTo = a.touchback and 115 or a.land
    else
      local short = not a.good and (a.miss == "short" or (not a.miss and o.dist > reach - 6 and rnd() < 0.5))
      local side = rnd() < 0.5 and -1 or 1
      local want = a.good and (rnd() - 0.5) * 3.2 or side * (GAP + 0.9 + rnd() * 2.4)
      if short then
        want = (rnd() - 0.5) * 4
        while power > 0 do
          local r = trace(aim, power, 0, wind)
          if not r.cross or r.cz < BAR - 0.4 then break end
          power = power - 0.04
        end
        -- A kick this close cannot fall short: it goes wide.
        if power <= 0 then power, want = 1, side * (GAP + 1.2) end
      end
      for _ = 1, 8 do
        local r = trace(aim, power, 0, wind)
        if not r.cross then break end
        aim = aim - (r.cy - MID - want)
      end
    end
    s.aim, s.power, s.strike = aim, power, 0
  end
  if o.auto then plan() end

  local function finish()
    gui.pop()
    o.done(s.res)
  end

  local function word(text, color, sub)
    s.word, s.color, s.sub = text, color, sub
  end

  -- The yard line the ball is on, counted from the nearer goal line.
  local function lineOf(x)
    local yl = max(1, min(99, floor(x - 10 + 0.5)))
    return yl > 50 and 100 - yl or yl
  end

  local function over()
    s.state, s.t = "done", 0
    local r = s.res
    if punt then
      if kind == "punt" then
        if r.touchback then
          word("TOUCHBACK", "sun")
        elseif r.oob then
          word("OUT OF BOUNDS", r.net >= 35 and "lime" or "sun", "AT THE " .. lineOf(ball.x))
        else
          word(r.net .. " YARD PUNT", r.net >= 40 and "lime" or (r.net >= 28 and "sun" or "coral"), "DOWNED AT THE " .. lineOf(ball.x))
        end
      else
        word(r.oob and "OUT OF BOUNDS" or (r.q > 0.85 and "BOOMED IT!" or (r.q > 0.55 and "GOOD KICK" or "A SHORT ONE")),
          r.oob and "coral" or (r.q > 0.55 and "lime" or "sun"))
      end
      return
    end
    local right = flip and "LEFT" or "RIGHT"
    local left = flip and "RIGHT" or "LEFT"
    if r.good then
      word(s.post and "OFF THE UPRIGHT AND IN!" or "IT IS GOOD!", "lime")
      fx.burst(sx(GOAL), F.sy(MID) - 30, "sun", 16, 70, 120)
    elseif r.miss == "short" then
      word("SHORT!", "coral")
    else
      word(s.post and "OFF THE UPRIGHT. NO GOOD" or ("WIDE " .. (r.miss == "right" and right or left)), "coral")
    end
    sfx.play(r.good and "crowd" or "groan")
  end

  local function strikeBall()
    s.state, s.t = "fly", 0
    -- A gust: the wind is never quite what the flags said.
    local gust = o.auto and 1 or 0.85 + rnd() * 0.3
    s.wind = { x = wind.x * gust, y = wind.y * gust }
    local b = launch(s.aim, s.power, s.strike)
    ball.x, ball.y, ball.z, ball.vx, ball.vy, ball.vz = b.x, b.y, b.z, b.vx, b.vy, b.vz
    sfx.play("kick")
    fx.shake(2)
  end

  -- What a kick at goal did as it reached the posts.
  local function atGoal(cy, cz)
    s.cross = { y = cy, z = cz }
    local off = cy - MID
    if cz < BAR then
      s.res = { good = false, miss = "short" }
    elseif abs(abs(off) - GAP) < 0.22 and not o.auto then
      -- Off the upright: it can fall either way.
      s.post = true
      local good = rnd() < 0.5
      s.res = { good = good, miss = not good and (off > 0 and "right" or "left") or nil }
      sfx.play("bump")
      fx.shake(3)
    elseif abs(off) < GAP then
      s.res = { good = true }
    else
      s.res = { good = false, miss = off > 0 and "right" or "left" }
    end
    if o.auto then s.res.good = o.auto.good end
  end

  -- A punt or kickoff comes down: it rolls on a little, unless it has gone out of play.
  local function land()
    ball.z = 0
    local r = { q = s.power * (1 - 0.6 * s.strike * s.strike) }
    s.res = r
    if ball.y < 0 or ball.y > WID then
      r.oob = true
    elseif ball.x >= 110 then
      r.touchback = true
    else
      local h = sqrt(ball.vx * ball.vx + ball.vy * ball.vy)
      local roll = s.rollTo and s.rollTo - ball.x or (2 + rnd() * 7) * min(1, h / 16)
      s.state, s.t = "roll", 0
      s.roll = { x = ball.x, y = ball.y, dx = roll, dy = s.rollTo and 0 or ball.vy / max(1, h) * abs(roll) + (rnd() - 0.5) * 3 }
      sfx.play("bump")
      return
    end
    r.net = floor(min(ball.x, 110) - o.los + 0.5)
    over()
  end

  -- The men under a punt run down the field; the man waiting for it moves to where it will land.
  local function chase(dt)
    if not punt then return end
    local tx, ty = ball.x, ball.y
    local function run(p, gx, gy, speed)
      local dx, dy = gx - p.x, gy - p.y
      local d = sqrt(dx * dx + dy * dy)
      if d < 0.6 then
        p.vx, p.vy = 0, 0
        return
      end
      p.vx, p.vy = dx / d * speed, dy / d * speed
      p.x, p.y, p.stride = p.x + p.vx * dt, p.y + p.vy * dt, p.stride + speed * dt
      p.face = p.vx >= 0 and 1 or -1
    end
    for i, p in ipairs(S.off) do
      if p ~= S.qb then run(p, tx - 3 - (i % 3) * 2, p.y + (ty - p.y) * 0.5, 7.5) end
    end
    if catcher then run(catcher, tx + 1.5, ty, 7) end
  end

  function s:update(dt)
    dt = min(dt, 1 / 20)
    self.t = self.t + dt
    local st = self.state
    -- Before the kick the camera sits ahead of the line; for a kick at goal it leans far enough to show the posts.
    local fx0, fy0 = punt and x0 + 20 or max(x0 + 20, GOAL - 22.5), MID
    if st == "set" then
      if self.t >= 1.1 then strikeBall() end
    elseif st == "aim" or st == "power" or st == "strike" then
      if st ~= "strike" then
        local _, my = input.move()
        local lim = punt and 22 or 10
        self.aim = max(-lim, min(lim, self.aim + my * dt * (punt and 14 or 7)))
      end
      if st == "power" then
        self.power = self.power + self.dir * dt / (0.62 * pace)
        if self.power >= 1 then
          self.power, self.dir, self.sweeps = 1, -1, self.sweeps + 1
        elseif self.power <= 0 then
          self.power, self.dir, self.sweeps = 0, 1, self.sweeps + 1
        end
      elseif st == "strike" then
        local sweep = (punt and 0.7 or max(0.4, 0.78 - (o.dist or 20) * 0.006)) * pace
        self.strike = self.strike + self.dir * dt * 2 / sweep
        if self.strike >= 1 then
          self.strike, self.dir, self.sweeps = 1, -1, self.sweeps + 1
        elseif self.strike <= -1 then
          self.strike, self.dir, self.sweeps = -1, 1, self.sweeps + 1
        end
      end
      -- Nobody is made to wait: after a few swings the kicker goes on his own.
      if self.sweeps >= 8 then self:action("a") end
    elseif st == "fly" then
      local left = dt
      while left > 0 and self.state == "fly" do
        left = left - STEP
        local px, py, pz = ball.x, ball.y, ball.z
        advance(ball, self.wind)
        if not punt and not self.res and ball.x >= GOAL then
          local k = (GOAL - px) / max(0.001, ball.x - px)
          atGoal(py + (ball.y - py) * k, pz + (ball.z - pz) * k)
          self.crossT = self.t
        end
        if ball.z <= 0 then
          if punt then
            land()
          else
            ball.z = 0
            if not self.res then
              self.res = { good = false, miss = "short" }
              if o.auto then self.res.good = o.auto.good end
            end
            over()
          end
        end
      end
      if #trail == 0 or self.t - trail[#trail][4] > 0.05 then trail[#trail + 1] = { ball.x, ball.y, ball.z, self.t } end
      -- A kick at goal is over a moment after it passes the posts.
      if self.state == "fly" and self.crossT and self.t - self.crossT > 0.45 then over() end
      chase(dt)
      fx0, fy0 = ball.x, ball.y
    elseif st == "roll" then
      local r = self.roll
      local k = min(1, self.t / 1.1)
      local e = 1 - (1 - k) * (1 - k)
      ball.x, ball.y = r.x + r.dx * e, r.y + r.dy * e
      ball.z = abs(sin(k * math.pi * 3)) * (1 - k) * 0.9
      chase(dt)
      fx0, fy0 = ball.x, ball.y
      local res = self.res
      if ball.y < 0 or ball.y > WID then
        res.oob = true
      elseif ball.x >= 110 then
        res.touchback = true
      end
      if res.oob or res.touchback or k >= 1 then
        ball.z = 0
        res.net = floor(min(ball.x, 110) - o.los + 0.5)
        for _, p in ipairs(S.players) do p.vx, p.vy = 0, 0 end
        over()
      end
    else
      fx0, fy0 = ball.x, ball.y
      if self.t >= (o.auto and 1.3 or 1.6) then return finish() end
    end
    F.follow(dt, flip and LEN - fx0 or fx0, max(8, min(WID - 8, fy0)), 0, st == "fly" and 7 or 4)
  end

  function s:action(a)
    if a ~= "a" then return end
    local st = self.state
    if st == "aim" then
      self.state, self.power, self.dir, self.sweeps = "power", 0, 1, 0
      sfx.play("move")
    elseif st == "power" then
      self.state, self.strike, self.dir, self.sweeps = "strike", -1, 1, 0
      sfx.play("move")
    elseif st == "strike" then
      strikeBall()
    elseif st == "done" and self.t > 0.3 then
      finish()
    end
  end

  local function drawBall(x, y, z)
    local zm = F.zoom
    local bx, by = floor(sx(x)), floor(F.sy(y))
    retro.color("black", 0.3)
    love.graphics.ellipse("fill", bx, by, 3 * zm, 1.5 * zm)
    by = floor(by - 2 * zm - z * LIFT * zm)
    -- It grows a little as it climbs toward the camera.
    local g = z > 9 and 1 or 0
    retro.rect(bx - 3 - g, by - 1, 7 + g * 2, 3, "cream")
    retro.rect(bx - 2 - g, by - 2 - g, 5 + g * 2, 5 + g * 2, "cream")
    retro.rect(bx - 1, by, 3, 1, "brown")
  end

  -- The posts as the kicker sees them, with the ball's place as it comes and where it crossed.
  local function drawGoalCam(pred)
    -- It sits under the wind, behind the kicker, so the real posts stay in view.
    local w, h = 66, 56
    local x = flip and retro.W - 74 or 8
    local y = F.TOP + 40
    skin.panel(x, y, w, h)
    local cx, gy = x + w / 2, y + h - 9
    retro.rect(x + 4, gy, w - 8, 5, "green", 0.8)
    retro.rect(cx - 1, gy - 10, 2, 10, "gold")
    retro.rect(cx - 13, gy - 11, 26, 2, "sun")
    retro.rect(cx - 13, gy - 40, 2, 30, "sun")
    retro.rect(cx + 11, gy - 40, 2, 30, "sun")
    local side = flip and -1 or 1
    local c = s.cross
    if pred then
      -- While aiming: where a full, clean kick on this line would cross.
      if not pred.cross then
        retro.text("SHORT", cx, y + 6, { c = "coral", align = "center" })
        return
      end
      local qx = max(x + 5, min(x + w - 6, cx + (pred.cy - MID) * side * 3.9))
      local qy = max(y + 5, min(gy, gy - 1 - pred.cz * 3))
      local good = abs(pred.cy - MID) < GAP and pred.cz > BAR
      retro.frame(floor(qx) - 3, floor(qy) - 3, 7, 7, good and "lime" or "coral")
      retro.rect(floor(qx), floor(qy), 1, 1, "white")
      return
    end
    local py, pz = c and c.y or ball.y, c and c.z or ball.z
    local px = cx + (py - MID) * side * 3.9
    local pyy = gy - 1 - pz * 3
    px, pyy = max(x + 5, min(x + w - 6, px)), max(y + 5, min(gy, pyy))
    if c then
      local good = s.res and s.res.good
      retro.rect(floor(px) - 2, floor(pyy) - 2, 5, 5, good and "lime" or "coral")
      retro.rect(floor(px) - 1, floor(pyy) - 1, 3, 3, "white")
    else
      -- Small while it is far away, full size as it gets there.
      local k = min(1, max(0, (ball.x - x0) / max(1, GOAL - x0)))
      local r = 1 + floor(k * 2)
      retro.rect(floor(px) - r, floor(pyy) - r, r * 2 + 1, r * 2 + 1, "cream")
    end
  end

  local function drawWind()
    local x = flip and retro.W - 74 or 8
    local y = F.TOP + 6
    skin.panel(x, y, 66, 30)
    retro.text("WIND " .. mph, x + 7, y + 6, { c = mph >= 12 and "coral" or (mph >= 6 and "sun" or "silver") })
    if mph == 0 then
      retro.text("CALM", x + 7, y + 17, { c = "slate" })
      return
    end
    -- An arrow the way it blows across the screen, longer for a stronger wind.
    local w = o.wind
    local n = sqrt(w.x * w.x + w.y * w.y)
    local ux, uy = w.x / n, w.y / n
    local len = 6 + min(14, mph) * 0.6
    local cx, cy = x + 46, y + 19
    len = len * 0.6
    love.graphics.setLineWidth(2)
    retro.color("white")
    love.graphics.line(cx - ux * len, cy - uy * len * 0.7, cx + ux * len, cy + uy * len * 0.7)
    love.graphics.polygon("fill",
      cx + ux * (len + 4), cy + uy * (len + 4) * 0.7,
      cx + ux * (len - 2) - uy * 4, cy + (uy * (len - 2) + ux * 4) * 0.7,
      cx + ux * (len - 2) + uy * 4, cy + (uy * (len - 2) - ux * 4) * 0.7)
    love.graphics.setLineWidth(1)
  end

  function s:draw()
    local st = self.state
    local aiming = st == "aim" or st == "power" or st == "strike"
    local zm = F.zoom
    local pred
    retro.clip(0, F.TOP, retro.W, F.VIEW)
    if aiming then
      -- The path of a full, clean strike on this line. With help on the wind is already in it.
      local dots = {}
      local r = trace(self.aim, 1, 0, o.assist and wind or { x = 0, y = 0 }, dots)
      pred = r
      for i, d in ipairs(dots) do
        local px, py = sx(d[1]), F.sy(d[2])
        local hy = floor(py - d[3] * LIFT * zm)
        retro.rect(floor(px), floor(py), 2, 1, "black", 0.35)
        retro.rect(floor(px) - 2, hy - 2, 4, 4, "black", 0.5)
        retro.rect(floor(px) - 1, hy - 1, 2, 2, i % 2 == 0 and "white" or "sun")
      end
      if r.cross then
        local good = abs(r.cy - MID) < GAP and r.cz > BAR
        retro.color(good and "lime" or "coral", 0.9)
        love.graphics.ellipse("line", sx(GOAL), F.sy(r.cy), 5 * zm, 2.5 * zm)
      elseif r.x then
        retro.color("sun", 0.6 + 0.3 * sin(self.t * 9))
        love.graphics.ellipse("line", sx(r.x), F.sy(r.y), 8 * zm, 3.5 * zm)
      end
    end
    for i = max(1, #trail - 14), #trail do
      local d = trail[i]
      retro.rect(floor(sx(d[1])), floor(F.sy(d[2]) - d[3] * LIFT * zm), 2, 2, "white", 0.15 + 0.5 * (i - (#trail - 14)) / 14)
    end
    drawBall(ball.x, ball.y, ball.z)
    if not punt and ball.x >= GOAL then
      -- The ball has gone behind the posts: the uprights it passed are drawn over it again.
      local px = sx(GOAL)
      local w = floor(2 * zm)
      if ball.y < MID - GAP then retro.rect(px, F.sy(MID - 3.1) - 34 * zm, w, 22 * zm, "sun") end
      if ball.y < MID + GAP then retro.rect(px, F.sy(MID + 3.1) - 34 * zm, w, 22 * zm, "sun") end
    end
    retro.clip()

    drawWind()
    if not punt and st ~= "set" then drawGoalCam(pred) end
    if st ~= "done" then
      skin.head(title, retro.W / 2, F.TOP + 6, { c = "sun", align = "center", s = 0.7 })
      if o.name then retro.text(o.name, retro.W / 2, F.TOP + 24, { c = "cream", align = "center", shadow = true }) end
    else
      -- The call goes low on the screen, clear of the posts and of the ball.
      local h = self.sub and 40 or 28
      local y = 210 - h
      retro.rect(0, y, retro.W, h, "black", 0.72)
      retro.rect(0, y - 2, retro.W, 2, self.color)
      retro.rect(0, y + h, retro.W, 2, self.color)
      skin.head(self.word, retro.W / 2, y + 4, { c = self.color, align = "center" })
      if self.sub then retro.text(self.sub, retro.W / 2, y + 28, { c = "cream", align = "center", shadow = true }) end
    end

    if aiming then
      -- the two meters: power on top, the strike under it
      local y = 178
      retro.rect(BAR_X - 48, y - 5, BAR_W + 100, 36, "black", 0.72)
      retro.rect(BAR_X, y, BAR_W, 8, "steel")
      for i = 0, 9 do
        retro.rect(BAR_X + i * 20, y, 19, 8, i >= 9 and "lime" or (i >= 6 and "sun" or "slate"), 0.85)
      end
      if st ~= "aim" then retro.rect(floor(BAR_X + self.power * (BAR_W - 3)), y - 3, 3, 14, "white") end
      retro.text("POWER", BAR_X - 6, y, { c = st == "power" and "white" or "slate", align = "right" })
      local y2 = y + 16
      local half = BAR_W / 2
      local win = punt and 0.3 or hw
      retro.rect(BAR_X, y2, BAR_W, 8, "wine", 0.8)
      retro.rect(floor(BAR_X + half - win * half), y2, floor(win * BAR_W), 8, "lime")
      retro.rect(BAR_X + half - 1, y2 - 2, 2, 12, "white", 0.6)
      if st == "strike" then retro.rect(floor(BAR_X + half + self.strike * (half - 2)) - 1, y2 - 3, 3, 14, "white") end
      retro.text("STRIKE", BAR_X - 6, y2, { c = st == "strike" and "white" or "slate", align = "right" })
      if kind == "fg" then
        retro.text("REACH", BAR_X + BAR_W + 6, y, { c = "slate" })
        retro.text(reach .. " YDS", BAR_X + BAR_W + 6, y2, { c = o.dist > reach and "coral" or "silver" })
      end
    end
    if st == "aim" then
      gui.hints({ { "A", "START" }, { "D-PAD", "AIM" } })
    elseif st == "power" then
      gui.hints({ { "A", "SET POWER" }, { "D-PAD", "AIM" } })
    elseif st == "strike" then
      gui.hints({ { "A", "KICK" } })
    elseif st == "done" then
      gui.hints({ { "A", "NEXT" } })
    end
  end

  return gui.push(s)
end

return Kick
