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
