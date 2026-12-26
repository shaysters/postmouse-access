-- Auto-walk (Shift+g, or LT + the right stick button on a controller): Postmouse walks the guide's
-- route by himself. It's the same walker that tests every route by hand
-- (steer.lua): it does what the guide tells a player to do, with the same waits,
-- so it goes nowhere a player couldn't. Any walking key stops it, and the guide
-- stays on, so you can go on by hand from there.
local World = require("world")
local safe = World.safe
local Auto = { active = false }
local Speech, Log, Guide, St
Auto.paused = nil      -- set by main.lua: a menu, the settings, a conversation or a cutscene is open
Auto.chase = nil       -- set by main.lua: the cat chase is on (it has its own running help)

local function now() return require("sched").now_ms() end

-- ------------------------------------------------------- what's said on the way
-- The guide tells a player which keys to press. While auto-walk presses them,
-- only what's happening is left. (First match counts; false: say nothing.)
local WORDS = {
  { "^Finding a route to (.*)%.$", "Auto-walk to %1." },
  { "^Facing the ledge", "Jumping." }, { "^Stop here", false }, { "^Hold w and jump", false }, { "^Press space to jump%.", false },
  { "^Jump forward here", false }, { "^Jump", "Jumping." }, { "^Drop down", "Dropping down." },
  { "^Facing the wall, across", "Running jump, onto a wall." }, { "^Facing the wall.*climb down", "Climbing down." }, { "^Facing the wall", "Climbing up." },
  { "^Facing the gap", "Running jump." }, { "^Narrow", "Along a narrow stretch." },
  { "^Hold forward and keep jumping", "Hopping up a slope." }, { "^Stop jumping", false },
  { "^High enough.*jump off", "Wall jump." }, { "^Low enough.*jump off", "Wall jump." }, { "^Stop%. .*jump off", "Wall jump." },
  { "^High enough", false }, { "^Low enough", false }, { "^Holding on", false }, { "^Climbing%. w goes", false },
  { "^Hold [wasd] ", false }, { "^Let go of", false }, { "^Press ", false }, { "^You're not moving", false },
  { "^Stop!", false }, { "^Stop", false }, { "^Too slow", false }, { "^Wrong way", false }, { "^Nearly there", false },
  { "^Landed", "Landed." }, { "^Missed", "Missed the jump. Trying again." }, { "^You're off the wall", "Off the wall. Trying again." },
  { "^Still stuck", "Still stuck. Finding another way." },
}
function Auto.words(text)
  text = text:gsub("%.? ?Walk slowly, holding control.*$", "")
  if text == "" then return nil end
  for _, w in ipairs(WORDS) do
    if text:find(w[1]) then
      if not w[2] then return nil end
      return (w[2]:gsub("%%1", function() return text:match(w[1]) end))
    end
  end
  return text
end
-- Speech for the guide and the climbing help: as always, but in auto-walk's
-- words and without the beacon and the beeps while auto-walk is on.
function Auto.wrap(speech)
  local W = setmetatable({}, { __index = speech })
  function W.say(text, ...)
    -- Something only you can do comes first: over to you.
    local yours = Auto.active and (text:find("^You can't go on here") or text:find("^It's too dark"))
    if yours then Auto.stop() end
    if Auto.active then text = Auto.words(text) end
    if text then speech.say(text, ...) end
    if yours then speech.queue("Auto-walk off.") end
  end
  function W.queue(text)
    if Auto.active then text = Auto.words(text) end
    if text then return speech.queue(text) end
  end
  function W.raw(cmd)
    if Auto.active and not cmd:find("^Q") then return end
    return speech.raw(cmd)
  end
  return W
end

-- ------------------------------------------------------------- whose key is it?
-- The game can't tell the keys auto-walk presses from yours, so it keeps count of its own.
local KEYS = { w = "W", a = "A", s = "S", d = "D", e = "E", space = "SpaceBar" }
local WATCH = { "W", "A", "S", "D", "E", "SpaceBar", "LeftShift", "LeftControl" }
local STICK = { "Gamepad_LeftStick_Up", "Gamepad_LeftStick_Down", "Gamepad_LeftStick_Left", "Gamepad_LeftStick_Right",
  "Gamepad_FaceButton_Bottom", "Gamepad_FaceButton_Left" }
local own = {}          -- key -> held (true), or its own until this time (ms)
local before = {}       -- keys that were down already when auto-walk began: they count once let go
local LATE = 400        -- a key auto-walk let go of may still look down for a moment

local function note_own(steps)
  local t = now()
  for s in steps:gmatch("%S+") do
    local k, rest = s:match("^(%a+)(.*)$")
    local name = KEYS[k]
    if k == "wait" then t = t + (tonumber(rest:match("%d+")) or 0)
    elseif name and rest == "+" then own[name] = true
    elseif name and rest == "-" then own[name] = t + LATE
    elseif name then t = t + (tonumber(rest:match("%d+")) or 80) own[name] = t + LATE end
  end
end
local function press(steps)
  note_own(steps)
  Speech.keys(steps)
end

local function players_key()
  local pc, Pad = World.controller(), package.loaded.pad
  if not pc then return nil end
  local hit
  local function look(name)
    local down = Pad and Pad.down(name)
    if not down then before[name] = nil return end
    if before[name] or own[name] == true or (own[name] or 0) > now() then return end
    hit = name
  end
  for _, n in ipairs(WATCH) do look(n) end
  for _, n in ipairs(STICK) do look(n) end
  return hit
end

-- ------------------------------------------------------------------- the walk
local walk            -- what's being walked: { route, n (its length), best (point got to) }
local tries, falls    -- in a row at one place, and on the whole trip
local waitUntil, quietSince = 0, nil
local saved

local function let_go()
  St.follow_result = nil
  St.gen = (St.gen or 0) + 1
  St.halt()
  St.force_yaw = nil
  St.result = "off"
  if St.unsprint then St.unsprint() end
  for k in pairs(own) do if own[k] == true then own[k] = now() + LATE end end
  Speech.keys("!")
  walk = nil
end

function Auto.stop(msg, queued)
  if not Auto.active then return end
  let_go()
  Auto.active = false
  if saved then St.STAND_WAIT_MS, St.STEP_DELAY_MS, St.LEAP_REACT_MS, St.KEY_LATE_MS = table.unpack(saved) saved = nil end
  if msg then if queued then Speech.queue(msg) else Speech.say(msg) end end
end

-- The guide stays on after auto-walk stops: its next point, and what comes there.
local function stop_for(msg)
  Auto.stop(msg)
end

-- It didn't work out: once more from here, or from the last safe spot.
local function again(why)
  tries, falls = tries + 1, falls + 1
  Log(string.format("auto-walk: %s, try %d (%d on this trip)", why, tries, falls))
  let_go()
  if tries > 4 or falls > 10 then
    stop_for("Auto-walk can't get past here, so it has stopped. The guide is still on.")
    return
  end
  waitUntil = now() + 1000
  if tries % 2 == 0 then safe(function() package.loaded.rescue.go_back() end) end
end

local function tick()
  if not Auto.active then return end
  if not Guide.active then Auto.stop(nil) return end      -- arrived, or the guide was switched off
  local p = World.player()
  if not p then return end
  if Auto.paused and Auto.paused() then
    if walk then let_go() end
    waitUntil = now() + 700
    for _, n in ipairs(WATCH) do before[n] = true end     -- the key that closed it isn't meant for us
    for _, n in ipairs(STICK) do before[n] = true end
    return
  end
  local k = players_key()
  if k then
    Log("auto-walk: stopped by " .. k)
    stop_for("Auto-walk off. The guide is still on.")
    return
  end
  if now() < waitUntil then return end
  local route, idx = Guide.current()
  if not route then
    if walk then let_go() end
    if Guide.cut_off() then again("no way from here") end   -- (the guide has said so)
    return
  end
  if Guide.direct then
    stop_for("Auto-walk can't go there: no way there is known. The guide's beacon points straight at it.")
    return
  end
  local mode = safe(function() return p.CharacterMovement.MovementMode end, 0)
  local up = safe(function() return p.CurrentAction == 0 end, true)
  local fr = St.follow_result
  if walk and walk.route == route and walk.n == #route then
    if fr and fr.running then
      if fr.at > walk.best then
        walk.best = fr.at
        if fr.at > walk.from + 3 then tries = 0 end
      end
      quietSince = nil
      return
    end
    if fr and fr.failed_at then again("stopped at point " .. tostring(fr.failed_at)) return end
    -- At the end of the route: the guide is about to say so. If it doesn't, something is a step off.
    quietSince = quietSince or now()
    if now() - quietSince > 4000 then quietSince = nil again("the end isn't the end") end
    return
  end
  -- A new route (the first one, another way round, or the last steps to something you use).
  if mode == 3 or (mode == 1 and not up) then return end   -- in the air, or getting up: in a moment
  if walk then let_go() end
  if not route[idx] then return end
  local pts = {}
  for i = 1, #route do pts[i] = route[i] end
  walk = { route = route, n = #route, best = idx - 1, from = idx - 1 }
  quietSince = nil
  St.follow(pts, idx)
end

-- item: what's picked in the scanner; the guide's own target counts if it's on already.
function Auto.toggle(item)
  if Auto.active then stop_for("Auto-walk off. The guide is still on.") return end
  if Auto.chase and Auto.chase() then
    Speech.say("Not in the chase: hold shift and w there, and the mod steers and jumps for you.")
    return
  end
  if Auto.paused and Auto.paused() then return end
  local _, target = Guide.current_route()
  before, own = {}, {}
  for _, n in ipairs(WATCH) do before[n] = true end
  for _, n in ipairs(STICK) do before[n] = true end
  walk, tries, falls, waitUntil, quietSince = nil, 0, 0, now() + 300, nil
  Auto.active = true
  if Guide.active then
    Speech.raw("Q")
    Speech.say("Auto-walk to " .. (target and target.name or "the beacon") .. ".")
  else
    Guide.start(item)
    if not Guide.active then Auto.active = false return end
  end
  saved = { St.STAND_WAIT_MS, St.STEP_DELAY_MS, St.LEAP_REACT_MS, St.KEY_LATE_MS }
  St.STAND_WAIT_MS, St.STEP_DELAY_MS, St.LEAP_REACT_MS, St.KEY_LATE_MS = 1000, 0, 150, 0
end

function Auto.start(speech, log, guide)
  Speech, Log, Guide = speech, log, guide
  St = require("steer")
  St.press = press
  require("sched").on_level(function() if Auto.active then Auto.stop(nil) end end)
  LoopAsync(50, function()
    if Auto.active then
      ExecuteInGameThread(function()
        local ok, err = pcall(tick)
        if not ok then Log("auto-walk error: " .. tostring(err)) end
      end)
    end
    return false
  end)
end

return Auto
