-- The one stamp you can miss for good: the birdhouse among red mushrooms (album
-- number 2, and no other stamp fills that place). The way there branches off the
-- way from Pablo to the crane's switch, on the crane's side of the river. With
-- the crane turned you can still walk back down to it, but not once you've
-- jumped off the last plank to the far side. The game never says so.
-- Said when Pablo has asked for help, at the switch, and on that last plank.
local World = require("world")
local safe = World.safe

local Missable = {}
local Speech

local ID = 2
local SPOTS = {
  switch = { x = -30373, y = 34153, z = 855 },
  plank = { x = -25330, y = 33620, z = 488, bridge = true },   -- its foot, before the jump across
}
local toldAt = {}       -- where it was said since the level loaded
local last, still = nil, 0
local afterTalk        -- polls since Pablo's talk ended, until the warning is said

-- true or false, or nil when the album can't be read.
local function taken()
  return safe(function()
    local v = FindFirstOf("BP_GameInstance_C").StampSaveData.ObtainedStamps[ID + 1]
    if type(v) == "userdata" then v = v:get() end
    if type(v) ~= "boolean" then return nil end
    return v
  end, nil)
end

-- Still there to take, and still a way to it.
function Missable.open()
  if World.world_name() ~= "Main_P" then return false end
  local save = World.save_data()
  local bridge = save and safe(function() return save.bBridgeInPlace end, nil)
  if type(bridge) ~= "boolean" then return false end
  local stage = safe(function() return save.QuestStage end, nil)
  if type(stage) ~= "number" or stage > 7 then return false end   -- 7: the crane is in place
  if bridge then   -- only while you're still on the crane's side
    local p = World.player()
    local l = p and World.location(p)
    if not l or l.x > -25000 or l.y > 35600 then return false end
  end
  return taken() == false
end

local HOW = "To go there, press ] until you hear stamps, pick the stamp on a birdhouse, then press g."

-- For the hints (i).
function Missable.hint()
  if not Missable.open() then return "" end
  return " The stamp on a birdhouse among red mushrooms is on the crane's side of the river: take it before you cross back."
end

function Missable.talk_ended(speakers)
  if not speakers["Pablo"] or toldAt.pablo or not Missable.open() then return end
  toldAt.pablo = true
  afterTalk = 0
end

-- After the new task, which the game shows a moment after the talk.
local function after_talk()
  if not afterTalk then return end
  afterTalk = afterTalk + 1
  local D = package.loaded.dialogue
  if afterTalk < 4 or (D and D.open) then return end
  afterTalk = nil
  if Missable.open() then
    Speech.queue("One stamp can only be taken on this trip, before you cross the river again: the one on a birdhouse among red mushrooms. "
      .. "It's a detour off the way to your new goal. " .. HOW)
  end
end

local function poll()
  local p = World.player()
  local l = p and World.location(p)
  local at
  for name, s in pairs(SPOTS) do
    if l and not toldAt[name] and math.abs(l.z - 57 - s.z) < 200 and (l.x - s.x) ^ 2 + (l.y - s.y) ^ 2 < 400 * 400 then at = name end
  end
  if not at then last, still = nil, 0 return end
  -- Only once you stand still: never in the middle of a jump.
  local moved = not last or (l.x - last.x) ^ 2 + (l.y - last.y) ^ 2 + (l.z - last.z) ^ 2 > 25
  last, still = l, moved and 0 or still + 1
  local D = package.loaded.dialogue
  if still < 3 or (D and D.open) then return end
  local save = World.save_data()
  if SPOTS[at].bridge and not safe(function() return save.bBridgeInPlace end, false) then return end
  toldAt[at] = true
  if Missable.open() then
    Speech.queue("You haven't taken the stamp on a birdhouse yet. "
      .. (at == "plank" and "This is the last chance: after the jump from the top of this plank, you can't come back for it. "
        or "You can still get there from here, but not once you've crossed the river on the way back. ") .. HOW)
  end
end

function Missable.start(speech)
  Speech = speech
  require("sched").on_level(function() toldAt, last, still, afterTalk = {}, nil, 0, nil end)
  LoopAsync(500, function()
    ExecuteInGameThread(function() pcall(after_talk) pcall(poll) end)
    return false
  end)
end

return Missable
