-- On-screen prompts from the game's HUD (WBP_HUD): tutorials, the current
-- task, and the run and skip prompts. The tutorials are pictures of keys, so
-- the mod says its own words when one fades in.
local World = require("world")
local safe = World.safe

local Hud = {}
local Speech

local TUTORIALS = {
  { "JumpingTutorial", "Tip: press space to jump." },
  { "SprintingTutorial", "Tip: hold left shift to sprint." },
  { "InteractTutorial", "Tip: press e to interact." },
  { "InstictTutorial", "Tip: press left alt to use your hearing sense. It shows your task and marks your goal." },
  { "ClimbingTutorial", "Tip: at yellow lichen, mushrooms or vines, press e to grab on, then hold w to climb." },
  { "ClimbingTutorial_Letgo", "Tip: on a wall, press e to let go, or space to jump off." },
  { "HoldToRun", "Hold left shift to run!" },
  { "CutsceneSkip", "Press c to skip the cutscene." },
}

local shown = {}
Hud.task = ""

local function hud()
  for _, h in ipairs(FindAllOf("WBP_HUD_C") or {}) do
    if h:IsValid() and safe(function() return h:IsInViewport() end, false) then return h end
  end
  return nil
end

-- Visible means: visible, and faded in (the HUD fades panels with opacity).
local function on_screen(w)
  return safe(function()
    if not w:IsVisible() then return false end
    local x = w
    for _ = 1, 8 do
      if x:GetRenderOpacity() < 0.5 then return false end
      local p = x:GetParent()
      if not p or not p:IsValid() then break end
      x = p
    end
    return true
  end, false)
end

local function poll()
  local h = hud()
  if not h then return end
  for _, t in ipairs(TUTORIALS) do
    local w = safe(function() return h[t[1]] end, nil)
    local now = w and on_screen(w) or false
    if now and not shown[t[1]] then Speech.queue(t[2]) end
    shown[t[1]] = now
  end
  local task = safe(function() return h.CurrentTask:GetText():ToString() end, "") or ""
  task = task:gsub("<[^>]*>", ""):gsub("^%s+", ""):gsub("%s+$", "")
  -- Before the first task, the widget still holds its designer placeholder.
  -- Seeing it means a new game: the next task is new and gets read.
  -- The chase's task is "run" some twenty times over, getting more and more garbled. Once is enough to hear.
  if task:lower():find("^run run run") then task = "Run run run!" end
  if task:find("^Text Box") then Hud.blank_seen = true; task = "" end
  if task ~= "" and task ~= Hud.task then
    local first = Hud.task == "" and not Hud.blank_seen
    Hud.task = task
    -- The first task is read when it first changes, not on loading a save.
    if not first then Speech.queue_game("New task: " .. task) end
  end
end

function Hud.say_task()
  if Hud.task ~= "" then Speech.say_game("Task: " .. Hud.task) else Speech.say("No task yet.") end
end

function Hud.start(speech)
  Speech = speech
  LoopAsync(200, function()
    ExecuteInGameThread(function() pcall(poll) end)
    return false
  end)
end

return Hud
