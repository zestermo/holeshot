local sfx = {}

local RATE = 22050
local sources = {}
local enabled = true
local volume, musicVolume = 1, 1
local tracks = {}
local musicSrc, musicName

local function osc(wave, p, duty)
  if wave == "square" then return p < (duty or 0.5) and 1 or -1 end
  if wave == "tri" then return 1 - 4 * math.abs(p - 0.5) end
  if wave == "saw" then return 2 * p - 1 end
  -- A horn section: a saw's edge on a square's body.
  if wave == "brass" then return (2 * p - 1) * 0.55 + (p < 0.5 and 0.45 or -0.45) end
  -- A pipe organ: a tone with its octave and the octave above that.
  if wave == "organ" then
    local a = p * 2 * math.pi
    return (math.sin(a) + 0.5 * math.sin(2 * a) + 0.3 * math.sin(4 * a)) * 0.6
  end
  error("Unknown wave " .. wave)
end

local function semis(...)
  local t = {}
  for i, s in ipairs({ ... }) do t[i] = 2 ^ (s / 12) end
  return t
end

local function tone(spec)
  local n = math.floor(RATE * spec.dur)
  local sd = love.sound.newSoundData(n, RATE, 16, 1)
  local phase, held = 0, 0
  for i = 0, n - 1 do
    local t = i / n
    local f = spec.f + ((spec.f2 or spec.f) - spec.f) * t
    if spec.arp then f = f * spec.arp[math.min(#spec.arp, math.floor(t * #spec.arp) + 1)] end
    local prev = phase
    phase = (phase + f / RATE) % 1
    local s
    if spec.wave == "noise" then
      if phase < prev or i == 0 then held = love.math.random() * 2 - 1 end
      s = held
    else
      s = osc(spec.wave, phase, spec.duty)
    end
    local env = math.min(1, i / (RATE * 0.004)) * (1 - t) ^ (spec.curve or 1.5)
    sd:setSample(i, s * env * (spec.vol or 0.3))
  end
  return sd
end

local PRESETS = {
  move = { wave = "tri", f = 880, dur = 0.03, vol = 0.25 },
  select = { wave = "square", f = 523, dur = 0.09, vol = 0.16, duty = 0.25, arp = semis(0, 7) },
  back = { wave = "square", f = 440, f2 = 330, dur = 0.08, vol = 0.16, duty = 0.25 },
  drop = { wave = "tri", f = 330, f2 = 160, dur = 0.12, vol = 0.35 },
  bump = { wave = "noise", f = 1800, dur = 0.05, vol = 0.18 },
  merge = { wave = "square", f = 392, dur = 0.16, vol = 0.16, duty = 0.25, arp = semis(0, 4, 7, 12) },
  pop = { wave = "square", f = 660, f2 = 990, dur = 0.07, vol = 0.16 },
  place = { wave = "tri", f = 220, f2 = 180, dur = 0.07, vol = 0.35 },
  clear = { wave = "square", f = 523, dur = 0.3, vol = 0.15, duty = 0.125, arp = semis(0, 4, 7, 12, 16, 19) },
  card = { wave = "noise", f = 6000, dur = 0.04, vol = 0.14 },
  dice = { wave = "noise", f = 2500, dur = 0.08, vol = 0.2, curve = 0.6 },
  hit = { wave = "noise", f = 900, dur = 0.15, vol = 0.28 },
  error = { wave = "square", f = 150, dur = 0.14, vol = 0.18, curve = 0.5 },
  win = { wave = "square", f = 523, dur = 0.8, vol = 0.15, duty = 0.25, arp = semis(0, 4, 7, 12, 7, 12, 16, 24), curve = 0.4 },
  lose = { wave = "square", f = 392, dur = 0.7, vol = 0.15, arp = semis(0, -1, -3, -5, -7, -12), curve = 0.5 },
  drum = { wave = "noise", f = 400, dur = 0.1, vol = 0.25 },
  whistle = { wave = "square", f = 2350, f2 = 2150, dur = 0.38, vol = 0.09, curve = 0.35 },
  kick = { wave = "tri", f = 190, f2 = 60, dur = 0.14, vol = 0.45 },
  crowd = { wave = "noise", f = 1500, f2 = 800, dur = 1.3, vol = 0.14, curve = 0.7 },
  groan = { wave = "noise", f = 500, f2 = 260, dur = 0.9, vol = 0.12, curve = 0.9 },
  horn = { wave = "saw", f = 196, dur = 0.7, vol = 0.12, curve = 0.3 },
  snap = { wave = "noise", f = 3200, dur = 0.035, vol = 0.2 },
  catch = { wave = "tri", f = 520, f2 = 380, dur = 0.06, vol = 0.3 },
}

-- Each token is an eighth note: a note like C5 or F#3, "-" holds the previous note, "." is a rest.
-- A track may also have harm (a second line under the lead), drums (one token an eighth, each letter a hit:
-- K kick, S snare, R two quick snares, T tom, H hat), wave (the lead's and harm's wave) and vol (their volume).
local TRACKS = {
  orchard = {
    bpm = 116, hats = true,
    lead = "E5 - G5 - C6 - G5 - A5 - G5 - E5 - - - F5 - A5 - D6 - A5 - G5 - F5 - D5 - - - "
      .. "E5 - G5 - C6 - E6 - D6 - C6 - A5 - G5 - F5 - E5 - D5 - G5 - C5 - - - - - . .",
    bass = "C3 . G3 . C3 . G3 . A2 . E3 . A2 . E3 . F2 . C3 . F2 . C3 . G2 . D3 . G2 . D3 . "
      .. "C3 . G3 . C3 . G3 . F2 . C3 . F2 . C3 . G2 . D3 . G2 . B2 . C3 . G2 . C3 - - .",
  },
  march = {
    bpm = 96, hats = true,
    lead = "D5 - - A4 D5 - F5 - E5 - D5 - C5 - A4 - F5 - - E5 F5 - G5 - A5 - - - G5 - E5 - "
      .. "D5 - - A4 D5 - F5 - G5 - F5 - E5 - D5 - C5 - E5 - A4 - C#5 - D5 - - - - - . .",
    bass = "D3 . D3 . A2 . A2 . C3 . C3 . A2 . A2 . F2 . F2 . C3 . C3 . A2 . A2 . C3 . C3 . "
      .. "D3 . D3 . A2 . A2 . G2 . G2 . G2 . G2 . A2 . A2 . A2 . A2 . D3 . A2 . D3 - - .",
  },
  -- Game day: a brass-band fight song.
  kickoff = {
    bpm = 132, hats = true,
    lead = "G4 - B4 D5 G5 - D5 - E5 - D5 B4 D5 - - . C5 - E5 G5 C6 - B5 A5 B5 - A5 G5 A5 - - . "
      .. "G4 - B4 D5 G5 - D5 - E5 - F#5 G5 A5 - - . B5 - A5 G5 E5 - F#5 - G5 - - - - - . .",
    bass = "G2 . D3 . G2 . D3 . C3 . G2 . G2 . D3 . C3 . G3 . C3 . G3 . D3 . A2 . D3 . D3 . "
      .. "G2 . D3 . G2 . D3 . C3 . G2 . D3 . D3 . E3 . B2 . C3 . D3 . G2 . D3 . G2 - - .",
  },
  calm = {
    bpm = 88,
    lead = "A5 - - C6 - - A5 - G5 - - F5 - - - - A5 - - C6 - - D6 - C6 - - - - - . . "
      .. "D6 - - C6 - - A5 - G5 - - A5 - - F5 - G5 - - E5 - - C5 - F5 - - - - - . .",
    bass = "F3 - - - C3 - - - C3 - - - G2 - - - F3 - - - A2 - - - F2 - - - C3 - - - "
      .. "D3 - - - A2 - - - C3 - - - G2 - - - C3 - - - G2 - - - F2 - - - - - - -",
  },
  smoke = {
    bpm = 76,
    lead = "A4 - - C5 E5 - D5 C5 B4 - - - G#4 - - - A4 - - C5 E5 - G5 F5 E5 - - - - - . . "
      .. "F5 - - E5 D5 - C5 - B4 - - C5 D5 - - - E5 - - D5 C5 - B4 - A4 - - - - - . .",
    bass = "A2 . E3 . A2 . E3 . E2 . B2 . E2 . G#2 . A2 . E3 . A2 . C3 . E2 . B2 . E2 . E2 . "
      .. "D2 . A2 . D2 . F2 . A2 . E3 . A2 . C3 . E2 . B2 . E2 . G#2 . A2 . E3 . A2 - - .",
  },
  -- Crown & Country, Classical: a lyre tune in the Dorian mode.
  agora = {
    bpm = 92,
    lead = "D5 - F5 - A5 - G5 F5 E5 - G5 - C5 - - - D5 - F5 - A5 - C6 - B5 - A5 - G5 - - - "
      .. "A5 - G5 F5 E5 - D5 - F5 - E5 - C5 - - - D5 - E5 F5 G5 - E5 - D5 - - - - - . .",
    bass = "D3 . A3 . D3 . A3 . C3 . G3 . C3 . G3 . D3 . A3 . D3 . A3 . G2 . D3 . G2 . D3 . "
      .. "F2 . C3 . F2 . C3 . C3 . G3 . C3 . G3 . D3 . A3 . C3 . G3 . D3 . A2 . D3 - - .",
  },
  -- Crown & Country, Medieval: a slow chant over a drone.
  abbey = {
    bpm = 80,
    lead = "A4 - - B4 C5 - B4 A4 G4 - - A4 E4 - - - A4 - - C5 D5 - E5 D5 C5 - B4 - A4 - - - "
      .. "E5 - - D5 C5 - D5 E5 G5 - - E5 D5 - - - C5 - B4 A4 G4 - B4 - A4 - - - - - . .",
    bass = "A2 - - - E3 - - - A2 - - - E3 - - - A2 - - - E3 - - - F2 - - - C3 - - - "
      .. "C3 - - - G3 - - - G2 - - - D3 - - - F2 - - - E2 - - - A2 - - - - - - -",
  },
  -- Crown & Country, Renaissance: a court dance.
  court = {
    bpm = 104, hats = true,
    lead = "G5 - B5 - D6 - B5 - C6 - A5 - B5 - - - A5 - C6 - B5 - G5 - A5 - F#5 - D5 - - - "
      .. "G5 - B5 - D6 - G6 - E6 - C6 - D6 - - - B5 - A5 G5 A5 - F#5 - G5 - - - - - . .",
    bass = "G2 . D3 . G2 . D3 . C3 . G3 . G2 . D3 . D3 . A3 . G2 . D3 . D3 . A3 . D3 . A2 . "
      .. "G2 . D3 . G2 . B2 . C3 . G3 . D3 . A3 . G2 . D3 . D3 . A2 . G2 . D3 . G2 - - .",
  },
  -- Crown & Country, Industrial: hammers and engines.
  foundry = {
    bpm = 112, hats = true,
    lead = "D5 D5 F5 D5 A5 - F5 - E5 E5 G5 E5 C5 - - - D5 D5 F5 A5 D6 - C6 A5 G5 - F5 - E5 - - - "
      .. "F5 F5 A5 F5 C6 - A5 - G5 G5 A#5 G5 D5 - - - A5 - G5 F5 E5 - C#5 - D5 - - - - - . .",
    bass = "D2 D3 D2 D3 D2 D3 D2 D3 C3 C2 C3 C2 C3 C2 C3 C2 D2 D3 D2 D3 D2 D3 D2 D3 A#2 A#3 A#2 A#3 A2 A3 A2 A3 "
      .. "F2 F3 F2 F3 F2 F3 F2 F3 G2 G3 G2 G3 G2 G3 G2 G3 A2 A3 A2 A3 A2 A3 A2 C#3 D3 D2 D3 D2 D3 - - .",
  },
  -- Crown & Country, Modern: a light step over a walking bass.
  avenue = {
    bpm = 120, hats = true,
    lead = "E5 - G5 . B5 - A5 G5 . E5 - D5 E5 - - . F5 - A5 . C6 - B5 A5 . G5 - E5 D5 - - . "
      .. "E5 - G5 . B5 - D6 C6 . A5 - G5 A5 - - . G5 - F5 E5 D5 - E5 . C5 - - - - - . .",
    bass = "C3 . E3 . G3 . A3 . G3 . E3 . C3 . G2 . F2 . A2 . C3 . D3 . G2 . B2 . D3 . G2 . "
      .. "A2 . C3 . E3 . G3 . F2 . A2 . C3 . D3 . G2 . B2 . D3 . G2 . C3 . G2 . C3 - - .",
  },
  -- Gridiron Dynasty, title: the fight song with the whole band, then its trio.
  fightsong = {
    bpm = 132, wave = "brass", vol = 0.06,
    lead = "G4 - B4 D5 G5 - D5 - E5 - D5 B4 D5 - - . C5 - E5 G5 C6 - B5 A5 B5 - A5 G5 A5 - - . "
      .. "G4 - B4 D5 G5 - D5 - E5 - F#5 G5 A5 - - . B5 - A5 G5 E5 - F#5 - G5 - - - - - . . "
      .. "E5 - - E5 G5 - E5 - C5 - - - D5 - E5 - F5 - - F5 A5 - F5 - D5 - - - - - G4 - "
      .. "E5 - - E5 G5 - C6 - B5 - A5 - G5 - E5 - D5 - E5 F#5 G5 - A5 B5 A5 - F#5 - D5 - . .",
    harm = "D4 - G4 B4 D5 - B4 - C5 - B4 G4 B4 - - . G4 - C5 E5 G5 - G5 E5 G5 - F#5 D5 F#5 - - . "
      .. "D4 - G4 B4 D5 - B4 - C5 - D5 E5 F#5 - - . G5 - F#5 E5 C5 - D5 - B4 - - - - - . . "
      .. "C5 - - C5 E5 - C5 - G4 - - - B4 - C5 - C5 - - C5 F5 - C5 - B4 - - - - - . . "
      .. "C5 - - C5 E5 - G5 - G5 - F5 - E5 - C5 - A4 - C5 D5 D5 - F#5 G5 F#5 - D5 - A4 - . .",
    bass = "G2 . D3 . G2 . D3 . C3 . G2 . G2 . D3 . C3 . G3 . C3 . G3 . D3 . A2 . D3 . D3 . "
      .. "G2 . D3 . G2 . D3 . C3 . G2 . D3 . D3 . E3 . B2 . C3 . D3 . G2 . D3 . G2 - - . "
      .. "C3 . G3 . C3 . G3 . C3 . G3 . C3 . G3 . F2 . C3 . F2 . C3 . G2 . D3 . G2 . D3 . "
      .. "C3 . G3 . C3 . G3 . G2 . D3 . C3 . G2 . D3 . A2 . D3 . A2 . D3 . A2 . D3 - - .",
    drums = "K . S . K K S . K . S S K . S R K . S . K K S . K . S S K . S R "
      .. "K . S . K K S . K . S S K . S R K . S . K K S . K S S S K . R R "
      .. "K . S . K . S . K . S . K . S . K . S . K . S . K . S . K . S R "
      .. "K . S . K . S . K . S . K . S . K . S S K S S S K S R R S S R R",
  },
  -- Gridiron Dynasty, on the field: the drumline's cadence with low brass answering it.
  drumline = {
    bpm = 124, wave = "brass", vol = 0.055,
    lead = ". . . . . . . . . . . . . . D4 D4 G4 - . G4 B4 - A4 G4 A4 - - . . . D4 D4 "
      .. "G4 - . G4 B4 - D5 B4 A4 - - - . . . . B4 - . B4 D5 - E5 D5 B4 - A4 - G4 - - . "
      .. "D5 . . . D5 . . . . . B4 . . . . . E5 . . . E5 . . . . . D5 . B4 . A4 . "
      .. "G4 - . G4 B4 - D5 E5 F#5 - E5 - D5 - - . E5 - D5 B4 A4 - B4 - G4 - - - - - . .",
    harm = ". . . . . . . . . . . . . . . . E4 - . E4 G4 - F#4 E4 . . . . . . . . "
      .. "E4 - . E4 G4 - B4 G4 . . . . . . . . G4 - . G4 B4 - C5 B4 G4 - F#4 - D4 - - . "
      .. ". . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . "
      .. "E4 - . E4 G4 - B4 C5 D5 - C5 - B4 - - . C5 - B4 G4 F#4 - G4 - D4 - - - - - . .",
    bass = "G2 . D3 . G2 . D3 . G2 . D3 . G2 . D3 . G2 . D3 . G2 . D3 . D3 . A2 . D3 . A2 . "
      .. "G2 . D3 . G2 . D3 . D3 . A2 . D3 . A2 . E2 . B2 . E2 . B2 . C3 . G2 . G2 . D3 . "
      .. "C3 . G2 . C3 . G2 . G2 . D3 . G2 . D3 . C3 . G2 . C3 . G2 . D3 . A2 . D3 . A2 . "
      .. "G2 . D3 . G2 . D3 . D3 . A2 . D3 . A2 . C3 . G2 . D3 . A2 . G2 . D3 . G2 - - .",
    drums = "K . S . K K S . K . S S K . S R K . S . K K S . K . S S K . R R "
      .. "K . S . K K S . K . S S K . S R K . S . K K S . K S S S K S R R "
      .. "K . T S K . T S K T S . K K S R K . T S K . T S K T S S R S R R "
      .. "K . S . K K S . K . S S K . S R K . S S K S S S K . S S K . . .",
  },
  -- Gridiron Dynasty, on the field: the stadium organ calls and the stands clap the answer.
  organ = {
    bpm = 126, wave = "organ", vol = 0.085,
    lead = "C5 E5 G5 - E5 G5 C6 - . . . . . . . . D5 F5 A5 - F5 A5 D6 - . . . . . . . . "
      .. "E5 G5 C6 - B5 - A5 - G5 - E5 - F5 - D5 - C5 - E5 - G5 - B5 - C6 - - - - - . . "
      .. "A5 - A5 G5 F5 - A5 - G5 - G5 F5 E5 - G5 - F5 - F5 E5 D5 - F5 - E5 - D5 - G5 - - . "
      .. "C5 E5 G5 - E5 G5 C6 - D5 F5 A5 - F5 A5 D6 - E6 - D6 C6 B5 - D6 - C6 - - - - - . .",
    harm = ". . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . "
      .. "C5 E5 G5 - G5 - F5 - E5 - C5 - D5 - B4 - E4 - G4 - B4 - D5 - E5 - - - - - . . "
      .. "F5 - F5 E5 C5 - F5 - E5 - E5 D5 C5 - E5 - D5 - D5 C5 A4 - D5 - C5 - B4 - D5 - - . "
      .. ". . . . . . . . . . . . . . . . C6 - B5 A5 G5 - B5 - E5 - - - - - . .",
    bass = "C3 . G3 . C3 . G3 . C3 . G3 . C3 . G3 . D3 . A3 . D3 . A3 . G2 . D3 . G2 . D3 . "
      .. "C3 . G3 . A2 . E3 . C3 . G3 . G2 . D3 . C3 . E3 . G2 . B2 . C3 . G2 . C3 - - . "
      .. "F2 . C3 . F2 . C3 . C3 . G3 . C3 . G3 . D3 . A3 . D3 . A3 . G2 . D3 . G2 . D3 . "
      .. "C3 . G3 . C3 . G3 . D3 . A3 . G2 . D3 . C3 . G3 . G2 . D3 . C3 . G2 . C3 - - .",
    drums = "K . H . K . H . S . S . S S S . K . H . K . H . S . S . S S S . "
      .. "K . S . K . S . K . S . K . S . K . S . K . S . K . S . K S S S "
      .. "K H S H K H S H K H S H K H S H K H S H K H S H K . S . S S R R "
      .. "K . S . K K S . K . S . K K S . K . S . K K S . K . S . K . . .",
  },
  -- Gridiron Dynasty, the coach's office: an easy tune over a walking bass.
  frontoffice = {
    bpm = 104, wave = "tri", vol = 0.16,
    lead = "E5 - . D5 C5 - A4 - C5 - D5 - E5 - - . G5 - . E5 D5 - C5 - D5 - - - . . B4 C5 "
      .. "D5 - . C5 B4 - G4 - A4 - C5 - E5 - - . F5 - E5 D5 C5 - B4 - A4 - - - - - . . "
      .. "A5 - . G5 E5 - G5 - A5 - - . C6 - A5 - G5 - . E5 D5 - E5 - G5 - - - . . E5 D5 "
      .. "C5 - . D5 E5 - G5 - F5 - E5 - D5 - C5 - B4 - C5 D5 E5 - G#4 - A4 - - - - - . .",
    bass = "A2 . C3 . E3 . C3 . A2 . C3 . E3 . C3 . C3 . E3 . G3 . E3 . G2 . B2 . D3 . B2 . "
      .. "G2 . B2 . D3 . B2 . A2 . C3 . E3 . C3 . D3 . F3 . E2 . G#2 . A2 . C3 . E3 . C3 . "
      .. "F2 . A2 . C3 . A2 . F2 . A2 . C3 . A2 . C3 . E3 . G3 . E3 . G2 . B2 . D3 . B2 . "
      .. "A2 . C3 . E3 . C3 . D3 . F3 . A3 . F3 . E2 . G#2 . B2 . G#2 . A2 . E3 . A2 - - .",
    drums = "K . H . S . H . K . H . S . H . K . H . S . H . K . H . S . H . "
      .. "K . H . S . H . K . H . S . H . K . H . S . H . K . H . S . S S "
      .. "K . H . S . H . K . H . S . H . K . H . S . H . K . H . S . H . "
      .. "K . H . S . H . K . H . S . H . K . H . S . H . K . H . S . S S",
  },
  -- Gridiron Dynasty, the fourth quarter and overtime: the clock is running.
  twominute = {
    bpm = 138, wave = "brass", vol = 0.055,
    lead = "E5 . E5 . G5 - F#5 E5 B4 - - . . . B4 D5 E5 . E5 . G5 - A5 G5 F#5 - - . . . . . "
      .. "E5 . E5 . G5 - F#5 E5 B4 - - . D5 - E5 - G5 - F#5 - E5 - D5 - E5 - - - . . . . "
      .. "C5 - E5 - G5 - E5 - D5 - F#5 - A5 - F#5 - E5 - G5 - B5 - G5 - A5 - G5 F#5 D#5 - F#5 - "
      .. "E5 . E5 . G5 - F#5 E5 B5 - - . A5 - G5 - F#5 - E5 - D#5 - F#5 - E5 - - - - - . .",
    harm = ". . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . "
      .. ". . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . "
      .. "A4 - C5 - E5 - C5 - B4 - D5 - F#5 - D5 - B4 - E5 - G5 - E5 - F#5 - E5 D#5 B4 - D#5 - "
      .. ". . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . .",
    bass = "E2 E2 E3 E2 E2 E2 E3 E2 E2 E2 E3 E2 E2 E2 E3 E2 E2 E2 E3 E2 E2 E2 E3 E2 D2 D2 D3 D2 D2 D2 D3 D2 "
      .. "E2 E2 E3 E2 E2 E2 E3 E2 E2 E2 E3 E2 D2 D2 D3 D2 C3 C3 G2 C3 D3 D3 A2 D3 E2 E2 E3 E2 E2 E2 E3 E2 "
      .. "C3 C3 G2 C3 C3 C3 G2 C3 D2 D2 D3 D2 D2 D2 D3 D2 E2 E2 E3 E2 E2 E2 E3 E2 B2 B2 F#2 B2 B2 B2 F#2 B2 "
      .. "E2 E2 E3 E2 E2 E2 E3 E2 E2 E2 E3 E2 C3 C3 G2 C3 B2 B2 F#2 B2 B2 B2 F#2 B2 E2 E2 E3 E2 E2 - - .",
    drums = "K . S K . K S . K . S K . K S . K . S K . K S . K . S K S S R R "
      .. "K . S K . K S . K . S K . K S . K . S K . K S . K S S K S S R R "
      .. "K . S K . K S . K . S K . K S . K . S K . K S . K S S K S S R R "
      .. "K . S K . K S . K . S K . K S . K . S K . K S . K . S . K . . .",
  },
  -- Gridiron Dynasty, after a win: a slow march for the walk off the field.
  victory = {
    bpm = 112, wave = "brass", vol = 0.06,
    lead = "D5 - - D5 F#5 - A5 - D6 - - - A5 - - . B5 - - A5 G5 - F#5 - E5 - - - - - . . "
      .. "D5 - - D5 F#5 - A5 - D6 - - - E6 - - . F#6 - E6 D6 C#6 - E6 - D6 - - - - - . . "
      .. "G5 - B5 - D6 - B5 - A5 - - - F#5 - - . G5 - F#5 - E5 - D5 - E5 - - - - - A5 - "
      .. "D6 - - D6 C#6 - B5 - A5 - - - B5 - - . C#6 - D6 - E6 - C#6 - D6 - - - - - . .",
    harm = "A4 - - A4 D5 - F#5 - F#5 - - - F#5 - - . G5 - - F#5 E5 - D5 - C#5 - - - - - . . "
      .. "A4 - - A4 D5 - F#5 - F#5 - - - C#6 - - . D6 - C#6 B5 A5 - C#6 - F#5 - - - - - . . "
      .. "D5 - G5 - B5 - G5 - F#5 - - - D5 - - . E5 - D5 - C#5 - B4 - C#5 - - - - - E5 - "
      .. "B5 - - B5 A5 - G5 - F#5 - - - G5 - - . A5 - B5 - C#6 - A5 - F#5 - - - - - . .",
    bass = "D3 . A2 . D3 . A2 . D3 . A2 . D3 . A2 . G2 . D3 . G2 . D3 . A2 . E3 . A2 . E3 . "
      .. "D3 . A2 . D3 . A2 . D3 . A2 . A2 . E3 . D3 . A2 . A2 . E3 . D3 . A2 . D3 - - . "
      .. "G2 . D3 . G2 . D3 . D3 . A2 . D3 . A2 . G2 . D3 . A2 . E3 . A2 . E3 . A2 . E3 . "
      .. "B2 . F#3 . B2 . F#3 . D3 . A2 . G2 . D3 . A2 . E3 . A2 . E3 . D3 . A2 . D3 - - .",
    drums = "K . S . K . S R K . S . K . S R K . S . K . S R K . S . K . S R "
      .. "K . S . K . S R K . S . K . S R K . S . K . S R K . S . K S R R "
      .. "K . S . K . S R K . S . K . S R K . S . K . S R K . S . K . S R "
      .. "K . S . K . S R K . S . K . S R K . S . K . S R K . S . K . . .",
  },
}

local NOTE = { C = -9, D = -7, E = -5, F = -4, G = -2, A = 0, B = 2 }

local function freq(tok)
  local l, acc, oct = tok:match("^(%a)(#?)(%d)$")
  assert(l and NOTE[l], "Bad note: " .. tok)
  return 440 * 2 ^ ((NOTE[l] + (acc == "#" and 1 or 0) + (tonumber(oct) - 4) * 12) / 12)
end

local function tokens(s)
  local t = {}
  for tok in s:gmatch("%S+") do t[#t + 1] = tok end
  return t
end

local function renderTrack(tr)
  local step = 60 / tr.bpm / 2
  local lead, bass = tokens(tr.lead), tokens(tr.bass)
  assert(#lead == #bass, "Lead and bass lengths differ")
  local n = math.floor(#lead * step * RATE)
  local buf = {}
  for i = 1, n do buf[i] = 0 end
  local voices = { { lead, tr.wave or "square", tr.vol or 0.07, 0.25 }, { bass, "tri", 0.15 } }
  if tr.harm then
    local harm = tokens(tr.harm)
    assert(#harm == #lead, "Lead and harmony lengths differ")
    voices[3] = { harm, tr.wave or "square", (tr.vol or 0.07) * 0.6, 0.25 }
  end
  for _, v in ipairs(voices) do
    local toks = v[1]
    local i = 1
    while i <= #toks do
      local tok = toks[i]
      if tok == "." or tok == "-" then
        i = i + 1
      else
        local len = 1
        while toks[i + len] == "-" do len = len + 1 end
        local f = freq(tok)
        local s0 = math.floor((i - 1) * step * RATE)
        local ns = math.floor(len * step * RATE)
        local phase = 0
        for k = 0, ns - 1 do
          phase = (phase + f / RATE) % 1
          local env = math.min(1, k / (RATE * 0.005)) * math.min(1, (ns - k) / (RATE * 0.02)) * (0.6 + 0.4 * math.exp(-k / (RATE * 0.15)))
          local idx = s0 + k + 1
          if idx <= n then buf[idx] = buf[idx] + osc(v[2], phase, v[4]) * env * v[3] end
        end
        i = i + len
      end
    end
  end
  if tr.hats then
    local hn = math.floor(RATE * 0.03)
    for q = 0, #lead - 1, 2 do
      local s0 = math.floor(q * step * RATE)
      for k = 0, hn - 1 do
        local idx = s0 + k + 1
        if idx <= n then buf[idx] = buf[idx] + (love.math.random() * 2 - 1) * 0.035 * (1 - k / hn) end
      end
    end
  end
  if tr.drums then
    local drums = tokens(tr.drums)
    assert(#drums == #lead, "Lead and drum lengths differ")
    -- One hit: a tone falling from f to f2 (or noise when f is nil) that dies away over dur seconds.
    local function hit(at, f, f2, dur, vol)
      local s0, hn, phase = math.floor(at * RATE), math.floor(RATE * dur), 0
      for k = 0, hn - 1 do
        local idx = s0 + k + 1
        if idx > n then break end
        local u = k / hn
        local v
        if f then
          phase = (phase + (f + (f2 - f) * u) / RATE) % 1
          v = math.sin(phase * 2 * math.pi)
        else
          v = love.math.random() * 2 - 1
        end
        buf[idx] = buf[idx] + v * vol * (1 - u) ^ 2
      end
    end
    local function snare(at, vol)
      hit(at, nil, nil, 0.09, vol)
      hit(at, 210, 170, 0.05, vol * 0.8)
    end
    for q, tok in ipairs(drums) do
      local at = (q - 1) * step
      for ch in tok:gmatch(".") do
        if ch == "K" then
          hit(at, 150, 45, 0.12, 0.3)
        elseif ch == "S" then
          snare(at, 0.11)
        elseif ch == "R" then
          snare(at, 0.08)
          snare(at + step / 2, 0.1)
        elseif ch == "T" then
          hit(at, 130, 85, 0.13, 0.22)
        elseif ch == "H" then
          hit(at, nil, nil, 0.03, 0.04)
        else
          assert(ch == ".", "Bad drum: " .. tok)
        end
      end
    end
  end
  local sd = love.sound.newSoundData(n, RATE, 16, 1)
  for i = 1, n do sd:setSample(i - 1, math.max(-1, math.min(1, buf[i]))) end
  return sd
end

function sfx.init()
  for name, spec in pairs(PRESETS) do sources[name] = love.audio.newSource(tone(spec), "static") end
end

function sfx.play(name, pitch)
  if not enabled then return end
  local s = assert(sources[name], "Unknown sound: " .. name):clone()
  s:setPitch(pitch or 1)
  s:setVolume(volume)
  s:play()
end

-- Both volumes run 0..1.
function sfx.setVolume(v)
  volume = v
end

function sfx.setMusicVolume(v)
  musicVolume = v
  if musicSrc then musicSrc:setVolume(0.6 * v) end
end

function sfx.setEnabled(on)
  enabled = on
end

function sfx.music(name)
  if name == musicName then return end
  if musicSrc then musicSrc:stop() end
  musicSrc, musicName = nil, name
  if not name then return end
  if not tracks[name] then
    tracks[name] = love.audio.newSource(renderTrack(assert(TRACKS[name], "Unknown track: " .. name)), "static")
  end
  musicSrc = tracks[name]
  musicSrc:setLooping(true)
  musicSrc:setVolume(0.6 * musicVolume)
  musicSrc:play()
end

-- Swaps the track for another while music is playing; does nothing while music is off.
function sfx.retune(name)
  if musicName then sfx.music(name) end
end

return sfx
