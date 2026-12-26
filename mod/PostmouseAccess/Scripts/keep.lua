-- Holds on to every name the mod uses, for as long as the game runs.
-- UE4SS 3.0.1 remembers the names of game functions and properties in a list that
-- points straight at Lua's own text, without telling Lua. Once Lua throws such a
-- text away (a line of code that ran only once, a name put together on the spot),
-- the list points at nothing, and the next name that lands on the same place in
-- the list crashes the game (crash reports of 2026-12-21, "UE4SS.dll+0x38EF4B").
-- Lua keeps only one copy of each short text, so keeping one is enough.
local Keep = {}
local names = {}

function Keep.name(s) names[s] = true return s end

function Keep.text(src)
  for w in src:gmatch("[%a_][%w_]*") do names[w] = true end
  for w in src:gmatch('"([^"\n]*)"') do names[w] = true end
  for w in src:gmatch("'([^'\n]*)'") do names[w] = true end
end

function Keep.file(path)
  local f = io.open(path, "r")
  if not f then return false end
  Keep.text(f:read("a"))
  f:close()
  return true
end

-- From now on, every script's names are kept before it runs.
function Keep.install(folder)
  Keep.file(folder .. "main.lua")
  local req, run = require, dofile
  function require(m)
    if not package.loaded[m] then Keep.file(folder .. m .. ".lua") end
    return req(m)
  end
  function dofile(p) Keep.file(p) return run(p) end   -- (dev tools)
end

return Keep
