-- The crane puzzle in Yellow Woods, spoken. How the game works (read from its
-- blueprints: BP_SimpleInteract_ControlPanelSwitch_Crane, BP_Generator,
-- BP_PushButton_Crane, BP_Crane):
--   * The control panel switch by the crane turns the generator on or off
--     (e toggles it; the save keeps bGeneratorOn).
--   * In the crane's cab are two floor buttons. Standing on one swings the
--     crane one way, if the generator is on.
--   * When the crane reaches its MinTurn angle (within 1 degree) it forms a
--     bridge across the river and the save sets bBridgeInPlace.
-- The game shows all this only with lights and movement, so the mod says it:
-- power on/off, which button you're on, which way the crane turns and how
-- many degrees are left, and when the bridge is in place.
local World = require("world")
local safe = World.safe

local Crane = {}
local Speech

local NEAR_CM = 8000        -- only speak within 80 m of the crane
local STEP_DEG = 10         -- progress every 10 degrees

local state = {
  power = nil, bridge = nil, button = nil,
  yaw = nil, moving = false, still = 0, toward = nil, lastStep = nil,
}

local function valid(o) return o and safe(function() return o:IsValid() end, false) end

local function crane_actor()
  local c = FindFirstOf("BP_Crane_C")
  if valid(c) then return c end
  return nil
end

-- Degrees between the crane and its bridge position.
local function to_go(c, yaw)
  local min = safe(function() return c.MinTurn end, -50) or -50
  local d = (yaw - min) % 360
  if d > 180 then d = 360 - d end
  return d
end

function Crane.degrees_to_bridge()
  local c = crane_actor()
  if not c then return nil end
  local yaw = safe(function() return c:K2_GetActorRotation().Yaw end, nil)
  if not yaw then return nil end
  return math.floor(to_go(c, yaw) + 0.5)
end

local function near(p, c)
  local a, b = World.location(p), World.location(c)
  if not a or not b then return false end
  local dx, dy = a.x - b.x, a.y - b.y
  return dx * dx + dy * dy < NEAR_CM * NEAR_CM
end

local function button_under(p)
  for _, b in ipairs(FindAllOf("BP_PushButton_Crane_C") or {}) do
    if valid(b) and safe(function() return b:IsOverlappingActor(p) end, false) then
      return safe(function() return b.bIsLeft end, false) and "left" or "right"
    end
  end
  return nil
end

local function poll()
  local save = World.save_data()
  local c = crane_actor()
  local p = World.player()
  if not save or not c or not p then
    state.power, state.bridge, state.yaw = nil, nil, nil
    return
  end
  local power = safe(function() return save.bGeneratorOn end, false) == true
  local bridge = safe(function() return save.bBridgeInPlace end, false) == true
  local isNear = near(p, c)

  -- First read after loading: remember, don't announce.
  if state.power == nil then
    state.power, state.bridge = power, bridge
  end
  if power ~= state.power then
    state.power = power
    if isNear then
      Speech.queue(power and "Generator on. The crane has power." or "Generator off. The crane has no power.")
    end
  end
  if bridge ~= state.bridge then
    state.bridge = bridge
    if bridge then Speech.queue("The crane is in place. It makes a bridge across the river.") end
  end

  if not isNear then state.button, state.yaw = nil, nil; return end

  local btn = button_under(p)
  if btn ~= state.button then
    if btn then
      local msg = "On the " .. btn .. " crane button."
      if bridge then msg = msg .. " The crane is already in place." end
      Speech.queue(msg)
    elseif state.button then
      Speech.queue("Off the crane button.")
    end
    state.button = btn
    state.pressed = btn and 0 or nil
  end

  local yaw = safe(function() return c:K2_GetActorRotation().Yaw end, nil)
  if not yaw then return end
  if state.yaw == nil then state.yaw = yaw; return end
  local d = to_go(c, yaw)
  local before = to_go(c, state.yaw)
  local moved = math.abs(d - before) > 0.1
  -- On a button and the crane still hasn't moved after 2 seconds. (Don't judge
  -- by the save's generator flag alone: with it off, the crane was seen turning,
  -- 2026-12-20.)
  if state.pressed then
    state.pressed = state.pressed + 1
    if moved or bridge then state.pressed = nil
    elseif state.pressed >= 8 then
      state.pressed = nil
      Speech.queue("The crane isn't moving." .. (power and " Try the other button." or " The generator is off."))
    end
  end
  state.yaw = yaw
  if moved then
    state.still = 0
    local toward = d < before
    if not state.moving or toward ~= state.toward then
      state.moving, state.toward = true, toward
      state.lastStep = math.floor(d / STEP_DEG)
      Speech.queue((toward and "Crane turning toward the bridge, " or "Crane turning away from the bridge, ")
        .. math.floor(d + 0.5) .. " degrees to go.")
    else
      local step = math.floor(d / STEP_DEG)
      if step ~= state.lastStep and not bridge then
        state.lastStep = step
        Speech.queue(math.floor(d + 0.5) .. " degrees.")
      end
    end
  elseif state.moving then
    state.still = state.still + 1
    if state.still >= 3 then
      state.moving = false
      if not bridge then
        Speech.queue("Crane stopped, " .. math.floor(d + 0.5) .. " degrees from the bridge.")
      end
    end
  end
end

function Crane.start(speech)
  Speech = speech
  LoopAsync(250, function()
    ExecuteInGameThread(function() pcall(poll) end)
    return false
  end)
end

-- The button Postmouse stands on right now ("left" or "right"), or nil.
function Crane.on_button() return state.button end

return Crane
