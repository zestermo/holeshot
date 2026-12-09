-- Great Moments: a ladder of short situations to play for medals, outside every career.
--
-- Each one: id (its key in the save), name, text (the situation), me and opp (club abbreviations), home (the
-- coach's club is at home), level (1 ROOKIE .. 4 LEGEND), weather and night for the day, set (where the match
-- starts: q, clock in seconds, the score as me and opp, ball "me" or "opp", yl the ball's yards from the goal
-- line of the side that has it, down, togo, to the coach's timeouts), drive (true: it ends when that possession
-- does; otherwise at the final whistle), and the three medals: bronze is always the goal itself, silver and
-- gold are { what it asks, test(r) } on top of it. r is the match's result: me, opp, clock (seconds left at the
-- end), toMe (timeouts kept), mine and theirs (plays, yds, pyd, ryd, fd, to).
-- A moment is open when the one before it has any medal; the first three are open from the start.
local Mm = {}

local function won(r)
  return r.me > r.opp
end

Mm.LIST = {
  { id = "goal", name = "FIRST AND GOAL", me = "PDX", opp = "SEA", home = true, level = 1,
    text = "Down four with half a minute left, and the ball on their eight. Four tries to punch it in.",
    set = { q = 4, clock = 30, me = 17, opp = 21, ball = "me", yl = 92, down = 1, togo = 8, to = 1 }, drive = true,
    goal = "Score the touchdown.",
    silver = { "With ten seconds or more to spare.", function(r) return r.clock >= 10 end },
    gold = { "In two plays or fewer.", function(r) return (r.mine.plays or 0) <= 2 end } },
  { id = "wall", name = "THE WALL", me = "CHI", opp = "DET", home = true, level = 1, defend = true,
    text = "You lead by four. They have first and goal on your five and twenty-five seconds. Keep them out.",
    set = { q = 4, clock = 25, me = 20, opp = 16, ball = "opp", yl = 95, down = 1, togo = 5, to = 0 }, drive = true,
    goal = "Do not let them score.",
    silver = { "Give up two yards or fewer.", function(r) return (r.theirs.pyd or 0) + (r.theirs.ryd or 0) <= 2 end },
    gold = { "Take the ball off them.", function(r) return (r.theirs.to or 0) >= 1 end } },
  { id = "photo", name = "PHOTO FINISH", me = "DEN", opp = "SLC", home = true, level = 1,
    text = "Down two at midfield with twenty-four seconds and one timeout. A field goal wins it, and up here they carry.",
    set = { q = 4, clock = 24, me = 22, opp = 24, ball = "me", yl = 50, down = 2, togo = 10, to = 1 }, drive = true,
    goal = "Take the lead.",
    silver = { "Without spending the timeout.", function(r) return r.toMe >= 1 end },
    gold = { "With a touchdown.", function(r) return r.me - r.opp >= 4 end } },
  { id = "holeshot", name = "HOLESHOT", me = "IND", opp = "STL", home = false, level = 2,
    text = "The race is won at the start. First drive of the game, from your own twenty-five: come away with points.",
    set = { q = 1, clock = 120, me = 0, opp = 0, ball = "me", yl = 25, down = 1, togo = 10, to = 3 }, drive = true,
    goal = "Score on the opening drive.",
    silver = { "With a touchdown.", function(r) return r.me >= 6 end },
    gold = { "In six plays or fewer.", function(r) return (r.mine.plays or 0) <= 6 end } },
  { id = "burnout", name = "BURN THE CLOCK", me = "BOI", opp = "LVG", home = true, level = 2,
    text = "Three points up, a minute and a half left, the ball on your own thirty. Keep it and the game is yours.",
    set = { q = 4, clock = 90, me = 24, opp = 21, ball = "me", yl = 30, down = 1, togo = 10, to = 2 },
    goal = "Win the game.",
    silver = { "Never give them the ball back.", function(r) return (r.theirs.plays or 0) == 0 end },
    gold = { "And do it all on the ground.", function(r) return (r.mine.pyd or 0) == 0 end } },
  { id = "ninety", name = "NINETY-FIVE YARDS", me = "LAX", opp = "SDG", home = false, level = 2,
    text = "Down four, one fifty on the clock, two timeouts, and the ball on your own five. The whole field is in front of you.",
    set = { q = 4, clock = 110, me = 20, opp = 24, ball = "me", yl = 5, down = 1, togo = 10, to = 2 }, drive = true,
    goal = "Score the touchdown.",
    silver = { "With fifteen seconds or more to spare.", function(r) return r.clock >= 15 end },
    gold = { "And a timeout still in your pocket.", function(r) return r.toMe >= 1 end } },
  { id = "bomb", name = "NOTHING OVER THE TOP", me = "BOS", opp = "NYS", home = true, level = 2, defend = true,
    text = "Three up with forty-five seconds left. They are at midfield, and nobody throws it deeper than they do.",
    set = { q = 4, clock = 45, me = 27, opp = 24, ball = "opp", yl = 50, down = 1, togo = 10, to = 0 }, drive = true,
    goal = "Do not let them score.",
    silver = { "Give up one first down at most.", function(r) return (r.theirs.fd or 0) <= 1 end },
    gold = { "Take the ball off them.", function(r) return (r.theirs.to or 0) >= 1 end } },
  { id = "gasp", name = "LAST GASP", me = "ATL", opp = "CAR", home = false, level = 3,
    text = "Down five. Twelve seconds, one timeout, and forty-eight yards to go. Somebody has to get behind them.",
    set = { q = 4, clock = 12, me = 19, opp = 24, ball = "me", yl = 52, down = 1, togo = 10, to = 1 }, drive = true,
    goal = "Score the touchdown.",
    silver = { "Without spending the timeout.", function(r) return r.toMe >= 1 end },
    gold = { "In one play.", function(r) return (r.mine.plays or 0) <= 1 end } },
  { id = "snow", name = "SNOW BOWL", me = "MKE", opp = "CLE", home = true, level = 3, weather = "snow",
    text = "Down two in the snow with two minutes left, from your own thirty-five. A frozen ball does not kick far.",
    set = { q = 4, clock = 120, me = 11, opp = 13, ball = "me", yl = 35, down = 1, togo = 10, to = 2 }, drive = true,
    goal = "Take the lead.",
    silver = { "With a touchdown.", function(r) return r.me - r.opp >= 4 end },
    gold = { "And both timeouts kept.", function(r) return r.toMe >= 2 end } },
  { id = "door", name = "SHUT THE DOOR", me = "PIT", opp = "PHI", home = false, level = 3, defend = true,
    text = "Three up on the road. They have a minute and a half and eighty yards to go, and the crowd behind them.",
    set = { q = 4, clock = 90, me = 23, opp = 20, ball = "opp", yl = 20, down = 1, togo = 10, to = 0 }, drive = true,
    goal = "Do not let them score.",
    silver = { "Give up thirty yards or fewer.", function(r) return (r.theirs.pyd or 0) + (r.theirs.ryd or 0) <= 30 end },
    gold = { "Take the ball off them.", function(r) return (r.theirs.to or 0) >= 1 end } },
  { id = "nine", name = "DOWN NINE", me = "KCP", opp = "OMA", home = true, level = 3,
    text = "Nine points down with three minutes and all your timeouts. Score, get it back, and score again.",
    set = { q = 4, clock = 180, me = 15, opp = 24, ball = "me", yl = 30, down = 1, togo = 10, to = 3 },
    goal = "Win the game.",
    silver = { "Without a turnover.", function(r) return (r.mine.to or 0) == 0 end },
    gold = { "By five points or more.", function(r) return r.me - r.opp >= 5 end } },
  { id = "final", name = "THE GRAND FINAL", me = "PDX", opp = "NYS", home = false, level = 4, night = true,
    text = "The Grand Final, under the lights. Down six, seventy-five seconds, one timeout, your own twenty. This is the one they will remember.",
    set = { q = 4, clock = 75, me = 20, opp = 26, ball = "me", yl = 20, down = 1, togo = 10, to = 1 }, drive = true,
    goal = "Score the touchdown.",
    silver = { "With ten seconds or more to spare.", function(r) return r.clock >= 10 end },
    gold = { "And the timeout still in your pocket.", function(r) return r.toMe >= 1 end } },
}

Mm.MEDALS = { "BRONZE", "SILVER", "GOLD" }

-- The medal a result earns: 0 none, 1 bronze, 2 silver, 3 gold. Gold needs silver, silver needs the goal.
function Mm.medal(mo, r)
  -- A stand is won by keeping them off the board, field goals included; everything else by being ahead.
  local ok
  if mo.defend and mo.drive then ok = r.opp == mo.set.opp else ok = won(r) end
  if not ok then return 0 end
  if not mo.silver[2](r) then return 1 end
  if not mo.gold[2](r) then return 2 end
  return 3
end

-- Whether moment i is open, given best (medals by id).
function Mm.open(i, best)
  return i <= 3 or (best[Mm.LIST[i - 1].id] or 0) > 0
end

return Mm
