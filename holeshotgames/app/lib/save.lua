local save = {}

local function ser(v, out)
  local t = type(v)
  if t == "boolean" then
    out[#out + 1] = tostring(v)
  elseif t == "number" then
    assert(v == v and v ~= math.huge and v ~= -math.huge, "Can't save nan or inf")
    out[#out + 1] = v % 1 == 0 and string.format("%d", v) or string.format("%.17g", v)
  elseif t == "string" then
    out[#out + 1] = string.format("%q", v)
  else
    assert(t == "table", "Can't save a " .. t)
    out[#out + 1] = "{"
    -- Count the unbroken run from 1 by hand: # may overshoot on a table with gaps, and a gap cannot be written.
    local n = 0
    while v[n + 1] ~= nil do n = n + 1 end
    for i = 1, n do
      ser(v[i], out)
      out[#out + 1] = ","
    end
    for k, val in pairs(v) do
      local kt = type(k)
      assert(kt == "string" or kt == "number", "Can't save a " .. kt .. " key")
      if not (kt == "number" and k >= 1 and k <= n and k % 1 == 0) then
        out[#out + 1] = "["
        ser(k, out)
        out[#out + 1] = "]="
        ser(val, out)
        out[#out + 1] = ","
      end
    end
    out[#out + 1] = "}"
  end
end

-- Reads the table literal written by ser as data; the file is never executed.
local function parse(s)
  local pos = assert(s:match("^return%s*()"), "Not a save file")
  local value

  local function skip()
    pos = s:find("%S", pos) or #s + 1
  end

  local function expect(c)
    skip()
    assert(s:sub(pos, pos) == c, "Bad save data at byte " .. pos)
    pos = pos + 1
  end

  local function str()
    local out, i = {}, pos + 1
    while true do
      local j = assert(s:find('["\\]', i), "Unfinished string in save data")
      out[#out + 1] = s:sub(i, j - 1)
      if s:sub(j, j) == '"' then
        pos = j + 1
        return table.concat(out)
      end
      local digits = s:match("^%d%d?%d?", j + 1)
      if digits then
        out[#out + 1] = string.char(tonumber(digits))
        i = j + 1 + #digits
      else
        local c = s:sub(j + 1, j + 1)
        out[#out + 1] = c == "r" and "\r" or c == "n" and "\n" or c
        i = j + 2
      end
    end
  end

  function value()
    skip()
    local c = s:sub(pos, pos)
    if c == '"' then return str() end
    if c == "{" then
      pos = pos + 1
      local t, n = {}, 0
      while true do
        skip()
        c = s:sub(pos, pos)
        if c == "}" then
          pos = pos + 1
          return t
        end
        if c == "[" then
          pos = pos + 1
          local k = value()
          expect("]")
          expect("=")
          t[k] = value()
        else
          n = n + 1
          t[n] = value()
        end
        skip()
        if s:sub(pos, pos) == "," then pos = pos + 1 end
      end
    end
    local word = assert(s:match("^[%w%.%+%-]+", pos), "Bad save data at byte " .. pos)
    pos = pos + #word
    if word == "true" then return true end
    if word == "false" then return false end
    return assert(tonumber(word), "Bad save value " .. word)
  end

  return value()
end

local function real(file)
  return love.filesystem.getSaveDirectory() .. "/" .. file
end

function save.exists(ns)
  return love.filesystem.getInfo(ns .. ".lua") ~= nil or love.filesystem.getInfo(ns .. ".bak") ~= nil
end

local function readFile(file)
  if not love.filesystem.getInfo(file) then return nil end
  local ok, data = pcall(function() return parse(assert(love.filesystem.read(file))) end)
  if ok and type(data) == "table" then return data end
  return nil, data
end

-- Only the backup exists when power was cut between the two renames in save.store; and if the newest file
-- cannot be read, the save before it is used instead.
function save.load(ns)
  local data, err = readFile(ns .. ".lua")
  if data then return data end
  local old = readFile(ns .. ".bak")
  if old then return old end
  assert(not err, err)
  return {}
end

-- Writes beside the old save and swaps it in by rename, so a power cut never leaves a half-written file.
function save.store(ns, tbl)
  local out = { "return " }
  ser(tbl, out)
  assert(love.filesystem.write(ns .. ".tmp", table.concat(out)))
  if love.filesystem.getInfo(ns .. ".lua") then
    love.filesystem.remove(ns .. ".bak")
    assert(os.rename(real(ns .. ".lua"), real(ns .. ".bak")))
  end
  assert(os.rename(real(ns .. ".tmp"), real(ns .. ".lua")))
end

function save.remove(ns)
  love.filesystem.remove(ns .. ".lua")
  love.filesystem.remove(ns .. ".bak")
end

return save
