-- Menu reading for Postmouse's single menu widget (WBP_PauseMenu).
-- The game moves focus itself (keyboard and gamepad); we speak whatever gets focus.
local Keep = require("keep")
local Menu = {}

local Speech, Log

local UI = "/Game/PostMouse/Blueprints/UI/"

-- Buttons are pictures with no text, so we name them from the widget name.
local BUTTONS = {
  MainMenu_Continue = "Continue",
  MainMenu_NewGame = "New game",
  MainMenu_LevelSelect = "Level select",
  MainMenu_Stamps = "Stamps",
  MainMenu_Settings = "Settings",
  MainMenu_Quit = "Quit to desktop",
  LevelSelect_Courtyard = "Yellow Woods",
  LevelSelect_Bedroom = "August's bedroom",
  LevelSelect_Rafters = "Rafters",
  LevelSelect_Clocktower = "Clocktower",
  LevelSelect_CourtyardNight = "Yellow Woods at night",
  LevelSelect_Basement = "Basement",
  LevelSelect_Return = "Back",
  Paused_Resume = "Resume",
  Paused_Settings = "Settings",
  Paused_Stamps = "Stamps",
  Paused_SaveAndQuit = "Save and quit to main menu",
  SimplePause_Resume = "Resume",
  SimplePause_Skip = "Skip",
  SimplePause_SaveAndQuit = "Save and quit to main menu",
  DeathByCat_Yes = "Try again",
  DeathByCat_Quit = "Quit to main menu",
  ReallyDeleteSaveFile_Yes = "Yes, start a new game",
  ReallyDeleteSaveFile_No = "No, keep my save",
  Settings_Apply = "Apply",
  Settings_Return = "Back",
  ShowControls = "Show controls",
  ControlsMenu_Return = "Back",
  Stamps_Return = "Back",
  InspectStamps_Return = "Back",
}

local CONTROLS = {
  ComboBoxString_Resolution = "Resolution",
  ComboBoxString_WindowMode = "Window mode",
  ComboBoxString_AntiAliasing = "Anti-aliasing",
  ComboBoxString_ShadowQuality = "Shadow quality",
  ComboBoxString_TextureQuality = "Texture quality",
  ComboBoxString_ButtonLayout = "Button layout",
  Slider_Sensitivity = "Camera sensitivity",
  Slider_FollowSensitivity = "Follow camera sensitivity",
}

-- The game has no descriptions for its settings, so these are the mod's own.
local HELP = {
  Slider_Sensitivity = "How fast the camera turns when you move the mouse.",
  Slider_FollowSensitivity = "How strongly the camera swings round to follow Postmouse as you move.",
  ComboBoxString_ButtonLayout = "Which buttons the game's on-screen prompts show: keyboard or a controller.",
  ComboBoxString_Resolution = "The size of the game picture, in pixels.",
  ComboBoxString_WindowMode = "Full screen, full screen in a window, or a normal window.",
  ComboBoxString_AntiAliasing = "Smooths jagged edges. Lower is faster on slow computers.",
  ComboBoxString_ShadowQuality = "How detailed shadows are. Lower is faster on slow computers.",
  ComboBoxString_TextureQuality = "How detailed surfaces look. Lower uses less video memory.",
  WBP_Button_ShowControls = "Lists the game's keys.",
  WBP_Button_Settings_Apply = "Use and save the settings you changed.",
}

-- The controls screen is a picture; this is the game's key map.
local CONTROLS_TEXT = "Move: w, a, s and d. Jump: space. Sprint: left shift. Walk: left control. " ..
  "Interact: e, to talk, pick up, and grab on to climb. Hearing sense: left alt. Throw: middle mouse button. " ..
  "Skip a cutscene: c. Pause: escape or tab. Look around: the mouse. " ..
  "In menus: arrows or w, a, s and d to move, enter, space or e to select, escape or backspace to go back."

-- Menu sections (Border widgets inside WBP_PauseMenu), in priority order:
-- dialogs first, so a dialog over a menu is the one announced.
local SECTIONS = {
  { "DeathByCat", "The cat caught you." },
  { "ReallyDeleteSaveFile?", "Start a new game? Your saved progress will be lost." },
  { "InspectStampMenu", "Stamp" },
  { "controlsMenu", "Controls. " .. CONTROLS_TEXT },
  { "SettingsMenu", "Settings" },
  { "StampsMenu", "Stamp collection" },
  { "LevelSelectMenu", "Level select" },
  { "PauseMenuSimple", "Paused" },
  { "pauseMenu", "Paused" },
  { "mainMenu", "Main menu" },
}

local function safe(fn, default)
  local ok, v = pcall(fn)
  if ok then return v end
  return default
end

local function name_of(obj) return require("world").name(obj) end

-- The game makes a new menu widget for each level load, so there can be
-- several; use the one on screen.
local function menu_widget()
  for _, m in ipairs(FindAllOf("WBP_PauseMenu_C") or {}) do
    if m:IsValid() and safe(function() return m:IsInViewport() end, false) then return m end
  end
  return nil
end

Menu.focused = nil      -- widget that has focus
require("sched").on_level(function() Menu.focused = nil end)
Menu.focusedKind = nil  -- "button", "combo", "slider", "stamp"
Menu.lastStamp = nil
local sectionAnnouncedAt = 0
local currentSection = nil

local function now() return os.clock() end

-- Stamps are scattered over the album page, so number them in reading
-- order (rows top to bottom, then left to right) from their positions.
local stampOrder = nil
local STAMP_IDS = { "00", "01", "02", "03", "10", "11", "12", "13", "20", "21", "22", "23" }

local function build_stamp_order(menu)
  local list = {}
  for _, id in ipairs(STAMP_IDS) do
    local p = safe(function() return menu[Keep.name("Stamp_" .. id)].Slot:GetPosition() end, nil)
    if not p then return nil end
    list[#list + 1] = { name = "Stamp_" .. id, x = p.X, y = p.Y }
  end
  table.sort(list, function(a, b) return a.y < b.y end)
  -- Group into rows: a new row starts when Y jumps by more than 120.
  local rows, row, lastY = {}, nil, nil
  for _, e in ipairs(list) do
    if not lastY or e.y - lastY > 120 then row = {}; rows[#rows + 1] = row end
    row[#row + 1] = e
    lastY = e.y
  end
  local order, n = {}, 0
  for _, r in ipairs(rows) do
    table.sort(r, function(a, b) return a.x < b.x end)
    for _, e in ipairs(r) do n = n + 1; order[e.name] = n end
  end
  return order
end

local function stamp_number(stampName)
  if not stampOrder then
    local m = menu_widget()
    if m then stampOrder = build_stamp_order(m) end
  end
  return stampOrder and stampOrder[stampName] or nil
end

local Pictures = require("pictures")
local function stamp_label(stamp)
  local n = stamp_number(name_of(stamp)) or "?"
  local found = safe(function() return stamp.Active end, false)
  local p = found and Pictures.STAMPS[name_of(stamp)]
  return string.format("Stamp %s of 12, %s", n, found and "collected" or "not found yet") .. (p and ": " .. p.place or "")
end
-- Opening a collected stamp: the picture, then the words on the paper slip beside it
-- (they're only in the picture). The description can be turned off in the mod's settings.
local function stamp_inspect(stamp)
  local found = safe(function() return stamp.Active end, false)
  local p = found and Pictures.STAMPS[name_of(stamp)]
  if not p then return "" end
  local S = package.loaded.settings
  local mode = S and S.get("describe") or 1
  local pic = mode == 1 and (" Picture: " .. p.picture) or ""
  return pic .. " The note beside it reads: " .. p.note .. (mode == 2 and " Press l to hear the picture described." or "")
end
-- l (R3 on a controller): the picture of the stamp you're looking at, unless
-- descriptions are off. Returns false when there's no picture to describe.
function Menu.describe_picture()
  local S = package.loaded.settings
  if S and S.get("describe") == 0 then return false end
  if currentSection ~= "InspectStampMenu" or not Menu.lastStamp then return false end
  local stamp = Menu.lastStamp
  local found = safe(function() return stamp.Active end, false)
  local p = found and Pictures.STAMPS[name_of(stamp)]
  if not p then return false end
  Speech.say(p.place .. ". " .. p.picture)
  return true
end

-- UE4SS 3.0.1 returns garbage for FString function results, so read the
-- SelectedOption property instead.
local function combo_value(combo)
  return safe(function()
    local c = combo.ComboBoxMain
    local v = c.SelectedOption:ToString()
    v = v:gsub("(%l)(%u)", "%1 %2")
    if v == "" then v = "not set" end
    local i, n = c:GetSelectedIndex(), c:GetOptionCount()
    if i >= 0 and n > 1 then v = string.format("%s, %d of %d", v, i + 1, n) end
    return v
  end, "")
end

local function slider_value(slider)
  return safe(function()
    local s = slider.SliderMain
    -- 0.25 to 4, default 1: read the number itself.
    return string.format("%.1f", s:GetValue())
  end, "")
end

-- "2 of 6" among the visible items of the box that holds this control.
local function position_of(w)
  return safe(function()
    local p = w:GetParent()
    if not p or not p:IsValid() then return "" end
    local count = p:GetChildrenCount()
    if count < 2 then return "" end
    local n, at = 0, nil
    for i = 0, count - 1 do
      local c = p:GetChildAt(i)
      if c and c:IsValid() and c:IsVisible() then
        n = n + 1
        if name_of(c) == name_of(w) then at = n end
      end
    end
    if at and n > 1 then return string.format(", %d of %d", at, n) end
    return ""
  end, "")
end

-- Spoken text for a focused widget.
function Menu.describe(w, kind)
  -- Settings rows are label + control pairs; a position there means nothing.
  if kind == "combo" or kind == "slider" or kind == "stamp" then return Menu.describe_plain(w, kind) end
  if currentSection == "SettingsMenu" or currentSection == "StampsMenu" then return Menu.describe_plain(w, kind) end
  if name_of(w):find("_Return$") then return Menu.describe_plain(w, kind) end
  return Menu.describe_plain(w, kind) .. position_of(w)
end

function Menu.describe_plain(w, kind)
  local n = name_of(w)
  if kind == "stamp" then return stamp_label(w) end
  if kind == "combo" then
    return (CONTROLS[n] or n) .. ", " .. combo_value(w) .. ", drop-down"
  end
  if kind == "slider" then
    return (CONTROLS[n] or n) .. ", " .. slider_value(w) .. ", slider"
  end
  local key = n:gsub("^WBP_Button_", "")
  local label = BUTTONS[key] or key
  local enabled = safe(function() return w.CustomIsEnabled end, true)
  if enabled == false then label = label .. ", unavailable" end
  return label
end

local lastFocusName, lastFocusAt = nil, 0

local function speak_focus(w, kind)
  local n = name_of(w)
  -- The game sometimes re-focuses the same control; say it once.
  if n == lastFocusName and now() - lastFocusAt < 0.6 then return end
  lastFocusName, lastFocusAt = n, now()
  Menu.focused, Menu.focusedKind = w, kind
  -- No menu section on screen yet: the section announcement will read it.
  if not currentSection then return end
  if kind == "stamp" then Menu.lastStamp = w end
  local text = Menu.describe(w, kind)
  local help = HELP[name_of(w)]
  if help then text = text .. ". " .. help end
  -- Right after a section title, queue behind it instead of cutting it off.
  if now() - sectionAnnouncedAt < 0.4 then Speech.queue(text) else Speech.say(text) end
end

local function on_focus(kind)
  return function(ctx)
    local w = safe(function() return ctx:get() end, nil)
    if not w then return end
    if kind == "button" then
      -- A stamp's button is named WBP_Button and lives inside a WBP_Stamp.
      if name_of(w) == "WBP_Button" then
        local stamp = safe(function() local o = w:GetOuter() return o and o:IsValid() and o:GetOuter() or nil end, nil)
        if stamp and name_of(stamp):match("^Stamp_") then
          speak_focus(stamp, "stamp")
          return
        end
      end
    end
    speak_focus(w, kind)
  end
end

local function on_slider_changed(ctx)
  local w = safe(function() return ctx:get() end, nil)
  if w then Speech.say(slider_value(w)) end
end

-- ---------------------------------------------------------------- sections


local function section_shown(menu, border)
  local b = safe(function() return menu[border] end, nil)
  if not b or not safe(function() return b:IsValid() end, false) then return false end
  -- Visible itself and every parent up to the menu.
  local w, depth = b, 0
  while w and depth < 20 do
    if not safe(function() return w:IsVisible() end, false) then return false end
    w = safe(function() local p = w:GetParent(); return (p and p:IsValid()) and p or nil end, nil)
    depth = depth + 1
  end
  return true
end

local function active_section(menu)
  for _, s in ipairs(SECTIONS) do
    if section_shown(menu, s[1]) then return s end
  end
  return nil
end

local function poll_sections()
  local menu = menu_widget()
  local sec = menu and active_section(menu) or nil
  local id = sec and sec[1] or nil
  if id ~= currentSection then
    currentSection = id
    if sec then
      local title = sec[2]
      if id == "LevelSelectMenu" then
        local open = 0
        for _, k in ipairs({ "Courtyard", "Bedroom", "Rafters", "Clocktower", "CourtyardNight", "Basement" }) do
          if safe(function() return menu[Keep.name("WBP_Button_LevelSelect_" .. k)].CustomIsEnabled end, false) then open = open + 1 end
        end
        title = title .. ", " .. (open == 0 and "no chapters unlocked yet" or (open .. " of 6 chapters unlocked"))
      elseif id == "SettingsMenu" then
        title = title .. ". Up and Down to move, Left and Right to change. Choose Apply to keep changes."
      end
      if id == "InspectStampMenu" and Menu.lastStamp then
        local text = safe(function() return Menu.lastStamp.Text:ToString() end, "")
        title = stamp_label(Menu.lastStamp) .. "." .. stamp_inspect(Menu.lastStamp) .. (text ~= "" and " " .. text or "")
      end
      Log("section: " .. id)
      Speech.say(title)
      sectionAnnouncedAt = now()
      if id == "SettingsMenu" then
        -- The game starts on Back at the bottom; start on the first setting instead.
        -- The focus hook then reads it.
        pcall(function() menu.Slider_Sensitivity.SliderMain:SetKeyboardFocus() end)
      -- Focus may already be inside the new section.
      elseif Menu.focused and safe(function() return Menu.focused:IsValid() end, false) then
        Speech.queue(Menu.describe(Menu.focused, Menu.focusedKind))
        lastFocusAt = now()
      end
    else
      Menu.focused, Menu.focusedKind = nil, nil
    end
  end
end

-- ---------------------------------------------------------------- setup

local HOOKS = {
  { UI .. "WBP_Button.WBP_Button_C:OnAddedToFocusPath", on_focus("button") },
  { UI .. "WBP_ComboBox.WBP_ComboBox_C:OnAddedToFocusPath", on_focus("combo") },
  { UI .. "WBP_Slider.WBP_Slider_C:OnAddedToFocusPath", on_focus("slider") },
  { UI .. "WBP_Slider.WBP_Slider_C:BndEvt__WBP_Slider_SliderMain_K2Node_ComponentBoundEvent_0_OnFloatValueChangedEvent__DelegateSignature", on_slider_changed },
}

local function try_hooks()
  local pending = 0
  for _, h in ipairs(HOOKS) do
    if not h.done then
      local ok, err = pcall(RegisterHook, h[1], h[2])
      if ok then
        h.done = true
        Log("hooked " .. h[1]:match("[^.]+$"))
      else
        pending = pending + 1
        h.err = err
      end
    end
  end
  return pending
end

function Menu.current_section() return currentSection end

-- Left/Right on a focused drop-down: the game has no keyboard way to change them.
function Menu.change_combo(delta)
  if Menu.focusedKind ~= "combo" or not currentSection then return false end
  local w = Menu.focused
  if not safe(function() return w:IsValid() end, false) then return false end
  ExecuteInGameThread(function()
    pcall(function()
      local c = w.ComboBoxMain
      local i, n = c:GetSelectedIndex(), c:GetOptionCount()
      local j = math.max(0, math.min(n - 1, i + delta))
      if j ~= i then
        c:SetSelectedIndex(j)
      end
      Speech.say(combo_value(w))
    end)
  end)
  return true
end

function Menu.repeat_focus()
  if Menu.focused and safe(function() return Menu.focused:IsValid() end, false) then
    Speech.say(Menu.describe(Menu.focused, Menu.focusedKind))
    return true
  end
  return false
end

function Menu.start(speech, log)
  Speech, Log = speech, log
  local tries = 0
  LoopAsync(1000, function()
    tries = tries + 1
    local pending = try_hooks()
    if pending == 0 then return true end
    if tries == 30 then
      for _, h in ipairs(HOOKS) do
        if not h.done then Log("hook failed: " .. h[1] .. " " .. tostring(h.err)) end
      end
      return true
    end
    return false
  end)
  LoopAsync(150, function()
    ExecuteInGameThread(function() pcall(poll_sections) end)
    return false
  end)
end

return Menu
