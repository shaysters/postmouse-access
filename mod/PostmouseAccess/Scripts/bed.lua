-- The bed puzzle in the bedroom (second letter), spoken. How the game works (read
-- from its blueprints: BP_PushButton_Bedroom, BP_ChildBed, BP_ControlPanel):
--   * The bed goes up while you stand on one floor button and down while you
--     stand on the other, and stops when you step off.
--   * Both buttons only work while one switch on the control panel is on. The five
--     switches there exclude each other. A button notices the switch when you step
--     on it, not while you stand on it.
--   * The up button's cap is missing. It lies on a shelf. Picked up with e, and put
--     down (e again) on its place or right in front of it, it snaps in. While
--     carrying it Postmouse is slow, can't jump, and e does nothing but put it down.
-- The game shows all this with lights and movement only, so the mod says it.
local World = require("world")
local safe, valid = World.safe, World.valid

local Bed = {}
local Speech

local STEP = 20        -- progress every 20 percent
local state = { button = nil, power = nil, cap = nil, pos = nil, moving = false, still = 0, step = nil }

local function first(cls)
  local a = FindFirstOf(cls)
  return valid(a) and a or nil
end

local function buttons()
  local up, down
  for _, b in ipairs(FindAllOf("BP_PushButton_Bedroom_C") or {}) do
    if valid(b) then
      if safe(function() return b.bIsUp end, false) == true then up = b else down = b end
    end
  end
  return up, down
end

-- How far up the bed is, 0 to 100, or nil.
function Bed.height()
  local bed = first("BP_ChildBed_C")
  if not bed then return nil end
  return safe(function()
    local m = bed.SK_Mattress
    return m:GetPosition() / m.AnimationData.AnimToPlay.SequenceLength * 100
  end, nil)
end

function Bed.power()
  local up, down = buttons()
  local b = down or up
  if not b then return nil end
  return safe(function() return b.PowerSource.bIsOn end, nil)
end

-- What Postmouse carries: "button", "something", or nil.
function Bed.carrying()
  local p = World.player()
  if not p then return nil end
  local o = safe(function() return p.PickUp_Object end, nil)
  if not valid(o) then return nil end
  if World.class_name(o):find("MissingButton") and not safe(function() return o:IsActorBeingDestroyed() end, false) then return "button" end
  -- The game keeps pointing at things that are gone, so look at the pose too.
  return safe(function() return p.CurrentAction end, 0) == 1 and "something" or nil
end

-- The step of the puzzle you're at: { key, actor, name }, or nil outside the
-- bedroom. The game's own goal marker stays on the buttons all along.
local seen = false   -- been at the buttons
function Bed.step()
  local up, down = buttons()
  if not (up and down) then seen = false return nil end
  local h = Bed.height()
  if h and h >= 98 then
    local hole = first("BP_SimpleInteract_CrawlThroughHole_ChangeLevel_C")
    if hole then return { key = "exit", actor = hole, name = "the pipe in the ceiling" } end
  end
  local cap = safe(function() return up.bHasButton end, false) == true
  if Bed.carrying() == "button" then seen = true return { key = "carry", actor = up, name = "the place of the missing button" } end
  local power = Bed.power()
  if power or cap then seen = true end
  if not seen then
    local l, q = World.location(World.player()), World.location(up)
    if l and q and math.abs(l.z - q.z) < 200 and (l.x - q.x) ^ 2 + (l.y - q.y) ^ 2 < 250 * 250 then seen = true end
    if not seen then return { key = "visit", actor = down, name = "the two buttons on the floor" } end
  end
  if not power then
    for _, s in ipairs(FindAllOf("BP_SimpleInteract_ControlPanelSwitch_Bedroom_C") or {}) do
      if valid(s) and safe(function() return s.ID end, nil) == 1 then return { key = "power", actor = s, name = "the control panel" } end
    end
  end
  if not cap then
    local m = first("BP_PickUpAble_MissingButton_C")
    if m then return { key = "cap", actor = m, name = "the loose button" } end
  end
  return { key = "ride", actor = up, name = "the bed's up button" }
end

Bed.PLACE = "e: put the button in its place"
Bed.PLACE_FROM = 80
-- Which floor button you stand on: "up", "down" or nil.
function Bed.on_button() return state.button end
-- The up button when the next thing is to put the loose one there or to stand on
-- it, or the switch to use: the five stand side by side.
function Bed.near_step(pt)
  local s = Bed.step()
  if not s or (s.key ~= "carry" and s.key ~= "ride" and s.key ~= "power") then return nil end
  local l = World.location(s.actor)
  if l and math.abs(l.z - pt.z) < 150 and (l.x - pt.x) ^ 2 + (l.y - pt.y) ^ 2 < 200 * 200 then return l, s.key, s.key == "power" and World.name(s.actor) or nil end
end

local GOAL = {
  power = "The buttons need power. Your goal is now the control panel. Press ] until you hear goals, then g, and the guide leads you there.",
  cap = "The up button's cap is missing. Your goal is now the loose button.",
  carry = "Your goal is now its place at the bed.",
  ride = "Now step onto the up button and stay there.",
  exit = "Your goal is now the pipe in the ceiling. The bed stays up: you can climb up its mattress.",
}

local function percent(h) return math.floor(h / 10 + 0.5) * 10 .. " percent up" end

local function poll()
  local up, down = buttons()
  local p = World.player()
  if not p or not (up or down) then state.power, state.cap, state.pos, state.button, state.goal, state.carry = nil, nil, nil, nil, nil, nil return end
  World.step_back(p)
  local power = Bed.power()
  local cap = up and safe(function() return up.bHasButton end, false) == true
  -- Which switch is on: turning one on turns the others off.
  local on
  for _, s in ipairs(FindAllOf("BP_SimpleInteract_ControlPanelSwitch_Bedroom_C") or {}) do
    if valid(s) and safe(function() return s.bIsOn end, false) == true then on = safe(function() return s.ID end, nil) end
  end
  if state.power ~= nil and on ~= state.on then
    Speech.queue(on and ("Switch " .. (5 - on) .. " of 5 from the left is on, the others are off.") or "All five switches are off.")
  end
  state.on = on
  local h = Bed.height()
  if state.power == nil then state.power, state.cap = power, cap end   -- first look after loading
  if power ~= state.power then
    state.power = power
    Speech.queue(power and "The buttons for the bed have power now." or "The buttons for the bed have no power now.")
  end
  if cap ~= state.cap then
    state.cap = cap
    if cap then Speech.queue("The button snaps into place. Now there are two: one for up, one for down.") end
  end

  local btn
  for name, b in pairs({ up = up, down = down }) do
    if safe(function() return b:IsOverlappingActor(p) end, false) == true then btn = name end
  end
  -- Picked up, or put down.
  local carry = Bed.carrying() == "button"
  if carry ~= (state.carry or false) then
    state.carry = carry
    if carry then Speech.queue("You're carrying the button. You can't jump or climb with it. e puts it down.")
    elseif not cap then Speech.queue("The button is on the ground in front of you. e picks it up again.") end
  end
  if btn ~= state.button then
    state.button, state.pressed = btn, btn and 0 or nil
    if btn then
      local msg = "On the bed's " .. btn .. " button."
      if btn == "up" and not cap then msg = "The bed's up button belongs here, but its cap is missing."
      elseif not power then msg = msg .. " Nothing happens: it has no power." end
      Speech.queue(msg)
    end
  end

  local s = Bed.step()
  -- (Up at the top, first "The bed is all the way up.")
  if s and s.key ~= state.goal and not (s.key == "exit" and state.moving) then
    if state.goal and GOAL[s.key] and not (s.key == "ride" and state.goal == "exit") then Speech.queue(GOAL[s.key]) end
    state.goal = s.key
  end
  if not h then return end
  if state.pos == nil then state.pos = h return end
  local moved = math.abs(h - state.pos) > 0.05
  local goingUp = h > state.pos
  state.pos = h
  if moved then
    state.still = 0
    local step = math.floor(h / STEP + 0.5)
    if not state.moving or goingUp ~= state.up then
      state.moving, state.up, state.step = true, goingUp, step
      Speech.queue(goingUp and "The bed goes up." or "The bed goes down.")
    elseif step ~= state.step and step > 0 and step * STEP < 100 then
      state.step = step
      Speech.queue(math.floor(step * STEP) .. " percent.")
    end
  elseif state.moving then
    state.still = state.still + 1
    if state.still >= 3 then
      state.moving = false
      Speech.queue(h >= 98 and "The bed is all the way up." or h <= 2 and "The bed is all the way down." or "The bed stops, " .. percent(h) .. ".")
    end
  end
end

function Bed.start(speech)
  Speech = speech
  LoopAsync(250, function()
    ExecuteInGameThread(function() pcall(poll) end)
    return false
  end)
end

return Bed
