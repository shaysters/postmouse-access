-- The puzzle of the level you're in, for the guide, the scanner and the goals:
-- the bed (bed.lua) or the clock tower's elevator (tower.lua). Both have
--   step()        the step you're at: { key, actor, name }
--   near_step(pt) the place to put what you carry, a button to stand on, or a
--                 switch to use: where, the step's key, and the switch's name
--   carrying()    what Postmouse carries: he can't jump or climb with it
--   on_button()   the button he stands on
--   PLACE         what to say when e would put the thing in its place
--   PLACE_FROM    from how many cm that works
local World = require("world")
local Bed = require("bed")
local Tower = require("tower")
local Puzzle = {}

local function now() return World.world_name() == Tower.WORLD and Tower or Bed end
function Puzzle.step() return now().step() end
function Puzzle.near_step(pt) return now().near_step(pt) end
function Puzzle.carrying() return now().carrying() end
function Puzzle.on_button() return now().on_button() end
function Puzzle.place() return now().PLACE, now().PLACE_FROM end

-- How the scanner starts the name of the switch each step needs.
Puzzle.SWITCH = { lever = "elevator lever 1", power = "control panel switch 4" }

return Puzzle
