local retro = require("lib.retro")
local S = require("gridiron.sim")
local Pad = require("gridiron.pad")
local skin = require("gridiron.skin")

-- How to play: one page for each part of the game. A page has a title, a picture drawn here from the game's own
-- players and button pictures (pic), rows of a button and what it does (rows; a row with no button is a note) and,
-- for the last page, plain paragraphs (text). gridiron.skin lays the page out on the coach's chalkboard.
local lg = love.graphics
local floor, sin = math.floor, math.sin
local THEM = { jersey = "silver", helmet = "navy" }
local G1, G2 = retro.mix("green", "black", 0.32), retro.mix("green", "black", 0.42)

local function us()
  return { jersey = skin.colors[1], helmet = skin.colors[2] }
end

-- Mown stripes and a yard line every 34 pixels.
local function turf(x, y, w, h)
  retro.rect(x, y, w, h, G1)
  for i = 0, floor(w / 34) do
    if i % 2 == 1 then retro.rect(x + i * 34, y, 34, h, G2) end
    if i > 0 then retro.rect(x + i * 34, y, 1, h, "white", 0.3) end
  end
end

local function stride(t, k)
  return floor(t * 9 + (k or 0)) % 6
end

local function ring(x, y, c, rx, ry, a)
  lg.setLineWidth(1)
  retro.color(c, a or 1)
  lg.ellipse("line", x, y, rx, ry)
end

-- The ring and marker that pick out the player's own defender. top is how far his head is above his feet.
local function mine(x, y, top, t)
  ring(x, y, "lime", 11, 4.5)
  ring(x, y, "lime", 12, 5)
  local hy = floor(y - top - 6 + sin(t * 6) * 1.5)
  retro.color("black")
  lg.polygon("fill", x - 5, hy - 1, x + 5, hy - 1, x, hy + 6)
  retro.color("lime")
  lg.polygon("fill", x - 3, hy, x + 3, hy, x, hy + 4)
end

local function route(c, pts)
  lg.setLineWidth(1)
  retro.color("black", 0.35)
  lg.push()
  lg.translate(1, 1)
  lg.line(pts)
  lg.pop()
  retro.color(c, 0.95)
  lg.line(pts)
  local ex, ey = pts[#pts - 1], pts[#pts]
  retro.rect(ex - 1, ey - 3, 2, 6, c)
  retro.rect(ex - 3, ey - 1, 6, 2, c)
end

local function ball(x, y, t, gx, gy)
  if gx then
    retro.color("black", 0.3)
    lg.ellipse("fill", gx, gy, 4, 2)
  end
  S.sketchBall(x, y, floor(t * 12) % 4)
end

local IDEAS = { a = { "HANDS" }, b = { "TURN" }, x = { "QUICK" }, y = { "DIVE" } }

-- The console's buttons, and the one idea each face button stands for.
local function padPic(x, y, w, h)
  retro.rect(x, y, w, h, "night", 0.5)
  local bx, by = x + 12, y + 22
  Pad.icon("l2", bx + 2, y + 5)
  Pad.icon("l", bx + 17, y + 9)
  Pad.icon("r", bx + 86, y + 9)
  Pad.icon("r2", bx + 97, y + 5)
  retro.rect(bx + 2, by + 2, 112, 46, "black", 0.5)
  retro.rect(bx, by, 112, 46, "steel")
  retro.rect(bx, by, 112, 1, "slate")
  retro.rect(bx + 2, by + 3, 108, 40, retro.mix("steel", "night", 0.45))
  Pad.icon("dpad", bx + 10, by + 8)
  Pad.icon("stick", bx + 30, by + 28)
  Pad.icon("stick", bx + 72, by + 28)
  retro.rect(bx + 47, by + 9, 7, 3, "slate")
  retro.rect(bx + 58, by + 9, 7, 3, "slate")
  local cx, cy = bx + 92, by + 15
  for _, f in ipairs({ "a", "b", "x", "y" }) do
    local dx, dy = Pad.offset(f)
    Pad.centred(f, cx + dx * 7, cy + dy * 7)
  end
  retro.text("ONE BUTTON, ONE IDEA", x + 198, y + 12, { align = "center", c = "sun", shadow = true })
  Pad.moves(x + 148, y + 30, IDEAS, "left")
end

-- The huddle: a play picked from the sheet, then both sides at the line with the routes drawn.
local function huddlePic(x, y, w, h, t)
  turf(x, y, w, h)
  local me = us()
  retro.rect(x + 118, y, 1, h, "sky", 0.8)
  retro.rect(x + 186, y, 1, h, "sun", 0.8)
  route("purple", { x + 116, y + 36, x + 160, y + 36, x + 190, y + 16 })
  route("gold", { x + 82, y + 58, x + 96, y + 73, x + 160, y + 73 })
  S.sketch(x + 112, y + 41, "stand", 1, me, 0, true)
  S.sketch(x + 158, y + 41, "stand", -1, THEM, 0, true)
  for i = 0, 2 do
    S.sketch(x + 112, y + 53 + i * 7, "set", 1, me, 0, true)
    S.sketch(x + 126, y + 53 + i * 7, "set", -1, THEM, 0, true)
  end
  S.sketch(x + 96, y + 60, "stand", 1, me, 0, true)
  S.sketch(x + 80, y + 60, "stand", 1, me, 0, true)
  S.sketch(x + 156, y + 62, "stand", -1, THEM, 0, true)
  S.sketch(x + 226, y + 52, "stand", -1, THEM, 0, true)
  Pad.diamond("x", x + 112, y + 9)
  Pad.diamond("b", x + 80, y + 28)
  -- The play sheet.
  skin.panel(x + 5, y + 5, 62, 44)
  retro.text("PASS", x + 9, y + 9, { c = "sun" })
  local names = { "SLANTS", "DEEP POST", "FLOOD" }
  local at = floor(t / 1.2) % 3 + 1
  for i, n in ipairs(names) do
    if i == at then retro.rect(x + 7, y + 8 + i * 10, 58, 9, skin.colors[1]) end
    retro.text(n, x + 10, y + 9 + i * 10, { c = i == at and "white" or "silver" })
  end
end

-- Passing: a throw wound up to one receiver, the ring where it will land and the men who are open.
local function passPic(x, y, w, h, t)
  turf(x, y, w, h)
  local me = us()
  retro.color("lime", 0.6)
  lg.setLineWidth(1)
  lg.line(x + 196, y + 72, x + 232, y + 72)
  ring(x + 232, y + 72, "lime", 9, 4)
  ring(x + 232, y + 72, "lime", 10, 4.5)
  retro.rect(x + 232, y + 72, 1, 1, "white")
  S.sketch(x + 72, y + 52, "block", 1, me)
  S.sketch(x + 86, y + 52, "block", -1, THEM)
  S.sketch(x + 40, y + 64, "wind", 1, me)
  S.sketch(x + 72, y + 74, "block", 1, me)
  S.sketch(x + 86, y + 74, "block", -1, THEM)
  S.sketch(x + 140, y + 52, "run", 1, me, stride(t))
  S.sketch(x + 246, y + 50, "run", 1, me, stride(t, 2))
  S.sketch(x + 258, y + 54, "run", 1, THEM, stride(t, 4))
  S.sketch(x + 172, y + 70, "run", 1, THEM, stride(t, 1))
  S.sketch(x + 196, y + 72, "run", 1, me, stride(t, 3))
  -- The power bar over the quarterback fills as the button is held.
  local pw = (t * 1.4) % 1.3
  retro.rect(x + 30, y + 23, 20, 5, "black", 0.7)
  retro.rect(x + 31, y + 24, 18, 3, "steel")
  retro.rect(x + 31, y + 24, floor(18 * math.min(1, pw)), 3, pw >= 0.6 and "coral" or "sun")
  retro.text(pw >= 0.6 and "BULLET" or "TOUCH", x + 40, y + 14, { align = "center", c = "white", shadow = true })
  Pad.diamond("x", x + 140, y + 9, false, 0.45)
  retro.rect(x + 135, y + 20, 11, 4, "black", 0.6)
  retro.rect(x + 136, y + 21, 9, 2, "lime")
  Pad.diamond("b", x + 246, y + 8, false, 0.45)
  Pad.diamond("a", x + 196, y + 29, true)
  retro.text("OPEN", x + 150, y + 19, { c = "lime", shadow = true })
end

-- Catching: A in stride as the ring closes, Y to dive for one that is out of reach.
local function catchPic(x, y, w, h, t)
  turf(x, y, w, h)
  local me = us()
  local k = 1 - (t * 0.9) % 1
  ring(x + 72, y + 68, k < 0.2 and "white" or "lime", 10 + 26 * k, 4 + 10 * k, 0.9)
  ring(x + 72, y + 68, "sun", 10, 4, 0.8)
  S.sketch(x + 72, y + 68, "catch", 1, me)
  S.sketch(x + 98, y + 62, "run", -1, THEM, stride(t))
  ball(x + 62 + 8 * (1 - k), y + 18 + 16 * (1 - k), t, x + 72, y + 68)
  Pad.diamond("a", x + 72, y + 16, k < 0.2)
  retro.text("IN STRIDE", x + 8, y + 6, { c = "cream", shadow = true })

  retro.rect(x + 136, y, 1, h, "black", 0.35)
  ring(x + 232, y + 68, "sun", 10, 4, 0.8)
  S.sketch(x + 204, y + 70, "dive", 1, me)
  ball(x + 226, y + 50, t, x + 232, y + 68)
  Pad.diamond("y", x + 204, y + 34, true)
  retro.text("AT FULL STRETCH", x + 144, y + 6, { c = "cream", shadow = true })
end

local RUNNER = { a = { "STIFF ARM" }, b = { "SPIN", false }, x = { "JUKE" }, y = { "DIVE" } }
local TACKLER = { a = { "HIT" }, b = { "SWITCH" }, y = { "DIVE" } }
local PASSDEF = { a = { "CATCH" }, b = { "SWITCH" }, x = { "SWAT" }, y = { "DIVE" } }

-- Running: the man with the ball, the tacklers closing on him and the move pad in its corner.
local function runPic(x, y, w, h, t)
  turf(x, y, w, h)
  local me = us()
  S.sketch(x + 140, y + 46, "block", 1, me)
  S.sketch(x + 154, y + 46, "block", -1, THEM)
  ring(x + 178, y + 62, "sun", 12, 5, 0.9)
  S.sketch(x + 178, y + 62, "run", 1, me, stride(t))
  S.sketchBall(x + 184, y + 48)
  S.sketch(x + 226, y + 52, "run", -1, THEM, stride(t, 2))
  S.sketch(x + 238, y + 74, "run", -1, THEM, stride(t, 4))
  Pad.moves(x + 4, y + h - 35, RUNNER, "left")
  retro.text("THE MOVE PAD", x + 6, y + h - 46, { c = "sun", shadow = true })
end

-- Defence, before the snap: the call and the man to play.
local function callPic(x, y, w, h, t)
  turf(x, y, w, h)
  local me = us()
  retro.rect(x + 176, y, 1, h, "sky", 0.8)
  S.sketch(x + 170, y + 40, "stand", 1, me, 0, true)
  S.sketch(x + 184, y + 40, "stand", -1, THEM, 0, true)
  for i = 0, 2 do
    S.sketch(x + 170, y + 54 + i * 7, "set", 1, me, 0, true)
    S.sketch(x + 184, y + 54 + i * 7, "set", -1, THEM, 0, true)
  end
  S.sketch(x + 200, y + 61, "stand", -1, THEM, 0, true)
  S.sketch(x + 216, y + 61, "stand", -1, THEM, 0, true)
  S.sketch(x + 108, y + 50, "stand", 1, me, 0, true)
  S.sketch(x + 108, y + 74, "stand", 1, me, 0, true)
  ring(x + 146, y + 61, "lime", 8, 3.5)
  ring(x + 146, y + 61, "lime", 9, 4)
  S.sketch(x + 146, y + 61, "stand", 1, me, 0, true)
  local hy = floor(y + 33 + sin(t * 6) * 1.5)
  retro.color("black")
  lg.polygon("fill", x + 141, hy - 1, x + 151, hy - 1, x + 146, hy + 6)
  retro.color("lime")
  lg.polygon("fill", x + 143, hy, x + 149, hy, x + 146, hy + 4)

  skin.panel(x + 5, y + 5, 78, 68)
  local calls = { "BALANCED", "BLITZ", "RUN STOP", "DEEP" }
  local at = floor(t / 1.2) % 4 + 1
  for i, n in ipairs(calls) do
    if i == at then retro.rect(x + 7, y + i * 10, 74, 9, skin.colors[1]) end
    retro.text(n, x + 10, y + 1 + i * 10, { c = i == at and "white" or "silver" })
  end
  retro.text("YOU PLAY", x + 10, y + 53, { c = "silver" })
  retro.text("LINEBACKER", x + 10, y + 62, { c = "sun" })
end

-- Defence, after the snap: the player's man running down the ball.
local function manPic(x, y, w, h, t)
  turf(x, y, w, h)
  local me = us()
  S.sketch(x + 30, y + 50, "run", 1, me, stride(t, 3))
  S.sketch(x + 190, y + 40, "block", 1, me)
  S.sketch(x + 204, y + 40, "block", -1, THEM)
  mine(x + 74, y + 62, 33, t)
  S.sketch(x + 74, y + 62, "run", 1, me, stride(t))
  S.sketch(x + 118, y + 56, "run", -1, THEM, stride(t, 2))
  S.sketchBall(x + 112, y + 42)
  Pad.moves(x + w - 4, y + h - 35, TACKLER, "right")
end

-- Defence against a pass: the ball coming down between a receiver and the player's man.
local function airPic(x, y, w, h, t)
  turf(x, y, w, h)
  local me = us()
  local k = (t * 0.8) % 1
  ring(x + 88, y + 66, "sun", 10, 4, 0.8)
  S.sketch(x + 96, y + 64, "catch", -1, THEM)
  mine(x + 78, y + 70, 33, t)
  S.sketch(x + 78, y + 70, "catch", 1, me)
  ball(x + 150 - 62 * k, y + 8 + 22 * k, t, x + 88, y + 66)
  S.sketch(x + 30, y + 46, "run", 1, me, stride(t, 2))
  Pad.moves(x + w - 4, y + h - 35, PASSDEF, "right")
end

-- Kicking: the aim, the wind and the meter.
local function kickPic(x, y, w, h, t)
  turf(x, y, w, h)
  local me = us()
  -- The goal, seen from the side of the field.
  retro.rect(x + 238, y + 30, 2, 34, "sun")
  retro.rect(x + 231, y + 30, 16, 2, "sun")
  retro.rect(x + 231, y + 8, 2, 23, "sun")
  retro.rect(x + 245, y + 4, 2, 27, "sun")
  for i = 1, 11 do
    local s = i / 12
    retro.rect(x + 74 + 162 * s, y + 58 - 40 * s - 60 * s * (1 - s), 2, 2, "white", 0.8)
  end
  S.sketch(x + 46, y + 64, "stand", 1, me, 0, true)
  S.sketch(x + 66, y + 66, "set", -1, me, 0, true)
  S.sketchBall(x + 72, y + 60)
  retro.text("WIND 9", x + 8, y + 6, { c = "white", shadow = true })
  retro.rect(x + 50, y + 9, 16, 2, "sky")
  retro.color("sky")
  lg.polygon("fill", x + 66, y + 6, x + 72, y + 10, x + 66, y + 14)
  -- The meter: the marker swings, and the strike is good in the green.
  local mx = x + 96
  retro.rect(mx - 1, y + 68, 102, 7, "black", 0.7)
  retro.rect(mx, y + 69, 100, 5, "steel")
  retro.rect(mx + 62, y + 69, 16, 5, "green")
  retro.rect(mx + floor(50 + 48 * sin(t * 3)), y + 67, 2, 9, "white")
end

return {
  {
    title = "THE BUTTONS",
    pic = padPic,
    rows = {
      { "A", "Hands: hike, catch, stiff arm, hit." },
      { "B", "Turn: spin, or switch defender." },
      { "X", "Quick: juke, or swat a pass." },
      { "Y", "Dive, every time, on both sides." },
      { "R2", "Sprint, whoever you are moving." },
      { { "L2", "R" }, "Lob a pass. Get rid of it." },
    },
  },
  {
    title = "THE HUDDLE",
    pic = huddlePic,
    rows = {
      { "D-PAD", "Pick a play. Left and right turn the page: run, pass, special." },
      { "A", "Call it, then A again to hike." },
      { "B", "Back to the huddle." },
      { "Y", "Show or hide the routes." },
      { "SEL", "Timeout, while the clock runs." },
    },
  },
  {
    title = "PASSING",
    pic = passPic,
    rows = {
      { "HOLD", "His button winds up the throw. Longer is harder and flatter." },
      { "D-PAD", "Leads him while you hold." },
      { "L2", "Hold it as well for a lob." },
      { "R", "While you hold: pump fake. If not: throw it away." },
      { "R2", "Sprint. Cross the line to run." },
    },
  },
  {
    title = "CATCHING",
    pic = catchPic,
    rows = {
      { "A", "As the ring turns white: caught in stride, and he runs on." },
      { "Y", "Dive for a ball out of reach. He is down where he lands." },
      { nil, "A press too early hurts a little. No press is an ordinary catch." },
    },
  },
  {
    title = "RUNNING",
    pic = runPic,
    rows = {
      { "A", "Stiff arm the man in front." },
      { "B", "Spin off a man at your side." },
      { "X", "Juke. Up or down picks the side." },
      { "Y", "Dive for the last yard." },
      { "R2", "Sprint while the green bar lasts." },
      { nil, "A dim button is resting." },
    },
  },
  {
    title = "DEFENCE: THE CALL",
    pic = callPic,
    rows = {
      { "D-PAD", "Balanced, blitz, run stop or deep." },
      { "L/R", "The man you play: linebacker, safety, corner, rusher or nobody." },
      { "A", "Snap the ball." },
      { "X", "Simulate the rest of the drive." },
      { nil, "Settings says whether you start each play with a man." },
    },
  },
  {
    title = "DEFENCE: YOUR MAN",
    pic = manPic,
    rows = {
      { "D-PAD", "He does his job until you move him." },
      { "A", "Hit the runner, or press it fast to fight off a block." },
      { "B", "Switch to the man nearest the ball." },
      { "Y", "Dive at the runner. Miss and you are down." },
      { "R2", "Sprint." },
    },
  },
  {
    title = "DEFENCE: THE PASS",
    pic = airPic,
    rows = {
      { "A", "Go up and catch it. Miss and your man is beaten." },
      { "X", "Swat it down: the safe play." },
      { "Y", "Dive at a ball out of reach." },
      { "B", "Switch to the man nearest the ball." },
      { nil, "Pick it off and you run it back yourself." },
    },
  },
  {
    title = "KICKING",
    pic = kickPic,
    rows = {
      { "D-PAD", "Aim. The arrow is the wind and the dots are a clean kick." },
      { "A", "Three presses: start the meter, set the power, strike in the green." },
      { nil, "You run back their kickoffs and punts like any other run." },
    },
  },
  {
    title = "THE BIG GAME",
    text = {
      "The bar under the clock is momentum. Big plays push it your way and turnovers push it back. A side on a roll throws straighter and tackles surer.",
      "Two big plays in a row and a man is redlining: a ring of fire under him and a step quicker for a few snaps. Theirs can too, so cover him.",
      "Away from home with the crowd against you, the play art flickers before the snap and your line jumps early.",
      "Every ground has its way: thin air, wind, mud, frost, heat, noise. The game-day screen says which.",
      "Each club has an old enemy, and a trophy the winner takes home.",
    },
  },
  {
    title = "THE CLUB",
    text = {
      "Take over a club or found your own, with its name, emblem and kit. You run it between games and play its matches.",
      "The careers screen also has Great Moments, famous finishes to play for medals; Exhibition, one game between any two clubs; and the Practice Field.",
      "Every club is known for something: a ground game, the deep ball, a pass rush, ball hawks. Scouting says what, and how to play against it.",
      "Fourth down: the Special page of the huddle has the punt and the field goal.",
      "Big plays are replayed, and Y on a result shows it again.",
      "Settings, in the office, turns the move pad, the defender and the passing help on or off.",
    },
  },
}
