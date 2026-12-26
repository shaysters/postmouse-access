-- World helpers: player, camera facing, directions and distances.
local World = {}

local function safe(fn, default)
  local ok, v = pcall(fn)
  if ok then return v end
  return default
end
World.safe = safe

-- Names. Asking an object that isn't there for its name crashes the game, and
-- pcall can't catch that (crash reports of 2026-12-20), so always go through these.
local function valid(o) return o ~= nil and safe(function() return o:IsValid() end, false) == true end
World.valid = valid
function World.name(o)
  if not valid(o) then return "" end
  return safe(function() return o:GetFName():ToString() end, "")
end
function World.class_name(o)
  if not valid(o) then return "" end
  return World.name(safe(function() return o:GetClass() end, nil))
end
-- The name of the level world, or "" (during loading there may be none).
function World.world_name()
  local pc = FindFirstOf("BP_PC_C")
  if not valid(pc) then return "" end
  return World.name(safe(function() return pc:GetWorld() end, nil))
end

-- A thing picked with the scanner is remembered for minutes, and the game may
-- have thrown it away since then (a stamp you took). Then it mustn't be touched at
-- all, so it's looked up by its name again each time: e = { actor, path }.
function World.remember(e)
  e.path = e.path or type(e.actor) ~= "table" and safe(function() return e.actor:GetFullName():match("%s(.+)$") end, nil) or nil
  return e
end
function World.alive(e)
  if not e or not e.actor then return nil end
  if not e.path then return e.actor end
  local o = safe(function() return StaticFindObject(require("keep").name(e.path)) end, nil)
  return valid(o) and o or nil
end

function World.controller()
  local pc = FindFirstOf("BP_PC_C")
  if pc and pc:IsValid() then return pc end
  return nil
end

function World.player()
  local pc = World.controller()
  if not pc then return nil end
  local p = safe(function() return pc.Pawn end, nil)
  if p and safe(function() return p:IsValid() end, false) then return p end
  return nil
end

function World.location(actor)
  return safe(function()
    local l = actor:K2_GetActorLocation()
    return { x = l.X, y = l.Y, z = l.Z }
  end, nil)
end

-- The camera sits on the player's CameraBoom, which turns on its own
-- (not with the controller). Movement keys follow the camera.
function World.boom()
  local p = World.player()
  if not p then return nil end
  local b = safe(function() return p.CameraBoom end, nil)
  if b and safe(function() return b:IsValid() end, false) then return b end
  return nil
end

-- Some places are shown from the side by a camera of their own (the shaft up to
-- the rafters). There w would mean "away from the camera", whichever way you're
-- turned. The game has its own setting for which way is forward, so use that:
-- w stays "the way you're facing", and turning works as everywhere else.
local side = { yaw = nil, on = false }
local function forward(p, x, y)
  safe(function() local v = p.CharacterWorldDirectionOverride; v.X, v.Y, v.Z = x, y, 0 end)
end
local function set_side_yaw(p, yaw)
  side.yaw = yaw
  forward(p, math.cos(math.rad(yaw)), math.sin(math.rad(yaw)))
end
-- Called ten times a second by the scanner.
function World.watch_camera()
  local pc, p = World.controller(), World.player()
  if not pc or not p then return end
  local on = safe(function()
    local v = World.class_name(pc:GetViewTarget())
    -- The cat chase is filmed from the front, by a camera on rails.
    return v:find("DynamicCameraSystem") ~= nil or (v:find("Camera") ~= nil and World.world_name() == "Level3_Laboratory_P")
  end, false)
  if on and not side.on then
    side.on = true
    set_side_yaw(p, safe(function() return p:K2_GetActorRotation().Yaw end, 0))
  elseif side.on and not on then
    side.on = false
    forward(p, 0, 0)
    if side.yaw then World.set_facing_yaw(side.yaw) end
  elseif side.on and safe(function() local v = p.CharacterWorldDirectionOverride return v.X == 0 and v.Y == 0 end, false) then
    set_side_yaw(p, side.yaw or 0)    -- new body after a level change or rescue
  end
end
function World.side_view() return side.on end

function World.facing_yaw()
  if side.on and side.yaw then return side.yaw end
  local pc = World.controller()
  local yaw = safe(function() return pc.PlayerCameraManager:GetCameraRotation().Yaw end, nil)
  if yaw == nil then
    local b = World.boom()
    yaw = b and safe(function() return b:K2_GetComponentRotation().Yaw end, 0) or 0
  end
  return yaw
end

function World.set_facing_yaw(yaw)
  if side.on then
    local p = World.player()
    if p then set_side_yaw(p, yaw) end
  end
  local b = World.boom()
  if not b then return false end
  return safe(function()
    local r = b:K2_GetComponentRotation()
    b:K2_SetWorldRotation({ Pitch = r.Pitch, Yaw = yaw, Roll = 0 }, false, {}, true)
    return true
  end, false)
end

local function norm(a)
  a = a % 360
  if a < 0 then a = a + 360 end
  return a
end
World.norm = norm   -- 0 to 360
-- How far one direction is from another: -180 to 180. (Not norm for this: a hair
-- to the left is 359.9 there, and the help at exact jumps took that for "turned away".)
function World.turn(a) return (a + 180) % 360 - 180 end

-- Compass from world yaw: the mod treats world +X as north, so yaw 90 is east.
local COMPASS = { "north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west" }
function World.compass(yaw)
  return COMPASS[(math.floor((norm(yaw) + 22.5) / 45) % 8) + 1]
end

function World.bearing(from, to)
  return math.deg(math.atan(to.y - from.y, to.x - from.x))
end

-- Where something is, the way the player chose in the mod's settings: "2 o'clock"
-- relative to where the camera faces (12 is straight ahead), "ahead on your
-- right", "45 degrees right", or a compass point ("north-east").
local WORDS = { "ahead", "ahead on your right", "on your right", "behind on your right",
  "behind you", "behind on your left", "on your left", "ahead on your left" }
function World.direction(rel, style)
  rel = norm(rel)
  if style == 1 then return WORDS[(math.floor((rel + 22.5) / 45) % 8) + 1] end
  if style == 2 then
    local d = math.floor(math.abs(World.turn(rel)) / 5 + 0.5) * 5
    if d < 5 then return "straight ahead" end
    if d >= 180 then return "straight behind you" end
    return d .. " degrees " .. (World.turn(rel) > 0 and "right" or "left")
  end
  local h = math.floor(rel / 30 + 0.5) % 12
  if h == 0 then h = 12 end
  return h .. " o'clock"
end
function World.clock(from, to, facing)
  local S = package.loaded.settings
  local style = S and S.get("directions") or 0
  if style == 3 then return World.compass(World.bearing(from, to)) end
  return World.direction(World.bearing(from, to) - facing, style)
end

-- Distances: Unreal units are centimetres.
function World.distance(from, to)
  local dx, dy, dz = to.x - from.x, to.y - from.y, to.z - from.z
  return math.sqrt(dx * dx + dy * dy + dz * dz) / 100, math.sqrt(dx * dx + dy * dy) / 100, dz / 100
end

function World.meters(m)
  if m < 1 then return "less than 1 meter" end
  local n = math.floor(m + 0.5)
  return n .. (n == 1 and " meter" or " meters")
end

-- "3 meters up" / "2 meters down"; nothing for small height changes.
function World.height(dz)
  if math.abs(dz) < 1.5 then return nil end
  local n = math.floor(math.abs(dz) + 0.5)
  return n .. (n == 1 and " meter " or " meters ") .. (dz > 0 and "up" or "down")
end

-- The game's save data (BP_GameInstance.SaveGameData, a BP_SaveGame). It holds
-- the story stage and puzzle flags such as bGeneratorOn and bBridgeInPlace.
function World.save_data()
  local gi = FindFirstOf("BP_GameInstance_C")
  if not gi or not safe(function() return gi:IsValid() end, false) then return nil end
  local s = safe(function() return gi.SaveGameData end, nil)
  if s and safe(function() return s:IsValid() end, false) then return s end
  return nil
end

-- EQuestStage values, read from the game's enum asset (EQuestStage.uasset):
-- the number stored in the save and the stage's name in the game's data.
World.STAGES = {
  [0] = "Default", "TaskGotten", "SpeakToTortoise", "WrongTortoise", "RescuePablo",
  "GeneratorHint", "EnabledGenerator", "CraneInPlace", "TaskGotten_02", "ClimbingUnlocked",
  "ClientsAreBirds", "Bedroom", "BedControl", "BedControl_02", "ExitBedroom", "Rafters",
  "Clocktower", "ClocktowerMoving", "StopClocktower", "FindBirds", "GoHome",
  "TaskGotten_03", "GoToBasement", "EnterBasement", "Run",
}

-- The current story stage's name, or nil before the save data exists.
function World.quest_stage()
  local s = World.save_data()
  if not s then return nil end
  local n = safe(function() return s.QuestStage end, nil)
  if type(n) ~= "number" then return nil end
  return World.STAGES[n]
end

-- The game's active goal markers, the current step of the story first. During
-- the second letter a marker tagged IGNORE is active all along: the robins'
-- nest on top of the clock tower, the letter's far destination.
-- Second letter: after the talk with Mert the game's goal stays on Mert until you
-- pass a trigger box beyond the ravine. A sighted player follows Mert's words to
-- the yellow lichen; without sight the goal would just say you've arrived.
-- Returns true when the goal moves on (see main.lua).
local mertDone = false
local function marker(name)
  for _, a in ipairs(FindAllOf("BP_Waymarker_C") or {}) do
    if World.name(a) == name then return a end
  end
end
function World.talk_ended(speakers)
  if mertDone or not speakers["Mert"] then return false end
  local m = marker("BP_Waymarker9")
  mertDone = m ~= nil and World.safe(function() return m.bIsActive end, false) == true
  return mertDone
end

function World.firefly_out()
  local f = FindFirstOf("BP_FireflyInJar_C")
  return World.valid(f) and World.safe(function() return f.bIsOutOfJar end, false) == true
end

function World.active_markers()
  local near, far = {}, {}
  local B = package.loaded.puzzle
  local step = B and B.step and World.safe(B.step, nil)
  for _, a in ipairs(FindAllOf("BP_Waymarker_C") or {}) do
    if World.safe(function() return a:IsValid() and a.bIsActive end, false) then
      local isFar = World.safe(function() return a:ActorHasTag(FName("IGNORE")) end, false)
      table.insert(isFar and far or near, { actor = a, far = isFar })
    end
  end
  -- After continuing a saved game, the treetop goal is active again even when
  -- you've long been past it, which would lead you all the way back. West of the
  -- treetops the next goal, the pipe, is the right one.
  for _, m in ipairs(near) do
    if World.name(m.actor) == "BP_Waymarker9" then
      if mertDone then m.actor = marker("BP_Waymarker11_2") or m.actor end
    else
      mertDone = false   -- another goal, or another game
    end
    if World.name(m.actor) == "BP_Waymarker11_2" then
      local l = World.location(World.player())
      if l and l.x < -3000 and l.y < 23000 then m.actor = marker("BP_Waymarker15_8") or m.actor end
    end
    -- First letter: continuing a saved game with the bridge in place, the goal can
    -- still be the crane's cab. The next one is the far end of the bridge.
    if World.name(m.actor) == "BP_Waymarker13_6" and World.safe(function() return World.save_data().bBridgeInPlace end, false) == true then
      m.actor = marker("BP_Waymarker3") or m.actor
    end
    -- First letter: quit on the way from the tortoise by the river to Pablo, and
    -- the game goes back to the tortoise. The drop beside the tortoise is too
    -- high to get back up. Pablo talks all the same, so he is the goal.
    if World.name(m.actor) == "BP_Waymarker7" then
      local l = World.location(World.player())
      if l and l.y < 46300 then m.actor = marker("BP_Waymarker2_2") or m.actor end
    end
  end
  -- Third letter: once Pablo has freed his firefly, it's on to the cellar; the
  -- game's goal stays where Pablo sits until you happen to walk past it.
  for _, m in ipairs(near) do
    if World.name(m.actor) == "BP_Waymarker16_2" and World.firefly_out() then m.actor = marker("BP_Waymarker17_2") or m.actor end
  end
  if #near == 2 and near[1].actor == near[2].actor then near[2] = nil end
  -- The bedroom's and the clock tower's puzzles have steps the game's marker doesn't show.
  if step then near = { { actor = step.actor, far = false, name = step.name } } end
  -- Third letter: both goals are active from the start. First to the dark woods, then the cellar.
  if #near == 2 and World.name(near[2].actor) == "BP_Waymarker16_2" then near[1], near[2] = near[2], near[1] end
  for _, m in ipairs(far) do near[#near + 1] = m end
  return near
end

-- Working a switch, the game puts Postmouse behind the lever, between it and the
-- wall, and leaves him there: a tight spot he only gets out of by eye. Put him
-- back where he stood. floorZ: the height of a floor that may move (an elevator).
local USING = 7        -- CurrentAction while working a switch
local stood, using = nil, false
function World.step_back(p, floorZ)
  floorZ = floorZ or 0
  local action = safe(function() return p.CurrentAction end, 0)
  local l = World.location(p)
  if not l then return end
  -- (Postmouse's own thoughts use the same pose; those need no step back.)
  if action == USING then using = using or safe(function() return p.bIsTalking end, false) ~= true return end
  if using then
    using = false
    local z = stood and stood.z - stood.floor + floorZ
    if stood and math.abs(z - l.z) < 60 and (stood.x - l.x) ^ 2 + (stood.y - l.y) ^ 2 < 200 * 200 then
      safe(function() p:K2_SetActorLocation({ X = stood.x, Y = stood.y, Z = z + 2 }, false, {}, true) end)
    end
    return
  end
  -- Only where he really stood: the end of a pull-up onto a ledge uses the same
  -- pose for a moment, and he'd be put back into the air next to the wall.
  if safe(function() return p.CharacterMovement.MovementMode end, 0) ~= 1 then stood = nil return end
  l.floor = floorZ
  stood = l
end

return World
