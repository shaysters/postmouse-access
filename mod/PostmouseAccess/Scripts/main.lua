-- Postmouse Access: screen reader support for Postmouse (UE 4.26, UE4SS).
local VERSION = "0.9.1"

local function mod_dir()
  local src = debug.getinfo(1, "S").source:gsub("^@", "")
  src = src:gsub("/", "\\")
  -- ...\Mods\PostmouseAccess\Scripts\main.lua -> ...\Mods\PostmouseAccess\
  return src:match("^(.*\\)Scripts\\[^\\]+$") or ".\\Mods\\PostmouseAccess\\"
end

local DIR = mod_dir()
package.path = DIR .. "Scripts\\?.lua;" .. package.path

require("keep").install(DIR .. "Scripts\\")   -- before anything touches the game (see keep.lua)

-- All of the mod's Lua runs on the game thread from here on (see sched.lua).
require("sched").install()

local Speech = require("speech")
pcall(function() require("native").set_dir(DIR) end)
local Log = function(msg) print("[PostmouseAccess] " .. tostring(msg) .. "\n") end
do
  local ok, on, err = pcall(function() return require("native").guard() end)
  if not (ok and on) then Log("no hook guard: " .. tostring(ok and err or on)) end
end

Log("version " .. VERSION .. ", folder " .. DIR)
-- A silent test run. One-shot: the file is
-- deleted when read, so a normal start is never silent.
do
  local f = io.open(DIR .. "dev_mute.txt", "r")
  if f then f:close(); os.remove(DIR .. "dev_mute.txt"); Speech.muted = true end
end
if Speech.init(DIR) then
  -- The pipe thread needs a moment to start. Said straight away, during the
  -- startup movie, not on the first heartbeat (which comes after the movie).
  require("sched").early(250, function()
    Speech.say("Postmouse Access " .. VERSION .. " loaded.")
    -- The startup movie plays while the mod loads; describe it.
    Speech.queue("Splash screen. The Critters Collective logo: white cartoon creatures huddled together. " ..
      "Then The Animation Workshop: a rearing horse drawn in white lines. " ..
      "Then the Game Hub Scandinavia and Sonic College logos. Then loading.")
  end)
end

-- Announce level changes.
local lastWorld = ""
local function world_name()
  local ok, name = pcall(function()
    local pc = FindFirstOf("PlayerController")
    if not pc or not pc:IsValid() then return "" end
    local world = pc:GetWorld()
    if not world or not world:IsValid() then return "" end
    return world:GetFullName()
  end)
  return ok and name or ""
end

LoopAsync(500, function()
  local name = world_name()
  if name ~= "" and name ~= lastWorld then
    lastWorld = name
    Log("world: " .. name)
  end
  return false
end)

local Menu = require("menu")
Menu.start(Speech, Log)

-- Mod keys. The game uses WASD, E, C, Space, Shift, Ctrl, Alt, Tab, Escape,
-- Enter and Backspace, so the mod stays off those.
local Dialogue = require("dialogue")
local okMissable, Missable = pcall(require, "missable")
if okMissable then Missable.start(Speech) else Log("missable failed to load: " .. tostring(Missable)) end
Dialogue.on_end = function(speakers)
  if okMissable then Missable.talk_ended(speakers) end
  if require("world").talk_ended(speakers) then
    Speech.queue("Your goal is now the lookout in the treetops. Press ] until you hear goals, then g, and the guide leads you there.")
  elseif speakers["Pablo"] and require("world").firefly_out() then
    Speech.queue("Your goal is now the cellar entrance. Press ] until you hear goals, then g, and the guide leads you there.")
  end
end
Dialogue.start(Speech, Log)

local Scanner = require("scanner")
Scanner.start(Speech, Log)

-- Auto-walk: the guide and the climbing help speak through it, in fewer words while it's on.
local okAuto, Auto = pcall(require, "autowalk")
if not okAuto then Log("auto-walk failed to load: " .. tostring(Auto)) end
local WalkSpeech = okAuto and Auto.wrap(Speech) or Speech

local okClimb, Climb = pcall(require, "climb")
if okClimb then Climb.start(WalkSpeech) else Log("climb failed to load: " .. tostring(Climb)) end

-- In the world means no menu and no dialogue on screen.
-- In the world means in a game level (not the main menu scene, where the
-- splash, loading and opening scene happen) with no menu or dialogue up.
local function in_world()
  if Menu.current_section() or Dialogue.open then return false end
  local world = require("world").world_name()
  return world ~= "" and world ~= "MainMenu_P"
end

-- o: the mod's settings, a list worked with the arrow keys.
local Settings = require("settings")
Settings.start(Speech, DIR)

-- Controller: the same actions on gamepad buttons (see pad.lua), and spoken
-- tips that name buttons once a controller is in use.
local Pad = require("pad")
Pad.names_from = function() return Settings.get("pad_names") == 1 and "ps" or "xbox" end
-- With the small keyboard setting, tips name period instead of Page Down.
local SMALL = {
  { "Page Down", "period" },
}
Speech.wording = function(text)
  text = Pad.wording(text)
  if Pad.mode == "pad" or Settings.get("keys") ~= 1 or type(text) ~= "string" then return text end
  for _, r in ipairs(SMALL) do
    local i, j = text:find(r[1], 1, true)
    while i do
      -- At the start of a sentence: "Period picks the nearest."
      local rep = r[2]
      if i == 1 or text:sub(1, i - 1):match("[%.%?!]%s+$") then rep = rep:gsub("^%l", string.upper) end
      text = text:sub(1, i - 1) .. rep .. text:sub(j + 1)
      i, j = text:find(r[1], i + #rep, true)
    end
  end
  return text
end
-- Every mod key: also notes that the keyboard is in use.
local function bind(k, a, b)
  if b then RegisterKeyBind(k, a, function() Pad.used_keys() b() end)
  else RegisterKeyBind(k, function() Pad.used_keys() a() end) end
end
bind(Key.O, function() if in_world() then Settings.toggle() else Settings.close() end end)

local okHearing, Hearing = pcall(require, "hearing")
if okHearing then
  Hearing.start(Speech)
  bind(Key.H, function() if in_world() then ExecuteInGameThread(function() Hearing.say_goal() end) end end)
else
  Log("hearing failed to load: " .. tostring(Hearing))
end

local okHud, Hud = pcall(require, "hud")
if okHud then
  Hud.start(Speech)
  bind(Key.T, function() if in_world() then ExecuteInGameThread(function() Hud.say_task() end) end end)
else
  Log("hud failed to load: " .. tostring(Hud))
end

-- Cutscene descriptions.
local okScenes, Scenes = pcall(require, "scenes")
if okScenes then Scenes.start(Speech, Log) else Log("scenes failed to load: " .. tostring(Scenes)) end
local okPlaces, Places = pcall(require, "places")
if okPlaces then Places.start(Speech, Log) else Log("places failed to load: " .. tostring(Places)) end
local function describe()
  if Menu.describe_picture() then return end
  ExecuteInGameThread(function()
    if okScenes and Scenes.describe() then return end
    local look = in_world() and Scanner.character_picture()
    if Settings.get("describe") == 0 then Speech.say("Descriptions are off. You can turn them on in the settings.")
    elseif look then
      Speech.say(look)
      if okPlaces then Places.describe(true) end
    elseif in_world() and okPlaces and Places.describe() then return
    elseif in_world() then Speech.say("Nothing to describe here.") end
  end)
end

-- The crane puzzle: power, buttons, which way the crane turns, bridge in place.
local okCrane, Crane = pcall(require, "crane")
if okCrane then Crane.start(Speech) else Log("crane failed to load: " .. tostring(Crane)) end

-- The bed puzzle in the bedroom: power, buttons, the bed going up and down.
local okBed, Bed = pcall(require, "bed")
if okBed then Bed.start(Speech) else Log("bed failed to load: " .. tostring(Bed)) end

-- The clock tower's elevator: cube, power, levers, gear wheels.
local okTower, Tower = pcall(require, "tower")
if okTower then Tower.start(Speech, Log) else Log("tower failed to load: " .. tostring(Tower)) end

-- The cat chase in the third letter: a slower cat, the guide, where the cat is.
local okChase, Chase = pcall(require, "chase")
if okChase then Chase.start(Speech, Log, Settings) else Log("chase failed to load: " .. tostring(Chase)) end

-- Saves when a new letter starts, which the game itself does much later.
local okProgress, Progress = pcall(require, "progress")
if okProgress then Progress.start(Speech, Log) else Log("progress failed to load: " .. tostring(Progress)) end

-- i: a hint for the current story step; press again for more detail.
local okHints, Hints = pcall(require, "hints")
if okHints then
  Hints.start(Speech)
  bind(Key.I, function() if in_world() then Hints.say() end end)
else
  Log("hints failed to load: " .. tostring(Hints))
end


-- l: describe the picture on screen (a stamp you've opened in the album), the cutscene, or the character here.
bind(Key.L, function() describe() end)

local function repeat_any()
  if Menu.current_section() and Menu.repeat_focus() then return end
  if Dialogue.repeat_line() then return end
  local G = package.loaded.guide
  if in_world() and G and G.active then ExecuteInGameThread(function() G.where_next() end); return end
  if in_world() and Scanner.selected then Scanner.repeat_item(); return end
  Speech.repeat_last()
end
bind(Key.R, repeat_any)
-- Turning by hand stops auto-walk (the guide stays on).
local function turn(d)
  local on = okAuto and Auto.active
  if on then Auto.stop() end
  Scanner.turn(d)
  if on then Speech.queue("Auto-walk off. The guide is still on.") end
end
local function left()
  if Menu.change_combo(-1) then return end
  if in_world() and not Settings.change(-1) then turn(-45) end
end
local function right()
  if Menu.change_combo(1) then return end
  if in_world() and not Settings.change(1) then turn(45) end
end
bind(Key.LEFT_ARROW, function() Dialogue.choose(1) left() end)
bind(Key.RIGHT_ARROW, function() Dialogue.choose(2) right() end)
bind(Key.DOWN_ARROW, function() Dialogue.choose(2) if in_world() and not Settings.move(1) then turn(180) end end)
bind(Key.UP_ARROW, function() Dialogue.choose(1) if in_world() and not Settings.move(-1) then Scanner.say_facing() end end)

-- Scanner: Page Down / Page Up step through things, nearest first;
-- ] and [ change category; slash turns you to face the selected thing; z is where am I.
bind(Key.PAGE_DOWN, function() if in_world() then Scanner.next_item(1) end end)
bind(Key.PAGE_UP, function() if in_world() then Scanner.next_item(-1) end end)
-- The same on a keyboard with no Page Up and Page Down: period and comma (they always work).
bind(Key.OEM_PERIOD, function() if in_world() then Scanner.next_item(1) end end)
bind(Key.OEM_COMMA, function() if in_world() then Scanner.next_item(-1) end end)
bind(Key.OEM_SIX, function() if in_world() then Scanner.next_category(1) end end)
bind(Key.OEM_FOUR, function() if in_world() then Scanner.next_category(-1) end end)
-- Darkvision's keys for the same thing: Ctrl+Page Down / Ctrl+Page Up.
bind(Key.PAGE_DOWN, { ModifierKey.CONTROL }, function() if in_world() then Scanner.next_category(1) end end)
bind(Key.PAGE_UP, { ModifierKey.CONTROL }, function() if in_world() then Scanner.next_category(-1) end end)
local function face()
  if not in_world() then return end
  local G = package.loaded.guide
  if G and G.active then ExecuteInGameThread(function() G.face_next() end) else Scanner.face_selected() end
end
bind(Key.OEM_TWO, face)
bind(Key.Z, function() if in_world() then Scanner.where_am_i() end end)

-- Guided path: g starts or stops a route to the selected scanner item.
-- While guiding, slash faces the next point and r says where it is.
-- Loaded safely: if it fails, menus, dialogue and the scanner still work.
local okGuide, Guide = pcall(require, "guide")
if okGuide then
  Guide.dir = DIR
  Guide.start_loop(WalkSpeech, Log)
  if okAuto then Auto.start(Speech, Log, Guide) end
  -- Shift+g: Postmouse walks the route by himself.
  bind(Key.G, { ModifierKey.SHIFT }, function()
    if okAuto and in_world() then ExecuteInGameThread(function() Auto.toggle(Scanner.selected) end) end
  end)
  bind(Key.G, function()
    if Pad.down("LeftShift") or Pad.down("RightShift") then return end
    if in_world() then ExecuteInGameThread(function() Guide.toggle(Scanner.selected) end) end
  end)
else
  Log("guided path failed to load: " .. tostring(Guide))
end

-- Backspace: back to the last safe spot, after a fall or when stuck.
local go_back
local okRescue, Rescue = pcall(require, "rescue")
if okRescue then
  Rescue.start(Speech, Log)
  Rescue.on_back = function() if okGuide then Guide.after_rescue() end end
  Rescue.on_fall = function(m, feet)
    if okGuide and Guide.expected_landing(feet) then return end
    if package.loaded.run and package.loaded.run.active() then return end   -- in the chase it jumps down on purpose
    if okAuto and Auto.active then Speech.queue("You fell " .. require("world").meters(m) .. ".") return end
    if m > 13 then Speech.queue("You fell too far. The game puts you back up in a moment.") return end
    Speech.queue("You fell " .. require("world").meters(m) .. ". Backspace puts you back up.")
  end
  go_back = function()
    local on = okAuto and Auto.active
    if on then Auto.stop() end
    Rescue.go_back()
    if on then Speech.queue("Auto-walk off.") end
  end
  bind(Key.BACKSPACE, function()
    if in_world() then ExecuteInGameThread(go_back) end
  end)
else
  Log("rescue failed to load: " .. tostring(Rescue))
end

-- The controller's buttons: the same actions as the keys above.
local function world_only(f) return function() if in_world() then f() end end end
local ACTIONS = {
  item_next = world_only(function() Scanner.next_item(1) end),
  item_prev = world_only(function() Scanner.next_item(-1) end),
  category_next = world_only(function() Scanner.next_category(1) end),
  category_prev = world_only(function() Scanner.next_category(-1) end),
  guide = world_only(function() if okGuide then ExecuteInGameThread(function() Guide.toggle(Scanner.selected) end) end end),
  face = face,
  ["repeat"] = repeat_any,
  where_am_i = world_only(function() Scanner.where_am_i() end),
  hint = world_only(function() if okHints then Hints.say() end end),
  task = world_only(function() if okHud then ExecuteInGameThread(function() Hud.say_task() end) end end),
  goal = world_only(function() if okHearing then ExecuteInGameThread(function() Hearing.say_goal() end) end end),
  turn_left = world_only(function() turn(-45) end),
  turn_right = world_only(function() turn(45) end),
  turn_around = world_only(function() turn(180) end),
  settings = function() if in_world() then Settings.toggle() else Settings.close() end end,
  settings_up = function() Settings.move(-1) end,
  settings_down = function() Settings.move(1) end,
  settings_left = function() Settings.change(-1) end,
  settings_right = function() Settings.change(1) end,
  rescue = world_only(function() if okRescue then ExecuteInGameThread(go_back) end end),
  describe = function() describe() end,
  autowalk = world_only(function() if okAuto and okGuide then ExecuteInGameThread(function() Auto.toggle(Scanner.selected) end) end end),
  combo_left = function() Menu.change_combo(-1) end,
  combo_right = function() Menu.change_combo(1) end,
}
Pad.act = function(name)
  local f = ACTIONS[name]
  if f then f() end
end
Pad.ctx = {
  in_world = in_world,
  menu_open = function() return Menu.current_section() ~= nil end,
  dialogue_open = function() return Dialogue.open == true end,
  settings_open = function() return Settings.is_open() end,
  cutscene = function()
    local p = require("world").player()
    return p ~= nil and require("world").safe(function() return p.bIsInCutscene == true end, false)
  end,
}
if okAuto then
  Auto.paused = function()
    if not in_world() or Settings.is_open() or Pad.ctx.cutscene() then return true end
    local p = require("world").player()
    return p == nil or require("world").safe(function() return p.bIsTalking == true end, false)
  end
  Auto.chase = function() local R = package.loaded.run return R ~= nil and R.active() end
end
Pad.start()

-- Dev-only research tools; absent from release builds.
local devOk, Dev = pcall(require, "dev")
if devOk and Dev then
  Dev.start(DIR, Speech, Log)
else
  Log("dev tools not present")
end
