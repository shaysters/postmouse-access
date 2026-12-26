-- Guided path: a beacon sound leads you point to point along the route
-- Nav found, with spoken cues for jumps, drops and climbs.
local World = require("world")
local Nav = require("nav")
local Planner = require("planner")
local Routes = require("routes")
local Rescue = require("rescue")
local Bed = require("bed")
local Puzzle = require("puzzle")
local Tower = require("tower")
local safe = World.safe

local Guide = {}
local Speech, Log

Guide.active = false
Guide.USE_SEARCH = false   -- dev only until the area survey exists
local target = nil        -- { actor = , name = }
local route = nil         -- waypoints
local idx = 0             -- next waypoint
local lastCue = 0
local offSince, fallenSince = nil, nil
local stuckSince, stuckBest = nil, nil
local stuckTimes = 0        -- how often in this trip
local jumpHinted = false
local hopTop = nil         -- index of the hop run top being aimed at
local lastFalling = false
local finished = nil        -- { route, at }: the route just completed
local groundAt = nil       -- since when he's been on his feet (nil while falling)
local hopStopSaid = false
local lastStuck = nil
local onWall = false      -- holding on to a wall at the last tick
local hang = nil           -- w held on a wall without getting anywhere: { z, t }
local sideHang = nil       -- a or d held on a wall without getting anywhere: { x, y, t }
local wallSaid = nil       -- when the wall jump was last explained
local rerouting = false
-- Every search for a way belongs to one trip number. A search can take 20 seconds;
-- if the guide was started anew or stopped meanwhile, its result is thrown away
-- (it once said "Drop down" for an old route, high up on a branch).
local tripNo = 0

local function send(cmd) Speech.raw(cmd) end

local function stop_beacon() send("Q") end

-- The cue for reaching route point wp; prev is the point before it.
-- A jump over 1 m up, or a big one straight after landing, needs a run-up,
-- unless it's within a metre: a standing jump reaches 1.8 m, and stepping back
-- off a small perch would be a fall.
-- What to do on the wall to get to a wall jump's landing.
local function wall_text(wp)
  if wp.action == "climb" then return "Hold w to climb up" end
  if wp.action == "climbdown" then return "Hold s to climb down" end
  if wp.action == "letgo" then return "Press e to let go: a ledge is right below you" end
  local along = Routes.wall_side(wp)
  if along then return "Let go of w. Hold " .. (along == "right" and "d" or "a") .. " to move along the wall to the " .. along end
  local side = Routes.wall_jump(wp)
  if side == "back" then return "Press space to jump off, straight back" end
  return "Hold " .. (side == "right" and "d" or "a") .. " and press space, to jump off to the " .. side
end

local function cue_for(wp, prev)
  if wp.action == "jump" then
    if Routes.standing_jump(wp, prev) then return "Stop here: high ledge ahead." end
    local far = prev and math.sqrt((wp.x - prev.x) ^ 2 + (wp.y - prev.y) ^ 2) > 100
    if far and (wp.z - prev.z > 100 or ((prev.action == "jump" or prev.action == "drop") and wp.z - prev.z > 80)) then
      return "Jump: take a step back, then run and jump"
    end
    return "Jump"
  end
  if wp.action == "drop" then return "Drop down" end
  if wp.action == "climb" then return wp.hop and "Stop. Climb ahead, with a jump first" or "Stop. Climb ahead" end
  if wp.action == "climbdown" then return "Stop. Climb down ahead" end
  if wp.wall then return "Stop. Sprint jump ahead, onto a wall you can climb" end
  if wp.action == "leap" then return "Stop. Sprint jump ahead, across a gap" end
  if wp.action == "gap" then return "Stop. Running jump ahead, across a gap" end
  return nil
end

-- Sprint jumps ("leap" points, only on prepared routes): gaps too wide for a
-- running jump. The point before a leap is the run-up spot, a set distance
-- from the edge. You stop there, the guide turns you to the gap, and you hold
-- shift and w. From a standing start the run is the same every time, so the
-- guide counts you in: beep, beep, high beep, a quarter second apart, and you
-- jump on the high beep. Both leaps in the Yellow Woods land when the jump
-- comes 0.4 to 0.77 s after you set off (tested 2026-11-29), so the high beep
-- at 0.5 s leaves a quarter second for reacting late.
-- Re-tested 2026-12-20 with real keys (dev/leap_trial.sh) on the current route:
-- onto the crane deck from (-27750, 39900) lands for jumps 0.55 to 0.8 s after
-- setting off; off the deck's west end from (-32700, 36300) lands for any jump
-- from 0.2 to 0.8 s, or none (walking off without sprint falls in the water).
-- "gap" points are the same without sprint, for gaps only just too wide for a
-- jump from standing: hold w alone, and the same three beeps, a little faster.
-- Between the mushrooms of the letter-2 trunks the jump lands 0.4 to 0.74 s
-- after setting off (real keys, 2026-12-21); the high beep comes at 0.4 s.
-- Onto a wall the run-up can be short (a mushroom of 2.5 m): faster beeps still.
local LEAP_BEAT_MS, GAP_BEAT_MS, WALL_BEAT_MS = 250, 200, 160
local standStill, standFaced, facedAt = nil, nil, nil   -- standing jumps: still since (ms), route index already faced
local leap = nil   -- { phase = "wait"|"ready"|"run", still = ms, t0 = ms, beeps = n, air = bool }
Guide.on_leap_beep = nil   -- dev: called with the beep number (3 = jump)

local function hspeed(p)
  local v = safe(function() return p:GetVelocity() end, nil)
  if not v then return 0 end
  return math.sqrt(v.X * v.X + v.Y * v.Y)
end

local function now_ms() return require("sched").now_ms() end

-- Whether e reaches the thing where he has come to a stop: only a look taken since he stopped counts.
-- In reach as he runs past isn't in reach where he ends up (the mossy stone's stamp, 7 of 14).
local stoppedAt = nil   -- kept up by every tick; nil while he moves
local function e_reaches_here(want)
  local S = require("scanner")
  return stoppedAt ~= nil and S.offered(want) and S.polled_at() > stoppedAt
end

-- Horizontal distance from point p to segment a-b, in cm.
local function seg_dist(p, a, b)
  local vx, vy = b.x - a.x, b.y - a.y
  local wx, wy = p.x - a.x, p.y - a.y
  local l2 = vx * vx + vy * vy
  local t = l2 > 0 and math.max(0, math.min(1, (wx * vx + wy * vy) / l2)) or 0
  local dx, dy = wx - t * vx, wy - t * vy
  return math.sqrt(dx * dx + dy * dy)
end

-- Say what a route is like and start following it.
local function announce(wps, partial, reason, prepared)
  Guide.direct = false
  route, idx = wps, 2
  hopTop, lastFalling = nil, false
  leap = nil
  standStill, standFaced = nil, nil
  local meters, drops, jumps, climbs, leaps, walls = 0, 0, 0, 0, 0, 0
  for i = 2, #wps do
    local a, b = wps[i - 1], wps[i]
    meters = meters + math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) / 100
    if b.action == "drop" then drops = drops + 1 elseif b.action == "jump" then jumps = jumps + 1
    elseif b.action == "climb" or b.action == "climbdown" then climbs = climbs + 1 elseif b.action == "leap" then leaps = leaps + 1 elseif b.action == "gap" then jumps = jumps + 1
    elseif Routes.wall_jump(b) then walls = walls + 1 end
  end
  local parts = {}
  if leaps > 0 then parts[#parts + 1] = leaps .. (leaps == 1 and " sprint jump" or " sprint jumps") end
  if jumps > 0 then parts[#parts + 1] = jumps .. (jumps == 1 and " jump" or " jumps") end
  if climbs > 0 then parts[#parts + 1] = climbs .. (climbs == 1 and " climb" or " climbs") end
  if walls > 0 then parts[#parts + 1] = walls .. (walls == 1 and " wall jump" or " wall jumps") end
  if drops > 0 then parts[#parts + 1] = drops .. (drops == 1 and " drop" or " drops") end
  local msg = (reason or "Route to ") .. target.name .. ", " .. World.meters(meters)
  if #parts > 0 then msg = msg .. ", " .. table.concat(parts, ", ") end
  if partial then
    msg = msg .. ". You can't walk all the way there yet: this goes as close as the ground allows. " ..
      "Something on the way may need solving first, such as a bridge or a switch"
  end
  Guide.partial = partial
  Guide.prepared = prepared
  Speech.say(msg .. ".")
  local c = cue_for(route[idx], route[idx - 1])
  if c then Speech.queue(c) end
end

-- What to do next, said on arriving at the end of a prepared route.
local ARRIVE_NOTES = {
  switch_to_crane = "The left button is one step ahead. Step onto it and stay there while the crane turns.",
}
local arriveNote = nil

-- A trip over the prepared routes (they form a network, see routes.lua).
local function try_prepared(pos, here, reason)
  local wps, r, tail = Routes.trip({ x = here.x, y = here.y, z = here.z - 57 }, pos)
  if not wps or #wps < 2 then return false end
  Log(string.format("following prepared routes to %s, %d points", r.id, #wps))
  announce(wps, r.partial and not tail, reason, true)
  arriveNote = not tail and { route = wps, text = ARRIVE_NOTES[r.id] } or nil
  return true
end
-- Dev and tests: the route being followed, and the point you're heading for.
function Guide.current() return route, idx end

-- What prepared routes have to leave out for now: the boulder that blocks the
-- ravine behind the post office from the second letter on, and climbs until
-- Postmouse has learned to climb.
Routes.blocked = function()
  local out = {}
  for _, b in ipairs(FindAllOf("BP_BlockingBoulder_C") or {}) do
    local l = safe(function() return b:IsValid() and World.location(b) end, nil)
    if l then out[#out + 1] = { x = l.x, y = l.y, z = l.z, r = 300 } end
  end
  return out
end
Routes.reach = function(here, p, hop)
  local ok, _, way = Nav.walk_line(here, p, Planner.deadly, hop, not hop)
  if ok then return "walk", way end
  return not hop and Nav.drop_line(here, p, Planner.deadly) and "drop" or nil
end
Routes.can_climb = function()
  return safe(function() return World.player().bCanClimb end, false) == true
end

-- Where to lead you for a target. Characters only talk to you from a small
-- zone in front of their face (ConversationBounds), which can be metres from
-- where they stand (a tortoise's head is above a rock, not at his feet).
-- A goal marker with a character beside it leads to that character's zone.
local function talk_spot(actor)
  return safe(function()
    local b = actor.ConversationBounds
    if not b or not b:IsValid() then return nil end
    local l = b:K2_GetComponentLocation()
    return { x = l.X, y = l.Y, z = l.Z }
  end, nil)
end

function Guide.target_point(actor)
  local spot = talk_spot(actor)
  if spot then return spot end
  local pos = World.location(actor)
  if not pos then return nil end
  if World.class_name(actor):find("PickUpAble") then pos.moves = true end
  if World.class_name(actor) == "BP_Waymarker_C" then
    local best, bestD = nil, 1000
    for _, n in ipairs(FindAllOf("BP_NPC_C") or {}) do
      local l = World.location(n)
      local d = l and math.sqrt((l.x - pos.x) ^ 2 + (l.y - pos.y) ^ 2) or math.huge
      if d < bestD then
        local sp = talk_spot(n)
        if sp then best, bestD = sp, d end
      end
    end
    if best then return best end
  end
  return pos
end

-- No route point you can walk straight to: look for a way to one nearby, and go
-- on from there. If there is none, say how to get back.
local start_route
local cutOff = nil   -- { x, y, reason }: no way found from here; try again elsewhere
local searchSince = nil   -- looking for a way back to a route since then (ms)
local searchSaid = false
local FULL_CAP = Planner.TIME_CAP
local function join_by_plan(pos, here, reason)
  local feet = { x = here.x, y = here.y, z = here.z - 57 }
  local pts = Routes.near_points(feet, 3000, 3)
  if #pts == 0 then return false end
  -- Nobody should stand there waiting for a minute: 5 s for each of three places.
  local cap, mine = FULL_CAP, tripNo
  searchSince, searchSaid = now_ms(), false
  local k = 0
  local function try()
    k = k + 1
    local q = pts[k]
    if not q or now_ms() - searchSince > 12000 then
      Planner.TIME_CAP, searchSince = cap, nil
      rerouting = false
      route = nil
      cutOff = { x = feet.x, y = feet.y, reason = reason }
      stop_beacon()
      Log(string.format("CUT OFF at %.0f %.0f %.0f", feet.x, feet.y, feet.z))
      Speech.say("No safe way found from here to the route. " .. (Rescue.count() > 0
        and "Press backspace: it puts you back on your last safe spot, and the guide goes on from there."
        or "I'll look again when you've moved a few steps."))
      return
    end
    Planner.TIME_CAP = 5
    Planner.plan(here, q, function(wps, status)
      if mine ~= tripNo then return end
      Planner.TIME_CAP = cap
      if not Guide.active then rerouting, searchSince = false, nil return end
      local e = wps and wps[#wps]
      if not e or #wps < 2 or status == "partial" or math.abs(e.x - q.x) + math.abs(e.y - q.y) > 250 or math.abs(e.z - q.z) > 100 then return try() end
      local rest, r, tail = Routes.trip({ x = e.x, y = e.y, z = e.z }, pos)
      if not rest then return try() end
      rerouting, searchSince = false, nil
      Guide.joined_at = #wps   -- dev: where the found way ends and the known route starts
      for i = 2, #rest do wps[#wps + 1] = rest[i] end
      Log(string.format("joined %s by plan, %d points", r.id, #wps))
      announce(wps, r.partial and not tail, reason, true)
    end)
  end
  rerouting = true
  try()
  return true
end

function Guide.cut_off() return cutOff ~= nil end
function start_route(reason)
  cutOff, Guide.joined_at = nil, 2
  tripNo = tripNo + 1
  local mine = tripNo
  Planner.cancel()
  rerouting, searchSince, Planner.TIME_CAP = false, nil, FULL_CAP
  local actor = World.alive(target)
  if not actor or not safe(function() return actor:IsValid() end, false) then
    Guide.stop("Target is gone.")
    return
  end
  local pos = Guide.target_point(actor)
  if not pos then Guide.stop("Can't find the target."); return end
  -- Surveyed area: a prepared route if there is one, else plan one live.
  if Guide.ensure_map() then
    local here0 = World.location(World.player())
    if here0 and try_prepared(pos, here0, reason) then return end
    -- Climbing is an ability the game unlocks later in the story (bCanClimb).
    -- Until then, routes don't use climbs.
    local canClimb = safe(function() return World.player().bCanClimb end, false) == true
    local cl = {}
    if canClimb then for _, c in ipairs(Nav.climbables()) do cl[#cl + 1] = c end end
    -- Back to a route only over ground, jumps and drops: a climb the search made
    -- up isn't proven to work.
    Planner.set_climbs({})
    if here0 and join_by_plan(pos, here0, reason) then return end
    Planner.set_climbs(cl)
    rerouting = true
    local here = World.location(World.player())
    Planner.plan(here, pos, function(wps, status)
      if mine ~= tripNo then return end
      rerouting = false
      if not Guide.active then return end
      if not wps or #wps < 2 then
        Guide.direct = true
        route, idx = { { x = here.x, y = here.y, z = here.z, action = "start" }, { x = pos.x, y = pos.y, z = pos.z, action = "walk" } }, 2
        Speech.say("No route found: " .. tostring(status) .. ". The beacon points in a straight line to " .. target.name .. ".")
        return
      end
      announce(wps, status == "partial", reason, false)
    end)
    return
  end
  -- No map for this area yet: straight-line beacon.
  if not Guide.USE_SEARCH then
    Guide.direct = true
    route, idx = { { x = 0, y = 0, z = 0, action = "start" }, { x = pos.x, y = pos.y, z = pos.z, action = "walk" } }, 2
    Speech.say("Beacon on " .. target.name .. ". It points in a straight line, so watch for drops and walls. Press g again to stop.")
    return
  end
  rerouting = true
  Nav.find(pos, function(wps, status)
    if mine ~= tripNo then return end
    rerouting = false
    if not Guide.active then return end
    if not wps or #wps < 2 then
      -- No path yet: point the beacon straight at the target instead.
      Guide.direct = true
      route, idx = { { x = 0, y = 0, z = 0, action = "start" }, { x = pos.x, y = pos.y, z = pos.z, action = "walk" } }, 2
      Speech.say("No path found yet. The beacon points in a straight line to " .. target.name .. ", so watch for drops and walls.")
      return
    end
    Guide.direct = false
    route, idx = wps, 2
    local n = 0
    for _, w in ipairs(wps) do if w.action ~= "walk" and w.action ~= "start" then n = n + 1 end end
    local msg = (reason or "Route to ") .. target.name .. ", " .. #wps - 1 .. " points"
    if n > 0 then msg = msg .. ", " .. n .. (n == 1 and " jump or climb" or " jumps and climbs") end
    if status == "partial" then msg = msg .. ". Only part of the way; I'll look again as you go" end
    Speech.say(msg .. ".")
  end)
end

-- Maps for surveyed areas: loaded when you're inside their bounds.
local MAPS = {
  { file = "yellow_woods", minX = -40000, minY = 12000, maxX = 24000, maxY = 56000, world = "Main_P",
    after_bridge = "yellow_woods_bridge" },   -- laid over it once the crane is a bridge
  { file = "bedroom", minX = -34500, minY = 1500, maxX = -24500, maxY = 11000, world = "Level2_Bedroom_P",
    bed_up = "bedroom_up" },   -- the same room with the bed raised
  { file = "rafters", minX = -26093, minY = -13011, maxX = -7993, maxY = 739, world = "Level2_Rafters_P", indoor = true },
  -- The cellar in two halves: down to the tunnel, and the tunnel where the cat chases him.
  { file = "laboratory", minX = 13000, minY = -5950, maxX = 34000, maxY = 23500, world = "Level3_Laboratory_P", indoor = true },
  { file = "chase", minX = 1000, minY = -34500, maxX = 24500, maxY = -5950, world = "Level3_Laboratory_P", indoor = true },
  { file = "clocktower", minX = -3493, minY = -16893, maxX = 3507, maxY = -9893, world = "Level2_Clocktower_P", indoor = true,
    floors = { [0] = "clocktower_ground", [2] = "clocktower_floor2", [3] = "clocktower_floor3" } },   -- surveyed with the elevator on floor 1
}
local loadedMap = nil
Guide.dir = nil
-- Spots routes must never use (dev route authoring, and known traps): { x, y, z, radius }.
Guide.avoid_list = {
  -- Gap between a boulder and a lichen-covered plank east of the post office:
  -- the map says a jump gets through, but Postmouse can't (tested 2026-11-06).
  { -2200, 52200, 860, 250 },
  -- Bottom edge of the rock slope in the ravine west of the mushrooms: jumps
  -- onto it bounce off. The jump from (-6000, 50300) west onto (-6150, 50300)
  -- works every time (tested 2026-11-06).
  { -6050, 50350, 1255, 30 },
}
-- Spots tested standable in the game that the survey says have no room: { x, y, z }.
Guide.open_list = {
  -- Take-off for the jump out of the ravine west of the mushrooms (tested 2026-11-06).
  { -6000, 50300, 1123 },
}
function Guide.ensure_map()
  local here = World.location(World.player())
  if not here or not Guide.dir then return false end
  local worldName = World.world_name()
  for _, m in ipairs(MAPS) do
    if worldName == m.world and here.x >= m.minX and here.x <= m.maxX and here.y >= m.minY and here.y <= m.maxY then
      local save = World.save_data()
      local bridge = m.after_bridge ~= nil and save ~= nil and safe(function() return save.bBridgeInPlace end, false) == true
      Routes.bridge = bridge
      local bed = m.bed_up and (Bed.height() or 0) >= 98
      Routes.bed_up = bed
      Routes.carrying = Puzzle.carrying() ~= nil
      Planner.CARRYING = Routes.carrying
      local patch = bridge and m.after_bridge or bed and m.bed_up or m.floors and m.floors[Tower.floor() or 1] or nil
      local key = m.file .. (patch and "+" .. patch or "")
      if loadedMap ~= key then
        local B = string.char(92)
        if not Planner.load(Guide.dir .. "maps" .. B .. m.file .. ".pmap") then return false end
        if patch and not Planner.patch(Guide.dir .. "maps" .. B .. patch .. ".pmap") then
          Log("no patch map " .. patch)
        end
        loadedMap = key
        Routes.dir = Guide.dir
        Routes.load(m.file)
        -- Kill zones come from the live level.
        Planner.set_hazards(Guide.kill_zones())
        Planner.set_caps(Guide.mushroom_caps())
        Planner.INDOOR = m.indoor == true
        Planner.set_walls(m.indoor and Guide.invisible_walls() or {})
        for _, z in ipairs(Guide.avoid_list) do Planner.avoid(z[1], z[2], z[3], z[4]) end
        for _, o in ipairs(Guide.open_list) do Planner.open(o[1], o[2], o[3]) end
      end
      return true
    end
  end
  return false
end

-- Boxes of the game's kill planes (falling or water deaths), padded a little.
function Guide.kill_zones()
  local out = {}
  for _, cls in ipairs({ "BP_KillPlane_C", "BP_KillOnLandingPlane_C" }) do
    local land = cls == "BP_KillOnLandingPlane_C"   -- safe to walk through, deadly to fall into
    for _, a in ipairs(FindAllOf(cls) or {}) do
      safe(function()
        local l, s, yaw = a:K2_GetActorLocation(), a:GetActorScale3D(), math.rad(a:K2_GetActorRotation().Yaw)
        -- A box of 32 cm half size, times the actor's scale, turned by its yaw.
        local ez = math.abs(s.Z) * 32
        out[#out + 1] = { cx = l.X, cy = l.Y, cos = math.cos(yaw), sin = math.sin(yaw), land = land,
                          ex = math.abs(s.X) * 32 + 40, ey = math.abs(s.Y) * 32 + 40,
                          -- Nothing below a kill plane can be reached without falling through it.
                          z0 = land and l.Z - ez or -1e6, z1 = l.Z + ez + 10 }   -- 7 cm above the water is safe (tested)
      end)
    end
  end
  Log("kill zones: " .. #out)
  return out
end

-- Invisible walls: blocking volumes, boxes of 1 m half size times the actor's scale.
-- Where the bounds say it has another shape, those bounds count: better too much wall than too little.
function Guide.invisible_walls()
  local out, odd = {}, 0
  for _, a in ipairs(FindAllOf("BlockingVolume") or {}) do
    safe(function()
      local l, s = a:K2_GetActorLocation(), a:GetActorScale3D()
      local function v(q) return { q.X, q.Y, q.Z } end
      local w = { x = l.X, y = l.Y, z = l.Z, f = v(a:GetActorForwardVector()), r = v(a:GetActorRightVector()), u = v(a:GetActorUpVector()),
                  hf = math.abs(s.X) * 100, hr = math.abs(s.Y) * 100, hu = math.abs(s.Z) * 100 }
      local o, e = {}, {}
      a:GetActorBounds(false, o, e, false)
      local ex = math.abs(w.f[1]) * w.hf + math.abs(w.r[1]) * w.hr + math.abs(w.u[1]) * w.hu
      local ez = math.abs(w.f[3]) * w.hf + math.abs(w.r[3]) * w.hr + math.abs(w.u[3]) * w.hu
      if e.X < 1 then return end    -- an empty one
      if math.abs(ex - e.X) < 15 + ex * 0.05 and math.abs(ez - e.Z) < 15 + ez * 0.05 and math.abs(o.X - w.x) < 15 then out[#out + 1] = w
      else
        odd = odd + 1
        out[#out + 1] = { x = o.X, y = o.Y, z = o.Z, f = { 1, 0, 0 }, r = { 0, 1, 0 }, u = { 0, 0, 1 }, hf = e.X, hr = e.Y, hu = e.Z }
      end
    end)
  end
  Log("invisible walls: " .. #out .. (odd > 0 and ", other shapes: " .. odd or ""))
  return out
end

-- Mushroom caps (the ScatterShroom meshes): centre, top height and radius.
function Guide.mushroom_caps()
  local out = {}
  for _, a in ipairs(FindAllOf("StaticMeshActor") or {}) do
    local n = World.name(a)
    if n:find("ScatterShroom") then
      local o, e = {}, {}
      if safe(function() a:GetActorBounds(false, o, e, false); return o.X ~= nil end, false) then
        out[#out + 1] = { x = o.X, y = o.Y, top = o.Z + e.Z, r = math.max(e.X, e.Y) }
      end
    end
  end
  Log("mushroom caps: " .. #out)
  return out
end

function Guide.start(item)
  if not item then Speech.say("Pick something with the scanner first."); return end
  target = item
  stoppedAt = nil
  Guide.active = true
  -- Spots avoided after getting stuck only count for one trip.
  if Planner.loaded() then
    Planner.set_hazards(Guide.kill_zones())
    for _, z in ipairs(Guide.avoid_list) do Planner.avoid(z[1], z[2], z[3], z[4]) end
  end
  route, idx, offSince = nil, 0, nil
  stuckSince, stuckBest = nil, nil
  stuckTimes = 0
  Speech.say("Finding a route to " .. item.name .. ".")
  start_route(nil)
end

function Guide.stop(msg)
  Guide.active = false
  tripNo = tripNo + 1
  Planner.cancel()
  rerouting, searchSince = false, nil
  leap = nil
  route, target = nil, nil
  stop_beacon()
  if msg then Speech.say(msg) end
end

function Guide.toggle(item)
  if Guide.active then Guide.stop("Guide off.") else Guide.start(item) end
end

-- Say how far and which way the next point is.
function Guide.where_next()
  if not Guide.active or not route or not route[idx] then Speech.say("No route."); return end
  local here = World.location(World.player())
  local wp = route[idx]
  local _, flat, dz = World.distance(here, wp)
  local h = World.height(dz)
  local c = cue_for(wp)
  Speech.say(string.format("Point %d of %d, %s, %s%s%s", idx - 1, #route - 1, World.meters(flat),
    World.clock(here, wp, World.facing_yaw()), h and (", " .. h) or "", c and (", then " .. c:lower()) or ""))
end

-- Face the next point.
function Guide.face_next()
  if not Guide.active or not route or not route[idx] then return false end
  local here = World.location(World.player())
  World.set_facing_yaw(World.bearing(here, route[idx]))
  Speech.say("Facing the next point.")
  return true
end

local function beacon_to(feet, pt)
  local _, flat, dz = World.distance(feet, pt)
  local rel = math.rad(World.norm(World.bearing(feet, pt) - World.facing_yaw()))
  local behind = math.cos(rel) < -0.2 and 1 or 0
  local pitch = 1 + math.max(-0.4, math.min(0.6, dz / 6))
  local interval = math.floor(math.max(120, math.min(900, flat * 120)))
  send(string.format("P%.2f,%.2f,%d,0.45,%d", math.sin(rel), pitch, interval, behind))
end

-- What to do on the wall now, for the "Climbing" message; nil without a route.
function Guide.wall_help()
  local wp = Guide.active and not Guide.direct and route and route[idx]
  if not wp or not (wp.action == "climb" or Routes.on_wall(wp)) then return nil end
  wallSaid = now_ms()
  return wall_text(wp)
end

-- For the test walker: when the guide turned him to the ledge or along the
-- narrow way that comes next (ms), nil if it hasn't.
function Guide.faced_at() return standFaced == idx and facedAt or nil end

function Guide.leap_phase() return leap and leap.phase or nil end

-- Counted-in jumps are safe against bad timing: until the high beep space does
-- nothing yet (held down, it jumps right then), and whoever hasn't jumped when
-- the edge is there is made to jump. Without sight there's no second cue for
-- where the edge is, and some of these windows are only a fifth of a second.
Guide.edge_jumps, Guide.late_jumps = 0, 0   -- dev: how often the mod jumped (no_edge = true: only past the edge)
Guide.no_edge = false
local jumpHeld = false
local function hold_jump(p, on)
  if on == jumpHeld then return end
  jumpHeld = on
  safe(function() p.JumpMaxCount = on and 0 or 1 end)
end
local function ground_ends(p)
  return safe(function()
    local v, l = p:GetVelocity(), World.location(p)
    local s = math.sqrt(v.X * v.X + v.Y * v.Y)
    if s < 100 then return false end
    -- Where he'll be next frame or so: no ground there, or falling away too
    -- steeply to run on (over 48 degrees), as on a rounded stone.
    local ux, uy, a = v.X / s, v.Y / s, s > 600 and 8 + s * 0.02 or 8   -- as late as is safe: he moves 8 to 17 cm a frame when running
    local function floor_at(d)
      local x, y = l.x + ux * d, l.y + uy * d
      local h = Nav.trace(p, x, y, l.z - 20, x, y, l.z - 57 - 90)
      return h and h.Location.Z
    end
    local z0, z1 = floor_at(a), floor_at(a + 25)
    if not z0 then return true end
    -- A sharp edge isn't a rounded one: jumping 25 cm early there falls short
    -- (mansion wall, jump to the ledge at 2523), so wait until he's at it.
    if not z1 or z1 < z0 - 60 then return false end
    return z1 < z0 - 28
  end, false)
end

-- Ground less than 25 cm under his feet?
local function ground_below(p)
  return safe(function()
    local l = World.location(p)
    return Nav.trace(p, l.x, l.y, l.z - 20, l.x, l.y, l.z - 57 - 25) ~= nil
  end, false)
end

-- A sprint jump at a wall: e only grabs it from 1.5 m away, for a fifth of a
-- second or so, and nothing tells you when. So he grabs on by himself, as soon
-- as the wall is in reach (or before that, if you pressed e yourself).
-- True once he's holding on.
local function wall_leap(p)
  local wp = route and route[idx]
  if not wp or not wp.wall then return false end
  local mode = safe(function() return p.CharacterMovement.MovementMode end, 0)
  local here = World.location(p)
  if mode == 3 and here and here.z - 57 > wp.z - 80 and (here.x - wp.x) ^ 2 + (here.y - wp.y) ^ 2 < 130 * 130 then
    local yaw = World.bearing(route[idx - 1], wp)
    local r = math.rad(yaw)
    local near = safe(function()
      local h = Nav.trace(p, here.x, here.y, here.z, here.x + 120 * math.cos(r), here.y + 120 * math.sin(r), here.z)
      return h ~= nil and h.Component:Get():GetCollisionResponseToChannel(14) == 2
    end, false)
    if not near then return false end
    safe(function()
      p:K2_SetActorRotation({ Pitch = 0, Yaw = yaw, Roll = 0 }, false)
      p:Climbing_Start()
    end)
    mode = safe(function() return p.CharacterMovement.MovementMode end, 0)
    Guide.air_grabs = (Guide.air_grabs or 0) + 1
  end
  if mode ~= 5 then return false end
  leap = nil
  hold_jump(p, false)
  idx = idx + 1
  stuckSince, stuckBest, offSince = nil, nil, nil
  return true
end

-- Every frame during a leap's count-in: the beeps need better timing than the
-- guide's 100 ms tick.
local function leap_fast()
  local p = World.player()
  if not p then return end
  if not Guide.active or not leap or (leap.phase ~= "ready" and leap.phase ~= "run") then hold_jump(p, false) return end
  local t = now_ms()
  if leap.late then
    if t - leap.late > 80 then leap.late = nil hold_jump(p, false) end
    return
  end
  hold_jump(p, not leap.jumped and (leap.phase == "ready" or leap.beeps < 3))
  if leap.phase == "run" and leap.jumped and wall_leap(p) then return end
  -- Over the gap, past the top of the jump: if something overhead (the clock
  -- tower's beams) or a bump cut it short, he's sent on to the landing point,
  -- like the wall jumps. A jump that's on its way there is left alone.
  if leap.phase == "run" and leap.jumped and not leap.aimed then
    local wp = route and route[idx]
    local v = safe(function() return p:GetVelocity() end, nil)
    local here = World.location(p)
    if wp and v and here and v.Z <= 0 and safe(function() return p.CharacterMovement.MovementMode == 3 end, false) then
      leap.aimed = true
      local up = here.z - 57 - wp.z
      local dx, dy = wp.x - here.x, wp.y - here.y
      local d = math.sqrt(dx * dx + dy * dy)
      if up > 2 and d > 20 then
        local tt = (v.Z + math.sqrt(v.Z * v.Z + 2 * 3955 * up)) / 3955
        local need = math.min(1100, d / (0.9 * tt))
        if math.sqrt(v.X * v.X + v.Y * v.Y) < 0.95 * need then
          safe(function() p:LaunchCharacter({ X = dx / d * need, Y = dy / d * need, Z = 0 }, true, false) end)
          Guide.air_aims = (Guide.air_aims or 0) + 1
          Log(string.format("leap cut short: sent on at %.0f to the landing point", need))
        end
      end
    end
  end
  if leap.phase == "run" and not leap.air and not leap.jumped then
    if safe(function() return p.CharacterMovement.MovementMode == 3 end, false) then
      -- In the air without having jumped: a bump on the run-up, or a slow frame
      -- let him run off the edge before it was seen. Jump now, in the air (the
      -- game allows that when the character may jump twice).
      if safe(function() return p:GetVelocity().Z end, 0) < 100 then
        if ground_below(p) then return end
        safe(function() p.JumpMaxCount = 2 p:Jump() end)
        jumpHeld, leap.late = nil, t
        Guide.late_jumps = Guide.late_jumps + 1
        Log("jumped just past the edge for the player")
      end
      leap.jumped = true
    elseif not Guide.no_edge and ground_ends(p) then
      leap.jumped = true
      hold_jump(p, false)
      safe(function() p:Jump() end)
      Guide.edge_jumps = Guide.edge_jumps + 1
      Log("jumped at the edge for the player")
    end
  end
  if leap.phase == "ready" then
    local wp, here = route and route[idx], World.location(p)
    local want = wp and here and World.bearing(here, wp)
    if hspeed(p) <= 30 then
      -- Keep him turned to the gap until he sets off: a turn that got lost, or a
      -- nudge of the mouse, would send the run-up off somewhere else.
      if want and t - (leap.turned or 0) > 100 and math.abs(World.turn(World.facing_yaw() - want)) > 3 then
        leap.turned = t
        World.set_facing_yaw(want)
      end
      return
    end
    -- Setting off to the side or backwards (another key than w): stopped before it gets him to an edge.
    local v = want and safe(function() return p:GetVelocity() end, nil)
    if v and math.abs(World.turn(math.deg(math.atan(v.Y, v.X)) - want)) > 40 then
      leap = { phase = "wait" }
      Guide.hold_here(p)
      Guide.wrong_runs = (Guide.wrong_runs or 0) + 1
      Log("run-up in the wrong direction: stopped")
      Speech.say("Wrong way. Stopped.")
      return
    end
    leap.phase, leap.t0, leap.beeps, leap.air = "run", t, 1, false
    send("T660,60,0.5")
    if Guide.on_leap_beep then Guide.on_leap_beep(1) end
    return
  end
  local gap = route and route[idx] and route[idx].action == "gap"
  local wall = route and route[idx] and route[idx].wall
  local beat = wall and WALL_BEAT_MS or gap and GAP_BEAT_MS or LEAP_BEAT_MS
  if leap.beeps == 1 and t - leap.t0 >= beat then
    leap.beeps = 2
    send("T660,60,0.5")
    if Guide.on_leap_beep then Guide.on_leap_beep(2) end
  elseif leap.beeps == 2 and t - leap.t0 >= 2 * beat then
    leap.beeps = 3
    -- Not sprinting: the jump can't carry that far. Stop before the edge.
    if hspeed(p) < (gap and 300 or wall and 520 or 800) and not safe(function() return p.CharacterMovement.MovementMode == 3 end, false) then
      leap = { phase = "wait" }
      Guide.hold_here(p)   -- the edge is a step away: "Stop" alone comes too late
      Speech.say(gap and "Too slow. Stopped before the edge. Let go, go back to the run-up spot, and hold w all the way."
        or "Too slow. Stopped before the edge. Let go, go back to the run-up spot, and hold shift as well as w.")
      return
    end
    send("T1320,150,0.75")
    if Guide.on_leap_beep then Guide.on_leap_beep(3) end
  end
end

-- The rest of a leap, from the guide's tick. Returns true when it handled the tick.
local function leap_tick(p, feet, wp)
  local a = route[idx - 1]
  if not a then return false end
  leap = leap or { phase = "wait" }
  local falling = safe(function() return p.CharacterMovement.MovementMode == 3 end, false)
  local sp = hspeed(p)
  local t = now_ms()
  local _, flatA, dzA = World.distance(feet, a)
  local _, flatL, dzL = World.distance(feet, wp)
  if leap.phase == "run" then
    -- (Not before leap_fast has seen the jump, or it couldn't make up for one that never came.)
    if falling then leap.air = leap.jumped or leap.air; return true end
    -- On the far side: carry on along the route.
    -- (Not during the run-up: over a short gap that's within 5 m already.)
    if (leap.air or flatL < 1) and flatL < 5 and math.abs(dzL) < 1.0 then
      if not leap.air then Guide.hold_here(p) end   -- walked across: nothing has stopped him yet
      leap = nil
      idx = idx + 1
      stuckSince, stuckBest, offSince = nil, nil, nil
      local nxt = route[idx]
      local c = nxt and cue_for(nxt, wp)
      Speech.say(c and ("Landed. " .. c) or "Landed.")
      return true
    end
    if leap.air then
      -- Came down short. In the water the game brings you back to dry ground.
      leap = { phase = "wait", missed = t }
      if wp.wall and not falling and dzA > 1.5 then
        leap = nil
        Speech.say("Missed. You're back down.")
        start_route("New route to ")
        return true
      end
      Speech.say("Missed. When you're back on your feet, go to the run-up spot and try again.")
      return true
    end
    -- Stopped again without jumping.
    if t - leap.t0 > 1000 and sp < 30 then
      leap = { phase = "wait" }
      Speech.say("Stopped. Go back to the run-up spot and try again.")
    end
    return true
  end
  -- Far from the run-up spot (brought back somewhere else): plan again.
  -- (Not while the game is bringing you back after a miss: about 5 s.)
  if flatA > 8 and not rerouting and not (leap.missed and t - leap.missed < 8000) then
    leap = nil
    Speech.say("Off route. Finding a new one.")
    start_route("New route to ")
    return true
  end
  if leap.phase == "ready" then
    -- Wandered off the spot slowly: back to waiting.
    if flatA > 1.2 then leap = { phase = "wait" } end
    return true
  end
  -- Waiting: the beacon leads you onto the run-up spot; standing still on it,
  -- you're turned to the gap and counted in.
  if flatA < 0.8 then leap.warned = nil end
  if flatA < 0.8 and math.abs(dzA) < 1.0 and not falling and sp < 20 then
    leap.still = leap.still or t
    if t - leap.still >= 300 then
      stop_beacon()
      World.set_facing_yaw(World.bearing(feet, wp))
      leap.phase = "ready"
      Speech.say((wp.wall and "Facing the wall, across a gap. Hold " or "Facing the gap. Hold ") .. (wp.action == "gap" and "w" or "shift and w")
        .. ", and jump on the high beep: beep, beep, high beep." .. (wp.wall and " You grab on by yourself." or ""))
    end
    return true
  end
  leap.still = nil
  -- Walked past the spot towards the edge.
  if flatA > 1.5 and flatL < select(2, World.distance(a, wp)) and not leap.warned then
    leap.warned = true
    Speech.say("Stop! The edge is ahead. Go back to the run-up spot.")
  end
  beacon_to(feet, a)
  return true
end

-- Exact spots (take-off spots, turns on narrow logs): nobody can stop within
-- 30 cm by ear, and one step too far is a fall. So the moment you step on the
-- spot you're stopped and held for a moment; letting go of w isn't a race.
-- Held for at least this long, and until the walking keys are up (4 s at most).
-- Landings after a jump or a drop are caught the same way: whoever still holds
-- the key would run on, and off a small ledge again.
local CATCH_MS, LAND_CATCH_MS, CATCH_MAX_MS = 700, 250, 4000
local LANDS = { jump = true, gap = true, leap = true, step = true, drop = true, letgo = true,
  wallright = true, wallleft = true, wallback = true }
local wasFalling = false
-- Only the key that brought you here has to come up. A new key pressed right
-- after it (w after d, on a wall) is your next move, and must not wait.
local function axis_down(p, name)
  return safe(function() return math.abs(p:GetInputAxisValue(FName(name))) > 0.1 end, false)
end
local function keys_held(p, c)
  if c.fwd == nil then c.fwd, c.side = axis_down(p, "MoveForwardBackwards"), axis_down(p, "MoveRightLeft") end
  if c.fwd and not axis_down(p, "MoveForwardBackwards") then c.fwd = false end
  if c.side and not axis_down(p, "MoveRightLeft") then c.side = false end
  return c.fwd or c.side
end
local caught = nil   -- { idx, till, pc }
-- Held on route point i (or on any) right now or just before.
function Guide.held(i) return caught ~= nil and caught.route == route and caught.idx == i end
-- Whether the mod is keeping Postmouse still right now, whatever keys are down.
function Guide.holding() return caught ~= nil and caught.pc ~= nil end
-- The point he's held on, for the test walker.
function Guide.held_point() return caught and caught.route and caught.route[caught.idx] or nil end
local function release()
  if not caught or not caught.pc then return end
  local pc = caught.pc
  caught.pc = nil
  safe(function() pc:SetIgnoreMoveInput(false) end)
end
-- Stops him right here, and holds him until the walking keys are up.
function Guide.hold_here(p)
  release()
  local t, pc = now_ms(), World.controller()
  caught = { land = true, till = t + LAND_CATCH_MS, max = t + CATCH_MAX_MS }
  keys_held(p, caught)
  safe(function() p.CharacterMovement:StopMovementImmediately() end)
  if safe(function() pc:SetIgnoreMoveInput(true) return true end, false) then caught.pc = pc end
end
-- On a wall it's sideways at 2.4 m a second: by the time you've heard "Stop"
-- you'd be a metre too far, and letting go there can miss the ledge. So the end
-- of each move on the wall holds Postmouse too, until the keys are up.
local sideAt = nil   -- where he last moved to, on the way sideways
local function catch_on_wall(i)
  i = i or idx
  local p, wp = World.player(), route[i]
  if caught and caught.route == route and caught.idx == i then return true end
  if not p or safe(function() return p.CharacterMovement.MovementMode end, 0) ~= 5 then return false end
  local here = World.location(p)
  if not here then return false end
  local z, there = here.z - 57, false
  if wp.action == "climb" then there = z >= wp.z
  elseif wp.action == "climbdown" then there = z <= wp.z
  elseif Routes.wall_side(wp) then
    -- There, or pushing against the end of the wall just before it.
    local d = math.sqrt((here.x - wp.x) ^ 2 + (here.y - wp.y) ^ 2)
    local t = now_ms()
    if not sideAt or sideAt.i ~= i or (sideAt.x - here.x) ^ 2 + (sideAt.y - here.y) ^ 2 > 9
      or not axis_down(p, "MoveRightLeft") then sideAt = { i = i, x = here.x, y = here.y, t = t } end
    there = d < 16 or (d < 45 and t - sideAt.t > 350)
  end
  if not there then return false end
  release()
  local t, pc = now_ms(), World.controller()
  caught = { route = route, idx = i, till = t + LAND_CATCH_MS, max = t + CATCH_MAX_MS }
  keys_held(p, caught)
  safe(function() p.CharacterMovement:StopMovementImmediately() end)
  if safe(function() pc:SetIgnoreMoveInput(true) return true end, false) then caught.pc = pc end
  return true
end
-- Whether Postmouse's whole body fits with its middle at x, y, z (his actor's
-- place, the middle of his capsule), touching nothing but what he stands on.
-- Every place the guide sets him onto is checked with this first.
local KS, NOCOL = nil, { R = 0, G = 0, B = 0, A = 0 }
local function body_fits(p, x, y, z)
  return safe(function()
    if not KS or not KS:IsValid() then KS = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary") end
    local cap = p.CapsuleComponent
    local r, h = cap:GetScaledCapsuleRadius(), cap:GetScaledCapsuleHalfHeight()
    local hit = {}
    -- 6 cm shorter at the bottom, so the floor under his feet isn't counted.
    return not KS:CapsuleTraceSingleByProfile(p, { X = x, Y = y, Z = z + 3 }, { X = x, Y = y, Z = z + 3.1 }, r, h - 3,
      cap:GetCollisionProfileName(), false, { p }, 0, hit, true, NOCOL, NOCOL, 0)
  end, true)
end
Guide.body_fits = body_fits
-- Moves him towards (x, y, z) as far as his body fits: all the way, or 3/4, 1/2
-- or 1/4 of the way; not at all if none fits. Never with sweep = true: a filled
-- hit result crashed UE4SS (2026-12-20 dump).
local function set_towards(p, here, x, y, z)
  for _, f in ipairs({ 1, 0.75, 0.5, 0.25 }) do
    local px, py, pz = here.x + (x - here.x) * f, here.y + (y - here.y) * f, here.z + (z - here.z) * f
    if body_fits(p, px, py, pz) then
      safe(function() p:K2_SetActorLocation({ X = px, Y = py, Z = pz }, false, {}, true) end)
      return f
    end
  end
  return 0
end
-- Exact and counted-in jumps end on their landing point: whoever holds w flies on
-- after it, and some ledges are only 2 m deep with a hole behind them. So once
-- he's over the point, or past it, and above its height, he drops straight down.
-- (A standing jump onto a ledge is stored as a "jump" with stand set.)
local function aimed(wp) return wp.stand or wp.plumb or wp.action == "gap" or (wp.action == "leap" and not wp.wall) end
local function over_landing(p, wp, prev)
  if not aimed(wp) or not prev or (caught and caught.over == wp) then return end
  local here = World.location(p)
  if not here or here.z - 57 < wp.z - 5 then return end
  local dx, dy = wp.x - prev.x, wp.y - prev.y
  local l = math.sqrt(dx * dx + dy * dy)
  if l < 1 then return end
  local along = ((here.x - prev.x) * dx + (here.y - prev.y) * dy) / l
  local side = math.abs((here.x - prev.x) * dy - (here.y - prev.y) * dx) / l
  -- Next frame he'd be past it (8 to 20 cm a frame).
  local v = safe(function() return p:GetVelocity() end, nil)
  local ahead = v and math.sqrt(v.X * v.X + v.Y * v.Y) * 0.008 or 4
  if along + ahead < l or along > l + 80 or side > 60 then return end
  release()
  local t, pc = now_ms(), World.controller()
  caught = { over = wp, till = t + 1500, max = t + CATCH_MAX_MS }
  keys_held(p, caught)
  safe(function() p.CharacterMovement:StopMovementImmediately() end)
  -- Exactly over the point: on a slow computer he flies up to 40 cm between two
  -- frames, and the sill of the tower's clock is no deeper than that.
  if (here.x - wp.x) ^ 2 + (here.y - wp.y) ^ 2 < 100 * 100 then set_towards(p, here, wp.x, wp.y, here.z) end
  if safe(function() pc:SetIgnoreMoveInput(true) return true end, false) then caught.pc = pc end
end
-- Landed on the right ledge, but at its rim beside the point: from there, w leads
-- past the point and off the other side. So he's put onto it, 1.5 m at most.
local function onto_point(p, here, wp, prev)
  if not aimed(wp) or not prev or math.abs(here.z - 57 - wp.z) > 45 then return end
  local d = math.sqrt((here.x - wp.x) ^ 2 + (here.y - wp.y) ^ 2)
  if d < 3 or d > 150 or d > 0.6 * math.sqrt((here.x - prev.x) ^ 2 + (here.y - prev.y) ^ 2) then return end
  safe(function() p.CharacterMovement:StopMovementImmediately() end)
  set_towards(p, here, wp.x, wp.y, math.max(here.z, wp.z + 60))
end

-- Jumps onto a high ledge from standing. Whoever holds w a moment before pressing
-- space has already walked half a metre, against the ledge or off a mushroom's
-- rim. So from "Facing the ledge" on, w doesn't move him: he waits on the exact
-- spot until he jumps, and the jump is aimed at the landing point. Any other
-- walking key, or turning away, sets him free at once.
local JUMP_V, JUMP_G = 1200, 3955     -- measured: take-off speed and gravity, cm
local ready = nil                     -- { wp, prev, route, pc, hint } before the jump, { air = true } in it
local function unready()
  local pc = ready and ready.pc
  ready = nil
  if pc then safe(function() pc:SetIgnoreMoveInput(false) end) end
end
local function push(p, here, wp, speed)
  local dx, dy = wp.x - here.x, wp.y - here.y
  local l = math.sqrt(dx * dx + dy * dy)
  if l < 5 then return end
  safe(function() p:LaunchCharacter({ X = dx / l * speed, Y = dy / l * speed, Z = 0 }, true, false) end)
end
-- For the test walker's sampler: whether he's waiting to jump, or in the jump.
function Guide.ready_state() return ready and (ready.air and "air" or (ready.pc and "held" or "ready")) or "-" end
local function standing_fast()
  local wp = Guide.active and not Guide.direct and route and route[idx] or nil
  if ready and (ready.wp ~= wp or ready.route ~= route) then unready() end
  if not wp or not wp.stand then return end
  local p, prev = World.player(), route[idx - 1]
  local here = p and World.location(p)
  if not here or not prev then return end
  local mode = safe(function() return p.CharacterMovement.MovementMode end, 0)
  if not ready then
    if mode ~= 1 or standFaced ~= idx or now_ms() - (facedAt or 0) < 50 then return end
    if (here.x - prev.x) ^ 2 + (here.y - prev.y) ^ 2 > 45 * 45 or math.abs(here.z - 57 - prev.z) > 60 then return end
    if axis_down(p, "MoveRightLeft") or safe(function() return p:GetInputAxisValue(FName("MoveForwardBackwards")) < -0.1 end, false) then return end
    if math.abs(World.turn(World.facing_yaw() - World.bearing(here, wp))) > 60 then return end
    local pc = World.controller()
    ready = { wp = wp, prev = prev, route = route }
    if safe(function() pc:SetIgnoreMoveInput(true) return true end, false) then ready.pc = pc end
    return
  end
  local rise = wp.z - prev.z
  if mode == 3 then
    local left = math.sqrt((here.x - wp.x) ^ 2 + (here.y - wp.y) ^ 2)
    if not ready.air then
      -- Off he goes: fast enough to be over the point when he comes down to its height.
      local pc = ready.pc
      ready.pc, ready.air = nil, true
      if pc then safe(function() pc:SetIgnoreMoveInput(false) end) end
      local t = (JUMP_V + math.sqrt(math.max(0, JUMP_V * JUMP_V - 2 * JUMP_G * math.max(rise, 0)))) / JUMP_G
      push(p, here, wp, math.min(500, left / (0.85 * t)))
    elseif not ready.over and here.z - 57 > wp.z + 2 then
      -- Above the ledge now. If its side held him back, he gets going again.
      ready.over = true
      local v = safe(function() return p:GetVelocity() end, nil)
      local vz = v and v.Z or 0
      local t = (vz + math.sqrt(math.max(0, vz * vz + 2 * JUMP_G * (here.z - 57 - wp.z)))) / JUMP_G
      local need = math.min(700, left / (0.8 * math.max(t, 0.1)))
      if v and math.sqrt(v.X * v.X + v.Y * v.Y) < need then push(p, here, wp, need) end
    end
    return
  end
  if ready.air then ready = nil return end    -- landed, on the ledge or not
  if axis_down(p, "MoveRightLeft") or safe(function() return p:GetInputAxisValue(FName("MoveForwardBackwards")) < -0.1 end, false)
    or mode ~= 1 or (here.x - prev.x) ^ 2 + (here.y - prev.y) ^ 2 > 60 * 60
    or math.abs(World.turn(World.facing_yaw() - World.bearing(here, wp))) > 60 then unready() return end
  if axis_down(p, "MoveForwardBackwards") then
    ready.since = ready.since or now_ms()
    if now_ms() - ready.since > 2500 then ready.since = now_ms() Speech.say("Press space to jump.") end
  else ready.since = nil end
end

-- Wall jumps: the game sends him off to the side of the key held when space is
-- pressed. Pressed together, or with a slow frame between them, the side key
-- can come too late, and he jumps straight back or not at all. So the moment
-- he leaves the wall upwards at a wall jump, he's sent towards its landing point.
-- (Letting go with e drops him without an upward kick: that's left alone.)
local wallMode = 0
local function wall_jump_aim()
  local p = World.player()
  local mode = p and safe(function() return p.CharacterMovement.MovementMode end, 0) or 0
  local was = wallMode
  wallMode = mode
  local wp = Guide.active and not Guide.direct and route and route[idx] or nil
  if was ~= 5 or mode ~= 3 or not wp or not Routes.wall_jump(wp) then return end
  local v = safe(function() return p:GetVelocity() end, nil)
  local here = World.location(p)
  if not v or not here or v.Z < 300 then return end
  local disc = v.Z * v.Z - 2 * JUMP_G * (wp.z - (here.z - 57))
  if disc < 0 then return end
  local t = (v.Z + math.sqrt(disc)) / JUMP_G
  local d = math.sqrt((wp.x - here.x) ^ 2 + (wp.y - here.y) ^ 2)
  push(p, here, wp, math.min(900, d / (0.9 * t)))
end

local function catch_fast()
  standing_fast()
  wall_jump_aim()
  if caught and caught.pc then
    local t, p = now_ms(), World.player()
    local held = p and keys_held(p, caught)
    if not Guide.active or not p or t >= caught.max or (t >= caught.till and not held) then release() end
  end
  if not Guide.active or Guide.direct or not route or not route[idx] then wasFalling = false return end
  if Routes.wall_goes_on(route, idx) and catch_on_wall() then return end
  if LANDS[route[idx].action] then
    local p = World.player()
    local mode = p and safe(function() return p.CharacterMovement.MovementMode end, 0) or 0
    if mode == 3 then
      wasFalling = true
      over_landing(p, route[idx], route[idx - 1])
    elseif wasFalling then
      wasFalling = false
      local here, wp = World.location(p), route[idx]
      if mode == 1 and here and math.abs(here.z - 57 - wp.z) < 100
        and (here.x - wp.x) ^ 2 + (here.y - wp.y) ^ 2 < 300 * 300 then
        Guide.hold_here(p)
        onto_point(p, here, wp, route[idx - 1])
        return
      end
    end
  else wasFalling = false end
  if caught and caught.route == route and caught.idx == idx then return end
  if not Routes.takeoff(route, idx) then return end
  local p = World.player()
  local here = p and World.location(p)
  if not here then return end
  local wp = route[idx]
  if math.abs(here.z - 57 - wp.z) > 60 then return end
  if math.sqrt((here.x - wp.x) ^ 2 + (here.y - wp.y) ^ 2) > 30 then return end
  -- Standing on it: not in the air, and not while the game still pulls him up
  -- over the top of a climb (moved then, he ended up on the very lip).
  if safe(function() return p.CharacterMovement.MovementMode ~= 1 end, true) then return end
  local pc = World.controller()
  release()
  caught = { route = route, idx = idx, till = now_ms() + CATCH_MS, max = now_ms() + CATCH_MAX_MS }
  keys_held(p, caught)
  safe(function() p.CharacterMovement:StopMovementImmediately() end)
  -- Onto the middle of the spot (30 cm at most), so the way along a log is exact.
  -- Only as far as his whole body fits: a spot drawn too close to a wall or a
  -- mushroom's rim would put him partly inside it, and the game would push him
  -- out anywhere, maybe up on top or off the edge.
  set_towards(p, here, wp.x, wp.y, here.z)
  if safe(function() pc:SetIgnoreMoveInput(true) return true end, false) then caught.pc = pc end
end

-- Right at the edge of the zone where Postmouse asks about heading back.
local function by_question(feet)
  return safe(function()
    local a = FindFirstOf("BP_SelfTalk_EndOfLetter1_C")
    if not a:IsValid() or World.save_data().bBridgeInPlace ~= true then return false end
    local l = World.location(a)
    return math.abs(l.z - feet.z) < 400 and (l.x - feet.x) ^ 2 + (l.y - feet.y) ^ 2 < 850 * 850
  end, false)
end

-- What to do there. Never talked to Pablo: only a thought, and no question comes.
local function question_help(p)
  local pablo = FindFirstOf("BP_NPC_Pablo_C")
  if safe(function() return pablo.bTalkedToPablo end, nil) == false then
    return "You can't go on here before Postmouse has talked to Pablo. Press ] until you hear people, pick Pablo, and press g."
  end
  local inside = safe(function() return FindFirstOf("BP_SelfTalk_EndOfLetter1_C").ConversationBounds:IsOverlappingActor(p) end, false)
  return "You can't go on here until you answer yes to heading back. "
    .. (inside and "Press e, and e again until you hear the question." or "Walk on until you hear the question.")
    .. " It starts on No: press right arrow to hear Yes, then e."
end

-- At the dark woods without a light (third letter): the game lets nobody in
-- before Pablo's firefly is out of its jar.
local function by_dark(feet)
  return safe(function()
    if not World.valid(FindFirstOf("BP_FireflyInJar_C")) or World.firefly_out() then return false end
    for _, a in ipairs(FindAllOf("BP_SelfTalk_C") or {}) do
      local l, r = World.location(a), a.ConversationBounds:GetScaledSphereRadius()
      if l and r > 1000 and (l.x - feet.x) ^ 2 + (l.y - feet.y) ^ 2 < (r + 150) ^ 2 then return true end
    end
    return false
  end, false)
end

-- After a fall that wasn't a step of the route. Returns true when the guide
-- expected this landing.
function Guide.expected_landing(feet)
  -- Arrived on landing from the route's last drop: the fall is reported after.
  if not Guide.active and finished and now_ms() - finished.at < 4000 then
    local r = finished.route
    for k = math.max(1, #r - 2), #r do
      local _, f, dz = World.distance(feet, r[k])
      if f < 3.5 and math.abs(dz) < 1.5 then return true end
    end
  end
  if not Guide.active or not route or Guide.direct then return false end
  for k = math.max(1, idx - 1), math.min(idx + 2, #route) do
    local _, f, dz = World.distance(feet, route[k])
    if f < 3.5 and math.abs(dz) < 1.5 then return true end
  end
  return false
end

-- Put back on a safe spot (Backspace): plan again from there.
function Guide.after_rescue()
  if not Guide.active or not target then return end
  leap, hopTop, onWall, wallSaid = nil, nil, false, nil
  stuckSince, stuckBest, offSince, standFaced, standStill = nil, nil, nil, nil, nil
  start_route("New route to ")
end

local function tick()
  if not Guide.active then return end
  local p = World.player()
  local here = p and World.location(p)
  if not here then stop_beacon(); return end
  if hspeed(p) >= 20 then stoppedAt = nil else stoppedAt = stoppedAt or now_ms() end
  if not route and cutOff and not rerouting and (here.x - cutOff.x) ^ 2 + (here.y - cutOff.y) ^ 2 > 300 * 300
    and safe(function() return p.CharacterMovement.MovementMode == 1 end, false) then
    start_route(cutOff.reason)
  end
  if rerouting and searchSince and not searchSaid and now_ms() - searchSince > 2000 then
    searchSaid = true
    Speech.say("Looking for a way from here back to the route.")
  end
  if not route then stop_beacon(); return end
  -- While the game moves Postmouse to another place, it's parked at the world's
  -- middle for a moment: nothing to say about that.
  if math.abs(here.x) < 1 and math.abs(here.y) < 1 then
    stop_beacon()
    stuckSince, stuckBest, offSince = nil, nil, nil
    return
  end
  -- A conversation holds you where you are, and a cutscene takes you along: wait quietly, that isn't
  -- being stuck or off the route.
  local D = package.loaded.dialogue
  -- (He's held some seconds before the first words come up.)
  if (D and D.open) or safe(function() return p.bIsInCutscene == true or p.bIsTalking == true end, false) then
    stop_beacon()
    stuckSince, stuckBest, offSince = nil, nil, nil
    return
  end
  -- Straight-line mode follows the target if it moves.
  if Guide.direct and route[2] then
    local actor = World.alive(target)
    local tp = actor and Guide.target_point(actor)
    if tp then route[2].x, route[2].y, route[2].z = tp.x, tp.y, tp.z end
  end
  local wp = route[idx]
  -- The last steps to something you use: on until e does something, and still does once he stands still
  -- (walking past, e can reach it for a moment only). Or until it's used already.
  if wp and wp.touch then
    local S, last = require("scanner"), route[#route - 1]
    local on = S.offered(wp.want)
    if e_reaches_here(wp.want) or Puzzle.on_button() == "up" or (now_ms() - route.arrivedAt > 12000 and not wp.until_on and not on)
      or (not on and not wp.until_on and not S.thing_near({ x = last.x, y = last.y, z = last.z })) then idx = idx + 1
    else beacon_to({ x = here.x, y = here.y, z = here.z - 57 }, wp) end
    return
  end
  if not wp and not route.touched and not Guide.partial and not Guide.direct then
    local S = require("scanner")
    local thing, step, want = S.thing_near({ x = route[#route].x, y = route[#route].y, z = route[#route].z })
    if thing and S.offered(want) then
      if not e_reaches_here(want) then return end   -- wait until he stands still
      thing = nil
    end
    if step == "ride" and Puzzle.on_button() == "up" then thing = nil end
    if thing then
      route.arrivedAt = route.arrivedAt or now_ms()
      if now_ms() - route.arrivedAt < 400 then return end
      route.touched = true
      route[#route + 1] = { x = thing.x, y = thing.y, z = here.z - 57, action = "walk", touch = true, until_on = step == "ride", want = want }
      Speech.say("Nearly there. Walk slowly towards the beacon until you " .. (step == "ride" and "stand on the button." or want and "hear e: " .. Puzzle.SWITCH[step] .. "."
        or S.asks_near(thing) and "hear a question. Postmouse asks himself whether to go in." or "hear e."))
      return
    end
  end
  if not wp then
    stop_beacon()
    if Guide.partial then
      Speech.say("This is as close as you can walk to " .. target.name .. " for now.")
    else
      local note = arriveNote and arriveNote.route == route and arriveNote.text
      -- A step too far, and he's on the button already.
      local C = note and package.loaded.crane
      if C and C.on_button and C.on_button() == "left" then note = "You're on the left button. Stay there while the crane turns." end
      Speech.say("You've arrived at " .. target.name .. "." .. (note and (" " .. note) or ""))
    end
    finished = { route = route, at = now_ms() }
    Guide.active = false
    return
  end
  local feet = { x = here.x, y = here.y, z = here.z - 57 }  -- capsule half height
  if (wp.action == "leap" or wp.action == "gap") and not Guide.direct and leap_tick(p, feet, wp) then return end
  local _, flat, dz = World.distance(feet, wp)
  -- Standing jump next: once you stand still near the take-off spot, you're
  -- turned to face the ledge, so you only have to press space.
  local prevWp = route[idx - 1]
  if not Guide.direct and Routes.standing_jump(wp, prevWp) then
    local _, fp, dp = World.distance(feet, prevWp)
    if fp < ((prevWp.action == "jump" or prevWp.action == "drop") and 0.9 or 0.4) and math.abs(dp) < 0.6 and hspeed(p) < 20 then
      standStill = standStill or now_ms()
      if standFaced ~= idx and now_ms() - standStill >= 300 then
        standFaced, facedAt = idx, now_ms()
        World.set_facing_yaw(World.bearing(feet, wp))
        Speech.say("Facing the ledge. Hold w and jump.")
      end
    else
      standStill = nil
      -- Left the spot (slipped, missed): turn you again when you're back on it.
      if select(2, World.distance(feet, prevWp)) > 1.5 then standFaced = nil end
    end
  end
  -- A narrow straight starts here: once you stand still, you're turned along it.
  if not Guide.direct and prevWp and prevWp.action == "turn" then
    if select(2, World.distance(feet, prevWp)) < 0.5 and hspeed(p) < 20 then
      standStill = standStill or now_ms()
      if standFaced ~= idx and now_ms() - standStill >= 300 then
        standFaced, facedAt = idx, now_ms()
        local yaw = World.bearing(feet, Routes.grab(wp, prevWp) and wp or route[Routes.straight_end(route, idx - 1)])
        World.set_facing_yaw(yaw)
        if Routes.grab(wp, prevWp) then
          -- e grabs what Postmouse's body faces, so turn the body too.
          safe(function() p:K2_SetActorRotation({ Pitch = 0, Yaw = yaw, Roll = 0 }, false) end)
          if wp.action == "climb" then
            Speech.say(string.format(wp.hop and "Facing the wall. It starts above your head: press space, then e while you're in the air, to grab on. Then hold w to climb %s."
              or "Facing the wall. Press e to grab on, then hold w to climb %s.", World.meters(wp.z / 100 - feet.z / 100)))
          else
            Speech.say(string.format("Facing the wall. Press e to grab on, then hold s to climb down %s.", World.meters(feet.z / 100 - wp.z / 100)))
          end
        elseif wp.action == "jump" then
          Speech.say("Narrow. You're facing straight along it. Hold w and jump once to get on, then keep holding w. Don't turn.")
        else
          local e = route[Routes.straight_end(route, idx - 1)]
          Speech.say("Narrow. You're facing straight along it. Hold w" .. (e and e.action == "turn" and " until you hear Stop. Don't turn." or ", don't turn."))
        end
      end
    else
      standStill = nil
      -- Left the spot (slipped, missed): turn you again when you're back on it.
      if select(2, World.distance(feet, prevWp)) > 1.5 then standFaced = nil end
    end
  end
  -- On a wall: only up and down matter, so the beacon just rises. No checks for
  -- being stuck or off the route up here.
  if not Guide.direct and safe(function() return p.CharacterMovement.MovementMode == 5 end, false) then
    -- (The "Climbing" message says the first move, see climb.lua.)
    if not onWall then onWall, wallSaid = true, now_ms() end
    stuckSince, stuckBest, offSince = nil, nil, nil
    -- High enough, or far enough along the wall, for the next move: say so,
    -- and again every 6 seconds.
    local along = Routes.wall_side(wp)
    if Routes.wall_goes_on(route, idx) and ((wp.action == "climb" and dz <= 0) or (wp.action == "climbdown" and dz >= 0) or (along and Guide.held(idx))) then
      -- The fast loop holds him at the height; if this loop saw it first, hold
      -- him now, or w carries him on up to the top, where he can stick.
      if not along then catch_on_wall(idx) end
      idx, wallSaid = idx + 1, now_ms()
      Speech.say((along and "Stop. " or wp.action == "climbdown" and "Low enough. " or "High enough. ") .. wall_text(route[idx]) .. ".")
      return
    elseif Routes.on_wall(wp) and now_ms() - (wallSaid or 0) > 6000 then
      wallSaid = now_ms()
      Speech.say(wall_text(wp) .. ".")
    end
    -- Along the wall, a or d is down but he hangs still: at the very top or
    -- bottom of a wall, something sticks out in his way. A little lower or
    -- higher, towards the move's height, he gets past.
    if along then
      local sk = axis_down(p, "MoveRightLeft") and not (caught and caught.pc)
      if not sk or not sideHang or (sideHang.x - feet.x) ^ 2 + (sideHang.y - feet.y) ^ 2 > 25 then
        sideHang = sk and { x = feet.x, y = feet.y, t = now_ms() } or nil
      elseif now_ms() - sideHang.t > 1500 then
        sideHang.t = now_ms() + 3000
        wallSaid = now_ms()
        local k = along == "right" and "d" or "a"
        local v = feet.z > wp.z - 5 and "s to climb down" or "w to climb up"
        Speech.say("You're not moving. Let go of " .. k .. ", hold " .. v .. " a little, then hold " .. k .. " again.")
      end
    end
    -- w or s is down but he hangs still: a rim or a bump stops him there.
    local key = axis_down(p, "MoveForwardBackwards") and not (caught and caught.pc)
    if not key or not hang or math.abs(hang.z - feet.z) > 8 then hang = key and { z = feet.z, t = now_ms() } or nil
    elseif now_ms() - hang.t > 1500 then
      hang = { z = feet.z, t = now_ms() + 3000 }
      wallSaid = now_ms()
      local k = wp.action == "climbdown" and "s" or "w"
      -- To the side of the way there; right on it, either side will do.
      local side = "a or d"
      if flat > 0.12 then
        local body = safe(function() return p:K2_GetActorRotation().Yaw end, 0)
        local off = (World.bearing(feet, wp) - body + 540) % 360 - 180
        side = off > 0 and "d" or "a"
      end
      Speech.say("You're not moving. Let go of " .. k .. ", tap " .. side .. " to move a little sideways, then hold " .. k .. " again.")
    end
    local up = (wp.action == "climb" or wp.action == "climbdown") and math.max(-0.4, math.min(1, dz / 10)) or 0
    send(string.format("P%d,%.2f,%d,0.45,0", along == "right" and 1 or along == "left" and -1 or 0,
      1.6 - 0.6 * up, math.floor(200 + 500 * up)))
    return
  end
  onWall = false
  -- Reached this point: move to the next, and give its cue.
  -- A drop point counts as reached from above: you're at the edge, so the
  -- beacon moves on and pulls you over it.
  -- Only on your feet (passing over a point mid-jump doesn't count), and a
  -- jump point only once you're up there, not standing underneath it.
  local falling = safe(function() return p.CharacterMovement.MovementMode == 3 end, false)
  if falling then groundAt = nil elseif not groundAt then groundAt = now_ms() end
  local level
  -- Came off a wall and landed well below: start again at the wall.
  if Routes.on_wall(wp) and not falling and dz > 1.5 and not rerouting then
    Speech.say("You're off the wall, too low. Back to where you grab on")
    start_route("New route to ")
    return
  end
  -- (One he has to come straight down on: only once he has landed. Passed over
  -- too early, he isn't stopped above it, and flies past a small landing.)
  if wp.plumb then level = math.abs(dz) < 0.6
  elseif wp.action == "drop" then level = dz < 0.6
  elseif wp.action == "jump" then
    -- A standing jump's top only once you're on it: at its foot, 25 to 40 cm
    -- below and within a stride, you haven't made the jump yet.
    -- And standing on it: falling past its corner, he can touch it for a frame
    -- and slide off to its foot (the cellar's step after the drop, 1 in 5).
    local stand = Routes.standing_jump(wp, route[idx - 1])
    level = dz < (stand and 0.2 or 0.4) and dz > -0.6 and not (stand and now_ms() - (groundAt or now_ms()) < 200)
  else level = math.abs(dz) < 1.0 end
  -- The take-off spot of a standing jump has to be exact (within about 25 cm).
  -- Hold him and put him onto its middle first (the frame-by-frame check may
  -- not have seen him there yet): 13 cm short of a wall's foot, e doesn't grab it.
  local exact = not Guide.direct and Routes.takeoff(route, idx)
  if exact and not Guide.held(idx) then
    safe(catch_fast)
    if Guide.held(idx) then return end
  end
  local reached = not falling and flat < ((Guide.direct or Routes.on_wall(wp)) and 1.5 or (exact and 0.3 or 0.9)) and level
  -- Landed from a jump still well below a jump point: missed it.
  if lastFalling and not falling and wp.action == "jump" and not hopTop and dz > 0.6 and dz < 2.5 and flat < 3
      and now_ms() - (Guide.missed_at or -1e9) > 3000 then   -- once, also when he bounces on landing
    Guide.missed_at = now_ms()
    Speech.say("Missed the jump. Take a step back and try again")
  end
  lastFalling = falling
  -- Near the top of a hop run: one more hop would carry you past it.
  if hopTop == idx and not hopStopSaid and not falling and flat < 1.3 and dz > -0.6 then
    hopStopSaid = true
    Speech.say("Stop jumping, walk")
  end
  if reached then
    if not onWall then Rescue.mark(feet) end
    idx = idx + 1
    stuckSince, stuckBest, jumpHinted = nil, nil, false
    Guide.wants_jump = false
    local nxt = route[idx]
    if nxt then
      -- A run of short jumps up a slope is one move: one cue at its start, then
      -- the beacon moves silently from point to point (aiming at each one
      -- keeps you from drifting off the side of the slope).
      local j = Routes.hop_run(route, idx)
      if hopTop and idx > hopTop then hopTop = nil end
      if j and not hopTop then
        hopTop, hopStopSaid = j, false
        Speech.say("Hold forward and keep jumping")
      elseif hopTop then
        send("T880,40,0.15")
      else
        local c = cue_for(nxt, route[idx - 1])
        if wp.action == "turn" then c = Routes.grab(nxt, wp) and cue_for(nxt, wp) or "Stop" end
        -- Next comes the take-off spot of a standing jump: get there slowly.
        -- (Not from one stop-and-turn spot to the next: there you're about to be
        -- turned, and held at the next one.)
        if Routes.takeoff(route, idx) and not (wp.action == "turn" and nxt.action == "turn") then
          c = (c and (c .. ". ") or "") .. "Walk slowly, holding control, and stop right on the beacon"
        end
        if c then Speech.say(c) else send("T880,60,0.25") end
      end
    end
    return
  end
  -- Standing on a later point (up to 3 ahead), for example after a jump that
  -- carried you further than planned: carry on from there.
  -- A spot you have to stop on only counts if you're standing on it, not when
  -- you run past it: "Climb ahead" would come while you're sliding away.
  if not falling and not hopTop then
    local v = safe(function() return p:GetVelocity() end, nil)
    local standing = v and v.X * v.X + v.Y * v.Y < 50 * 50
    for k = idx + 1, math.min(idx + 3, #route) do
      local _, fk, dk = World.distance(feet, route[k])
      -- (Not while it's still a step above you: then you're standing below the ledge.)
      local exactK = Routes.takeoff(route, k)
      if fk < (exactK and 0.3 or 0.9) and dk < 0.4 and dk > -0.6 and (standing or not exactK) then
        if exactK then idx = k return end   -- held there and ticked off next time
        idx = k + 1
        stuckSince, stuckBest, jumpHinted = nil, nil, false
        local nxt = route[idx]
        if nxt then
          local c = cue_for(nxt, route[k])
          if c then Speech.say(c) else send("T880,60,0.25") end
        end
        return
      end
    end
  end
  -- Skip ahead if you've already passed this point (never a take-off spot:
  -- you have to stand on that one).
  if route[idx + 1] and not Routes.takeoff(route, idx) and wp.action ~= "climb" and not Routes.on_wall(wp)
    and not (wp.action == "jump" and dz > 0.4) and not (falling and aimed(wp)) then
    local _, f2 = World.distance(feet, route[idx + 1])
    local _, seg = World.distance(wp, route[idx + 1])
    if f2 < seg and f2 < flat then
      idx = idx + 1
      -- A new point: measure the progress towards it afresh, or "Stuck" would
      -- come after 5 seconds of walking along nicely.
      stuckSince, stuckBest, jumpHinted = nil, nil, false
      -- Passing straight on to the take-off spot of a standing jump: still say so.
      if Routes.takeoff(route, idx) then
        Speech.say("Walk slowly, holding control, and stop right on the beacon")
      end
      return
    end
  end
  -- No progress towards the next point for 5 seconds: something the map
  -- missed is in the way. Avoid the spot just ahead and plan again.
  -- At a climb, no progress is expected while you grab on: remind instead.
  if Routes.grab(wp, prevWp) and not Guide.direct then
    if not stuckBest or flat < stuckBest - 0.3 then
      stuckBest, stuckSince = flat, os.clock()
    elseif os.clock() - stuckSince > 15 then
      stuckBest, stuckSince = flat, os.clock()
      standFaced = nil   -- turn you to the wall again, in case you turned away
    end
  elseif not Guide.direct and Routes.standing_jump(wp, prevWp)
      and select(2, World.distance(feet, prevWp)) < 0.9 then
    -- On the take-off spot of a standing jump: standing still here is expected,
    -- so remind instead of looking for another way.
    if not stuckSince then
      stuckSince = os.clock()
    elseif os.clock() - stuckSince > 10 then
      stuckSince = os.clock()
      Speech.say("Hold w and jump: the ledge is right ahead.")
    end
  elseif not Guide.direct and prevWp and prevWp.action == "turn"
      and select(2, World.distance(feet, prevWp)) < 0.5 then
    if not stuckSince then
      stuckSince = os.clock()
    elseif os.clock() - stuckSince > 10 then
      stuckSince, standFaced = os.clock(), nil   -- turn you along it again, in case you turned away
    end
  elseif not Guide.direct and not rerouting then
    if not stuckBest or flat < stuckBest - 0.3 then
      stuckBest, stuckSince = flat, os.clock()
      jumpHinted, Guide.wants_jump = false, false
    elseif os.clock() - stuckSince > 1.5 and by_dark(feet) then
      jumpHinted = false
      stuckSince = os.clock() + 8
      stuckBest = flat
      Speech.say("It's too dark to go on here without a light. Talk to Pablo first: he stands at the edge of the dark woods, and he has one for you.")
    elseif os.clock() - stuckSince > 1.5 and by_question(feet) then
      -- After "No" at the end of the first letter the game shuts the way off
      -- until you step back and come again; nothing else tells you that.
      stuckBest, stuckSince, jumpHinted = nil, nil, false
      stuckSince = os.clock() + 8
      stuckBest = flat
      Speech.say(question_help(p))
    elseif os.clock() - stuckSince > 3 and not jumpHinted and wp.z > feet.z + 20 then
      -- Stuck below the next point: usually a rim or ledge you have to jump onto.
      jumpHinted = true
      Guide.wants_jump = true
      Speech.say("Jump forward here.")
    elseif os.clock() - stuckSince > (jumpHinted and 8 or 5) then
      stuckBest, stuckSince, jumpHinted = nil, nil, false
      local dx, dy = wp.x - feet.x, wp.y - feet.y
      local l = math.sqrt(dx * dx + dy * dy)
      -- Stuck again near the same place: avoid a wider area each time (up to 3 m).
      local radius = 40
      if lastStuck and math.abs(lastStuck.x - feet.x) < 150 and math.abs(lastStuck.y - feet.y) < 150 then
        radius = math.min(300, lastStuck.r * 2)
      end
      lastStuck = { x = feet.x, y = feet.y, r = radius }
      if l > 1 then Planner.avoid(feet.x + dx / l * (60 + radius / 2), feet.y + dy / l * (60 + radius / 2), feet.z, radius) end
      Log(string.format("STUCK at %.0f %.0f %.0f heading for %.0f %.0f %.0f (%s, point %d)", feet.x, feet.y, feet.z, wp.x, wp.y, wp.z, wp.action, idx))
      stuckTimes = stuckTimes + 1
      Speech.say(stuckTimes >= 2 and "Still stuck. Backspace puts you back on the last safe spot. Finding another way."
        or "Stuck. Finding another way.")
      start_route("New route to ")
      return
    end
  end
  -- Off the route for 3 seconds: find a new one.
  local prev = route[idx - 1] or wp
  -- Fallen off it: standing well below both ends of this stretch (being right
  -- under the route isn't being on it).
  local standing = safe(function() return p.CharacterMovement.MovementMode == 1 end, false)
  if not Guide.direct and not rerouting and standing and feet.z < math.min(prev.z, wp.z) - 250 then
    fallenSince = fallenSince or os.clock()
    if os.clock() - fallenSince > 1.5 then
      fallenSince = nil
      Speech.say("You're " .. World.meters((math.min(prev.z, wp.z) - feet.z) / 100) .. " below the route. Finding a way back up.")
      start_route("New route to ")
      return
    end
  else fallenSince = nil end
  if not Guide.direct and seg_dist(feet, prev, wp) > 400 and not rerouting then
    offSince = offSince or os.clock()
    if os.clock() - offSince > 3 then
      offSince = nil
      Speech.say("Off route. Finding a new one.")
      start_route("New route to ")
      return
    end
  else
    offSince = nil
  end
  -- Beacon: pan by direction, pitch by height, faster when close.
  local rel = math.rad(World.norm(World.bearing(feet, wp) - World.facing_yaw()))
  local pan = math.sin(rel)
  local behind = math.cos(rel) < -0.2 and 1 or 0
  local pitch = 1 + math.max(-0.4, math.min(0.6, dz / 6))
  local interval = math.floor(math.max(120, math.min(900, flat * 120)))
  send(string.format("P%.2f,%.2f,%d,0.45,%d", pan, pitch, interval, behind))
end

-- For the dev autopilot: the point being walked to and the move to get there.
function Guide.current_route() return route, target end
function Guide.loaded_map() return loadedMap end

function Guide.next_point()
  if not Guide.active or not route then return nil end
  return route[idx]
end

function Guide.start_loop(speech, log)
  require("sched").on_level(function()
    caught, ready, jumpHeld = nil, nil, false
    if Guide.active then Guide.stop(nil) end
    target = nil
  end)
  Speech, Log = speech, log
  LoopAsync(100, function()
    ExecuteInGameThread(function()
      local ok, err = pcall(tick)
      if not ok then Log("guide error: " .. tostring(err)) end
    end)
    return false
  end)
  LoopAsync(10, function()
    if Guide.active or ready or (caught and caught.pc) then
      ExecuteInGameThread(function()
        local ok, err = pcall(catch_fast)
        if not ok then Log("catch error: " .. tostring(err)) end
      end)
    end
    if (leap and Guide.active) or jumpHeld then
      ExecuteInGameThread(function()
        local ok, err = pcall(leap_fast)
        if not ok then Log("leap error: " .. tostring(err)) end
      end)
    end
    return false
  end)
end

return Guide
