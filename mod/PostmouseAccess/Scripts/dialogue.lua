-- Dialogue reading (WBP_NPCDialogue). The game types lines out letter by
-- letter; we read the whole line from the current dialogue entry instead.
local Keep = require("keep")
local Dialogue = {}

local Speech, Log

-- Field names of the game's dialogue structs (Struct_NPCDialogue, Struct_Reply).
local F_TEXT = "Text_2_7214A19148F54DA975D709A630CB4A5C"
local F_SPEAKER = "Speaker_23_8C9613B4427737BEE585B68BA0DA7C74"
local F_REPLY1 = "Reply_01_19_9EAC149E4A16A196AD7DDFA66543181E"
local F_REPLY2 = "Reply_02_20_173FE60C4EAE4286D1BA3CBA6F135144"
local F_REPLY_TEXT = "ReplyText_2_0F2343BF4099B4C6A03692A82B144B60"
local F_REPLY_ACTIVE = "bIsActive_5_1B09880F49C9B435FE485F9C3F8D81B4"

local function safe(fn, default)
  local ok, v = pcall(fn)
  if ok then return v end
  return default
end

local lastKey = nil
local lastFocus = nil
Dialogue.line = nil      -- last full line spoken, for repeat
Dialogue.open = false
Dialogue.on_end = nil    -- called with the speakers' names (a set) when a talk is over
local speakers = {}

local function widget()
  for _, d in ipairs(FindAllOf("WBP_NPCDialogue_C") or {}) do
    if d:IsValid() and safe(function() return d:IsInViewport() and d:IsVisible() end, false) then return d end
  end
  return nil
end

local function reply(entry, field)
  return safe(function()
    local r = entry[field]
    if not r[F_REPLY_ACTIVE] then return nil end
    local t = r[F_REPLY_TEXT]:ToString()
    if t == "" then return nil end
    return t
  end, nil)
end

local function answer_focus(d)
  for i, name in ipairs({ "Answer_01", "Answer_02" }) do
    local a = safe(function() return d[name] end, nil)
    if a and safe(function() return a:IsVisible() and (a:HasKeyboardFocus() or a:HasFocusedDescendants()) end, false) then
      local t = safe(function() return d[Keep.name(name .. "_Text")]:GetText():ToString() end, "")
      return i, t
    end
  end
  return nil
end

-- Postmouse's thoughts start by themselves when he walks into a round zone, and he
-- can't move until they're over. Stopping right on the zone's rim, his breathing
-- alone moves him in and out, so the thought starts over again and again and no
-- answer ever counts. So bring him a few centimetres further in (or out, if
-- there's no room; the thought goes on either way).
local settled = false
local function settle(d)
  if settled then return end
  settled = true
  safe(function()
    local World = require("world")
    local Nav = require("nav")
    local zone, p = d.NPCRef, World.player()
    if not p or not World.class_name(zone):find("SelfTalk") then return end
    local l, c = p:K2_GetActorLocation(), zone:K2_GetActorLocation()
    local x, y, z = l.X, l.Y, l.Z
    local dx, dy = c.X - x, c.Y - y
    local n = math.sqrt(dx * dx + dy * dy)
    if n < 60 then return end   -- well inside
    dx, dy = dx / n, dy / n
    for _, far in ipairs({ 14, 8, -14 }) do
      local free = true
      -- Body width at three heights, and ground under his feet.
      for _, h in ipairs({ -8, 15, 45 }) do
        for _, side in ipairs({ -15, 0, 15 }) do
          local sx, sy = x - dy * side, y + dx * side
          if Nav.trace(p, sx, sy, z + h, sx + dx * (far + (far > 0 and 19 or -19)), sy + dy * (far + (far > 0 and 19 or -19)), z + h) then free = false end
        end
      end
      local g = Nav.trace(p, x + dx * far, y + dy * far, z, x + dx * far, y + dy * far, z - 90)
      if free and g and math.abs(g.Location.Z - (z - 57.7)) < 6 then
        p:K2_SetActorLocation({ X = x + dx * far, Y = y + dy * far, Z = z }, false, {}, true)
        Log("moved " .. far .. " cm into the zone of a thought")
        return
      end
    end
  end)
end

-- The game takes e away while you talk and gives it back a second after. Not when e
-- opened the question at the far end of the bridge: then e was dead for everybody,
-- Pablo too, until the game was loaded again. So give it back here.
local deadSince = nil
local function give_e_back()
  safe(function()
    local p = require("world").player()
    if not p or p.CanTalkToNPC ~= false or p.bIsTalking == true or p.bIsInCutscene == true then deadSince = nil return end
    local now = require("sched").now_ms()
    deadSince = deadSince or now
    if now - deadSince < 2000 then return end
    deadSince = nil
    p.CanTalkToNPC = true
    Log("e for talking given back")
  end)
end

local function poll()
  local d = widget()
  if not d then
    give_e_back()
    if Dialogue.open then
      Dialogue.open = false; settled = false; lastKey = nil; lastFocus = nil
      local who = speakers
      speakers = {}
      if Dialogue.on_end then Dialogue.on_end(who) end
    end
    return
  end
  Dialogue.open = true
  deadSince = nil
  settle(d)
  local entry = safe(function() return d.CurrentNPCDialogue end, nil)
  if not entry then return end
  local text = safe(function() return entry[F_TEXT]:ToString() end, "")
  text = text:gsub("<[^>]*>", "")  -- rich-text tags such as <Yell>river</>
  local speaker = safe(function() return entry[F_SPEAKER]:ToString() end, "")
  if speaker == "" then speaker = safe(function() return d.Char_Name_Left:GetText():ToString() end, "") end
  if speaker:match("^[%.%s]+$") then speaker = "" end   -- "..." for Postmouse's own thoughts
  if speaker ~= "" then speakers[speaker] = true end
  -- The same line can come back under a new ID right away; say it once.
  local key = speaker .. "\0" .. text
  if text ~= "" and key ~= lastKey then
    lastKey = key
    lastFocus = nil
    local line = speaker ~= "" and (speaker .. ": " .. text) or text
    local r1, r2 = reply(entry, F_REPLY1), reply(entry, F_REPLY2)
    if r1 or r2 then
      local choices = {}
      if r1 then choices[#choices + 1] = r1 end
      if r2 then choices[#choices + 1] = r2 end
      line = line .. " Answers: " .. table.concat(choices, ", or ") .. "."
      if r1 and r2 then line = line .. " Choose with the arrow keys, then e." end
    end
    Dialogue.line = line
    Log("dialogue: " .. line)
    Speech.say_game(line)
  end
  local i, t = answer_focus(d)
  if i and i ~= lastFocus then
    lastFocus = i
    if t and t ~= "" then Speech.say_game(t .. ", answer " .. i .. " of 2") end
  elseif not i then
    lastFocus = nil
  end
end

-- An arrow key at a question: on to answer 1 or 2. The game itself only takes left
-- and right (and a and d); up and down did nothing and said nothing.
function Dialogue.choose(i)
  if not Dialogue.open then return end
  ExecuteInGameThread(function()
    safe(function()
      local d = widget()
      if d and d.Answer_01:IsVisible() and d.Answer_02:IsVisible() then d[i == 1 and "Answer_01" or "Answer_02"]:SetFocus() end
    end)
  end)
end

function Dialogue.repeat_line()
  if Dialogue.open and Dialogue.line then Speech.say_game(Dialogue.line); return true end
  return false
end

function Dialogue.start(speech, log)
  Speech, Log = speech, log
  LoopAsync(100, function()
    ExecuteInGameThread(function() pcall(poll) end)
    return false
  end)
end

return Dialogue
