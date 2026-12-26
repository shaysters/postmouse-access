-- The mod's own settings: a list you open and close with o while playing. Up and
-- Down go through it, Left and Right change a value, at once. Kept in the mod's
-- folder (settings.txt), so there's nothing to edit by hand.
local Settings = {}
local Speech, path, picked
local open, at = false, 1

-- Each: key, name, values (what's stored and what's said), default, and a help line.
local LIST = {
  {
    key = "cat_speed", name = "The cat's speed in the chase", default = 60,
    values = { { 40, "40 percent" }, { 50, "50 percent" }, { 60, "60 percent, the mod's own" }, { 70, "70 percent" },
      { 80, "80 percent" }, { 90, "90 percent" }, { 100, "100 percent, as the game made it" } },
    help = "In the third letter a cat chases Postmouse, at first exactly as fast as he sprints. Slower gives you more time.",
  },
  {
    key = "chase_help", name = "Running help in the chase", default = 1,
    values = { { 1, "on, the mod's own" }, { 0, "off" } },
    help = "On, you hold shift and w, and the mod turns Postmouse along the way and jumps at the edges. At a wall you press e to climb. Off, you steer and jump yourself.",
  },
  {
    key = "describe", name = "Descriptions", default = 1,
    values = { { 1, "automatic, the mod's own" }, { 2, "on a key press: l" }, { 0, "off" } },
    help = "Cutscenes, places, stamp pictures and characters. Automatic, cutscenes are described as they play, places the first time you stand still there, characters the first time you can talk to them, and opening a stamp you've collected "
      .. "describes its picture before reading the note beside it; l says the description again. On a key press, l describes the "
      .. "cutscene so far, the stamp's picture, the character you can talk to, or the place you're in. Off, there are no descriptions. Subtitles are always read.",
  },
  {
    key = "directions", name = "How directions are given", default = 0,
    values = { { 0, "clock, the mod's own: 2 o'clock, with 12 o'clock straight ahead" }, { 1, "words: ahead on your right" },
      { 2, "degrees: 45 degrees right" }, { 3, "compass points: north-east" } },
    help = "How the scanner, where am I and the guide say where something is. Clock, words and degrees go from where the camera faces. "
      .. "Compass points don't change as you turn: up arrow says which way you face.",
  },
  {
    key = "glossary", name = "Sound glossary", default = 0, list = true,
    help = "Left and Right go through the mod's sounds, and each one plays as it's named.",
  },
  {
    key = "keys", name = "Keyboard", default = 0,
    values = { { 0, "full, the mod's own: the mod names Page Up and Page Down" },
      { 1, "small: the mod names period and comma instead of Page Down and Page Up" } },
    help = "For keyboards with no Page Up and Page Down: period and comma go through the scanner, and ] and [ change its category. "
      .. "Both sets of keys always work; this only changes which keys the mod's tips and hints name.",
  },
  {
    key = "pad_names", name = "Controller button names", default = 0,
    values = { { 0, "Xbox: A, B, X, Y, LT, RT" }, { 1, "PlayStation: Cross, Circle, Square, Triangle, L2, R2" } },
    help = "Which buttons the mod names when you play with a controller. A PlayStation controller through Steam works like an Xbox one, so only the names change.",
  },
}
local value = {}

-- The sound glossary: each sound the mod plays, played as it's named.
-- (play: what to send to the sound bridge; ms: how long to let a beacon run.)
local beacon = function(pan, pitch, interval, behind) return { "P" .. pan .. "," .. pitch .. "," .. interval .. ",0.45," .. behind } end
local SOUNDS = {
  { "Guide beacon, straight ahead: a bright beep from the middle. The next point on the way is in front of you.", beacon(0, 1, 500, 0), 1600 },
  { "Guide beacon, to your right: the same beep from the right. Turn right until it's in the middle.", beacon(0.9, 1, 500, 0), 1600 },
  { "Guide beacon, to your left.", beacon(-0.9, 1, 500, 0), 1600 },
  { "Guide beacon, behind you: lower and duller. Turn around.", beacon(0, 1, 500, 1), 1600 },
  { "Guide beacon, the point is far away: slow beeps.", beacon(0, 1, 900, 0), 2400 },
  { "Guide beacon, the point is close: fast beeps. They get faster as you come closer.", beacon(0, 1, 150, 0), 1600 },
  { "Guide beacon, the point is above you: higher beeps. Up a slope, or a jump or climb up.", beacon(0, 1.5, 500, 0), 1600 },
  { "Guide beacon, the point is below you: lower beeps.", beacon(0, 0.7, 500, 0), 1600 },
  { "On a wall, climbing: slow, lower beeps. Hold w to go on up.", beacon(0, 1, 700, 0), 2000 },
  { "On a wall, move sideways: quick high beeps from one side. Tap a or d towards them.", beacon(0.9, 1.6, 200, 0), 1600 },
  { "Point reached: a soft tick. Keep going; the beacon moves on to the next point.", { "T880,60,0.25" }, 0 },
  { "Keep jumping: a quieter tick after each hop, on a run of short jumps up a slope.", { "T880,40,0.15" }, 0 },
  { "Running jump count-in: beep, beep, high beep. Jump on the high beep.", { "T660,60,0.5", 200, "T660,60,0.5", 200, "T1320,150,0.75" }, 0 },
}
local playGen = 0
local function play(i)
  local s = SOUNDS[i]
  if not s or not Speech.raw then return end
  playGen = playGen + 1
  local gen = playGen
  -- Once the name is mostly spoken (a guess: screen reader speeds differ a lot).
  -- Left or Right at either end of the list plays the same sound again.
  local wait = math.min(2500, 300 + #s[1] * 25)
  local steps, k = s[2], 1
  local function step()
    if gen ~= playGen or not open then Speech.raw("Q") return true end
    local a = steps[k]
    if a == nil then
      if s[3] > 0 then LoopAsync(s[3], function() if gen == playGen then Speech.raw("Q") end return true end) end
      return true
    end
    k = k + 1
    if type(a) == "number" then LoopAsync(a, step) return true end
    Speech.raw(a)
    return step()
  end
  Speech.raw("Q")
  LoopAsync(wait, step)
end

local function index(s)
  if s.list then return value[s.key] end
  for i, v in ipairs(s.values) do if v[1] == value[s.key] then return i end end
end
local function load_file()
  for _, s in ipairs(LIST) do value[s.key] = s.default end
  local f = path and io.open(path, "r")
  if not f then return end
  for l in f:lines() do
    local k, v = l:match("^(%w[%w_]*)=(%-?%d+)")
    for _, s in ipairs(LIST) do
      if s.key == k and not s.list then
        local old = value[k]
        value[k] = tonumber(v)
        if not index(s) then value[k] = old end
      end
    end
  end
  f:close()
end
local function save_file()
  local f = path and io.open(path, "w")
  if not f then return false end
  for _, s in ipairs(LIST) do if not s.list then f:write(s.key, "=", tostring(value[s.key]), "\n") end end
  f:close()
  return true
end

-- The installer asks for the keyboard, and leaves an answer here only when one
-- was picked. It counts once, so the last choice wins, wherever it was made.
local function take_picked()
  local f = picked and io.open(picked, "r")
  if not f then return end
  local s = f:read("*a") or ""
  f:close()
  local k = s:match('"keyboard"%s*:%s*"(%w+)"')
  if k == "small" then value.keys = 1 elseif k == "full" then value.keys = 0 end
  if not k or save_file() then os.remove(picked) end
end

function Settings.get(key) return value[key] end
function Settings.is_open() return open end

local function say(withHelp)
  local s = LIST[at]
  if s.list then
    local i = value[s.key]
    if i == 0 then
      Speech.say(s.name .. "." .. (withHelp and " " .. s.help .. " " .. at .. " of " .. #LIST .. "." or ""))
    else
      Speech.say(i .. " of " .. #SOUNDS .. ". " .. SOUNDS[i][1])
      play(i)
    end
    return
  end
  local i = index(s) or 1
  Speech.say(s.name .. ": " .. s.values[i][2] .. "." .. (withHelp and " " .. s.help or "")
    .. (withHelp and #LIST > 1 and " " .. at .. " of " .. #LIST .. "." or ""))
end

function Settings.toggle()
  open = not open
  if not open then playGen = playGen + 1 Speech.raw("Q") Speech.say("Mod settings closed.") return end
  local s = LIST[at]
  if s.list then value[s.key] = 0 end
  Speech.say("Mod settings. Left and Right change a value, Up and Down go through the list, o closes it. "
    .. s.name .. (s.list and "" or (": " .. s.values[index(s) or 1][2])) .. ". " .. s.help)
end
function Settings.close()
  if open then playGen = playGen + 1 Speech.raw("Q") end
  open = false
end

-- The arrow keys while the list is open. Return true when they were for it.
function Settings.move(d)
  if not open then return false end
  if LIST[at].list and value[LIST[at].key] ~= 0 then playGen = playGen + 1 Speech.raw("Q") end
  at = (at - 1 + d) % #LIST + 1
  if LIST[at].list then value[LIST[at].key] = 0 end
  say(true)
  return true
end
function Settings.change(d)
  if not open then return false end
  local s = LIST[at]
  if s.list then
    value[s.key] = math.max(1, math.min(#SOUNDS, value[s.key] + d))
    say(false)
    return true
  end
  local i = math.max(1, math.min(#s.values, (index(s) or 1) + d))
  value[s.key] = s.values[i][1]
  local ok = save_file()
  say(false)
  if not ok then Speech.queue("It couldn't be saved, so it only counts until you quit.") end
  return true
end

function Settings.start(speech, dir)
  Speech, path, picked = speech, dir .. "settings.txt", dir .. "installer.json"
  load_file()
  take_picked()
end

return Settings
