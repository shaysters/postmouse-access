-- Controller: the mod's keys on a gamepad, and spoken tips that name the
-- buttons instead of keys once you play with one.
--
-- The game itself already works with a controller (left stick walks, A jumps,
-- X interacts, B is the hearing sense, LT walks slowly, RT sprints, the d-pad
-- works the menus). While playing, the d-pad and the left stick button do
-- nothing in the game, so the mod's actions sit there; holding LT gives each a
-- second use. LT on its own only makes Postmouse walk slowly, so holding it
-- while standing changes nothing.
--
--   d-pad right / left        next / previous thing around you
--   LT + d-pad right / left   next / previous category
--   d-pad up                  guide on or off
--   LT + d-pad up             face the guide's next point, or what you picked
--   d-pad down                repeat (with the guide on: where its next point is)
--   LT + d-pad down           where am I
--   left stick button         a hint for what to do now
--   LT + left stick button    your task
--   LT + B                    is your goal in sight (B is also the game's hearing sense)
--   LT + LB / LT + RB         turn 45 degrees left / right
--   LT + RT                   turn around
--   View                      the mod's settings (d-pad moves and changes, View or B closes)
--   LT + View                 back to the last safe spot
--   right stick button        describe what's here
--   LT + right stick button   auto-walk on or off
-- (In a cutscene View is the game's skip, and the mod does nothing with it.)
-- In menus and conversations the game uses the d-pad, so there only these:
--   left stick button         repeat
--   LB / RB                   change a drop-down's value
--
-- The keys are read from the game's own input (IsInputKeyDown), polled every
-- 40 ms, so the mod notices what the game notices: nothing while the game
-- isn't the window in front.
local World = require("world")
local Pad = {}

Pad.mode = "keys"        -- "pad" once a controller was used last, "keys" after the keyboard
Pad.names = "xbox"       -- "xbox" or "ps": which button names the mod says

local NAMES = {
  xbox = { A = "A", B = "B", X = "X", Y = "Y", LT = "LT", RT = "RT", LB = "LB", RB = "RB",
    L3 = "the left stick button", R3 = "the right stick button", View = "View", Menu = "Menu" },
  ps = { A = "Cross", B = "Circle", X = "Square", Y = "Triangle", LT = "L2", RT = "R2", LB = "L1", RB = "R1",
    L3 = "L3", R3 = "R3", View = "Create", Menu = "Options" },
}
-- Set by main.lua: reads the setting.
Pad.names_from = nil
function Pad.name(b)
  local which = Pad.names_from and Pad.names_from() or Pad.names
  return (NAMES[which] or NAMES.xbox)[b] or b
end

local PAD_KEYS = {
  "Gamepad_DPad_Up", "Gamepad_DPad_Down", "Gamepad_DPad_Left", "Gamepad_DPad_Right",
  "Gamepad_LeftThumbstick", "Gamepad_RightThumbstick", "Gamepad_Special_Left", "Gamepad_Special_Right",
  "Gamepad_FaceButton_Bottom", "Gamepad_FaceButton_Right", "Gamepad_FaceButton_Left", "Gamepad_FaceButton_Top",
  "Gamepad_LeftShoulder", "Gamepad_RightShoulder", "Gamepad_LeftTrigger", "Gamepad_RightTrigger",
  "Gamepad_LeftStick_Up", "Gamepad_LeftStick_Down", "Gamepad_LeftStick_Left", "Gamepad_LeftStick_Right",
  "Gamepad_RightStick_Up", "Gamepad_RightStick_Down", "Gamepad_RightStick_Left", "Gamepad_RightStick_Right",
}
-- Keyboard keys that mean the keyboard is in use again.
local KEY_KEYS = { "W", "A", "S", "D", "SpaceBar", "E", "LeftShift", "LeftControl", "LeftAlt" }

local fkeys = nil
local function fkey(n)
  fkeys = fkeys or {}
  if not fkeys[n] then fkeys[n] = { KeyName = FName(n) } end
  return fkeys[n]
end

local down = {}            -- key name -> down at the last poll
local pc = nil
local function is_down(n)
  local ok, r = pcall(function() return pc:IsInputKeyDown(fkey(n)) end)
  return ok and r == true
end
-- Whether a gamepad key is down right now (for other scripts, e.g. sprinting).
function Pad.down(n)
  pc = World.controller()
  return pc ~= nil and is_down(n)
end
-- The keyboard was used (the mod's own key bindings call this).
function Pad.used_keys() Pad.mode = "keys" end

-- Called with the action's name when its button is pressed; set by main.lua.
Pad.act = nil
-- Context, set by main.lua: in_world(), menu_open(), dialogue_open(), settings_open().
Pad.ctx = {}

local function short(n) return (n:gsub("^Gamepad_", "")) end

local function pressed(n)
  local c = Pad.ctx
  local act = Pad.act
  if not act then return end
  local lt = down.Gamepad_LeftTrigger
  local k = short(n)
  -- In a cutscene View skips it (the game's own): the mod leaves View alone then.
  if k == "Special_Left" and c.cutscene and c.cutscene() then return end
  if c.settings_open and c.settings_open() then
    if k == "DPad_Up" then act("settings_up") elseif k == "DPad_Down" then act("settings_down")
    elseif k == "DPad_Left" then act("settings_left") elseif k == "DPad_Right" then act("settings_right")
    elseif k == "Special_Left" or k == "FaceButton_Right" then act("settings") end
    return
  end
  if (c.menu_open and c.menu_open()) or (c.dialogue_open and c.dialogue_open()) or not (c.in_world and c.in_world()) then
    if k == "LeftThumbstick" then act("repeat")
    elseif k == "RightThumbstick" then act("describe")
    elseif k == "LeftShoulder" then act("combo_left") elseif k == "RightShoulder" then act("combo_right") end
    return
  end
  local map = lt and {
    DPad_Right = "category_next", DPad_Left = "category_prev", DPad_Up = "face", DPad_Down = "where_am_i",
    LeftThumbstick = "task", FaceButton_Right = "goal", LeftShoulder = "turn_left", RightShoulder = "turn_right",
    RightTrigger = "turn_around", Special_Left = "rescue", RightThumbstick = "autowalk",
  } or {
    DPad_Right = "item_next", DPad_Left = "item_prev", DPad_Up = "guide", DPad_Down = "repeat",
    LeftThumbstick = "hint", Special_Left = "settings", RightThumbstick = "describe",
  }
  if map[k] then act(map[k]) end
end

local function poll()
  pc = World.controller()
  if not pc then return end
  local any = false
  for _, n in ipairs(PAD_KEYS) do
    local d = is_down(n)
    if d then any = true end
    if d and not down[n] then
      Pad.mode = "pad"
      down[n] = true
      local ok, err = pcall(pressed, n)
      if not ok then print("[PostmouseAccess] pad: " .. tostring(err) .. "\n") end
    else down[n] = d end
  end
  if not any and Pad.mode == "pad" then
    for _, n in ipairs(KEY_KEYS) do
      if is_down(n) then Pad.mode = "keys" break end
    end
  end
end

function Pad.start()
  LoopAsync(40, function()
    ExecuteInGameThread(function() pcall(poll) end)
    return false
  end)
end

-- ------------------------------------------------------------------ wording
-- What the mod says names keys. Played with a controller, the same lines name
-- the buttons. Only the mod's own lines go through this, never the game's
-- text (dialogue, menus, task), so a character's words are never changed.
local function rules()
  local n = Pad.name
  local dpad = function(d) return d .. " on the d-pad" end
  local lt = function(b) return n("LT") .. " plus " .. b end
  return {
    -- The game's key list (the controls screen is a picture), from its own controller bindings.
    { plain = true, "Move: w, a, s and d. Jump: space. Sprint: left shift. Walk: left control. " ..
      "Interact: e, to talk, pick up, and grab on to climb. Hearing sense: left alt. Throw: middle mouse button. " ..
      "Skip a cutscene: c. Pause: escape or tab. Look around: the mouse. " ..
      "In menus: arrows or w, a, s and d to move, enter, space or e to select, escape or backspace to go back.",
      "Move: the left stick. Jump: " .. n("A") .. ". Sprint: " .. n("RT") .. " or " .. n("RB") .. ". Walk: " .. n("LT") .. " or " .. n("LB") .. ". " ..
      "Interact: " .. n("X") .. ", to talk, pick up, and grab on to climb. Hearing sense: " .. n("B") .. ". Throw: " .. n("Y") .. ". " ..
      "Skip a cutscene: " .. n("View") .. ". Pause: " .. n("Menu") .. ". Look around: the right stick; clicking it puts the camera behind Postmouse. " ..
      "In menus: the d-pad to move, " .. n("A") .. " to select, " .. n("B") .. " to go back. " ..
      n("LB") .. " and " .. n("RB") .. " change a drop-down, and " .. n("L3") .. " repeats." },
    { "keeps w forward", "keeps the stick's forward pointing ahead" },
    { "Left and Right change a value, Up and Down go through the list, o closes it",
      "Left and right on the d-pad change a value, up and down go through the list, " .. n("View") .. " or " .. n("B") .. " closes it" },
    { "w goes up, s goes down, a and d go sideways, and e lets go",
      "the stick forward goes up, back goes down, left and right go sideways, and " .. n("X") .. " lets go" },
    { "w goes up, s down, a and d sideways", "the stick forward goes up, back down, left and right sideways" },
    { "try a or d", "try the stick left or right" },
    { "with the arrow keys, then", "with left and right on the d-pad, then" },
    { "press right arrow to hear Yes", "press right on the d-pad to hear Yes" },
    { "with the left arrow", "with left on the d-pad" },
    { "Page Down", "Right on the d-pad" },
    -- Walking and running.
    { "hold shift and w", "hold " .. n("RT") .. " and push the stick forward" },
    { "tap a or d", "tap the stick left or right" },
    { "tap a", "tap the stick left" },
    { "tap d", "tap the stick right" },
    { "hold w and shift", "push the stick forward and hold " .. n("RT") },
    { "w and shift", "the stick and " .. n("RT") },
    { "hold shift as well as w", "hold " .. n("RT") .. " as well as the stick forward" },
    { "hold w and jump", "push the stick forward and press " .. n("A") },
    { "holding w", "pushing the stick forward" },
    { "hold only w", "push the stick only forward" },
    { "hold w", "push the stick forward" },
    { "hold s", "pull the stick back" },
    { "hold a or d", "push the stick left or right" },
    { "hold a", "push the stick left" },
    { "hold d", "push the stick right" },
    { "let go of w", "let go of the stick" },
    { "let go of s", "let go of the stick" },
    { "let go of a", "let go of the stick" },
    { "let go of d", "let go of the stick" },
    { "left shift", n("RT") },
    { "shift", n("RT") },
    { "holding control", "holding " .. n("LT") },
    { "left alt", n("B") },
    { "backspace", lt(n("View")) },
    { "space", n("A") },
    { "press enter", "press " .. n("A") },
    { "press c to skip", "press " .. n("View") .. " to skip" },
    -- The mod's own keys.
    { "press %]", "press " .. lt(dpad("right")) },
    { "press %[", "press " .. lt(dpad("left")) },
    { "shift and g", lt(n("R3")) },
    { "press g", "press " .. dpad("up") },
    { "then g", "then " .. dpad("up") },
    { "use g", "use " .. dpad("up") },
    { "and g to", "and " .. dpad("up") .. " to" },
    { "press t", "press " .. lt(n("L3")) },
    { "press i", "press " .. n("L3") },
    { "Press l to hear the picture described", "Press " .. n("R3") .. " to hear the picture described" },
    { "l says the description again", n("R3") .. " says the description again" },
    { "and l describes the picture", "and " .. n("R3") .. " describes the picture" },
    { "on a key press: l", "on a button press: " .. n("R3") },
    { "up arrow says which way you face", lt(dpad("up")) .. " says which way you face" },
    { "Left and Right go through the mod's sounds", "Left and right on the d-pad go through the mod's sounds" },
    { "Tap a or d towards them", "Push the stick towards them" },
    { "press h", "press " .. lt(n("B")) },
    { "press o", "press " .. n("View") },
    { "press e", "press " .. n("X") },
    { "then e", "then " .. n("X") },
    { "e lets go", n("X") .. " lets go" },
    { "e puts", n("X") .. " puts" },
    { "what e does", "what " .. n("X") .. " does" },
    { "says e:", "says " .. n("X") .. ":" },
  }
end
-- Each rule matches whole words, in any of: lower case, Capitalised.
local function cap(s) return (s:gsub("^%l", string.upper)) end
local function apply(text, pat, rep)
  -- Word edges only where the rule starts or ends with a letter ("press ]" ends in a bracket).
  local head = pat:match("^%a") and "%f[%w]" or ""
  local tail = pat:match("%a$") and "%f[^%w']" or ""
  for _, v in ipairs({ { pat, rep }, { cap(pat), cap(rep) } }) do
    text = text:gsub(head .. v[1] .. tail, (v[2]:gsub("%%", "%%%%")))
  end
  return text
end
function Pad.wording(text)
  if Pad.mode ~= "pad" or type(text) ~= "string" then return text end
  for _, r in ipairs(rules()) do
    if r.plain then
      local i, j = text:find(r[1], 1, true)
      if i then text = text:sub(1, i - 1) .. r[2] .. text:sub(j + 1) end
    else text = apply(text, r[1], r[2]) end
  end
  -- A lone e is always the interact key: "e: talk to Pablo", "e picks it up again".
  text = text:gsub("^e%f[^%w']", Pad.name("X")):gsub("([%s%(])e%f[^%w']", "%1" .. Pad.name("X"))
  return text
end

return Pad
