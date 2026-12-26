-- Hearing sense (left alt). The game turns on listening mode
-- (bIsInListeningMode), shows the task and marks the goal. It is meant to play
-- the goal marker's sound when the marker is in plain sight, but in this
-- version the sound never plays (PlaySound is never called). So while hearing
-- sense is on, the mod checks the sight line itself, twice a second, with one
-- native trace, and says when the goal comes into or goes out of sight.
local World = require("world")
local safe = World.safe

local Hearing = {}
local Speech

local lastListening, lastHeard = false, false

local function active_marker()
  local m = World.active_markers()[1]
  return m and m.actor
end

local function where(w)
  local here = World.location(World.player())
  local pos = World.location(w)
  if not here or not pos then return "" end
  local _, flat, dz = World.distance(here, pos)
  local h = World.height(dz)
  return World.meters(flat) .. ", " .. World.clock(here, pos, World.facing_yaw()) .. (h and (", " .. h) or "")
end

local Native = nil
local lastCheck = 0

-- Clear line from Postmouse's eyes to the goal?
local function in_sight(w)
  Native = Native or package.loaded.native
  if not Native then return false end
  local here = World.location(World.player())
  local pos = World.location(w)
  local tracer = Native.tracer_args()
  if not here or not pos or not tracer then return false end
  local r = Native.job(string.format("S%s;%.0f,%.0f,%.0f,%.0f,%.0f,%.0f", tracer, here.x, here.y, here.z + 40, pos.x, pos.y, pos.z))
  return r ~= nil and r:match("^ok%s*$") ~= nil
end

local function poll()
  local p = World.player()
  if not p then return end
  local listening = safe(function() return p.bIsInListeningMode end, false) == true
  if listening ~= lastListening then
    lastListening = listening
    Speech.say(listening and "Hearing sense on." or "Hearing sense off.")
    lastHeard = false
  end
  if not listening then return end
  if os.clock() - lastCheck < 0.5 then return end
  lastCheck = os.clock()
  local w = active_marker()
  local heard = w and in_sight(w) or false
  if heard ~= lastHeard then
    lastHeard = heard
    if heard then
      Speech.queue("Goal in sight: " .. where(w) .. ".")
    else
      Speech.queue("Goal out of sight.")
    end
  end
end

-- h: the current goal, and whether hearing sense can hear it.
function Hearing.say_goal()
  local w = active_marker()
  if not w then Speech.say("No goal marked right now."); return end
  local state
  if lastListening then
    state = lastHeard and "In sight." or "Out of sight, something is in the way."
  else
    state = "Press left alt for hearing sense to check if it's in sight."
  end
  Speech.say("Goal: " .. where(w) .. ". " .. state)
end

function Hearing.start(speech)
  Speech = speech
  LoopAsync(200, function()
    ExecuteInGameThread(function() pcall(poll) end)
    return false
  end)
end

return Hearing
