-- port = the launch script's file name in the ports folder; rom = { system = Knulli system folder, path = full ROM path }.
return {
  {
    name = "Made for Dad",
    games = {
      { id = "dads-conquest", title = "Dad's Conquest", port = "Dad's Conquest.sh", note = "Take the continent from three rival generals" },
      { id = "orchard-drop", title = "Orchard Drop", port = "Orchard Drop.sh", note = "Drop and merge fruit up to a pumpkin" },
      { id = "patience", title = "Patience", port = "Patience.sh", note = "Klondike solitaire" },
      { id = "doubles", title = "Doubles", port = "Doubles.sh", note = "Slide and double the number tiles" },
      { id = "crate-packer", title = "Crate Packer", port = "Crate Packer.sh", note = "Fill rows to clear the dock" },
    },
  },
  {
    name = "The Back Room",
    games = {
      { id = "last-hand", title = "Last Hand", port = "Last Hand.sh", note = "Blackjack by candlelight against The House" },
      { id = "hi-lo-heist", title = "Hi-Lo Heist", port = "Hi-Lo Heist.sh", note = "Guess higher or lower to crack the vault" },
      { id = "showdown", title = "Showdown", port = "Showdown.sh", note = "Wild-card poker with a cheating fox" },
    },
  },
  {
    name = "Conquer the world",
    games = {
      { id = "unciv", title = "Unciv", port = "Unciv.sh", note = "Build an empire, one turn at a time" },
      { id = "freeciv", title = "FreeCiv", port = "FreeCiv.sh", note = "The classic Civ II-style game" },
      { id = "sevenkingdoms", title = "Seven Kingdoms", port = "Seven Kingdoms - Ancient Adversaries.sh", note = "Real-time empires: pause often" },
      -- { id = "risk-ps1", title = "Risk", rom = { system = "psx", path = "/userdata/roms/psx/Risk.chd" }, note = "The board game, on PlayStation" },
    },
  },
  {
    name = "Quick battles",
    games = {
      { id = "wesnoth", title = "Battle for Wesnoth", port = "Battle for Wesnoth.sh", note = "Hex tactics with fantasy armies" },
      { id = "lgeneral", title = "LGeneral", port = "LGeneral.sh", note = "WWII campaigns, Panzer General style" },
      { id = "asc", title = "Advanced Strategic Command", port = "Advanced Strategic Command.sh", note = "Deep hex wargame" },
      { id = "pockettactics", title = "Pocket Tactics", port = "Pocket Tactics.sh", note = "Small battles for short sessions" },
    },
  },
  {
    name = "Chess night",
    games = {
      { id = "dreamchess", title = "DreamChess", port = "DreamChess.sh", note = "Chess against the computer" },
      { id = "nicechess", title = "NiceChess", port = "NiceChess.sh", note = "Chess against the computer" },
    },
  },
  {
    name = "Builders",
    games = {
      { id = "openttd", title = "OpenTTD", port = "OpenTTD.sh", note = "Run a transport empire" },
    },
  },
}
