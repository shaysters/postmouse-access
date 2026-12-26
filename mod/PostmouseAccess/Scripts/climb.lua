-- Climbing announcements.
-- bCanClimb on the player is the climbing ability, which the story unlocks
-- later on. With it, e (Interact) at a climbable grabs on, the movement mode
-- becomes 5 (flying) while on the wall, w climbs, s climbs down, a and d move
-- sideways, e lets go (you drop straight down), space jumps off backwards, and at the
-- top it climbs over the ledge by itself.
local World = require("world")
local safe = World.safe

local Climb = {}
local Speech

Climb.climbing = false
local lastGrip = false

-- Where one piece of lichen ends and the next one sticks out a little,
-- Postmouse sometimes hangs under its rim although w is held (bedroom, lichen
-- by the desk: about one climb in ten). Going down a little and up again frees
-- him, so do that for the player. Where that doesn't help (clock tower, the
-- leaning plank up to the baby birds: about one climb in eight, measured
-- 2026-12-24), he's lifted past the spot instead: only if his body fits all the
-- way and the same piece of wall goes on in front of him up there, so never
-- over the top of a climb or onto bare wall.
local DIPS = { 15, 25, 40 }
local LIFT = { 0, 26, 40 }
Climb.dips = 0         -- dev: how often it was needed (and where, once Climb.seen is a list)
local rim              -- { z, t, tries, top }

-- Whether there's room for him straight up to `up` centimetres higher (or lower, if negative), with the
-- same thing to hold on to in front of him there (l = his middle).
local function wall_goes_on(p, l, up)
  return safe(function()
    local ks = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    local prof, black = p.CapsuleComponent:GetCollisionProfileName(), { R = 0, G = 0, B = 0, A = 0 }
    local a = math.rad(p:K2_GetActorRotation().Yaw)
    local cx, cy, s = math.cos(a), math.sin(a), up > 0 and 1 or -1
    local function sweep(x1, y1, z1, x2, y2, z2, r, h)
      local hit = {}
      if not ks:CapsuleTraceSingleByProfile(p, { X = x1, Y = y1, Z = z1 }, { X = x2, Y = y2, Z = z2 }, r, h, prof, false, {}, 0, hit, true, black, black, 0) then return nil end
      return hit.Component:Get():GetFullName()
    end
    if sweep(l.x - cx, l.y - cy, l.z + s, l.x - cx, l.y - cy, l.z + up, 15, 50) then return false end
    local function front(z) return sweep(l.x - 10 * cx, l.y - 10 * cy, z, l.x + 60 * cx, l.y + 60 * cy, z, 5, 5) end
    local here = front(l.z)
    -- 20 higher as well: he must have wall to go on with, not just its last edge.
    return here ~= nil and here == front(l.z + up) and here == front(l.z + up + 20 * s)
  end, false)
end
local function unstick(p)
  local axis = safe(function() return p:GetInputAxisValue(FName("MoveForwardBackwards")) end, 0)
  local G = package.loaded.guide
  if axis < 0.1 or (G and G.holding()) then rim = nil return end
  local l, now = World.location(p), os.clock()
  if not l then return end
  if not rim or l.z > rim.top + 5 then rim = { z = l.z, top = l.z, t = now, tries = 0 } return end
  if math.abs(l.z - rim.z) > 2 then rim.z, rim.t = l.z, now return end
  if now - rim.t < 0.45 or rim.tries > #DIPS then return end
  rim.tries, rim.t = rim.tries + 1, now
  local dip = DIPS[rim.tries]
  if dip then
    Climb.dips = Climb.dips + 1
    if Climb.seen then Climb.seen[#Climb.seen + 1] = string.format("%.1f try%d %.1f,%.1f,%.1f %s", now, rim.tries, l.x, l.y, l.z, LIFT[rim.tries] > 0 and wall_goes_on(p, l, LIFT[rim.tries]) and "lift" or "dip") end
    local up = LIFT[rim.tries]
    if up > 0 and wall_goes_on(p, l, up) then
      safe(function() p:K2_SetActorLocation({ X = l.x, Y = l.y, Z = l.z + up }, false, {}, true) end)
    else
      safe(function() p:K2_SetActorLocation({ X = l.x, Y = l.y, Z = l.z - dip }, false, {}, true) end)
    end
  elseif not (G and G.active) then
    Speech.say("It doesn't go any higher here. Try a or d to move sideways.")
  end
end

-- Seams. The game holds him about 2 cm deep in a leaning wall, so his body can
-- catch on an edge buried inside it, where a second piece of the wall begins
-- (clock tower, the plank to the baby birds, measured 2026-12-24: it stopped 22
-- of 36 climbs). Nothing there can be seen or heard. So on every frame that w or
-- s is held on a wall and he has come to a stop, move him on along it: a few
-- centimetres, more if he's still stuck, and only if his body fits and the same
-- wall goes on there (never at the real top, bottom or end of a wall).
local SEAM = { 4, 8, 14, 26 }
local STILL_MS = 40
Climb.seams = 0        -- dev: how often it was needed
local seam             -- { z, t, step }: his height when he last got on, and when
local function pass_seams()
  local p = Climb.climbing and World.player()
  if not p or p.CharacterMovement.MovementMode ~= 5 then seam = nil return end
  local axis = p:GetInputAxisValue(FName("MoveForwardBackwards"))
  local G = package.loaded.guide
  if math.abs(axis) < 0.1 or (G and G.holding()) then seam = nil return end
  local l, now, dir = World.location(p), require("sched").now_ms(), axis > 0 and 1 or -1
  if not seam or seam.dir ~= dir then seam = { z = l.z, t = now, step = 1, dir = dir } return end
  if (l.z - seam.z) * dir > 0.5 then
    -- Properly on his way again: the next seam starts with the smallest step.
    if (l.z - seam.z) * dir > 1 and seam.from and (l.z - seam.from) * dir > 40 then seam.step, seam.from = 1, nil end
    seam.z, seam.t = l.z, now
    return
  end
  local up = SEAM[seam.step]
  if now - seam.t < STILL_MS or not up then return end
  seam.t = now
  if not wall_goes_on(p, l, dir * up) then return end
  Climb.seams = Climb.seams + 1
  if Climb.seen then Climb.seen[#Climb.seen + 1] = string.format("%.0f seam %.1f,%.1f,%.1f %+d", now, l.x, l.y, l.z, dir * up) end
  p:K2_SetActorLocation({ X = l.x, Y = l.y, Z = l.z + dir * up }, false, {}, true)
  seam.from, seam.step, seam.z = seam.from or l.z, seam.step + 1, l.z + dir * up
end

local function poll()
  local p = World.player()
  if not p then return end
  local mode = safe(function() return p.CharacterMovement.MovementMode end, 1)
  local climbing = mode == 5
  if climbing ~= Climb.climbing then
    Climb.climbing = climbing
    if climbing then
      local G = package.loaded.guide
      local help = safe(function() return G.wall_help() end, nil)
      Speech.say(help and ("Holding on. " .. help .. ".") or "Climbing. w goes up, s down, a and d sideways. e lets go.")
    else
      -- With the guide on, its next instruction says it all.
      local G = package.loaded.guide
      if not (G and G.active) then Speech.say("Off the wall.") end
    end
  end
  if climbing then return unstick(p) end
  rim = nil
  -- bCanClimb is the climbing ability, unlocked later in the story.
  local can = safe(function() return p.bCanClimb end, false) == true
  if can and not lastGrip and Climb.knownLocked then
    Speech.say("You can climb now. At yellow lichen, mushrooms or vines, face the wall, press e, then hold w.")
  end
  if not can then Climb.knownLocked = true end
  lastGrip = can
end

function Climb.start(speech)
  Speech = speech
  LoopAsync(16, function()
    if Climb.climbing then
      ExecuteInGameThread(function()
        local ok, err = pcall(pass_seams)
        if not ok then Climb.seam_error = tostring(err) end
      end)
    end
    return false
  end)
  LoopAsync(150, function()
    ExecuteInGameThread(function() pcall(poll) end)
    return false
  end)
end

return Climb
