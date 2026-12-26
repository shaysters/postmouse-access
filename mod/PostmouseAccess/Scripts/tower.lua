-- The clock tower's elevator (second letter), spoken. How the game works (read
-- from its blueprints: BP_ElevatorControlPanel, BP_PushButton_ActivateElevator,
-- BP_PushButton_Clocktower, BP_SimpleInteract_ControlPanelSwitch_*):
--   * The button on the tower's floor gives the elevator power while a wooden
--     cube lies on it. A cube is picked up with e and put down with e; near the
--     button it snaps on.
--   * The cabin has three levers, one per floor. With power the first one works.
--     The other two only work once a lever outside, higher up, was used. They
--     aren't needed: from floor 1 there's a way up to the nest on foot.
--   * The big button on the cabin's floor turns all the gear wheels and swings
--     the clock's hand while something is on it. When it stops, they stay as they
--     are, crooked. The way up was measured with everything at rest, so the mod
--     puts wheels and hand back to where they were when the level started.
-- The game shows all this with lights and movement only, so the mod says it.
local World = require("world")
local safe, valid = World.safe, World.valid

local Tower = {}
Tower.WORLD = "Level2_Clocktower_P"
local Speech
local FIRST_CUBE = "BP_PickUpAble_Box3_5"   -- the one the way to the button was made for

local function first(cls)
  local a = FindFirstOf(cls)
  return valid(a) and a or nil
end
local function elevator() return first("BP_ElevatorControlPanel_C") end
local function get(a, prop, default)
  if not a then return default end
  return safe(function() return a[prop] end, default)
end

local function attached_to(a)
  local o = safe(function() return a:GetAttachParentActor() end, nil)
  return valid(o) and World.class_name(o) or ""
end

-- The elevator's floor (0 is the ground), while it stands or where it's going.
function Tower.floor()
  local n = get(elevator(), "CurrentFloorID", nil)
  return type(n) == "number" and n or nil
end

-- What Postmouse carries: "cube" or nil.
function Tower.carrying()
  local p = World.player()
  if not p or safe(function() return p.CurrentAction end, 0) ~= 1 then return nil end
  local o = safe(function() return p.PickUp_Object end, nil)
  return valid(o) and World.class_name(o):find("PickUpAble_Box") and "cube" or nil
end

-- The cubes: the one on the power button, the one on the gears' button, and the
-- one to fetch (the usual one, or another that already lies closer to the button).
local function cubes(button)
  local onPower, onGears, fetch
  local b = button and World.location(button)
  for _, c in ipairs(FindAllOf("BP_PickUpAble_Box_C") or {}) do
    if valid(c) then
      local at = attached_to(c)
      if at == "BP_PushButton_ActivateElevator_C" then onPower = c
      elseif at == "BP_PushButton_Clocktower_C" then onGears = c end
      if World.name(c) == FIRST_CUBE and not fetch then fetch = c end
      local l = b and World.location(c)
      if l and math.abs(l.z - b.z) < 100 and (l.x - b.x) ^ 2 + (l.y - b.y) ^ 2 < 200 * 200 then fetch = c end
    end
  end
  return onPower, onGears, fetch
end

-- The step you're at: { key, actor, name }, or nil outside the tower. The game's
-- own goal marker goes by way of levers that aren't needed.
function Tower.step()
  if World.world_name() ~= Tower.WORLD then return nil end
  local e, button = elevator(), first("BP_PushButton_ActivateElevator_C")
  if not e or not button then return nil end
  local onPower, onGears, fetch = cubes(button)
  if (Tower.floor() or 0) > 0 then
    if onGears then return { key = "stop", actor = onGears, name = "the cube on the elevator's button" } end
    local birds = first("BP_Birds_C")
    return birds and { key = "nest", actor = birds, name = "the baby robins" } or nil
  end
  if Tower.carrying() then return { key = "carry", actor = button, name = "the power button on the floor" } end
  if not onPower then return fetch and { key = "cube", actor = fetch, name = "the wooden cube" } or nil end
  for _, s in ipairs(FindAllOf("BP_SimpleInteract_ControlPanelSwitch_Elevator_C") or {}) do
    if valid(s) and get(s, "ID") == 1 then return { key = "lever", actor = s, name = "the elevator's first lever" } end
  end
end

-- The power button when the next thing is to put the cube there, or the lever
-- to use: the three stand side by side, so it has to be the right one.
function Tower.near_step(pt)
  local s = Tower.step()
  if not s or (s.key ~= "carry" and s.key ~= "lever") then return nil end
  local l = World.location(s.actor)
  if l and math.abs(l.z - pt.z) < 150 and (l.x - pt.x) ^ 2 + (l.y - pt.y) ^ 2 < 200 * 200 then return l, s.key, s.key == "lever" and World.name(s.actor) or nil end
end
function Tower.on_button() return nil end
Tower.PLACE = "e: put the cube on the button"
Tower.PLACE_FROM = 60    -- from further away it falls beside the button (tested 2026-12-21)

-- ---------------------------------------------------------------- names for the scanner

function Tower.object_name(a)
  local c = World.class_name(a)
  if c == "BP_SimpleInteract_ControlPanelSwitch_Elevator_C" then
    local id = get(a, "ID")
    return "elevator lever " .. tostring(id) .. " of 3, to floor " .. tostring(id)
      .. (get(a, "bIsOnLocal", false) == true and "" or ", it has no power")
  elseif c == "BP_SimpleInteract_ControlPanelSwitch_Rafters_C" then
    return "lever that gives power to elevator lever " .. tostring(get(a, "ID"))
  elseif c == "BP_PickUpAble_Box_C" then
    local at = attached_to(a)
    return "wooden cube" .. (at == "BP_PushButton_ActivateElevator_C" and ", on the power button"
      or at == "BP_PushButton_Clocktower_C" and ", on the elevator's floor button" or "")
  elseif c == "BP_PushButton_ActivateElevator_C" then
    return "power button for the elevator, " .. (get(a, "bIsOn", false) == true and "pressed" or "not pressed")
  elseif c == "BP_PushButton_Clocktower_C" then
    return "big button on the elevator's floor, it turns the gear wheels"
  end
end

-- ---------------------------------------------------------------- the wheels

local rest = nil     -- { of = elevator's address, wheels = { { mesh, pitch, yaw, roll } } }
local function remember_rest(e)
  local id = safe(function() return e:GetAddress() end, 0)
  if rest and rest.of == id then return end
  if get(first("BP_PushButton_Clocktower_C"), "bIsOn", false) == true then return end
  rest = { of = id, wheels = {} }
  for _, g in ipairs(FindAllOf("BP_Gear_C") or {}) do
    local m = valid(g) and safe(function() return g.StaticMesh end, nil)
    if valid(m) then
      safe(function()
        local r = m.RelativeRotation
        rest.wheels[#rest.wheels + 1] = { mesh = m, p = r.Pitch, y = r.Yaw, r = r.Roll }
      end)
    end
  end
end
local function to_rest()
  if not rest then return end
  for _, w in ipairs(rest.wheels) do
    if valid(w.mesh) then
      safe(function() w.mesh:K2_SetRelativeRotation({ Pitch = w.p, Yaw = w.y, Roll = w.r }, false, {}, true) end)
    end
  end
  local h = first("BP_ClockHand_C")
  if h then safe(function() h.Timeline:SetPlaybackPosition(0.0, false, true) end) end
end

-- ---------------------------------------------------------------- what's going on

local GOAL = {
  cube = "The cube isn't on the button any more, so the elevator has no power. Your goal is the cube again.",
  carry = "Your goal is now the power button on the floor.",
  lever = "Your goal is now the first lever in the elevator. The guide leads you there.",
  nest = "Your goal is now the baby robins, at the very top. Press ] until you hear goals, then g.",
  stop = "While the wheels turn, the way up isn't safe. Your goal is the cube on the elevator's button: take it off.",
}
local state = {}

local function poll()
  if World.world_name() ~= Tower.WORLD then
    if next(state) then state = {} end
    rest = nil
    return
  end
  local p, e = World.player(), elevator()
  local l = p and World.location(p)
  local at = e and World.location(e)
  if not l or not at then return end
  remember_rest(e)
  World.step_back(p, at.z)

  local button = first("BP_PushButton_ActivateElevator_C")
  local onPower, onGears = cubes(button)
  local power = get(e, "bIsPoweredOn", false) == true
  local new = state.power == nil

  -- Picked up, put down, or snapped onto a button.
  local carry = Tower.carrying() ~= nil
  if not new and carry ~= state.carry then
    if carry then Speech.queue("You're carrying the cube. You can't jump or climb with it. e puts it down.") end
    state.down = not carry and 0 or nil
  end
  -- Put down: it takes about a second to fall into place.
  if state.down then
    state.down = state.down + 1
    if onPower then state.down = nil Speech.queue("The cube lies on the button, and the elevator has power.")
    elseif onGears then state.down = nil
    elseif state.down > 6 then state.down = nil Speech.queue("The cube is on the ground near you. e picks it up again.") end
  end
  -- (With the cube that's said below, or above.)
  if not new and power ~= state.power and not onPower then
    Speech.queue(power and "The elevator has power now." or "The elevator has no power now.")
  end
  -- Postmouse himself on the power button.
  local on = safe(function() return button:IsOverlappingActor(p) end, false) == true
  if on and not state.on and not carry and not onPower then
    Speech.queue("You're on the button that gives the elevator power. Something has to stay on it, such as a cube.")
  end
  state.power, state.carry, state.on, state.onPower = power, carry, on, onPower ~= nil

  -- The elevator.
  local moving, floor = get(e, "bForcedMovement", false) == true, Tower.floor() or 0
  local inside = math.abs(l.x - at.x) < 350 and math.abs(l.y - at.y) < 450 and math.abs(l.z - at.z) < 400
  if moving and not state.moving then
    state.from, state.said = state.z or at.z, 0
    state.up = safe(function() return e.TargetLocationHeights[floor + 1] end, at.z + 1) > at.z
    Speech.queue("The elevator goes " .. (state.up and "up" or "down") .. (inside and ". Stay where you are." or ", without you."))
  elseif state.moving and not moving then
    Speech.queue(floor == 0 and "The elevator is at the bottom." or "The elevator stops at floor " .. floor .. " of 3.")
  elseif moving and inside then
    local to = safe(function() return e.TargetLocationHeights[floor + 1] end, nil)
    if type(to) == "number" and math.abs(to - state.from) > 3000 then
      local part = math.floor((at.z - state.from) / (to - state.from) * 4)
      if part > state.said and part < 4 then state.said = part Speech.queue(part * 25 .. " percent.") end
    end
  end
  state.moving, state.z = moving, at.z

  -- The big button on the cabin's floor.
  local gears = get(first("BP_PushButton_Clocktower_C"), "bIsOn", false) == true and get(e, "ButtonPressed", false) == true
  if gears ~= (state.gears or false) then
    if gears then
      Speech.queue(onGears and "The cube lies on the elevator's button, and now all the tower's gear wheels keep turning."
        or "You're on the big button on the elevator's floor. All the tower's gear wheels turn while you stand here. Step off, the way up needs them still.")
    else
      to_rest()
      Speech.queue("The gear wheels stand still again.")
    end
    state.gears = gears
  end
  state.onGears = onGears ~= nil

  local s = Tower.step()
  if s and s.key ~= state.goal and not moving then
    -- (A cube put down on the way: "e picks it up again" says it all.)
    if state.goal and GOAL[s.key] and not (s.key == "cube" and state.goal == "carry") then Speech.queue(GOAL[s.key]) end
    state.goal = s.key
  end
end

function Tower.start(speech, log)
  Speech = speech
  require("sched").on_level(function() rest, state = nil, {} end)
  LoopAsync(250, function()
    ExecuteInGameThread(function()
      local ok, err = pcall(poll)
      if not ok and err ~= Tower.lastError then Tower.lastError = err if log then log("tower: " .. tostring(err)) end end
    end)
    return false
  end)
end

return Tower
