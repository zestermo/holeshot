-- main.lua fills these in; games call app.gameOver{ title =, lines = {}, win = bool }.
local app = {}

function app.gameOver(info)
  error("app.gameOver called before main.lua set it up")
end

return app
