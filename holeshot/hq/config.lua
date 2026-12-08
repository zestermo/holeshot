return {
  title = "HOLESHOT",
  name = "Driver",

  colors = {
    ink = "#10292a",
    panel = "#1b3d3b",
    teal = "#2fc0b5",
    accent = "#d23a2a",
    text = "#e9fbf8",
    dim = "#9fb9b6",
  },

  -- 1.0 fits five rows on screen; 1.25 fits four with larger text.
  text_scale = 1.0,

  -- nil uses LÖVE's built-in font; otherwise a .ttf path inside this folder, e.g. "fonts/Barlow-SemiBold.ttf".
  font = nil,

  -- Anbernic puts A on the right like Nintendo; SDL reports buttons by position, so A arrives as "b".
  nintendo_layout = true,

  battery_path = "/sys/class/power_supply/battery/capacity",
}
