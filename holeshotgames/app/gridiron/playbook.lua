-- The playbook: sixty plays in seven formations.
-- Every play has five skill slots beside the five linemen and the quarterback.
-- dx is yards from the line of scrimmage (negative is behind it); dy is yards from the ball (negative is the far side).
-- role: "route" (eligible, gets a throw button in slot order), "block", "carry" (takes the handoff) or "lead".
-- Waypoints are { forward, outward } offsets from the slot's own start; outward is away from the ball, so the
-- same route works on either side. after = "go" keeps running along the last leg, "sit" settles at the last point.
-- A play may also carry: handoff = { slot, t, mesh } (runs), keeper (the quarterback runs; true or a path of
-- { dx, dy } spots; read is how long the defence takes to see it is a run), drop = { dx, dy } (where a
-- quarterback under centre sets up to throw), fake (linebackers bite).
local MID = 53.33 / 2

local X = { pos = "WR", dx = -0.5, dy = -19 }
local Z = { pos = "WR", dx = -1.2, dy = 19 }
local SLOT_FAR = { pos = "WR", dx = -1.2, dy = -10 }
local SLOT_NEAR = { pos = "WR", dx = -1.2, dy = 10 }
local TE_FAR = { pos = "TE", dx = -0.7, dy = -4.6 }
local TE_NEAR = { pos = "TE", dx = -0.7, dy = 4.6 }
local FLEX_FAR = { pos = "TE", dx = -1.2, dy = -6 }
local GUN_RB = { pos = "RB", dx = -4.8, dy = 2 }
local GUN_RB_FAR = { pos = "RB", dx = -4.8, dy = -2 }
local HB = { pos = "RB", dx = -6.5, dy = 0 }
local I_FB = { pos = "FB", dx = -4.5, dy = 0 }
local I_HB = { pos = "RB", dx = -7, dy = 0 }
local P_HB = { pos = "RB", dx = -6.8, dy = 0 }
-- Trips: three receivers bunched to the near side.
local T_MID = { pos = "WR", dx = -1.2, dy = 11.5 }
local T_IN = { pos = "WR", dx = -1.2, dy = 6 }
-- Goal line: one receiver split tight to the far side.
local G_WR = { pos = "WR", dx = -0.5, dy = -12 }
local G_FB = { pos = "FB", dx = -4, dy = 0 }

local GUN = { -4.5, 0 }
local CENTER = { -1.3, 0 }
local PISTOL = { -3.5, 0 }
local DROP3, DROP5 = { -4, 0 }, { -6, 0 }

local SIT = { after = "sit" }

local function slot(base, role, route, o)
  local s = { pos = base.pos, dx = base.dx, dy = base.dy, role = role, route = route }
  for k, v in pairs(o or {}) do s[k] = v end
  return s
end
local function rt(base, route, o)
  return slot(base, "route", route, o)
end
local function bl(base)
  return slot(base, "block")
end

-- Route shapes, written once.
local R = {
  slant = { { 1.5, 0 }, { 5.5, -7 } },
  quick = { { 5, 0 }, { 5.5, 7 } },
  out = { { 10, 0 }, { 10.5, 6 } },
  curl = { { 13, 0 }, { 11, -1.5 } },
  hitch = { { 6, 0 }, { 5, -0.5 } },
  go = { { 30, 0 } },
  seam = { { 10, 0 }, { 30, -2 } },
  post = { { 12, 0 }, { 22, -10 } },
  corner = { { 12, 0 }, { 20, 6 } },
  sail = { { 10, 0 }, { 17, 8 } },
  dig = { { 12, 0 }, { 13, -14 } },
  drag = { { 2, 0 }, { 5.5, -20 } },
  over = { { 4, 0 }, { 14, -22 } },
  flat = { { 2, 3 }, { 3, 9 } },
  stick = { { 5, 0 }, { 5.5, 3 } },
  sit6 = { { 6, 0 } },
  comeback = { { 15, 0 }, { 12.5, 4 } },
  fade = { { 3, 2 }, { 22, 4 } },
  swing = { { -1, 5 }, { 2, 9 } },
  wheel = { { 0, 5 }, { 3, 9 }, { 13, 10 } },
  angle = { { 2, 4 }, { 7, -3 } },
  check = { { 4, -3 } },
  pivot = { { 5, -3 }, { 5.5, 4 } },
  snag = { { 4, -4 }, { 5, -5 } },
  bubble = { { -1.5, 4 }, { -1, 7 } },
  tunnel = { { -1, -5 }, { -0.5, -8 } },
  stutter = { { 6, 0 }, { 5.5, 0 }, { 30, 0 } },
}

local plays = {
  ------------------------------------------------------------------ SHOTGUN
  {
    name = "SLANTS", form = "SHOTGUN", kind = "pass", qb = GUN, note = "Quick throws breaking inside.",
    slots = {
      rt(X, R.slant),
      rt(Z, R.slant),
      rt(SLOT_NEAR, R.slant),
      rt(TE_FAR, R.sit6, SIT),
      bl(GUN_RB),
    },
  },
  {
    name = "OUTS", form = "SHOTGUN", kind = "pass", qb = GUN, note = "Sideline throws that stop the clock.",
    slots = {
      rt(X, R.out, SIT),
      rt(Z, R.out, SIT),
      rt(SLOT_NEAR, R.quick, SIT),
      rt(TE_FAR, { { 8, 0 } }, SIT),
      rt(GUN_RB, R.swing, SIT),
    },
  },
  {
    name = "CURLS", form = "SHOTGUN", kind = "pass", qb = GUN, note = "Receivers stop and turn at twelve.",
    slots = {
      rt(X, R.curl, SIT),
      rt(Z, R.curl, SIT),
      rt(SLOT_NEAR, { { 2, 2 }, { 3, 6 } }, SIT),
      rt(TE_FAR, { { 7, 0 }, { 6, 0 } }, SIT),
      bl(GUN_RB),
    },
  },
  {
    name = "SCREEN", form = "SHOTGUN", kind = "pass", qb = GUN, note = "Dump it to the back behind blockers.",
    slots = {
      rt(GUN_RB_FAR, { { -0.5, 6 }, { 1, 11 } }, { after = "sit", delay = 0.2 }),
      rt(Z, { { 12, 0 }, { 20, -8 } }),
      rt(TE_NEAR, { { 8, 0 }, { 16, 0 } }),
      bl(X),
      bl(SLOT_FAR),
    },
  },
  {
    name = "MESH", form = "SHOTGUN", kind = "pass", qb = GUN, note = "Two crossers rub off each other.",
    slots = {
      rt(SLOT_FAR, { { 2, 0 }, { 5, -14 } }, SIT),
      rt(SLOT_NEAR, { { 2, 0 }, { 6.5, -14 } }, SIT),
      rt(X, R.corner),
      rt(Z, R.post),
      bl(GUN_RB),
    },
  },
  {
    name = "FOUR VERTS", form = "SHOTGUN", kind = "pass", qb = GUN, note = "Everybody deep. Lob it over the top.",
    slots = {
      rt(X, R.go),
      rt(Z, R.go),
      rt(SLOT_FAR, R.seam),
      rt(SLOT_NEAR, R.seam),
      rt(GUN_RB, R.swing, SIT),
    },
  },
  {
    name = "FLOOD", form = "SHOTGUN", kind = "pass", qb = GUN, note = "Three levels to the near side.",
    slots = {
      rt(Z, R.go),
      rt(SLOT_NEAR, { { 10, 0 }, { 12, 8 } }, SIT),
      rt(GUN_RB, { { 0, 6 }, { 2.5, 12 } }, SIT),
      rt(X, R.post),
      bl(TE_FAR),
    },
  },
  {
    name = "PLAY ACTION", form = "SHOTGUN", kind = "pass", qb = GUN, fake = true, note = "Fake the run, then throw deep.",
    slots = {
      rt(X, { { 14, 0 }, { 26, -12 } }),
      rt(Z, R.go),
      rt(SLOT_NEAR, { { 10, 0 }, { 11, -9 } }, SIT),
      rt(TE_FAR, { { 1, 0 }, { 4, 7 } }, { after = "sit", delay = 0.8 }),
      bl(GUN_RB),
    },
  },
  {
    name = "TEXAS", form = "SHOTGUN", kind = "pass", qb = GUN, note = "The back angles inside a clearing tight end.",
    slots = {
      rt(GUN_RB, R.angle),
      rt(TE_FAR, R.seam),
      rt(X, R.hitch, SIT),
      rt(Z, R.comeback, SIT),
      rt(SLOT_NEAR, R.quick, SIT),
    },
  },
  {
    name = "GUN DRAW", form = "SHOTGUN", kind = "run", qb = GUN, note = "Show pass, then hand it off late.",
    handoff = { slot = 5, t = 0.62, mesh = { -4.6, 1 } },
    slots = {
      rt(X, R.go),
      rt(Z, R.go),
      rt(SLOT_NEAR, R.quick, SIT),
      bl(TE_FAR),
      slot(GUN_RB, "carry", { { 0.6, -1.4 }, { 4.5, -2 }, { 11, -2 } }, { delay = 0.3 }),
    },
  },

  ------------------------------------------------------------------ SINGLEBACK
  {
    name = "INSIDE ZONE", form = "SINGLEBACK", kind = "run", qb = CENTER, note = "Straight ahead behind the guards.",
    handoff = { slot = 5, t = 0.5, mesh = { -3, 0.3 } },
    slots = {
      bl(X),
      bl(Z),
      bl(TE_NEAR),
      bl(TE_FAR),
      slot(HB, "carry", { { 3, 0.5 }, { 6.5, 1 }, { 12, 1.5 } }),
    },
  },
  {
    name = "STRETCH", form = "SINGLEBACK", kind = "run", qb = CENTER, note = "Race to the near sideline.",
    handoff = { slot = 5, t = 0.45, mesh = { -3.5, 2.5 } },
    slots = {
      bl(X),
      bl(Z),
      bl(TE_NEAR),
      bl(SLOT_NEAR),
      slot(HB, "carry", { { 1.5, 4 }, { 4.5, 9 }, { 8, 12 }, { 14, 13 } }),
    },
  },
  {
    name = "COUNTER", form = "SINGLEBACK", kind = "run", qb = CENTER, note = "One step near, then cut back far.",
    handoff = { slot = 5, t = 0.6, mesh = { -3.6, -0.5 } },
    slots = {
      bl(X),
      bl(Z),
      bl(TE_NEAR),
      bl(TE_FAR),
      slot(HB, "carry", { { 1, 1.4 }, { 4, -1 }, { 8, -3 }, { 14, -4 } }),
    },
  },
  {
    name = "TOSS SWEEP", form = "SINGLEBACK", kind = "run", qb = CENTER, note = "A quick pitch around the far end.",
    handoff = { slot = 5, t = 0.4, mesh = { -3, -2.2 } },
    slots = {
      bl(X),
      bl(SLOT_FAR),
      bl(TE_FAR),
      bl(Z),
      slot({ pos = "RB", dx = -6.5, dy = -0.01 }, "carry", { { 1.5, 4.5 }, { 4.5, 9.5 }, { 8, 12.5 }, { 14, 13.5 } }),
    },
  },
  {
    name = "STICK", form = "SINGLEBACK", kind = "pass", qb = CENTER, drop = DROP3, note = "Three steps and throw to the tight end.",
    slots = {
      rt(TE_NEAR, R.stick, SIT),
      rt(Z, R.out, SIT),
      rt(SLOT_NEAR, R.flat, SIT),
      rt(X, R.slant),
      bl(HB),
    },
  },
  {
    name = "TE CROSS", form = "SINGLEBACK", kind = "pass", qb = CENTER, drop = DROP5, note = "The tight end crosses under a deep post.",
    slots = {
      rt(TE_NEAR, R.over),
      rt(X, R.post),
      rt(Z, R.curl, SIT),
      bl(HB),
      bl(TE_FAR),
    },
  },
  {
    name = "BOOTLEG", form = "SINGLEBACK", kind = "pass", qb = CENTER, drop = { -6, 7 }, fake = true,
    note = "Fake the stretch and roll out near.",
    slots = {
      rt(TE_NEAR, { { 2, 2 }, { 4, 9 } }, { after = "sit", delay = 0.5 }),
      rt(Z, R.go),
      rt(X, R.over),
      bl(TE_FAR),
      bl(HB),
    },
  },
  {
    name = "POST AND DIG", form = "SINGLEBACK", kind = "pass", qb = CENTER, drop = DROP5, note = "Deep post over an in-breaking route.",
    slots = {
      rt(Z, { { 12, 0 }, { 13, -8 } }, SIT),
      rt(X, R.post),
      rt(SLOT_NEAR, R.sit6, SIT),
      rt(HB, R.check, SIT),
      bl(TE_FAR),
    },
  },
  {
    name = "HB WHEEL", form = "SINGLEBACK", kind = "pass", qb = CENTER, drop = DROP5, note = "The back slips out and turns up the sideline.",
    slots = {
      rt(HB, R.wheel, SIT),
      rt(Z, R.curl, SIT),
      rt(TE_NEAR, R.sit6, SIT),
      rt(X, R.dig),
      bl(TE_FAR),
    },
  },

  ------------------------------------------------------------------ I-FORM
  {
    name = "POWER", form = "I-FORM", kind = "run", qb = CENTER, note = "Follow the fullback off tackle.",
    handoff = { slot = 5, t = 0.6, mesh = { -3.8, 0.8 } },
    slots = {
      bl(X),
      bl(Z),
      bl(TE_NEAR),
      slot(I_FB, "lead", { { 3, 3 }, { 6, 4.5 } }),
      slot(I_HB, "carry", { { 3.5, 1 }, { 7, 3.8 }, { 12, 4.5 } }),
    },
  },
  {
    name = "LEAD DIVE", form = "I-FORM", kind = "run", qb = CENTER, note = "Fullback first, straight up the gut.",
    handoff = { slot = 5, t = 0.5, mesh = { -3.2, 0 } },
    slots = {
      bl(X),
      bl(Z),
      bl(TE_NEAR),
      slot(I_FB, "lead", { { 4, 0.6 }, { 8, 0.6 } }),
      slot(I_HB, "carry", { { 4, 0.4 }, { 8, 0.4 }, { 13, 0.4 } }),
    },
  },
  {
    name = "FB TRAP", form = "I-FORM", kind = "run", qb = CENTER, note = "A quick give to the fullback.",
    handoff = { slot = 4, t = 0.35, mesh = { -2.4, -0.3 } },
    slots = {
      bl(X),
      bl(Z),
      bl(TE_NEAR),
      slot({ pos = "FB", dx = -4.5, dy = -0.01 }, "carry", { { 3, 1.5 }, { 7, 2.5 }, { 12, 3 } }),
      slot(I_HB, "lead", { { 2, 4 }, { 5, 8 } }),
    },
  },
  {
    name = "PITCH WIDE", form = "I-FORM", kind = "run", qb = CENTER, note = "Pitch to the near edge behind the fullback.",
    handoff = { slot = 5, t = 0.42, mesh = { -3.2, 2.2 } },
    slots = {
      bl(X),
      bl(Z),
      bl(TE_NEAR),
      slot(I_FB, "lead", { { 2, 4 }, { 5, 8.5 }, { 9, 11 } }),
      slot(I_HB, "carry", { { 2, 4 }, { 5, 9 }, { 8.5, 12 }, { 14.5, 13 } }),
    },
  },
  -- PITCH WEAK is added below as the mirror of PITCH WIDE.
  {
    name = "FAKE AND FLAT", form = "I-FORM", kind = "pass", qb = CENTER, drop = DROP5, fake = true,
    note = "Fake the dive. The fullback leaks to the flat.",
    slots = {
      rt(I_FB, { { 2, 4 }, { 3, 10 } }, { after = "sit", delay = 0.3 }),
      rt(TE_NEAR, R.corner),
      rt(X, R.dig),
      rt(Z, R.curl, SIT),
      bl(I_HB),
    },
  },
  {
    name = "DEEP SHOT", form = "I-FORM", kind = "pass", qb = CENTER, drop = { -7, 0 }, fake = true,
    note = "Both backs stay in to block. Two men deep.",
    slots = {
      rt(Z, R.post),
      rt(X, R.corner),
      rt(TE_NEAR, { { 8, 0 } }, { after = "sit", delay = 0.6 }),
      bl(I_FB),
      bl(I_HB),
    },
  },
  {
    name = "TE DELAY", form = "I-FORM", kind = "pass", qb = CENTER, drop = DROP5, note = "The tight end blocks, then slips out behind them.",
    slots = {
      rt(TE_NEAR, { { 8, 0.5 } }, { after = "sit", delay = 0.5 }),
      rt(X, R.slant),
      rt(Z, R.out, SIT),
      bl(I_HB),
      bl(I_FB),
    },
  },
  {
    name = "HB SWING", form = "I-FORM", kind = "pass", qb = CENTER, drop = DROP3, note = "Swing it to the halfback with a blocker ahead.",
    slots = {
      rt(I_HB, { { -0.5, 6 }, { 1, 11 } }, SIT),
      rt(TE_NEAR, R.seam),
      rt(X, R.slant),
      bl(Z),
      bl(I_FB),
    },
  },

  ------------------------------------------------------------------ PISTOL
  {
    name = "PISTOL DIVE", form = "PISTOL", kind = "run", qb = PISTOL, note = "A downhill give right behind the centre.",
    handoff = { slot = 5, t = 0.4, mesh = { -4, 0.4 } },
    slots = {
      bl(X),
      bl(Z),
      bl(SLOT_NEAR),
      bl(TE_FAR),
      slot(P_HB, "carry", { { 3.5, 0.3 }, { 7, -0.5 }, { 13, -1 } }),
    },
  },
  {
    name = "ZONE WEAK", form = "PISTOL", kind = "run", qb = PISTOL, note = "Outside zone to the tight end's side.",
    handoff = { slot = 5, t = 0.4, mesh = { -4.2, -1.6 } },
    slots = {
      bl(X),
      bl(Z),
      bl(SLOT_NEAR),
      bl(TE_FAR),
      slot({ pos = "RB", dx = -6.8, dy = -0.01 }, "carry", { { 1.5, 4 }, { 4.5, 8.5 }, { 8, 11 }, { 14, 12 } }),
    },
  },
  {
    name = "KEEPER SWEEP", form = "PISTOL", kind = "run", qb = PISTOL, note = "The quarterback keeps it around the near end.",
    keeper = { { -3.2, 3 }, { 0, 7 }, { 6, 9 } }, read = 0.55,
    slots = {
      bl(X),
      bl(Z),
      bl(SLOT_NEAR),
      bl(TE_FAR),
      slot(P_HB, "lead", { { 2.5, 5 }, { 6, 9 }, { 10, 10 } }),
    },
  },
  {
    name = "PISTOL DRAW", form = "PISTOL", kind = "run", qb = PISTOL, note = "The wideouts run deep. The back waits, then goes.",
    handoff = { slot = 5, t = 0.45, mesh = { -4.5, 0.3 } },
    slots = {
      rt(X, R.go),
      rt(Z, R.go),
      bl(SLOT_NEAR),
      bl(TE_FAR),
      slot(P_HB, "carry", { { 3, 0.8 }, { 7, 1.5 }, { 13, 2 } }, { delay = 0.12 }),
    },
  },
  {
    name = "POP PASS", form = "PISTOL", kind = "pass", qb = PISTOL, fake = true, note = "Fake the dive. Hit the tight end up the seam.",
    slots = {
      rt(TE_FAR, { { 8, 0 }, { 11, -1 } }, SIT),
      rt(Z, R.go),
      rt(X, R.hitch, SIT),
      rt(SLOT_NEAR, R.slant),
      bl(P_HB),
    },
  },
  {
    name = "DAGGER", form = "PISTOL", kind = "pass", qb = PISTOL, note = "The slot clears deep. The dig comes in behind.",
    slots = {
      rt(Z, { { 14, 0 }, { 15, -13 } }),
      rt(SLOT_NEAR, R.seam),
      rt(X, R.comeback, SIT),
      rt(TE_FAR, R.sit6, SIT),
      rt(P_HB, R.swing, SIT),
    },
  },
  {
    name = "SMASH", form = "PISTOL", kind = "pass", qb = PISTOL, note = "Hitch outside, corner over the top.",
    slots = {
      rt(Z, R.hitch, SIT),
      rt(SLOT_NEAR, R.sail),
      rt(X, R.hitch, SIT),
      rt(TE_FAR, { { 10, 0 }, { 18, 7 } }),
      bl(P_HB),
    },
  },
  {
    name = "BUBBLE", form = "PISTOL", kind = "pass", qb = PISTOL, note = "A quick one to the slot behind the wideout.",
    slots = {
      rt(SLOT_NEAR, R.bubble, SIT),
      rt(X, R.slant),
      rt(TE_FAR, R.sit6, SIT),
      bl(Z),
      bl(P_HB),
    },
  },
  {
    name = "PISTOL CROSS", form = "PISTOL", kind = "pass", qb = PISTOL, note = "Crossers at two depths with a deep clear-out.",
    slots = {
      rt(SLOT_NEAR, R.drag),
      rt(X, R.over),
      rt(Z, R.go),
      rt(TE_FAR, R.flat, SIT),
      bl(P_HB),
    },
  },

  ------------------------------------------------------------------ TRIPS
  {
    name = "SAIL", form = "TRIPS", kind = "pass", qb = GUN, note = "Deep, middle and flat to the crowded side.",
    slots = {
      rt(T_MID, R.sail),
      rt(T_IN, R.flat, SIT),
      rt(Z, R.go),
      rt(X, R.hitch, SIT),
      rt(GUN_RB_FAR, R.check, SIT),
    },
  },
  {
    name = "SPACING", form = "TRIPS", kind = "pass", qb = GUN, note = "Three men sit down five yards apart.",
    slots = {
      rt(T_IN, { { 5, -2 } }, SIT),
      rt(T_MID, { { 5.5, 0 } }, SIT),
      rt(Z, { { 6, 0 }, { 5, -1 } }, SIT),
      rt(X, R.hitch, SIT),
      rt(GUN_RB_FAR, R.check, SIT),
    },
  },
  {
    name = "TUNNEL SCREEN", form = "TRIPS", kind = "pass", qb = GUN, note = "The wideout steps back behind two blockers.",
    slots = {
      rt(Z, R.tunnel, { after = "sit", delay = 0.25 }),
      rt(X, R.go),
      bl(T_MID),
      bl(T_IN),
      bl(GUN_RB_FAR),
    },
  },
  {
    name = "LEVELS", form = "TRIPS", kind = "pass", qb = GUN, note = "In-breaking routes stacked at five and ten.",
    slots = {
      rt(T_IN, { { 5, 0 }, { 5.5, -9 } }, SIT),
      rt(T_MID, { { 10, 0 }, { 10.5, -11 } }, SIT),
      rt(Z, R.go),
      rt(X, R.hitch, SIT),
      rt(GUN_RB_FAR, R.swing, SIT),
    },
  },
  {
    name = "LONE DIG", form = "TRIPS", kind = "pass", qb = GUN, note = "Everyone sits short. One man breaks in behind them.",
    slots = {
      rt(X, { { 12, 0 }, { 13, -10 } }, SIT),
      rt(T_IN, R.stick, SIT),
      rt(T_MID, R.hitch, SIT),
      rt(Z, R.hitch, SIT),
      rt(GUN_RB_FAR, R.swing, SIT),
    },
  },
  {
    name = "SWITCH", form = "TRIPS", kind = "pass", qb = GUN, note = "Outside man posts, the next one wheels wide.",
    slots = {
      rt(Z, { { 12, -2 }, { 24, -8 } }),
      rt(T_MID, { { 5, 5 }, { 16, 6 } }, SIT),
      rt(T_IN, R.sit6, SIT),
      rt(X, { { 12, 0 }, { 13, -10 } }, SIT),
      rt(GUN_RB_FAR, R.check, SIT),
    },
  },
  {
    name = "SNAG", form = "TRIPS", kind = "pass", qb = GUN, note = "A triangle: corner, snag and flat.",
    slots = {
      rt(Z, R.snag, SIT),
      rt(T_MID, R.sail),
      rt(T_IN, { { 2, 2 }, { 3, 6 } }, SIT),
      rt(X, R.hitch, SIT),
      rt(GUN_RB_FAR, R.check, SIT),
    },
  },
  {
    name = "AWAY DIVE", form = "TRIPS", kind = "run", qb = GUN, note = "Hand it off away from the crowd.",
    handoff = { slot = 5, t = 0.45, mesh = { -4.6, -0.6 } },
    slots = {
      bl(X),
      bl(Z),
      bl(T_MID),
      bl(T_IN),
      slot(GUN_RB_FAR, "carry", { { 1.5, 0.5 }, { 5, 1.5 }, { 11, 2 } }),
    },
  },

  ------------------------------------------------------------------ EMPTY
  {
    name = "ALL HITCH", form = "EMPTY", kind = "pass", qb = GUN, note = "Short and quick. Take whoever is open.",
    slots = {
      rt(X, R.hitch, SIT),
      rt(Z, R.hitch, SIT),
      rt(SLOT_FAR, { { 5, 0 }, { 5.5, 5 } }, SIT),
      rt(SLOT_NEAR, { { 5, 0 }, { 5.5, 5 } }, SIT),
      rt(TE_NEAR, R.sit6, SIT),
    },
  },
  {
    name = "SHALLOW", form = "EMPTY", kind = "pass", qb = GUN, note = "A drag underneath and a dig behind it.",
    slots = {
      rt(SLOT_NEAR, { { 2, 0 }, { 5, -13 } }, SIT),
      rt(SLOT_FAR, { { 12, 0 }, { 13, -12 } }),
      rt(X, R.go),
      rt(Z, R.comeback, SIT),
      rt(TE_NEAR, R.flat, SIT),
    },
  },
  {
    name = "TWIN POSTS", form = "EMPTY", kind = "pass", qb = GUN, note = "Two posts split the deep men.",
    slots = {
      rt(X, R.post),
      rt(SLOT_NEAR, { { 10, 0 }, { 22, -6 } }),
      rt(Z, R.out, SIT),
      rt(SLOT_FAR, R.quick, SIT),
      rt(TE_NEAR, R.sit6, SIT),
    },
  },
  {
    name = "HITCH AND GO", form = "EMPTY", kind = "pass", qb = GUN, note = "Sell the hitch, then run by him.",
    slots = {
      rt(X, R.stutter),
      rt(Z, R.hitch, SIT),
      rt(SLOT_FAR, R.stick, SIT),
      rt(SLOT_NEAR, R.slant),
      rt(TE_NEAR, R.flat, SIT),
    },
  },
  {
    name = "PIVOT", form = "EMPTY", kind = "pass", qb = GUN, note = "The slots start in, then break back out.",
    slots = {
      rt(SLOT_NEAR, R.pivot, SIT),
      rt(SLOT_FAR, R.pivot, SIT),
      rt(X, R.go),
      rt(Z, R.go),
      rt(TE_NEAR, { { 8, 0 }, { 7, 0 } }, SIT),
    },
  },
  {
    name = "SEAM READ", form = "EMPTY", kind = "pass", qb = GUN, note = "Slots up the seams, wideouts turn at six.",
    slots = {
      rt(SLOT_FAR, R.seam),
      rt(SLOT_NEAR, R.seam),
      rt(X, R.hitch, SIT),
      rt(Z, R.hitch, SIT),
      rt(TE_NEAR, R.sit6, SIT),
    },
  },
  {
    name = "QB DRAW", form = "EMPTY", kind = "run", qb = GUN, note = "Drop as if to throw, then run it yourself.",
    keeper = { { -5.2, 0 }, { 3, 0.5 }, { 9, 0.5 } }, read = 0.55,
    slots = {
      rt(X, R.go),
      rt(Z, R.go),
      rt(SLOT_FAR, R.quick, SIT),
      rt(SLOT_NEAR, R.quick, SIT),
      bl(TE_NEAR),
    },
  },

  ------------------------------------------------------------------ GOAL LINE
  {
    name = "QB SNEAK", form = "GOAL LINE", kind = "run", qb = CENTER, keeper = true, note = "One yard, straight up the middle.",
    slots = {
      bl(G_WR),
      bl(TE_NEAR),
      bl(TE_FAR),
      slot(G_FB, "lead", { { 3.5, 0 } }),
      slot(HB, "lead", { { 5, 0.5 } }),
    },
  },
  {
    name = "GOAL DIVE", form = "GOAL LINE", kind = "run", qb = CENTER, note = "Low and hard behind the fullback.",
    handoff = { slot = 5, t = 0.4, mesh = { -2.8, 0.2 } },
    slots = {
      bl(G_WR),
      bl(TE_NEAR),
      bl(TE_FAR),
      slot(G_FB, "lead", { { 3.5, 0.5 }, { 7, 0.5 } }),
      slot(HB, "carry", { { 3.5, 0.3 }, { 7, 0.3 }, { 11, 0.3 } }),
    },
  },
  {
    name = "WEDGE", form = "GOAL LINE", kind = "run", qb = CENTER, note = "The fullback takes it into the pile.",
    handoff = { slot = 4, t = 0.25, mesh = { -2.2, 0.2 } },
    slots = {
      bl(G_WR),
      bl(TE_NEAR),
      bl(TE_FAR),
      slot(G_FB, "carry", { { 2.5, 0.4 }, { 6, 0.4 }, { 10, 0.4 } }),
      slot(HB, "lead", { { 4, 2 }, { 7, 3 } }),
    },
  },
  {
    name = "GOAL POWER", form = "GOAL LINE", kind = "run", qb = CENTER, note = "Off the near tackle with a lead blocker.",
    handoff = { slot = 5, t = 0.5, mesh = { -3.4, 1 } },
    slots = {
      bl(G_WR),
      bl(TE_NEAR),
      bl(TE_FAR),
      slot(G_FB, "lead", { { 2.5, 3.5 }, { 5.5, 5.5 } }),
      slot(HB, "carry", { { 2.5, 1.5 }, { 5.5, 4.5 }, { 10, 5.5 } }),
    },
  },
  {
    name = "PYLON TOSS", form = "GOAL LINE", kind = "run", qb = CENTER, note = "Pitch it and race for the near corner.",
    handoff = { slot = 5, t = 0.42, mesh = { -3, 2.2 } },
    slots = {
      bl(G_WR),
      bl(TE_NEAR),
      bl(TE_FAR),
      slot(G_FB, "lead", { { 2, 4 }, { 4.5, 8.5 }, { 8, 11 } }),
      slot(HB, "carry", { { 1.5, 4 }, { 4.5, 9 }, { 8, 12 }, { 13, 13 } }),
    },
  },
  {
    name = "TE POP", form = "GOAL LINE", kind = "pass", qb = CENTER, drop = { -3, 0 }, fake = true,
    note = "Fake the dive. The tight end is alone behind them.",
    slots = {
      rt(TE_NEAR, { { 5, 1 }, { 8.5, 2 } }, SIT),
      rt(TE_FAR, { { 3, 2 }, { 4, 6 } }, SIT),
      rt(G_WR, R.slant),
      bl(G_FB),
      bl(HB),
    },
  },
  {
    name = "CORNER FADE", form = "GOAL LINE", kind = "pass", qb = CENTER, drop = DROP3, note = "Lob it to the far corner for the tall man.",
    slots = {
      rt(G_WR, { { 3, 2 }, { 8, 7 } }, SIT),
      rt(TE_FAR, { { 2, 2 }, { 3, 6 } }, SIT),
      rt(TE_NEAR, R.sit6, SIT),
      bl(G_FB),
      bl(HB),
    },
  },
  {
    name = "BOOT FLAT", form = "GOAL LINE", kind = "pass", qb = CENTER, drop = { -5, 7 }, fake = true,
    note = "Roll near. Fullback in the flat, tight end behind.",
    slots = {
      rt(G_FB, { { 2, 4 }, { 4, 10 } }, { after = "sit", delay = 0.3 }),
      rt(TE_NEAR, { { 6, 1 }, { 10, 6 } }, SIT),
      rt(G_WR, R.over),
      bl(TE_FAR),
      bl(HB),
    },
  },
}

local book = { plays = plays, R = R }
book.FORMS = { "SHOTGUN", "SINGLEBACK", "I-FORM", "PISTOL", "TRIPS", "EMPTY", "GOAL LINE" }
book.FAV_MIN, book.FAV_MAX = 4, 12

-- The same play flipped left to right. Routes are written as "outward", so only the starting spots change side.
function book.mirror(play, name)
  if not name and play.flip then return play.flip end
  local function side(pt)
    return pt and { pt[1], -pt[2] } or nil
  end
  local m = {}
  for k, v in pairs(play) do m[k] = v end
  m.name = name or play.name
  m.qb, m.drop = side(play.qb), side(play.drop)
  if play.handoff then m.handoff = { slot = play.handoff.slot, t = play.handoff.t, mesh = side(play.handoff.mesh) } end
  if type(play.keeper) == "table" then
    m.keeper = {}
    for i, pt in ipairs(play.keeper) do m.keeper[i] = side(pt) end
  end
  m.slots = {}
  for i, s in ipairs(play.slots) do
    local c = {}
    for k, v in pairs(s) do c[k] = v end
    -- A man lined up dead centre still has to know which way "outward" is, so he is nudged a hair across.
    c.dy = s.dy == 0 and -0.01 or -s.dy
    m.slots[i] = c
  end
  if name then
    m.flip = nil
  else
    m.flip, play.flip = play, m
  end
  return m
end

-- Named mirrored variants sit right after the play they come from.
local function variant(of, name, note)
  for i, p in ipairs(plays) do
    if p.name == of then
      local m = book.mirror(p, name)
      m.note = note
      table.insert(plays, i + 1, m)
      return
    end
  end
  error("no play named " .. of)
end
variant("PITCH WIDE", "PITCH WEAK", "The same pitch, run to the far side.")

book.byName = {}
for i, p in ipairs(plays) do book.byName[p.name] = i end

-- What a new coach carries on game day.
book.DEFAULT = { "INSIDE ZONE", "STRETCH", "POWER", "GUN DRAW", "SLANTS", "CURLS", "STICK", "MESH", "FLOOD", "PLAY ACTION" }

-- fav is a list of play names (the career's C.fav). Returns play numbers; falls back to the default list
-- when fewer than FAV_MIN of the names are real plays.
function book.favourites(fav)
  local out, seen = {}, {}
  for _, name in ipairs(fav or {}) do
    local i = book.byName[name]
    if i and not seen[i] and #out < book.FAV_MAX then
      seen[i] = true
      out[#out + 1] = i
    end
  end
  if #out >= book.FAV_MIN then return out end
  out = {}
  for _, name in ipairs(book.DEFAULT) do out[#out + 1] = book.byName[name] end
  return out
end

-- The pages of the whole book: one per formation, each a list of play numbers.
function book.formations()
  local pages = {}
  for _, form in ipairs(book.FORMS) do
    local pg = { name = form, plays = {} }
    for i, p in ipairs(plays) do
      if p.form == form then pg.plays[#pg.plays + 1] = i end
    end
    pages[#pages + 1] = pg
  end
  return pages
end

-- The huddle's pages: favourites, then every formation, then the kicking page.
function book.huddle(fav)
  local pages = { { name = "FAVOURITES", plays = book.favourites(fav), fav = true } }
  for _, pg in ipairs(book.formations()) do pages[#pages + 1] = pg end
  pages[#pages + 1] = { name = "SPECIAL", special = { "PUNT", "FIELD GOAL" } }
  return pages
end

-- Checks every play. Returns nil when the book is sound, or a line about the first thing wrong.
local POS = { WR = true, TE = true, RB = true, FB = true }
local ROLE = { route = true, block = true, carry = true, lead = true }
function book.check()
  local names, forms = {}, {}
  for _, f in ipairs(book.FORMS) do forms[f] = true end
  for i, p in ipairs(plays) do
    local function bad(text)
      return "play " .. i .. " (" .. tostring(p.name) .. "): " .. text
    end
    if type(p.name) ~= "string" or p.name == "" then return bad("no name") end
    if names[p.name] then return bad("duplicate name") end
    names[p.name] = true
    if not forms[p.form] then return bad("unknown formation " .. tostring(p.form)) end
    if p.kind ~= "pass" and p.kind ~= "run" then return bad("kind must be pass or run") end
    if type(p.note) ~= "string" or #p.note > 60 then return bad("note missing or too long") end
    if type(p.qb) ~= "table" or #p.qb ~= 2 or p.qb[1] > -1 or p.qb[1] < -8 then return bad("bad quarterback spot") end
    if #p.slots ~= 5 then return bad("needs five skill slots, has " .. #p.slots) end
    local n = { WR = 0, TE = 0, RB = 0, FB = 0 }
    local routes, carries = 0, 0
    for k, s in ipairs(p.slots) do
      if not POS[s.pos] then return bad("slot " .. k .. " has unknown position " .. tostring(s.pos)) end
      if not ROLE[s.role] then return bad("slot " .. k .. " has unknown role " .. tostring(s.role)) end
      n[s.pos] = n[s.pos] + 1
      if s.dx > -0.4 or s.dx < -9 then return bad("slot " .. k .. " lines up offside or too deep") end
      if math.abs(s.dy) > MID - 2 then return bad("slot " .. k .. " lines up out of bounds") end
      if s.role == "route" then routes = routes + 1 end
      if s.role == "carry" then carries = carries + 1 end
      if s.role ~= "block" then
        if type(s.route) ~= "table" or #s.route == 0 then return bad("slot " .. k .. " has no path") end
        local side = s.dy < 0 and -1 or 1
        for _, w in ipairs(s.route) do
          local y = s.dy + w[2] * side
          if math.abs(y) > MID then return bad("slot " .. k .. " runs out of bounds") end
          if w[1] > 45 or s.dx + w[1] < -12 then return bad("slot " .. k .. " runs too far") end
        end
      end
      for j = 1, k - 1 do
        local o = p.slots[j]
        if math.abs(o.dx - s.dx) < 0.8 and math.abs(o.dy - s.dy) < 1.2 then return bad("slots " .. j .. " and " .. k .. " overlap") end
      end
    end
    if n.WR > 4 or n.TE > 2 or n.RB + n.FB > 2 then return bad("more players at a position than a roster has") end
    if routes > 5 then return bad("more than five routes") end
    if p.kind == "pass" then
      if routes == 0 then return bad("a pass with nobody to throw to") end
      if p.handoff or p.keeper or carries > 0 then return bad("a pass cannot have a handoff, keeper or carrier") end
    else
      if p.fake or p.drop then return bad("a run cannot have a fake or a drop") end
      if p.keeper then
        if p.handoff or carries > 0 then return bad("a keeper cannot also hand off") end
      else
        local h = p.handoff
        if type(h) ~= "table" or not p.slots[h.slot] then return bad("a run with no handoff slot") end
        if p.slots[h.slot].role ~= "carry" or carries ~= 1 then return bad("the handoff must go to the one carrier") end
        if type(h.t) ~= "number" or h.t < 0.2 or h.t > 1.2 or type(h.mesh) ~= "table" then return bad("bad handoff timing or mesh") end
      end
    end
  end
  for _, name in ipairs(book.DEFAULT) do
    if not book.byName[name] then return "default favourite " .. name .. " is not a play" end
  end
  if #book.DEFAULT < book.FAV_MIN or #book.DEFAULT > book.FAV_MAX then return "default favourites out of range" end
  return nil
end

return book
