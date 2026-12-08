return {
  title = "HOLESHOT",
  name = "Driver",

  colors = {
    asphalt = "#0c0d12",
    panel = "#1c1e26",
    amber = "#ffb000",
    green = "#2bd964",
    red = "#e3262e",
    text = "#f4f1e8",
    dim = "#8d919c",
  },

  text_scale = 1.0,

  -- nil uses LÖVE's built-in font; otherwise a .ttf path inside this folder, e.g. "fonts/Barlow-SemiBold.ttf".
  font = nil,

  -- Anbernic puts A on the right like Nintendo; SDL reports buttons by position, so A arrives as "b".
  nintendo_layout = true,

  battery_path = "/sys/class/power_supply/battery/capacity",
}
