-- The league: two conferences of four divisions of four. A team's id is its place in this list and never changes.
-- jersey and helmet are palette names; the sprite's grey layers are multiplied by them. market is 1 (small) to 5.
local CONFS = { "PACIFIC", "ATLANTIC" }
local DIVS = { "WEST", "NORTH", "SOUTH", "CENTRAL", "NORTH", "EAST", "SOUTH", "CENTRAL" }
local list = {
  { "PDX", "PORTLAND", "BURNOUTS", "wine", "sun", 3, "ROSE CITY DRAGWAY" },
  { "SEA", "SEATTLE", "SQUALLS", "teal", "silver", 4, "SOUND PIER FIELD" },
  { "SDG", "SAN DIEGO", "SWELLS", "sky", "cream", 3, "BREAKWATER PARK" },
  { "LAX", "LOS ANGELES", "MARQUEE", "purple", "gold", 5, "BOULEVARD BOWL" },

  { "DEN", "DENVER", "PROSPECTORS", "brown", "gold", 4, "MILE MARK STADIUM" },
  { "SLC", "SALT LAKE", "STAMPEDE", "red", "white", 2, "WASATCH GROUNDS" },
  { "BOI", "BOISE", "BIGHORNS", "blue", "coral", 1, "SAWTOOTH FIELD" },
  { "LVG", "LAS VEGAS", "JACKPOTS", "black", "red", 3, "NEON STRIP DOME" },

  { "ARI", "ARIZONA", "SCORPIONS", "coral", "night", 4, "SONORA PIT" },
  { "DAL", "DALLAS", "WRANGLERS", "navy", "silver", 5, "LONE STAR YARD" },
  { "HOU", "HOUSTON", "GUSHERS", "steel", "coral", 5, "DERRICK FIELD" },
  { "ABQ", "ALBUQUERQUE", "DUSTERS", "gold", "teal", 1, "MESA BOWL" },

  { "KCP", "KANSAS CITY", "PITMASTERS", "red", "gold", 3, "SMOKEHOUSE STADIUM" },
  { "OKL", "OKLAHOMA", "TWISTERS", "slate", "sun", 2, "PLAINS WIND PARK" },
  { "OMA", "OMAHA", "PLAINSMEN", "green", "cream", 1, "STOCKYARD FIELD" },
  { "MIN", "MINNESOTA", "LUMBERJACKS", "plum", "white", 3, "NORTH WOODS DOME" },

  { "DET", "DETROIT", "MOTORS", "navy", "silver", 4, "ASSEMBLY LINE FIELD" },
  { "CHI", "CHICAGO", "FOUNDRY", "night", "coral", 5, "LAKESHORE WORKS" },
  { "CLE", "CLEVELAND", "FORGE", "bark", "coral", 3, "IRON LAKE STADIUM" },
  { "MKE", "MILWAUKEE", "MALLETS", "green", "gold", 2, "COOPERAGE PARK" },

  { "NYS", "NEW YORK", "SKYLINE", "blue", "white", 5, "FIVE BOROUGH FIELD" },
  { "BOS", "BOSTON", "LANTERNS", "wine", "cream", 4, "OLD HARBOR YARD" },
  { "PHI", "PHILADELPHIA", "KEYSTONES", "teal", "white", 4, "BELL TOWER FIELD" },
  { "PIT", "PITTSBURGH", "SMELTERS", "black", "gold", 3, "THREE FORKS STADIUM" },

  { "CAR", "CAROLINA", "COPPERHEADS", "brown", "sun", 3, "PIEDMONT PARK" },
  { "ATL", "ATLANTA", "HEATWAVE", "red", "night", 4, "PEACHTREE BOWL" },
  { "MIA", "MIAMI", "TIDES", "sky", "coral", 4, "BISCAYNE FIELD" },
  { "NSH", "NASHVILLE", "STRINGS", "plum", "sun", 2, "BROADWAY YARD" },

  { "IND", "INDIANAPOLIS", "THROTTLE", "blue", "gold", 2, "BRICKYARD FIELD" },
  { "STL", "ST. LOUIS", "RIVERBOATS", "navy", "red", 3, "GATEWAY LANDING" },
  { "MEM", "MEMPHIS", "BLUESMEN", "sky", "night", 2, "DELTA STAGE" },
  { "NOL", "NEW ORLEANS", "KREWE", "purple", "green", 2, "CRESCENT DOME" },
}
local T = { confs = CONFS, divs = DIVS }
for i, t in ipairs(list) do
  local div = math.floor((i - 1) / 4) + 1
  T[i] = {
    id = i, abbr = t[1], city = t[2], name = t[3], jersey = t[4], helmet = t[5], market = t[6], stadium = t[7],
    div = div, conf = div <= 4 and 1 or 2,
  }
end
function T.divName(div)
  return CONFS[div <= 4 and 1 or 2] .. " " .. DIVS[div]
end
return T
