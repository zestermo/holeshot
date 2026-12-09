-- The league: two conferences of four divisions of four. A team's id is its place in this list and never changes.
-- jersey and helmet are palette names; the sprite's grey layers are multiplied by them. market is 1 (small) to 5.
local CONFS = { "PACIFIC", "ATLANTIC" }
local DIVS = { "WEST", "NORTH", "SOUTH", "CENTRAL", "NORTH", "EAST", "SOUTH", "CENTRAL" }
local list = {
  { "PDX", "PORTLAND", "BURNOUTS", "wine", "sun", 3, "ROSE CITY DRAGWAY" },
  { "SEA", "SEATTLE", "SQUALLS", "teal", "silver", 4, "SOUND PIER FIELD" },
  { "SDG", "SAN DIEGO", "STINGRAYS", "sky", "cream", 3, "BREAKWATER PARK" },
  { "LAX", "LOS ANGELES", "IMPALAS", "purple", "gold", 5, "BOULEVARD BOWL" },

  { "DEN", "DENVER", "COUGARS", "brown", "gold", 4, "MILE MARK STADIUM" },
  { "SLC", "SALT LAKE", "STAMPEDE", "red", "white", 2, "WASATCH GROUNDS" },
  { "BOI", "BOISE", "BIGHORNS", "blue", "coral", 1, "SAWTOOTH FIELD" },
  { "LVG", "LAS VEGAS", "JACKPOTS", "black", "red", 3, "NEON STRIP DOME" },

  { "ARI", "ARIZONA", "SCORPIONS", "coral", "night", 4, "SONORA PIT" },
  { "DAL", "DALLAS", "WRANGLERS", "navy", "silver", 5, "LONE STAR YARD" },
  { "HOU", "HOUSTON", "GUSHERS", "steel", "coral", 5, "DERRICK FIELD" },
  { "ABQ", "ALBUQUERQUE", "ROADRUNNERS", "gold", "teal", 1, "MESA BOWL" },

  { "KCP", "KANSAS CITY", "PITMASTERS", "red", "gold", 3, "SMOKEHOUSE STADIUM" },
  { "OKL", "OKLAHOMA", "TWISTERS", "slate", "sun", 2, "PLAINS WIND PARK" },
  { "OMA", "OMAHA", "BISON", "green", "cream", 1, "STOCKYARD FIELD" },
  { "MIN", "MINNESOTA", "LUMBERJACKS", "plum", "white", 3, "NORTH WOODS DOME" },

  { "DET", "DETROIT", "MOTORS", "navy", "silver", 4, "ASSEMBLY LINE FIELD" },
  { "CHI", "CHICAGO", "FOUNDRY", "night", "coral", 5, "LAKESHORE WORKS" },
  { "CLE", "CLEVELAND", "WOLVES", "bark", "coral", 3, "IRON LAKE STADIUM" },
  { "MKE", "MILWAUKEE", "MALLETS", "green", "gold", 2, "COOPERAGE PARK" },

  { "NYS", "NEW YORK", "SKYLINE", "blue", "white", 5, "FIVE BOROUGH FIELD" },
  { "BOS", "BOSTON", "LANTERNS", "wine", "cream", 4, "OLD HARBOR YARD" },
  { "PHI", "PHILADELPHIA", "KEYSTONES", "teal", "white", 4, "BELL TOWER FIELD" },
  { "PIT", "PITTSBURGH", "SMELTERS", "black", "gold", 3, "THREE FORKS STADIUM" },

  { "CAR", "CAROLINA", "COPPERHEADS", "brown", "sun", 3, "PIEDMONT PARK" },
  { "ATL", "ATLANTA", "FIREBIRDS", "red", "night", 4, "PEACHTREE BOWL" },
  { "MIA", "MIAMI", "BARRACUDAS", "sky", "coral", 4, "BISCAYNE FIELD" },
  { "NSH", "NASHVILLE", "MOCKINGBIRDS", "plum", "sun", 2, "BROADWAY YARD" },

  { "IND", "INDIANAPOLIS", "THROTTLE", "blue", "gold", 2, "BRICKYARD FIELD" },
  { "STL", "ST. LOUIS", "RIVERBOATS", "navy", "red", 3, "GATEWAY LANDING" },
  { "MEM", "MEMPHIS", "CATFISH", "sky", "night", 2, "DELTA STAGE" },
  { "NOL", "NEW ORLEANS", "KREWE", "purple", "green", 2, "CRESCENT DOME" },
}
local T = { confs = CONFS, divs = DIVS }
for i, t in ipairs(list) do
  local div = math.floor((i - 1) / 4) + 1
  T[i] = {
    id = i, abbr = t[1], city = t[2], name = t[3], jersey = t[4], helmet = t[5], market = t[6], stadium = t[7],
    div = div, conf = div <= 4 and 1 or 2, logo = i,
  }
end

-- What each club is known for: how it likes to move the ball and how it likes to stop it. A club's identity
-- shapes the squad a new league gives it (L.new), what its coach calls on the field and in simulated games, and
-- who it drafts. tip is what the scouts tell a coach who has to play against it; plays are the ones its coach
-- leans on, by name.
T.OFF = {
  ground = { name = "GROUND GAME", note = "Runs first, behind a heavy line.", pass = -0.13,
    tip = "THEY WANT TO RUN. CALL RUN STOP ON EARLY DOWNS AND MAKE THEM THROW." },
  deep = { name = "DEEP BALL", note = "A big arm and fast receivers.", pass = 0.05,
    tip = "THEY THROW LONG. THE DEEP CALL KEEPS IT IN FRONT OF YOU.",
    plays = { "FOUR VERTS", "PLAY ACTION", "DEEP SHOT", "POST AND DIG", "HB WHEEL", "HITCH AND GO", "TWIN POSTS", "DAGGER", "SAIL", "SWITCH", "SEAM READ" } },
  quick = { name = "QUICK PASS", note = "Short throws, on time.", pass = 0.08,
    tip = "THE BALL IS OUT FAST, SO A BLITZ SELDOM GETS THERE. COVER AND TACKLE.",
    plays = { "SLANTS", "STICK", "MESH", "SCREEN", "HB SWING", "ALL HITCH", "SPACING", "TEXAS", "BUBBLE", "SNAG", "SHALLOW", "PIVOT", "TUNNEL SCREEN", "POP PASS" } },
  mobile = { name = "RUNNING PASSER", note = "A quarterback who runs when the pocket breaks.", pass = -0.03,
    tip = "THEIR QUARTERBACK RUNS WHEN HE IS CHASED. PLAY A LINEBACKER AND STAY IN FRONT OF HIM.",
    plays = { "KEEPER SWEEP", "QB DRAW", "BOOTLEG", "PISTOL DIVE", "ZONE WEAK", "PISTOL CROSS", "POP PASS" } },
  balanced = { name = "BALANCED", note = "Nothing they lean on.", pass = 0 },
}
T.DEF = {
  rush = { name = "PASS RUSH", note = "They come after the passer.",
    tip = "THEY BLITZ MORE THAN ANYBODY. THROW QUICKLY, OR RUN A DRAW AT THEM." },
  hawks = { name = "BALL HAWKS", note = "A secondary that takes the ball away.",
    tip = "THEIR SECONDARY SITS ON LONG THROWS. RUN, AND THROW SHORT." },
  wall = { name = "RUN WALL", note = "Nothing up the middle.",
    tip = "THEY CROWD THE LINE TO STOP THE RUN. THROW OVER THEM." },
  balanced = { name = "BALANCED", note = "Nothing they lean on." },
}
local IDENTITY = {
  PDX = { "deep", "rush" }, SEA = { "quick", "hawks" }, SDG = { "deep", "hawks" }, LAX = { "mobile", "balanced" },
  DEN = { "ground", "rush" }, SLC = { "ground", "wall" }, BOI = { "ground", "wall" }, LVG = { "deep", "balanced" },
  ARI = { "quick", "rush" }, DAL = { "balanced", "wall" }, HOU = { "deep", "balanced" }, ABQ = { "mobile", "hawks" },
  KCP = { "balanced", "rush" }, OKL = { "mobile", "rush" }, OMA = { "ground", "wall" }, MIN = { "ground", "balanced" },
  DET = { "quick", "wall" }, CHI = { "ground", "wall" }, CLE = { "balanced", "rush" }, MKE = { "ground", "balanced" },
  NYS = { "deep", "hawks" }, BOS = { "quick", "hawks" }, PHI = { "balanced", "wall" }, PIT = { "balanced", "rush" },
  CAR = { "quick", "rush" }, ATL = { "deep", "balanced" }, MIA = { "mobile", "hawks" }, NSH = { "quick", "balanced" },
  IND = { "deep", "rush" }, STL = { "balanced", "hawks" }, MEM = { "quick", "hawks" }, NOL = { "mobile", "balanced" },
}
for i = 1, #list do
  local id = IDENTITY[T[i].abbr]
  T[i].off, T[i].def = id[1], id[2]
end

-- What each ground is like to play at. The match and the kicking screens read the trait from the day's scene.
T.GROUND = {
  altitude = { name = "THIN AIR", note = "Long kicks. Visitors tire late." },
  wind = { name = "WIND TUNNEL", note = "It always blows here." },
  dome = { name = "UNDER A ROOF", note = "No weather, and the noise stays in." },
  mud = { name = "HEAVY PITCH", note = "Rain turns the middle to mud." },
  frost = { name = "FROZEN FIELD", note = "Early snow, and kicks fall short." },
  heat = { name = "FURNACE", note = "Visitors wilt late on." },
  loud = { name = "WALL OF NOISE", note = "The crowd rattles visitors early." },
  fast = { name = "FAST TRACK", note = "Dry days make everybody quicker." },
}
local GROUNDS = {
  PDX = "mud", SEA = "loud", SDG = "fast", LAX = "fast", DEN = "altitude", SLC = "altitude", BOI = "frost", LVG = "dome",
  ARI = "heat", DAL = "fast", HOU = "heat", ABQ = "altitude", KCP = "loud", OKL = "wind", OMA = "mud", MIN = "dome",
  DET = "fast", CHI = "wind", CLE = "frost", MKE = "frost", NYS = "wind", BOS = "mud", PHI = "loud", PIT = "mud",
  CAR = "fast", ATL = "heat", MIA = "heat", NSH = "loud", IND = "fast", STL = "mud", MEM = "heat", NOL = "dome",
}

-- Each club has one old enemy in its own division, and the two play for a trophy that the winner takes home.
-- The number is the trophy's place on the honours sheet.
T.TROPHIES = {
  { "PDX", "SEA", "THE CHROME PISTON" }, { "SDG", "LAX", "THE PACIFIC CUP" }, { "DEN", "SLC", "THE SUMMIT SHIELD" },
  { "BOI", "LVG", "THE LUCKY HORSESHOE" }, { "ARI", "ABQ", "THE DESERT STAR" }, { "DAL", "HOU", "THE BRANDING IRON" },
  { "KCP", "OMA", "THE PRAIRIE BELL" }, { "OKL", "MIN", "THE WEATHER VANE" }, { "DET", "CHI", "THE STEEL CRANKSHAFT" },
  { "CLE", "MKE", "THE OAK CASK" }, { "NYS", "BOS", "THE HARBOR LANTERN" }, { "PHI", "PIT", "THE KEYSTONE" },
  { "CAR", "ATL", "THE DOGWOOD CUP" }, { "MIA", "NSH", "THE SILVER GUITAR" }, { "IND", "STL", "THE STARTING LIGHTS" },
  { "MEM", "NOL", "THE BRASS TRUMPET" },
}
do
  local by = {}
  for i = 1, #list do
    by[T[i].abbr] = i
    T[i].ground = GROUNDS[T[i].abbr]
  end
  for k, r in ipairs(T.TROPHIES) do
    local a, b = by[r[1]], by[r[2]]
    r.a, r.b, r.name = a, b, r[3]
    T[a].rival, T[b].rival, T[a].trophy, T[b].trophy = b, a, k, k
  end
end

-- The trophy two clubs play for, as its place in T.TROPHIES, or nil when they are not old enemies.
function T.trophyFor(a, b)
  return T[a].rival == b and T[a].trophy or nil
end

-- A club's identity in a few words, as "GROUND GAME, RUN WALL".
function T.identity(tid)
  local t = T[tid]
  return T.OFF[t.off].name .. ", " .. T.DEF[t.def].name
end

-- Names a coach can give a club he founds, besides the one the city's club has, the names that go with the spare
-- emblems and one he types himself.
T.SPARE = { "HOLESHOTS", "REDLINES", "GEARHEADS", "FUELERS", "SLIPSTREAM", "IRONSIDES", "NIGHT SHIFT", "LOWRIDERS" }

-- Puts every club back as the list above has it, then, for a career whose coach founded his own club, dresses
-- the club in his city (club.tid): his name for it, his emblem (club.logo: another club's id, which then wears
-- what his city's club gave up so all 32 stay different, or one of the spare emblems), his kit from the kit room
-- (club.kit: jersey, helmet, pants, trim, design, ajersey, apants) and his name for the ground (club.ground).
-- logo is the id of the emblem a club is drawn with; pants, trim, design and away are nil for a club that wears
-- the plain kit.
function T.custom(club)
  for i, t in ipairs(list) do
    local c = T[i]
    c.name, c.jersey, c.helmet, c.logo, c.stadium = t[3], t[4], t[5], i, t[7]
    c.pants, c.trim, c.design, c.away = nil, nil, nil, nil
  end
  if not club or not T[club.tid] then return end
  local mine = T[club.tid]
  if club.name then mine.name = club.name end
  local other = T[club.logo or 0]
  if other and other ~= mine then
    mine.jersey, mine.helmet, mine.logo, other.jersey, other.helmet, other.logo = other.jersey, other.helmet, other.id, mine.jersey, mine.helmet, mine.id
  elseif club.logo then
    mine.logo = club.logo
  end
  local k = club.kit
  if k then
    mine.jersey, mine.helmet, mine.pants, mine.trim = k.jersey or mine.jersey, k.helmet or mine.helmet, k.pants, k.trim
    mine.design = k.design ~= "plain" and k.design or nil
    mine.away = { jersey = k.ajersey or "white", pants = k.apants }
  end
  if club.ground then mine.stadium = club.ground end
end
function T.divName(div)
  return CONFS[div <= 4 and 1 or 2] .. " " .. DIVS[div]
end
return T
