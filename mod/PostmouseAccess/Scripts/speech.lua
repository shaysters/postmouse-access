-- Speech through pm_speech.dll (Prism). See bridge/src/pm_speech.c for the pipe protocol.
local Speech = {}

local PIPE = "\\\\.\\pipe\\PostmouseAccess"
local pipe = nil
local loaded = false
local modDir = nil

function Speech.init(dir)
  modDir = dir
  local ok, err = package.loadlib(dir .. "bin\\pm_speech.dll", "*")
  if not ok then
    print("[PostmouseAccess] could not load pm_speech.dll: " .. tostring(err) .. "\n")
    return false
  end
  loaded = true
  return true
end

local function open_pipe()
  if pipe then return pipe end
  if not loaded then return nil end
  local f = io.open(PIPE, "wb")
  if f then
    f:setvbuf("no")
    pipe = f
  end
  return pipe
end

local function send(cmd, text)
  if Speech.muted and cmd ~= "K" then return true end   -- dev: background test runs stay silent
  text = tostring(text or ""):gsub("[\r\n]+", " ")
  local p = open_pipe()
  if not p then return false end
  local ok = p:write(cmd .. text .. "\n")
  if not ok then
    pcall(function() p:close() end)
    pipe = nil
    p = open_pipe()
    if not p then return false end
    p:write(cmd .. text .. "\n")
  end
  return true
end

Speech.last = ""

-- UE4SS hands the game's text over in the Windows code page, so curly quotes, dots and dashes are
-- single bytes that no screen reader understands. Turn them into proper UTF-8.
local CP1252 = { [0x80] = 0x20AC, [0x82] = 0x201A, [0x83] = 0x0192, [0x84] = 0x201E, [0x85] = 0x2026, [0x86] = 0x2020,
  [0x87] = 0x2021, [0x88] = 0x02C6, [0x89] = 0x2030, [0x8A] = 0x0160, [0x8B] = 0x2039, [0x8C] = 0x0152, [0x8E] = 0x017D,
  [0x91] = 0x2018, [0x92] = 0x2019, [0x93] = 0x201C, [0x94] = 0x201D, [0x95] = 0x2022, [0x96] = 0x2013, [0x97] = 0x2014,
  [0x98] = 0x02DC, [0x99] = 0x2122, [0x9A] = 0x0161, [0x9B] = 0x203A, [0x9C] = 0x0153, [0x9E] = 0x017E, [0x9F] = 0x0178 }
function Speech.utf8(text)
  if type(text) ~= "string" or not text:find("[\128-\255]") or utf8.len(text) then return text end
  return (text:gsub("[\128-\255]", function(c) return utf8.char(CP1252[c:byte()] or c:byte()) end))
end

-- interrupt defaults to true: new information replaces old.
-- Set by pad.lua: rewrites key names into controller buttons when one is in use.
Speech.wording = nil
-- game: the game's own words (dialogue, its task text), never rewritten.
function Speech.say(text, interrupt, game)
  if text == nil or text == "" then return end
  text = Speech.utf8(text)
  if not game and Speech.wording then
    local ok, t = pcall(Speech.wording, text)
    if ok and type(t) == "string" then text = t end
  end
  Speech.last = text
  if interrupt == false then send("S", text) else send("I", text) end
  print("[PostmouseAccess] say: " .. text .. "\n")
end

function Speech.queue(text) Speech.say(text, false) end
-- The game's own words: as they are, whatever controller is in use.
function Speech.say_game(text, interrupt) Speech.say(text, interrupt, true) end
function Speech.queue_game(text) Speech.say(text, false, true) end
-- Beacon and cue tone commands for the bridge (P, Q, T lines).
function Speech.raw(cmd)
  local c, rest = cmd:sub(1, 1), cmd:sub(2)
  send(c, rest)
end
-- Keys for auto-walk (see bridge/src/pm_keys.c); "!" lets go of everything.
function Speech.keys(steps) send("K", steps) end
function Speech.stop() send("X", "") end
function Speech.repeat_last() if Speech.last ~= "" then send("I", Speech.last) end end

return Speech
