-- Saving at the start of a letter. The game notes a new letter in its save only
-- at some later moment: the second letter once you've talked to Mert, the third
-- one a good way into the woods. Quit before that, and Continue puts you back into
-- the letter before, for the third letter even out of the clock tower to the foot
-- of the mansion. So as soon as Postmouse stands safely at the start of a new
-- letter, the mod asks the game to save, with the game's own function.
local World = require("world")
local safe, valid = World.safe, World.valid
local Progress = {}
local Speech
local steady = 0

local function poll()
  if World.world_name() ~= "Main_P" then steady = 0 return end
  local gi, p = FindFirstOf("BP_GameInstance_C"), World.player()
  if not valid(gi) or not p then steady = 0 return end
  local save = safe(function() return gi.SaveGameData end, nil)
  local now = safe(function() return gi.CurrentState end, nil)
  local saved = valid(save) and safe(function() return save.GameState end, nil) or nil
  if type(now) ~= "number" or type(saved) ~= "number" or now <= saved or now < 2 or now > 3 then steady = 0 return end
  local ok = safe(function()
    local l = World.location(p)
    return p.CharacterMovement.MovementMode == 1 and not p.bIsTalking and math.abs(l.x) > 1
  end, false)
  steady = ok and steady + 1 or 0
  if steady < 6 then return end
  steady = 0
  safe(function() gi:SavePlayerData() end)
  if safe(function() return save.GameState end, nil) == now then
    Speech.queue("The start of the " .. (now == 3 and "third" or "second") .. " letter is saved.")
  else
    Progress.failed = (Progress.failed or 0) + 1
  end
end

function Progress.start(speech, log)
  Speech = speech
  require("sched").on_level(function() steady = 0 end)
  LoopAsync(500, function()
    if (Progress.failed or 0) > 3 then return false end
    ExecuteInGameThread(function()
      local ok, err = pcall(poll)
      if not ok and err ~= Progress.lastError then Progress.lastError = err if log then log("progress: " .. tostring(err)) end end
    end)
    return false
  end)
end

return Progress
