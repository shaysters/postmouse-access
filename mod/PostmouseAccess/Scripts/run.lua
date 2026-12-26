-- Running help for the cat chase. The guide's way (listen, stop, stand on the
-- exact spot) is no use at 12 metres a second with a cat behind, so here the mod
-- does the steering: whoever holds shift and w runs along the measured line
-- (routes\chase.txt), is turned at every bend, and jumps at every edge. Letting
-- go of w stops him, as always. At the climbs you press e yourself.
local World = require("world")
local Routes = require("routes")
local safe = World.safe

local Run = {}
local Speech, Log
local pts, seg            -- the line, and the point he's heading for
local st = {}             -- what's going on right now
local calm                -- the point up to which the cat hardly moves
local HALF = 57

Run.stuck, Run.jumps, Run.missed = 0, 0, 0   -- dev: counted for the tests
Run.trace = nil          -- dev: a table here gets where he ran
Run.paused = false       -- time stands still, before the chase begins

local function axis(p, name) return safe(function() return p:GetInputAxisValue(FName(name)) end, 0) or 0 end
local function mode(p) return safe(function() return p.CharacterMovement.MovementMode end, 0) end
local function now() return require("sched").now_ms() end

-- How far along a..b (0 to 1, or beyond) and how far off the line.
local function project(h, a, b)
  local dx, dy = b.x - a.x, b.y - a.y
  local l2 = dx * dx + dy * dy
  if l2 < 1 then return 1, math.sqrt((h.x - b.x) ^ 2 + (h.y - b.y) ^ 2) end
  local t = ((h.x - a.x) * dx + (h.y - a.y) * dy) / l2
  local c = math.max(0, math.min(1, t))
  return t, math.sqrt((h.x - a.x - c * dx) ^ 2 + (h.y - a.y - c * dy) ^ 2), c
end

-- The stretch of the line nearest to him, height counting double: the way goes
-- over the tables, and under them is another place altogether.
local function join(f)
  local best, bi
  for i = 2, #pts do
    local a, b = pts[i - 1], pts[i]
    local _, d, c = project(f, a, b)
    local z = (b.action == "climb" or b.action == "drop") and a.z or a.z + (b.z - a.z) * (c or 1)
    local s = d + 2 * math.abs(f.z - z)
    if not best or s < best then best, bi = s, i end
  end
  st, calm = {}, nil
  seg = bi
  -- Beside or past the take-off spot, below the ledge: take the run-up again.
  local a = pts[seg]
  if a and a.action ~= "walk" and a.action ~= "drop" and seg > 2 then seg = seg - 1 end
  Log(string.format("run: joins at point %d (%.0f cm off)", seg, best or -1))
end

-- The game takes up sprinting at the moment shift goes down, and only then. In the
-- chase it's down before that counts, as often as not (scenes, the try again menu).
Run.dev_shift = nil   -- dev: a posted shift is taken back by Windows at once, so the tests set this
function Run.shift_down()
  local pc = World.controller()
  if Run.dev_shift or safe(function() return pc:IsInputKeyDown({ KeyName = FName("LeftShift") }) end, false) == true then return true end
  -- On a controller the game sprints with RT or RB.
  local Pad = package.loaded.pad
  return Pad ~= nil and (Pad.down("Gamepad_RightTrigger") or Pad.down("Gamepad_RightShoulder"))
end
function Run.w_down(p) return axis(p, "MoveForwardBackwards") > 0.1 end
-- Up to a spot where he turns back, he only runs: at a sprint he'd jump too far.
local function careful()
  for i = seg, math.min(seg + 3, #pts) do if pts[i].action == "back" then return true end end
end
local function sprint(p)
  if careful() then
    safe(function() if p.CharacterMovement.MaxWalkSpeed > 500 then p.CharacterMovement.MaxWalkSpeed = 500 end end)
    return
  end
  if not Run.shift_down() then return end
  safe(function()
    local m, s = p.CharacterMovement, p.SprintingSpeed
    if p.CurrentAction == 0 and (not p.bSprintHeld or m.MaxWalkSpeed < s) and not p.bWalkHeld then
      p.bSprintHeld = true
      m.MaxWalkSpeed = s
    end
  end)
end

local function hold_jump(p, on)
  if st.held == on then return end
  st.held = on
  safe(function() p.JumpMaxCount = on and 0 or 1 end)
end

local function turn_to(f, x, y, dt)
  local want = World.bearing(f, { x = x, y = y })
  local is = World.facing_yaw()
  local d = World.turn(want - is)
  local most = 540 * dt
  World.set_facing_yaw(World.turn(is + math.max(-most, math.min(most, d))))
  return math.abs(d)
end

local function cue(b)
  if b.action == "climb" then return "Climb. Press e, and keep holding w." end
end

-- Places to wait in (action "hide" in the line), which only eyes would tell you:
-- 1: the cat jumps over the planks he's under and stands in the way, and an
--    invisible wall keeps the way shut until it's gone (the game moves it 6 m down).
-- 2: on the tables the cat drops down in front of him, lunges to the edge, leaps up
--    onto a shelf and runs off along the tables ahead.
-- 3: under the boards. The cat reaches in with its paw, and the way out at the
--    other end is shut by an invisible wall until it changes sides.
local walls = {}
local function wall_at(x, y)   -- where the invisible wall is now that stood at x, y at first
  local k = x .. "," .. y
  if not World.valid(walls[k]) then
    walls[k] = nil
    for _, a in ipairs(FindAllOf("BlockingVolume") or {}) do
      local l = World.location(a)
      if l and (l.x - x) ^ 2 + (l.y - y) ^ 2 < 100 * 100 then walls[k] = a break end
    end
  end
  return walls[k] and World.location(walls[k])
end
local function wall_down() local l = wall_at(19936, -22908) return not l or l.z < -6300 end
local function wall_gone() local l = wall_at(11087, -31917) return not l or l.x > 11400 end
-- (Running below it as it leaps works only just, and not at the cat's full speed.
-- And once the scene is over, running past its trigger box plays it all over again.
-- So he goes while the cat runs off, far ahead of him.)
local function cat_ahead()
  local c = FindFirstOf("BP_CatChase_C")
  local l = World.valid(c) and safe(function() return c.BodyCollision:K2_GetComponentLocation() end, nil)
  return l and l.X < 13500 and l.X > 12000 and l.Y < -29500
end
-- calm: until so many points further on the cat hardly moves, for whoever needs a
-- moment to set off again.
local HIDES = {
  { x = 21050, y = -22320, free = wall_down, most = 40000,
    say = "Hide! Stay here under the planks. The cat jumps over you. I'll say when the way is free.", go = "The way is free. Run!" },
  { x = 17100, y = -26468, free = cat_ahead, most = 25000, calm = 3,
    say = "Back! The cat is right in front of you. Wait here.", go = "It has run on ahead. Run!" },
  { x = 11405, y = -31950, free = wall_gone, most = 30000, calm = 6,
    say = "Hide! Stay here under the boards. The cat reaches in for you, but it can't get this far.", go = "The way is free. Run!" },
}
local function hide_at(b)
  for _, h in ipairs(HIDES) do if h.x == b.x and h.y == b.y then return h end end
end
local kept = nil   -- the controller, while he's kept still
local function keep(p, on)
  if on == (kept ~= nil) then return end
  if on then
    local pc = World.controller()
    safe(function() p.CharacterMovement:StopMovementImmediately() end)
    if safe(function() pc:SetIgnoreMoveInput(true) return true end, false) then kept = pc end
  else
    local pc = kept
    kept = nil
    safe(function() pc:SetIgnoreMoveInput(false) end)
  end
end
function Run.hiding() return kept ~= nil end
function Run.calm() return calm ~= nil and seg ~= nil and seg <= calm end

local JUMPS = { jump = true, leap = true, gap = true, step = true }

local function step()
  if Run.paused then return end
  local p = World.player()
  local l = p and World.location(p)
  if not l or (math.abs(l.x) < 1 and math.abs(l.y) < 1) then seg = nil if kept then keep(p, false) end return end
  local f = { x = l.x, y = l.y, z = l.z - HALF }
  local t = now()
  local dt = math.min(0.1, math.max(0.001, (t - (st.t or t - 10)) / 1000))
  -- Moved by the game (caught, put back to the start of a part): join afresh.
  if st.f and (f.x - st.f.x) ^ 2 + (f.y - st.f.y) ^ 2 > 400 * 400 then seg = nil end
  if not seg or not pts[seg] then
    if seg then return false end
    join(f)
    if not seg then return end
  end
  st.t, st.f = t, f
  local m = mode(p)
  if Run.trace and t - (Run.traced or 0) > 100 then   -- dev: where he ran
    Run.traced = t
    local v = safe(function() return p:GetVelocity() end, {})
    local b = World.boom()
    local pc = World.controller()
    Run.trace[#Run.trace + 1] = string.format("%.0f seg %d  %.0f,%.0f,%.0f v %.0f,%.0f,%.0f m%d act %s cam %.0f boom %.0f ign %s w %.1f", t, seg, f.x, f.y, f.z, v.X or 0, v.Y or 0, v.Z or 0, m,
      tostring(safe(function() return p.CurrentAction end, "?")), World.facing_yaw(), b and safe(function() return b:K2_GetComponentRotation().Yaw end, 0) or 0,
      tostring(safe(function() return pc:IsMoveInputIgnored() end, "?")), axis(p, "MoveForwardBackwards"))
  end
  local a, b = pts[seg - 1], pts[seg]
  local v = safe(function() return p:GetVelocity() end, nil)
  local sp = v and math.sqrt(v.X * v.X + v.Y * v.Y) or 0
  local w = axis(p, "MoveForwardBackwards") > 0.1

  if b.action == "hide" and m == 1 and (f.x - b.x) ^ 2 + (f.y - b.y) ^ 2 < 60 * 60 then
    local h = hide_at(b)
    st.hid = st.hid or t
    if h and t - st.hid < h.most and not h.free() then
      if not kept then
        keep(p, true)
        Speech.say(h.say)
      end
      return
    end
    if kept then
      keep(p, false)
      if h then
        Speech.say(h.go)
        calm = h.calm and seg + h.calm
      end
    end
  elseif kept then keep(p, false) end

  if m == 5 then st.air, st.stuck, st.climbed = nil, nil, true hold_jump(p, false) return end
  -- Past this point: on to the next one.
  if m == 1 then
    for _ = 1, 3 do
      local u, off = project(f, a, b)
      local done
      if JUMPS[b.action] or b.action == "drop" then
        done = st.air == seg and math.abs(f.z - b.z) < 90 or (b.action == "drop" and u >= 1 and f.z < b.z + 90)
        if st.air == seg and not done then
          -- Came down somewhere else.
          Log(string.format("run: missed point %d, at %.0f %.0f %.0f", seg, f.x, f.y, f.z))
          Run.missed = Run.missed + 1
          seg = nil
          return
        end
      elseif b.action == "climb" then
        done = f.z > b.z - 60
      else
        local near = (f.x - b.x) ^ 2 + (f.y - b.y) ^ 2
        done = (u >= 1 or near < 40 * 40) and math.abs(f.z - b.z) < 150
        if b.action == "hide" then done = near < 60 * 60 or u >= 1.5 end   -- (opened above)
        if b.action == "turn" then done = done or near < 60 * 60 end
      end
      if not done then break end
      st.air, st.climbed, st.said, st.beep, st.hid = nil, nil, nil, nil, nil
      seg = seg + 1
      a, b = b, pts[seg]
      if not b then hold_jump(p, false) Log("run: end of the line") return false end
      if a.action == "back" or a.action == "hide" then
        if a.action == "back" then safe(function() p.CharacterMovement:StopMovementImmediately() end) end
        World.set_facing_yaw(World.bearing(f, b))
      end
    end
  end

  -- Where to look: a little ahead on the line, but at a jump straight at its landing.
  local x, y = b.x, b.y
  if not JUMPS[b.action] and b.action ~= "climb" and b.action ~= "drop" then
    local ahead = 25 + sp * 0.09
    local i, u = seg, project(f, a, b)
    local px, py = a.x + math.max(0, u) * (b.x - a.x), a.y + math.max(0, u) * (b.y - a.y)
    while pts[i] do
      local q = pts[i]
      local d = math.sqrt((q.x - px) ^ 2 + (q.y - py) ^ 2)
      if d >= ahead then px, py = px + (q.x - px) / d * ahead, py + (q.y - py) / d * ahead break end
      px, py, ahead = q.x, q.y, ahead - d
      local n = pts[i + 1]
      -- Not round the corner of a climb or a jump: those are run at straight.
      if not n or q.action == "turn" or q.action == "hide" or q.action == "back" or JUMPS[n.action] and ahead > 0 and d > 60 then break end
      i = i + 1
    end
    x, y = px, py
  end
  -- In a jump on along its direction, not back to a landing point he's flown past.
  if m == 3 and (JUMPS[b.action] or b.action == "drop") then
    local dx, dy = b.x - a.x, b.y - a.y
    local d = math.max(1, math.sqrt(dx * dx + dy * dy))
    if project(f, a, b) > 0.7 then x, y = b.x + dx / d * 400, b.y + dy / d * 400 end
  end
  if not w then
    hold_jump(p, false)
    st.stuck = nil
    st.idle = st.idle or t
    if t - st.idle > 8000 then
      st.idle = t + 7000
      Speech.queue("Hold w and shift to run on.")
    end
    return
  end
  st.idle = nil
  if m == 1 then sprint(p) end
  local offAim = turn_to(f, x, y, dt)
  if b.action == "climb" and m == 1 then
    -- e grabs what his body faces.
    local yaw = World.bearing(f, b)
    if sp < 100 then safe(function() p:K2_SetActorRotation({ Pitch = 0, Yaw = yaw, Roll = 0 }, false) end) end
    -- (Said once he stands there: during a fall or a landing the game doesn't take e.)
    if t - (st.said or 0) > 4000 and sp < 50 and safe(function() return p.CurrentAction end, 0) == 0 then
      st.said = t
      Speech.say(cue(b))
    end
    hold_jump(p, false)
    return
  end

  -- Jumps: space does nothing before the edge, and at the edge he jumps.
  if m == 1 then
    local n = JUMPS[b.action] and b or pts[seg + 1]
    if n and JUMPS[n.action] then
      local e = JUMPS[b.action] and a or b
      local d = math.sqrt((f.x - e.x) ^ 2 + (f.y - e.y) ^ 2)
      if not st.beep and (d < math.max(120, sp * 0.3) or n == b) then st.beep = true Speech.raw("T1320,120,0.6") end
      if n == b and offAim < 25 then
        hold_jump(p, false)
        safe(function() p:Jump() end)
        if not st.air then Run.jumps = Run.jumps + 1 end
        st.air = seg
      elseif n ~= b then hold_jump(p, true) end
    else hold_jump(p, false) end
  elseif m == 3 then
    -- In the air, wherever it began: this is the jump (or the drop) that's due.
    local n = pts[seg + 1]
    if JUMPS[b.action] or b.action == "drop" then st.air = seg
    elseif n and (JUMPS[n.action] or n.action == "drop") and project(f, a, b) > 0.9 then
      seg = seg + 1
      st.air = seg
      if JUMPS[n.action] then
        -- Ran off the edge a frame early: jump in the air.
        safe(function() p.JumpMaxCount = 2 p:Jump() end)
        st.held = nil
        Log("run: jumped just past the edge")
      end
    end
  end

  -- Not getting on although w is down.
  if m == 1 and sp < 60 then
    st.stuck = st.stuck or t
    if t - st.stuck > 700 then
      st.stuck = t
      Run.stuck = Run.stuck + 1
      Log(string.format("run: STUCK at %.0f %.0f %.0f heading for point %d (%.0f %.0f)", f.x, f.y, f.z, seg, b.x, b.y))
      hold_jump(p, false)
      safe(function() p:Jump() end)
    end
  else st.stuck = nil end
end

function Run.active() return pts ~= nil end
function Run.point() return seg, pts and pts[seg] end

function Run.start(speech, log)
  if pts then return true end
  Speech, Log = speech, log
  local r = Routes.read("chase").tunnel
  if not r then return false end
  pts, seg, st = r.points, nil, {}
  return true
end
function Run.stop()
  if not pts then return end
  local p = World.player()
  if p then hold_jump(p, false) keep(p, false) end
  pts, seg, st = nil, nil, {}
end

function Run.loop(log)
  require("sched").on_level(function() pts, seg, st, walls, kept = nil, nil, {}, {}, nil end)
  LoopAsync(10, function()
    if pts then
      ExecuteInGameThread(function()
        if not pts then return end
        local ok, err = pcall(step)
        if not ok and err ~= Run.err then Run.err = err log("run: " .. tostring(err)) end
      end)
    end
    return false
  end)
end

return Run
