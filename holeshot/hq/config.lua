return {
  colors = {
    asphalt = "#0c0d12",
    panel = "#1c1e26",
    amber = "#ffb000",
    green = "#2bd964",
    red = "#e3262e",
    text = "#f4f1e8",
    dim = "#8d919c",
  },

  sounds = true,

  -- Anbernic puts A on the right like Nintendo; SDL reports buttons by position, so A arrives as "b".
  nintendo_layout = true,

  battery_path = "/sys/class/power_supply/battery/capacity",
}
