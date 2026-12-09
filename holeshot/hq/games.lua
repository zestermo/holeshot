-- port = the launch script's file name in the ports folder; rom = { system = Knulli system folder, path = full ROM path }.
-- Shelves are built as: Favourites, Holeshot Originals (original = true), then one per genre in the order below.
return {
  genres = { "Strategy", "Sports", "Action", "Puzzle", "Cards", "Board", "Simulation" },
  games = {
    { id = "conquest", title = "Conquest", port = "Conquest.sh", genre = "Strategy", original = true, note = "Take the continent from three rival generals" },
    { id = "orchard-drop", title = "Orchard Drop", port = "Orchard Drop.sh", genre = "Puzzle", original = true, note = "Drop and merge fruit up to a pumpkin" },
    { id = "last-hand", title = "Last Hand", port = "Last Hand.sh", genre = "Cards", original = true, note = "Blackjack by candlelight against The House" },
    { id = "hi-lo-heist", title = "Hi-Lo Heist", port = "Hi-Lo Heist.sh", genre = "Cards", original = true, note = "Guess higher or lower to crack the vault" },
    { id = "showdown", title = "Showdown", port = "Showdown.sh", genre = "Cards", original = true, note = "Wild-card poker with a cheating fox" },
    { id = "patience", title = "Patience", port = "Patience.sh", genre = "Cards", original = true, note = "Klondike solitaire" },
    { id = "doubles", title = "Doubles", port = "Doubles.sh", genre = "Puzzle", original = true, note = "Slide and double the number tiles" },
    { id = "crate-packer", title = "Crate Packer", port = "Crate Packer.sh", genre = "Puzzle", original = true, note = "Fill rows to clear the dock" },
    { id = "gridiron-dynasty", title = "Gridiron Dynasty", port = "Gridiron Dynasty.sh", genre = "Sports", original = true, note = "Call the plays and throw the passes" },
    { id = "crown-and-country", title = "Crown & Country", port = "Crown & Country.sh", genre = "Simulation", original = true, note = "Raise a city from its first farms" },

    { id = "unciv", title = "Unciv", port = "Unciv.sh", genre = "Strategy", note = "Build an empire, one turn at a time" },
    { id = "freeciv", title = "FreeCiv", port = "FreeCiv.sh", genre = "Strategy", note = "Classic turn-based empire building" },
    { id = "sevenkingdoms", title = "Seven Kingdoms", port = "Seven Kingdoms - Ancient Adversaries.sh", genre = "Strategy", note = "Real-time empires: pause often" },
    { id = "wesnoth", title = "Battle for Wesnoth", port = "Battle for Wesnoth.sh", genre = "Strategy", note = "Hex tactics with fantasy armies" },
    { id = "lgeneral", title = "LGeneral", port = "LGeneral.sh", genre = "Strategy", note = "Turn-based WWII campaigns" },
    { id = "asc", title = "Advanced Strategic Command", port = "Advanced Strategic Command.sh", genre = "Strategy", note = "Deep hex wargame" },
    { id = "pockettactics", title = "Pocket Tactics", port = "Pocket Tactics.sh", genre = "Strategy", note = "Small battles for short sessions" },
    -- { id = "risk-ps1", title = "Risk", rom = { system = "psx", path = "/userdata/roms/psx/Risk.chd" }, genre = "Board", note = "The board game, on PlayStation" },

    { id = "dreamchess", title = "DreamChess", port = "DreamChess.sh", genre = "Board", note = "Chess against the computer" },
    { id = "nicechess", title = "NiceChess", port = "NiceChess.sh", genre = "Board", note = "Chess against the computer" },

    { id = "openttd", title = "OpenTTD", port = "OpenTTD.sh", genre = "Simulation", note = "Run a transport empire" },
  },
}
