-- The walker: does what the guide says. Auto-walk uses it (autowalk.lua), and so do
-- the tests of every route. Also, dev only: steer Postmouse by hand and record the path walked, for routes
-- through places the planner can't handle. Used from dev "lua" commands:
--   local St = require("steer")
--   St.rec_start()                       start recording
--   St.go(yaw, ms, opts)                 walk facing yaw for ms; opts.jump = jump at start,
--                                        opts.jumpAfter = ms before jumping, opts.speed = 0..1
--   St.rec_stop() -> points              stop; points are { x, y, z, action }
--   St.status()                          position, movement mode
local World = require("world")

local St = {}
local rec, recording = {}, false
local lastPos, lastMode = nil, 1
local airStartZ, airPeakZ = nil, nil

-- Movement input. Input added from the mod's own tick reaches the game too
-- late in the frame: in between, the game brakes, and Postmouse crawls at
-- 0.5 m/s instead of running (2026-12-20). Added from inside the game's own
-- "move forward" input handler, which runs every frame just before movement,
-- it speeds up exactly like holding w (5 m/s within 0.3 s). So the walker
-- only sets what it wants (push), and a hook on that handler applies it.
-- A push lasts 100 ms unless renewed, so a finished walk stops by itself.
local drive = nil
local hookedPath = nil
local function ensure_hook(p)
  local path = p:GetClass():GetFullName():match("%s(.+)$")
  if not path or hookedPath == path then return end
  local ok, err = pcall(RegisterHook, path .. ":InpAxisEvt_MoveForwardBackwards_K2Node_InputAxisEvent_5", function(self)
    local d = drive
    if not d or require("sched").now_ms() - d.t > 100 then return end
    pcall(function() self:get():AddMovementInput({ X = d.x, Y = d.y, Z = 0 }, d.s, false) end)
  end)
  if ok then hookedPath = path else print("[PostmouseAccess] steer hook failed: " .. tostring(err) .. "\n") end
end
local function push(p, x, y, s)
  -- After waiting on a standing-jump spot: press forward along the camera, as a player would.
  if St.force_yaw then local r = math.rad(St.force_yaw); x, y = math.cos(r), math.sin(r) end
  ensure_hook(p)
  drive = { x = x, y = y, s = s or 1.0, t = require("sched").now_ms() }
end
function St.halt() drive = nil end
-- Another level: every walk, leap and climb stops before it touches anything (crash of 2026-12-22 12:01: a
-- test walk still running when the level changed, UE4SS.dll+0x4BAAAF as on 12-21).
require("sched").on_level(function() St.gen = (St.gen or 0) + 1 drive = nil if St.result == "running" then St.result = "level changed" end end)

local function feet()
  local p = World.player()
  local l = World.location(p)
  return { x = l.x, y = l.y, z = l.z - 57 }, p
end

local function add(pt, action)
  rec[#rec + 1] = { x = math.floor(pt.x + 0.5), y = math.floor(pt.y + 0.5), z = math.floor(pt.z + 0.5), action = action }
end

-- Sampling: walking points every metre; when you leave the ground, the
-- landing point is marked jump (went up first) or drop (only fell);
-- while on a wall (mode 5), the point where you get off is marked climb.
local function sample()
  if not recording then return end
  local pt, p = feet()
  local mode = p.CharacterMovement.MovementMode
  if mode == 3 then
    if lastMode ~= 3 then airStartZ, airPeakZ = pt.z, pt.z end
    airPeakZ = math.max(airPeakZ or pt.z, pt.z)
  elseif lastMode == 3 and mode == 1 then
    local rose = airPeakZ and airStartZ and airPeakZ > airStartZ + 30
    local fell = airStartZ and pt.z < airStartZ - 45
    add(pt, rose and "jump" or (fell and "drop" or "walk"))
    lastPos = pt
  elseif lastMode == 5 and mode ~= 5 then
    add(pt, "climb")
    lastPos = pt
  elseif mode == 1 and lastPos then
    local d = math.sqrt((pt.x - lastPos.x) ^ 2 + (pt.y - lastPos.y) ^ 2)
    if d >= 100 or math.abs(pt.z - lastPos.z) > 40 then add(pt, "walk"); lastPos = pt end
  end
  lastMode = mode
end

function St.rec_start()
  rec, recording = {}, true
  local pt = feet()
  add(pt, "start")
  lastPos, lastMode = pt, 1
  if not St.loop then
    St.loop = true
    LoopAsync(50, function()
      ExecuteInGameThread(function() pcall(sample) end)
      return false
    end)
  end
  return "recording"
end

function St.rec_stop()
  recording = false
  local pt = feet()
  if rec[#rec] and (math.abs(rec[#rec].x - pt.x) > 30 or math.abs(rec[#rec].y - pt.y) > 30) then add(pt, "walk") end
  return rec
end

function St.points() return rec end

-- Walk facing `yaw` (degrees, world) for `ms` milliseconds.
function St.go(yaw, ms, opts)
  opts = opts or {}
  local t0 = os.clock()
  local jumped = false
  World.set_facing_yaw(yaw)
  LoopAsync(16, function()
    local el = (os.clock() - t0) * 1000
    if el > ms then return true end
    ExecuteInGameThread(function()
      pcall(function()
        local p = World.player()
        local r = math.rad(yaw)
        push(p, math.cos(r), math.sin(r), opts.speed or 1.0)
        if (opts.jump or opts.jumpAfter) and not jumped and el >= (opts.jumpAfter or 0) then p:Jump(); jumped = true end
      end)
    end)
    return false
  end)
  return "going"
end

-- Go to a point, steering straight at it every frame. opts.jumpDist: jump once
-- when the horizontal distance falls to this (cm). Sets St.result to
-- "reached" or "failed" (no progress for 2.5 s, or 20 s in all).
-- A point counts as reached within 45 cm across and 60 cm in height;
-- opts.drop also accepts being anywhere below it once across.
function St.go_to(x, y, z, opts)
  opts = opts or {}
  St.force_yaw = nil
  St.result = "running"
  -- Each go_to stops the one before it; old loops must not steer or report.
  St.gen = (St.gen or 0) + 1
  local gen = St.gen
  local t0, best, bestAt, jumped = os.clock(), math.huge, os.clock(), false
  local backing, backBy = nil, 150
  local jumpAt, tries = nil, 0
  local wDown, flown = false, false
  St.backed = false
  LoopAsync(16, function()
    if St.gen ~= gen or St.result ~= "running" then
      if wDown then wDown = false; St.keys("w-") end
      return true
    end
    ExecuteInGameThread(function()
      pcall(function()
        if St.gen ~= gen then return end
        local pt, p = feet()
        local dx, dy = x - pt.x, y - pt.y
        local d = math.sqrt(dx * dx + dy * dy)
        -- A jump point only counts once you're really up there, not standing below it.
        local below = opts.jumpDist and 40 or 60
        -- Only on the ground: passing over a point mid-jump isn't reaching it.
        local grounded = p.CharacterMovement.MovementMode == 1
        -- Standing jump with real keys: w stays down until he has landed.
        -- (The keys reach the game late when it runs in the background: the
        -- jump isn't over before it has begun.)
        if jumped and not grounded then flown = true end
        local landed = jumped and grounded and jumpAt and (os.clock() - jumpAt > (opts.keyJump and not flown and 1.2 or 0.35 + (St.STEP_DELAY_MS or 0) / 1000))
        if opts.keyJump and jumped and wDown and landed then
          wDown = false; St.keys("w-")
        end
        -- Dev trace of this go_to: a sample every ~100 ms.
        St.trace = St.trace or {}
        if St.trace_gen ~= gen then St.trace, St.trace_gen, St.trace_t = {}, gen, 0 end
        if os.clock() - St.trace_t > 0.1 then
          St.trace_t = os.clock()
          St.trace[#St.trace + 1] = string.format("%.1f:%.0f,%.0f,%.0f m%d", os.clock() - t0, pt.x, pt.y, pt.z, p.CharacterMovement.MovementMode)
        end
        -- Standing jump: first come to a stop where you are, then face the
        -- ledge; the jump goes off at once after that (d is under jumpDist).
        if opts.stand and not opts.settled then
          bestAt = os.clock()
          local v = p:GetVelocity()
          if grounded and math.sqrt(v.X * v.X + v.Y * v.Y) < 20 then
            -- St.STAND_WAIT_MS > 0: wait like a player and let the guide turn you.
            opts.stillAt = opts.stillAt or os.clock()
            -- A player presses w after hearing "Facing the ledge", half a second at the earliest.
            local G = St.STAND_WAIT_MS > 0 and package.loaded.guide
            local waited = (os.clock() - opts.stillAt) * 1000
            local faced = not (G and G.active) or (G.faced_at() and require("sched").now_ms() - G.faced_at() >= 500) or waited > 4000
            if waited >= St.STAND_WAIT_MS and faced then
              opts.settled = true
              if St.STAND_WAIT_MS == 0 then World.set_facing_yaw(math.deg(math.atan(dy, dx))) end
              St.stand_yaw = World.facing_yaw()
              if St.STAND_WAIT_MS > 0 then St.force_yaw = St.stand_yaw end
              if opts.hopOn then p:Jump() end
            end
          else
            opts.stillAt = nil
          end
          return
        end
        -- Stopped a little short and the guide has turned him to the ledge and holds him: he's there, as for a player.
        local G0 = opts.takeoff and package.loaded.guide
        if G0 and G0.active and G0.faced_at() and G0.faced_at() > opts.takeoff and d < 45 then St.result = "reached"; return end
        if grounded and d < (opts.radius or 45) and ((pt.z > z - below and pt.z < z + 60) or (opts.drop and pt.z < z + 60)) then St.result = "reached"; return end
        if d < best - 10 then best, bestAt = d, os.clock() end
        -- With the guide on, do what it says when stuck: "Jump forward here".
        local G = St.STAND_WAIT_MS > 0 and package.loaded.guide
        if G and G.wants_jump and grounded then
          G.wants_jump, bestAt = false, os.clock()
          St.hinted_jumps = (St.hinted_jumps or 0) + 1
          p:Jump()
        end
        if os.clock() - bestAt > (G and 5 or 2.5) or os.clock() - t0 > 20 then St.result = "failed"; return end
        -- Hop runs aim at each point of the run in turn, like the guide's beacon.
        local ax, ay = dx, dy
        if opts.via then
          local v = opts.via[opts.vi or 1]
          while v and math.sqrt((v.x - pt.x) ^ 2 + (v.y - pt.y) ^ 2) < 70 do
            opts.vi = (opts.vi or 1) + 1
            v = opts.via[opts.vi]
          end
          if v then ax, ay = v.x - pt.x, v.y - pt.y end
        end
        local al = math.max(1, math.sqrt(ax * ax + ay * ay))
        -- (With real keys, a player's view doesn't turn during the jump either.)
        if not (opts.keyJump and wDown) then World.set_facing_yaw(math.deg(math.atan(ay, ax))) end
        -- Backing off for a run-up: move away until 1.5 m beyond the take-off (1 s at most), room to get up to speed, nothing else.
        if backing then
          if d < opts.jumpDist + backBy and os.clock() - backing < 1.0 then
            push(p, -dx / d, -dy / d, 1.0)
            bestAt = os.clock()
            return
          end
          backing = nil
          best, bestAt = math.huge, os.clock()
        end
        if not wDown then push(p, ax / al, ay / al, opts.speed or 1.0) end
        -- Hop run: jump again every time you land, until the last 1.3 m, where the
        -- guide says "Stop jumping, walk" (a hop
        -- carries about 1.8 m, so hopping there overshoots the top).
        if opts.hop and grounded and d > 130 then p:Jump() end
        -- Jump only on the ground (a jump pressed mid-air does nothing) and at running
        -- speed; too slow and already close: back off first.
        -- Missed: landed again still below the point. Like the guide says, take
        -- a step back and try again (twice at most).
        -- Landed from a standing jump: let go of w and follow the beacon again.
        if landed then St.force_yaw = nil end
        if landed and pt.z < z - below then
          tries = tries + 1
          St.retries = (St.retries or 0) + 1
          if tries > 2 then St.result = "failed"; return end
          jumped, jumpAt, flown = false, nil, false
          backing, backBy = os.clock(), 80
          bestAt = os.clock()
          return
        end
        -- Already up at the point's height (a jump carried you further): just walk.
        -- opts.gap: a jump across a gap to ground that isn't higher.
        -- Held on the take-off spot by the guide ("Hold w and jump"), w doesn't move him: jump from there, like a player.
        local held = opts.stand and opts.settled and os.clock() - bestAt > 0.8
        if opts.jumpDist and not jumped and grounded and (d <= opts.jumpDist or held) and (pt.z < z - 30 or opts.gap) then
          local v = p:GetVelocity()
          local speed = math.sqrt(v.X * v.X + v.Y * v.Y)
          if speed >= 420 or not opts.runUp then
            if opts.keyJump then
              wDown = true
              St.keys(string.format("w+ wait:%d space:80", St.STEP_DELAY_MS or 0))
            else p:Jump() end
            jumped = true; jumpAt = os.clock()
            St.last_jump = string.format("d=%.0f speed=%.0f at %.0f,%.0f,%.0f backed=%s", d, speed, pt.x, pt.y, pt.z, tostring(St.backed))
          else
            backing, backBy = os.clock(), 150; St.backed = true
          end
        end
      end)
    end)
    return false
  end)
  return "going"
end

-- Sprint jump across a gap, as the guide counts it in: from standing still on
-- the run-up spot, face the landing point, hold sprint and forward, and jump
-- St.LEAP_JT seconds after setting off (the guide's high beep is at 0.5 s).
-- Sprint is set the way the game's own sprint key does (bSprintHeld and the
-- sprinting speed). Sets St.result like go_to.
-- Caution (2026-12-20): movement input from Lua speeds up far slower than the
-- real w key (about 1.2 m/s after 0.5 s, against 11 m/s with keys), so this
-- falls short where a player lands. Check leaps with dev/leap_trial.sh.
St.LEAP_JT = 0.5
St.LEAP_REACT_MS = 150   -- dev, guide on: jump this long after the high beep (negative: never jump)
St.STAND_WAIT_MS = 0   -- dev: wait this long on a standing-jump spot before jumping
St.WALL_WAIT_S = 0.6     -- dev: how long the walker hangs on a wall before a wall jump
St.STEP_DELAY_MS = 100   -- dev, guide on: standing jumps are made with real keys, space this long after w
St.stand_yaw = nil
-- gap = true: no sprint, and with real keys (dev/postkey.py), because movement
-- input from Lua speeds up too slowly for the timing to mean anything.
-- from: the run-up spot. Run past it, or put down beside it: back onto it slowly, like the guide's beacon says
-- (2026-12-25: auto-walk stood 1.1 m beyond it, and the count-in never came).
function St.leap(x, y, z, gap, wall, from)
  St.result = "running"
  St.gen = (St.gen or 0) + 1
  local gen = St.gen
  local now = function() return require("sched").now_ms() end
  local t0, still, moved, jumped, air = now(), nil, nil, false, false
  local readyAt, beep3 = nil, nil
  local idle, homing = nil, false
  local p0 = World.player()
  local walkMax = p0.CharacterMovement.MaxWalkSpeed
  -- Called off halfway (auto-walk stopped): no more sprinting.
  St.unsprint = function()
    St.unsprint = nil
    if gap then return end
    pcall(function()
      local p = World.player()
      p.bSprintHeld = false
      p.CharacterMovement.MaxWalkSpeed = walkMax
    end)
  end
  local function done(res)
    St.unsprint = nil
    pcall(function()
      local p = World.player()
      if gap then St.keys("w-") return end
      p.bSprintHeld = false
      p.CharacterMovement.MaxWalkSpeed = walkMax
    end)
    St.result = res
  end
  LoopAsync(16, function()
    if St.gen ~= gen or St.result ~= "running" then return true end
    ExecuteInGameThread(function()
      pcall(function()
        if St.gen ~= gen or St.result ~= "running" then return end
        local pt, p = feet()
        local t = now()
        local m = p.CharacterMovement.MovementMode
        local v = p:GetVelocity()
        local sp = math.sqrt(v.X * v.X + v.Y * v.Y)
        if t - t0 > 15000 then done("failed"); return end
        if not moved then
          if homing then
            local hx, hy = from.x - pt.x, from.y - pt.y
            local hd = math.sqrt(hx * hx + hy * hy)
            if hd < 30 or m ~= 1 then homing, still, idle = false, nil, nil St.halt()
            else push(p, hx / hd, hy / hd, 0.4) end
            return
          end
          idle = sp <= 20 and m == 1 and (idle or t) or nil
          if from and idle and t - idle > 800 and math.abs(from.z - pt.z) < 60 and not (package.loaded.guide and package.loaded.guide.leap_phase() == "ready") then
            local hd = math.sqrt((from.x - pt.x) ^ 2 + (from.y - pt.y) ^ 2)
            if hd > 60 and hd < 400 then homing = true return end
          end
          -- Stand still for 300 ms first, like the guide waits before counting in.
          if sp > 20 or m ~= 1 then still = nil; return end
          still = still or t
          if t - still < 300 then return end
          if St.STAND_WAIT_MS > 0 then
            -- With the guide on: wait for it to face you and count you in, take
            -- STAND_WAIT_MS to set off, and jump on its high beep.
            local G = package.loaded.guide
            if not (G and G.leap_phase() == "ready") then still = t - 300; return end
            readyAt = readyAt or t
            if t - readyAt < St.STAND_WAIT_MS then return end
            beep3 = nil
            G.on_leap_beep = function(n) if n == 3 then beep3 = now() end end
          else
            World.set_facing_yaw(math.deg(math.atan(y - pt.y, x - pt.x)))
          end
          if gap then St.keys("w+") else
            p.bSprintHeld = true
            p.CharacterMovement.MaxWalkSpeed = p.SprintingSpeed
          end
          moved = t
          St.last_leap = nil
        end
        if m == 3 then air = true end
        if wall and m == 5 then done("reached") return end
        if air and m == 1 then
          local d = math.sqrt((x - pt.x) ^ 2 + (y - pt.y) ^ 2)
          St.last_leap = string.format("landed %.0f,%.0f,%.0f d=%.0f dz=%.0f", pt.x, pt.y, pt.z, d, pt.z - z)
          done((d < 500 and math.abs(pt.z - z) < 100) and "reached" or "failed")
          return
        end
        if not air then
          local r = math.rad(World.facing_yaw())
          if not gap then push(p, math.cos(r), math.sin(r), 1.0) end
          local due
          if St.STAND_WAIT_MS > 0 then due = beep3 and St.LEAP_REACT_MS >= 0 and t - beep3 >= St.LEAP_REACT_MS
          else due = t - moved >= St.LEAP_JT * 1000 end
          if not jumped and due then
            if gap then St.keys("space") else p:Jump() end
            jumped = true
            St.last_jump = string.format("leap at %.0f,%.0f,%.0f speed=%.0f", pt.x, pt.y, pt.z, sp)
          end
        elseif not gap then
          -- Keep holding forward in the air, as a player holding w would.
          local r = math.rad(World.facing_yaw())
          push(p, math.cos(r), math.sin(r), 1.0)
        end
      end)
    end)
    return false
  end)
  return "leaping"
end

-- Real key presses: dev/postkey.py (started by walk.py and play.py) reads this
-- file and sends the keys to the game's window, also in the background.
-- (St.press, set by autowalk.lua: through the mod's own bridge program instead.)
St.press = nil
function St.keys(steps)
  if St.press then return St.press(steps) end
  local f = io.open(require("routes").dir .. "dev_out\\keys.txt", "a")
  if f then f:write(steps .. "\n") f:close()
  else LoopAsync(20, function() St.keys(steps) return true end) end   -- the file was busy: once more
end

-- A climb, as the guide says it: wait to be turned to the wall, press e, hold w
-- until Postmouse has pulled himself over the top, or (hang) until he's at
-- height z, still holding on, for a wall jump.
-- down = true: hold s instead, down to height z.
function St.climb(x, y, z, hang, down, hop)
  local key = down and "s" or "w"
  St.result = "running"
  St.gen = (St.gen or 0) + 1
  local gen, t0, grabbed, high = St.gen, os.clock(), nil, os.clock()
  local bestZ, low, holding = -1e9, 1e9, false
  St.trace, St.trace_gen, St.trace_t = {}, gen, 0
  local function finish(r)
    if holding then St.key_up(key) holding = false end
    St.result = r
  end
  LoopAsync(16, function()
    if St.gen ~= gen or St.result ~= "running" then if holding then St.keys(key .. "-") holding = false end return true end
    ExecuteInGameThread(function()
      pcall(function()
        if St.gen ~= gen or St.result ~= "running" then return end
        local pt, p = feet()
        local mode = p.CharacterMovement.MovementMode
        local t = os.clock() - t0
        if os.clock() - St.trace_t > 0.25 then
          St.trace_t = os.clock()
          St.trace[#St.trace + 1] = string.format("%.1f:%.0f,%.0f,%.0f m%d", t, pt.x, pt.y, pt.z, mode)
        end
        if pt.z > bestZ + 5 then bestZ, high = pt.z, os.clock() end
        -- Already holding on (after moving sideways): just go on up.
        if not grabbed and mode == 5 then grabbed, high = os.clock(), os.clock() end
        if not grabbed then
          -- Give the guide time to turn us (and to say so).
          if t > math.max(1.2, St.STAND_WAIT_MS / 1000) then
            grabbed = os.clock()
            St.keys(hop and "space:80 wait:200 e" or "e")   -- hop: grab on in the air
          end
          return
        end
        if mode == 5 and not holding and os.clock() - grabbed > 0.3 + St.KEY_LATE_MS / 1000 then holding = true St.keys(key .. "+") end
        if down then
          if pt.z < low - 5 then low, high = pt.z, os.clock() end
          if (hang and mode == 5 or mode == 1) and pt.z <= z + 5 then finish("reached"); return end
          if os.clock() - math.max(high, grabbed) > 4 then finish("failed") end
          return
        end
        if hang and mode == 5 and pt.z >= z then finish("reached"); return end
        if not hang and mode == 1 and pt.z > z - 100 then finish("reached"); return end
        if os.clock() - math.max(high, grabbed) > 4 then finish("failed") end
      end)
    end)
    return false
  end)
end

-- Lets go of a key as late as a person would (St.KEY_LATE_MS after hearing it).
St.KEY_LATE_MS = 0
function St.key_up(k)
  if St.KEY_LATE_MS <= 0 then St.keys(k .. "-") return end
  LoopAsync(St.KEY_LATE_MS, function() St.keys(k .. "-") return true end)
end

-- Along a wall: hold d or a until the spot is reached.
function St.wall_side(x, y, side)
  St.result = "running"
  St.gen = (St.gen or 0) + 1
  local gen, t0, holding = St.gen, os.clock(), false
  local k = side == "right" and "d" or "a"
  LoopAsync(16, function()
    if St.gen ~= gen or St.result ~= "running" then if holding then St.key_up(k) holding = false end return true end
    ExecuteInGameThread(function()
      pcall(function()
        local pt, p = feet()
        local t = os.clock() - t0
        if t > 0.4 + St.KEY_LATE_MS / 1000 and not holding and St.result == "running" then holding = true St.keys(k .. "+") end
        -- The guide holds us at the spot and says "Stop"; without it, stop there ourselves.
        local G = package.loaded.guide
        local d = math.sqrt((pt.x - x) ^ 2 + (pt.y - y) ^ 2)
        local h = G and G.active and G.held_point()
        if (h and math.abs(h.x - x) + math.abs(h.y - y) < 2) or (d < 12 and not (G and G.active)) then St.result = "reached"
        elseif t > 6 or p.CharacterMovement.MovementMode ~= 5 then St.result = "failed" end
      end)
    end)
    return false
  end)
end

-- A wall jump: half a second to hear the guide, then d or a and space.
function St.wall_jump(x, y, z, side)
  St.result = "running"
  St.gen = (St.gen or 0) + 1
  local gen, t0, sent = St.gen, os.clock(), false
  LoopAsync(50, function()
    if St.gen ~= gen or St.result ~= "running" then return true end
    ExecuteInGameThread(function()
      pcall(function()
        local pt, p = feet()
        local t, mode = os.clock() - t0, p.CharacterMovement.MovementMode
        if not sent and t > St.WALL_WAIT_S + St.KEY_LATE_MS / 1000 then
          sent = true
          local k = side == "right" and "d" or side == "left" and "a" or nil
          St.keys(k and (k .. "+ wait:80 space wait:400 " .. k .. "-") or side == "letgo" and "e" or "space")
        elseif sent and t > 1.2 and mode == 1 then
          St.result = (math.sqrt((pt.x - x) ^ 2 + (pt.y - y) ^ 2) < 150 and math.abs(pt.z - z) < 100) and "reached" or "failed"
        elseif t > 6 then St.result = "failed" end
      end)
    end)
    return false
  end)
end

-- Strict walk: follow route points in order, doing only what the guide says
-- (walk, jump at "jump" points, walk off at "drop" points), no recoveries.
-- St.follow_result: { running, at = index reached, failed_at = index }.
function St.follow(points, from)
  St.follow_result = { running = true, at = from - 1 }
  local fr = St.follow_result
  local i = from
  local ti = from
  local Routes = require("routes")
  local function step()
    local q = points[i]
    if not q then St.follow_result.running = false; return end
    ti = i
    -- Same as the guide: a run of short jumps up a slope is one move.
    local j = Routes.hop_run(points, i)
    if j then
      ti = j
      local e = points[j]
      local via = {}
      for k = i, j - 1 do via[#via + 1] = points[k] end
      St.go_to(e.x, e.y, e.z, { hop = true, via = via, radius = j == #points and 90 or nil })
      return
    end
    if q.action == "gap" then
      St.leap(q.x, q.y, q.z, true, nil, points[i - 1])
      return
    end
    if q.action == "leap" then
      St.leap(q.x, q.y, q.z, nil, q.wall, points[i - 1])
      return
    end
    if q.action == "climb" then
      St.climb(q.x, q.y, q.z, Routes.on_wall(points[i + 1]), nil, q.hop)
      return
    end
    if q.action == "climbdown" then
      St.climb(q.x, q.y, q.z, Routes.on_wall(points[i + 1]), true)
      return
    end
    if Routes.wall_side(q) then
      St.wall_side(q.x, q.y, Routes.wall_side(q))
      return
    end
    if q.action == "letgo" then
      St.wall_jump(q.x, q.y, q.z, "letgo")
      return
    end
    if Routes.wall_jump(q) then
      St.wall_jump(q.x, q.y, q.z, Routes.wall_jump(q))
      return
    end
    local prev = points[i - 1]
    -- The last steps onto or up to something you use: slowly, until you're there.
    if q.touch then
      St.go_to(q.x, q.y, q.z, { speed = 0.4, radius = 12 })
      return
    end
    -- Take-off spot of a standing jump: walk there slowly (left control, as the
    -- guide says) and stop on it.
    if Routes.takeoff(points, i) then
      St.go_to(q.x, q.y, q.z, { speed = 0.4, radius = 20, takeoff = require("sched").now_ms() })
      return
    end
    -- A narrow straight: stop, be turned along it, and hold forward to its end.
    if prev and prev.action == "turn" then
      ti = Routes.straight_end(points, i - 1)
      local e = points[ti]
      St.go_to(e.x, e.y, e.z, { stand = true, hopOn = q.action == "jump", radius = e.action == "turn" and 30 or nil })
      return
    end
    if Routes.standing_jump(q, prev) then
      local sd = math.sqrt((q.x - prev.x) ^ 2 + (q.y - prev.y) ^ 2)
      -- Landing counts within 90 cm, as for the guide.
      St.go_to(q.x, q.y, q.z, { jumpDist = sd + 60, stand = true, radius = 90, gap = q.z - prev.z <= 30,
        keyJump = St.STAND_WAIT_MS > 0 })
      return
    end
    local seg = prev and math.sqrt((q.x - prev.x) ^ 2 + (q.y - prev.y) ^ 2) or 0
    -- Same rule as the guide's cue: a big jump right after landing needs a run-up.
    local big = q.action == "jump" and prev and seg > 100 and (q.z - prev.z > 100 or ((prev.action == "jump" or prev.action == "drop") and q.z - prev.z > 80))
    St.go_to(q.x, q.y, q.z, {
      -- Big jumps up to 2 m out take off a step before the point: the point is
      -- often right at the foot of the rise, too close to clear its edge.
      -- Longer ones need running speed to carry that far (tested 2026-11-06).
      gap = q.action == "jump" and prev and q.z - prev.z <= 30 or nil,
      jumpDist = q.action == "jump" and (seg + ((big and seg <= 200) and 60 or 30)) or nil,
      -- Like the guide's cue ("take a step back, then run and jump"): every big jump gets a run-up.
      runUp = big,
      drop = q.action == "drop",
      -- The end of the route: the guide says you've arrived within 90 cm.
      radius = i == #points and 90 or nil,
    })
  end
  step()
  LoopAsync(100, function()
    if St.follow_result ~= fr or not fr.running then return true end
    -- Same as the guide: standing on a later point (up to 3 ahead), for
    -- example after a jump that carried you further, counts as reaching it.
    if St.result == "running" then
      local pt, p = feet()
      if p.CharacterMovement.MovementMode == 1 then
        local v = p:GetVelocity()
        local standing = v.X * v.X + v.Y * v.Y < 50 * 50
        for k = ti + 1, math.min(ti + 3, #points) do
          local q = points[k]
          local exact = Routes.takeoff(points, k)
          if not q.touch and math.sqrt((q.x - pt.x) ^ 2 + (q.y - pt.y) ^ 2) < (exact and 20 or 90) and q.z - pt.z < 40 and q.z - pt.z > -60 and (standing or not exact) then
            St.skips = (St.skips or 0) + 1
            ti = k
            St.result = "reached"
            break
          end
        end
      end
    end
    if St.result == "reached" then
      St.follow_result.at = ti
      i = ti + 1
      step()
    elseif St.result == "failed" then
      St.follow_result.running = false
      St.follow_result.failed_at = ti
    end
    return false
  end)
  return "following"
end

function St.status()
  local pt, p = feet()
  return string.format("%.0f %.0f %.0f mode=%s yaw=%.0f", pt.x, pt.y, pt.z, tostring(p.CharacterMovement.MovementMode), World.facing_yaw())
end

return St
