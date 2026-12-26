-- Place descriptions: what a part of the world looks like. Said the first time you get there, as set in the
-- mod's settings ("Descriptions": automatic, on a key press, or off); l (R3 on a controller) says it again
-- while you're there. The texts are in pictures.lua (Pictures.PLACES), written from pictures taken in the game.
local World = require("world")
local safe = World.safe
local Places = {}
local Speech
local been = {}      -- places described since the game started
local steady, last = 0, nil

local function mode()
  local S = package.loaded.settings
  return S and S.get("describe") or 1
end

-- The place he's in: the smallest one around him in this level, or nil.
function Places.here()
  local l = World.location(World.player())
  if not l then return nil end
  local best
  for _, p in ipairs(require("pictures").PLACES[World.world_name() or ""] or {}) do
    local dx, dy = l.x - p.x, l.y - p.y
    if dx * dx + dy * dy <= p.r * p.r and l.z >= (p.z0 or -1e9) and l.z <= (p.z1 or 1e9)
        and (not best or p.r < best.r) then best = p end
  end
  return best
end

-- queued: after what's being said (a character's description), instead of now.
function Places.describe(queued)
  local p = Places.here()
  if not p then return false end
  been[p.name] = true
  if queued then Speech.queue(p.text) else Speech.say(p.text) end
  return true
end

-- Only while he stands on firm ground with nobody talking and no cutscene on: a description must never
-- cover what a jump or a climb needs.
local function calm()
  return safe(function()
    local p = World.player()
    if not p or p.bIsTalking or p.bIsInCutscene then return false end
    -- Lined up for a jump, a climb or a narrow stretch: the guide's words come first.
    local G = package.loaded.guide
    -- (Auto-walk's stops are short: wait until it's there.)
    local A = package.loaded.autowalk
    if A and A.active then return false end
    if G and G.active and (G.holding() or G.faced_at() or G.leap_phase() == "ready" or G.leap_phase() == "run") then return false end
    if p.CharacterMovement.MovementMode ~= 1 then return false end
    local v = p:GetVelocity()
    return v.X * v.X + v.Y * v.Y < 100
  end, false)
end

local function poll()
  if mode() ~= 1 then return end
  local p = Places.here()
  if not p or been[p.name] or p ~= last or not calm() then steady, last = 0, p return end
  steady = steady + 1
  if steady < 2 then return end
  been[p.name] = true
  Speech.queue(p.text)
end

function Places.start(speech, log)
  Speech = speech
  LoopAsync(700, function()
    ExecuteInGameThread(function()
      local ok, err = pcall(poll)
      if not ok and err ~= Places.lastError then Places.lastError = err if log then log("places: " .. tostring(err)) end end
    end)
    return false
  end)
end

return Places
