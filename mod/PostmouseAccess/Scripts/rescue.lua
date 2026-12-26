-- Never stuck: Backspace puts Postmouse back on the last safe spot. Without
-- sight you can't look around for the way out of a crack, or for where you fell
-- from, so the mod remembers where you stood. Only ever back to places you've
-- already been, never forward.
local World = require("world")
local Rescue = {}
local Speech, Log
local function safe(f, d) local ok, v = pcall(f) if ok then return v end return d end
local function now() return require("sched").now_ms() end

local MAX = 60
local trail = {}        -- oldest first: { x, y, z (feet), route = true for a reached route point }
local steady, last = 0, nil
local fallFrom = nil    -- height where the current fall began
local world = nil
local back = nil        -- { t, x, y, z }: where the last press put you

local function flat2(a, b) return (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 end

local function push(pt, route)
  local e = trail[#trail]
  if e and flat2(e, pt) < 60 * 60 and math.abs(e.z - pt.z) < 60 then
    e.route = e.route or route
    return
  end
  trail[#trail + 1] = { x = pt.x, y = pt.y, z = pt.z, route = route }
  if #trail > MAX then table.remove(trail, 1) end
end

-- The guide calls this when you reach a point of the route on your feet.
function Rescue.mark(feet) push(feet, true) end
function Rescue.count() return #trail end

local function busy(p)
  local D = package.loaded.dialogue
  return (D and D.open) or safe(function() return p.bIsTalking end, false)
end

local function sample()
  local p = World.player()
  local l = p and World.location(p)
  if not l then return end
  -- Parked at the world's middle while the game moves Postmouse.
  if math.abs(l.x) < 1 and math.abs(l.y) < 1 then steady, last = 0, nil return end
  local w = World.world_name()
  if w == "" then return end
  if w ~= world then world, trail, last, back = w, {}, nil, nil end
  local feet = { x = l.x, y = l.y, z = l.z - 57 }
  -- The game put Postmouse somewhere else (a new letter, another level).
  if last and not back and flat2(last, feet) > 2500 * 2500 then trail = {} end
  local mode = safe(function() return p.CharacterMovement.MovementMode end, 0)
  if mode == 3 then
    fallFrom = fallFrom and math.max(fallFrom, feet.z) or math.max(feet.z, last and last.z or feet.z)
    steady = 0
  elseif mode == 1 then
    if fallFrom and fallFrom - feet.z > 250 and Rescue.on_fall then
      safe(function() Rescue.on_fall((fallFrom - feet.z) / 100, feet) end)
    end
    fallFrom = nil
    steady = steady + 1
    local e = trail[#trail]
    -- Lying there after a hard landing is no safe spot: from a deadly fall the
    -- game puts Postmouse back up by itself.
    local up = safe(function() return p.CurrentAction == 0 end, true)
    if steady >= 3 and up and not busy(p) and (not e or flat2(e, feet) > 200 * 200 or math.abs(e.z - feet.z) > 100) then push(feet) end
  else
    fallFrom, steady = nil, 0
  end
  if back and flat2(back, feet) > 300 * 300 then back = nil end
  last = feet
end

local function ground(p, e)
  local h = require("nav").trace(p, e.x, e.y, e.z + 60, e.x, e.y, e.z - 80)
  return h ~= nil
end

function Rescue.go_back()
  local p = World.player()
  local l = p and World.location(p)
  if not l then return end
  if busy(p) then return end
  local mode = safe(function() return p.CharacterMovement.MovementMode end, 0)
  if mode == 5 then Speech.say("You're holding on to a wall. Press e to let go first.") return end
  local feet = { x = l.x, y = l.y, z = l.z - 57 }
  -- The newest spot that isn't right here. Pressing again goes one further back,
  -- because the spot you were put on is dropped.
  local e
  while #trail > 0 do
    local t = table.remove(trail)
    if (flat2(t, feet) > 150 * 150 or math.abs(t.z - feet.z) > 80) and ground(p, t) then e = t break end
  end
  if not e then Speech.say("No earlier safe spot to go back to yet.") return end
  safe(function() p.CharacterMovement:StopMovementImmediately() end)
  -- The game measures a fall from here on; else a much lower spot would kill.
  safe(function() p.LastHeight = e.z + 60 end)
  -- Never with sweep = true: a filled hit result crashes UE4SS.
  safe(function() p:K2_SetActorLocation({ X = e.x, Y = e.y, Z = e.z + 60 }, false, {}, true) end)
  safe(function() p.CharacterMovement:StopMovementImmediately() end)
  local d = math.sqrt(flat2(e, feet)) / 100
  local up = (e.z - feet.z) / 100
  Log(string.format("rescue: %.0f %.0f %.0f -> %.0f %.0f %.0f", feet.x, feet.y, feet.z, e.x, e.y, e.z))
  back = { x = e.x, y = e.y, z = e.z, t = now() }
  last, fallFrom, steady = { x = e.x, y = e.y, z = e.z }, nil, 0
  local h = World.height(up)
  Speech.say("Back on a safe spot, " .. World.meters(d) .. " away" .. (h and (", " .. h) or "") .. ".")
  if Rescue.on_back then safe(Rescue.on_back) end
end

function Rescue.start(speech, log)
  Speech, Log = speech, log
  LoopAsync(200, function()
    ExecuteInGameThread(function() safe(sample) end)
    return false
  end)
end

return Rescue
