-- The cat chase at the end of the third letter. How the game does it (read from
-- its blueprints and level sequences, see docs/research/story_and_crane.md):
--   * BP_CatChase follows a fixed path (a level sequence) in four parts, each
--     started by a trigger box Postmouse runs through. Touching the cat means
--     starting that part again.
--   * The cat runs 12 m a second, exactly as fast as Postmouse sprints, so you
--     have to keep the head start you begin with. The game slows it by 2 percent
--     for each time it caught you, down to 80 percent.
-- Without sight there's no reading the way ahead at that speed. So the mod slows
-- the cat further, in the game's own way (the sequence's play rate), as chosen in
-- the mod's settings, turns the guide on, and says where the cat is.
local World = require("world")
local safe, valid = World.safe, World.valid

local Chase = {}
Chase.WORLD = "Level3_Laboratory_P"
local Speech, Settings, Log
local Run = require("run")
local state = {}

local function cat()
  local a = FindFirstOf("BP_CatChase_C")
  return valid(a) and a or nil
end

-- Slows the cat down to the chosen speed; never faster than the game has it.
local function slow(c)
  local want = (Settings.get("cat_speed") or 100) / 100
  local s = safe(function() return c.CurrentSequencePlayer end, nil)
  if not valid(s) then return end
  local now = safe(function() return s:GetPlayRate() end, nil)
  if type(now) ~= "number" then return end
  if Run.hiding() then
    want = 1             -- no need to wait longer than the game has it
  elseif Run.calm() then
    want = 0.02          -- just out of hiding: hardly at all, until he's past
  elseif state.held then
    want = math.min(want, state.game or 1)
  elseif now > want + 0.001 then
    state.game = now
  else return end
  state.held = Run.hiding() or Run.calm()
  if math.abs(now - want) > 0.001 then safe(function() s:SetPlayRate(want) end) end
end

local function guide_on()
  local G = package.loaded.guide
  if Settings.get("chase_help") == 1 and Run.start(Speech, Log) then
    if G and G.active then G.stop(nil) end
    return
  end
  -- With the running help switched off he's on his own: the guide with its stops and
  -- exact spots only gets in the way here. (g still gives a beacon on the way out.)
  if G and G.active then G.stop(nil) end
end

-- The chase opens in slow motion with "Hold left shift to run!", and it goes on
-- only with a new press of shift: one that was down already doesn't count, and
-- after a few seconds the cat has him. So time stands still until he runs.
local function waiting(p)
  Run.paused = safe(function() return p.bChaseStart end, false) == true
  if not Run.paused then state.waiting = nil return false end
  -- (Not during the opening scene: that has to play.)
  if not state.waiting and safe(function() return p.CurrentAction end, 1) ~= 0 then return false end
  local gs = StaticFindObject("/Script/Engine.Default__GameplayStatics")
  if not state.waiting then
    state.waiting = os.clock()
    Speech.say("The cat is right behind you! Time stands still until you run. " .. (Settings.get("chase_help") == 1
      and "Hold w and shift, and keep holding them: the mod steers and jumps for you. When you hear climb, press e."
      or "Hold w and shift to sprint. The running help is switched off in the mod's settings, so you steer and jump yourself."))
  end
  if not (Run.shift_down() and Run.w_down(p)) then
    safe(function() gs:SetGlobalTimeDilation(p, 0.0001) end)
    if os.clock() - state.waiting > 14 then
      state.waiting = os.clock()
      Speech.say("Time is standing still. Let go of w and shift, then press and hold both again to run.")
    end
    return true
  end
  -- What the game does on that press.
  safe(function() p.bSprintHeld = true p.bChaseStart = false end)
  safe(function() gs:SetGlobalTimeDilation(p, 1.0) end)
  safe(function() p.HUD:FadeHoldToRun(false) end)
  safe(function() p.Mesh:GetAnimInstance():StopAllMontages(0.1) end)
  return true
end

-- Where the game puts him after "Try again" (and after loading the save), in the
-- second to the last part. The cat isn't there yet: it comes at the next trigger box.
local BACK = { { 17782, -25201 }, { 12218, -30951 }, { 10397, -32713 } }
local function back_again(p, here)
  if state.met or Run.active() or Settings.get("chase_help") ~= 1 then return end
  if safe(function() return p.CurrentAction end, 1) ~= 0 then return end
  for i, b in ipairs(BACK) do
    if (here.x - b[1]) ^ 2 + (here.y - b[2]) ^ 2 < 300 * 300 and here.z < -4500 then
      state.met = true
      Run.start(Speech, Log)
      Speech.queue("You are in the tunnel, part " .. (i + 1) .. " of 4 of the chase. The cat isn't here yet. When you're ready, hold w and shift: the mod steers and jumps for you.")
      return
    end
  end
end

local STEPS = { 25, 15, 10, 6, 3 }   -- metres to the cat that are worth a word, once each
local function poll()
  if World.world_name() ~= Chase.WORLD then
    if next(state) then state = {} end
    Run.stop()
    return
  end
  local c, p = cat(), World.player()
  local here, there = p and World.location(p), c and World.location(c)
  if not here or not there then return end
  local on = safe(function() return c.bIsActive end, false) == true
  local stage = safe(function() return c.ChaseStage end, 0)
  -- Caught or fallen, the game parks him at the world's middle for a moment.
  local away = math.abs(here.x) < 1 and math.abs(here.y) < 1
  if away then
    if not state.away and on then Speech.say("The cat got you. The game puts you back to the start of this part.") end
    state.away = true
    return
  end
  if state.away then state.away, state.step = nil, nil end
  if on and waiting(p) then
    if not state.on then guide_on() end
    state.on = on
    return
  end
  if not on then back_again(p, here) end
  -- (The last part, along the river, has a cat you only hear: never "active".)
  if on or Run.active() or stage == 4 then slow(c) end
  if on then
    if not state.on then
      guide_on()
    end
    local d = math.sqrt((here.x - there.x) ^ 2 + (here.y - there.y) ^ 2) / 100
    local step = 0
    for i, m in ipairs(STEPS) do if d <= m then step = i end end
    local was = state.step or 0
    if step > was and not Run.hiding() then Speech.queue("Cat " .. World.meters(d) .. " away.") end
    -- Told again only once it has fallen well back.
    if step > was or (step < was and d > (STEPS[was] or 0) + 4) then state.step = step end
    state.off = nil
  elseif state.on then
    -- (In its scenes it's "not active" for half a second now and then.)
    state.off = state.off or os.clock()
    if os.clock() - state.off < 1.5 then return end
    if not Run.hiding() then Speech.queue("The cat is gone for now.") end
    state.off = nil
  end
  state.on, state.stage = on, stage
end

function Chase.start(speech, log, settings)
  Speech, Settings, Log = speech, settings, log
  Run.loop(log)
  require("sched").on_level(function() state = {} end)
  LoopAsync(100, function()
    ExecuteInGameThread(function()
      local ok, err = pcall(poll)
      if not ok and err ~= Chase.lastError then Chase.lastError = err if log then log("chase: " .. tostring(err)) end end
    end)
    return false
  end)
end

return Chase
