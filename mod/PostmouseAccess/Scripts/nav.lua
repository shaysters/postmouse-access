-- Route finding. The game has no navigation mesh, so the mod surveys the
-- ground itself with line traces as it searches (A* on a 50 cm grid) and
-- uses Postmouse's real limits: step 45 cm, jump about 1.8 m up and 3 m across.
local World = require("world")
local safe = World.safe

local Nav = {}
local Log = function(m) print("[PostmouseAccess] " .. tostring(m) .. string.char(10)) end

local CELL = 50            -- grid size, cm
local STEP = 45            -- CharacterMovement.MaxStepHeight
local JUMP_UP = 160        -- apex is ~184 cm (JumpZVelocity 1200, gravity x4); keep a margin
local JUMP_ACROSS = 6      -- cells (3 m), walking jump length
local DROP = 700           -- longest drop we route down
local HEAD = 110           -- clearance needed above a floor
local MAX_EXPANSIONS = 4000   -- on-the-fly search only suits short routes; long ones need the area survey
local PER_TICK = 150       -- search steps per game-thread slice (keeps the game smooth)

local K = nil
local function kismet()
  if not K or not K:IsValid() then K = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary") end
  return K
end

local NOCOLOR = { R = 0, G = 0, B = 0, A = 0 }

-- One line trace on the Visibility channel. Returns hit table or nil.
local function trace(ctx, ax, ay, az, bx, by, bz)
  local hit = {}
  local ok = kismet():LineTraceSingle(ctx, { X = ax, Y = ay, Z = az }, { X = bx, Y = by, Z = bz },
    0, false, {}, 0, hit, true, NOCOLOR, NOCOLOR, 0)
  if not ok then return nil end
  return hit
end

Nav.trace = trace

-- Whether you can simply walk from a to b (feet) in a straight line: ground all
-- the way, no step, hole, wall or too steep slope. Checked in the live level.
-- deadly(x, y, z): optional, whether the ground there kills. hop: one step up
-- of at most 1.4 m is fine, for a jump. Second result: "jump" if it took one,
-- else why not. gentle: also refuse a steep lip of more than 30 cm (the round
-- side of a log): he bumps into it, and slides off beside it.
function Nav.walk_line(a, b, deadly, hop, gentle)
  local p = World.player()
  if not p then return false end
  local dx, dy = b.x - a.x, b.y - a.y
  local l = math.sqrt(dx * dx + dy * dy)
  if l < 40 then return math.abs(b.z - a.z) < 60 end
  local n = math.ceil(l / 20)
  local ux, uy = dx / l, dy / l
  local z, steep, lx, ly, lz = a.z, 0, a.x, a.y, a.z
  local hopped = false
  local z1, z2 = a.z, a.z     -- the floor one and two steps back
  for i = 1, n do
    local x, y = a.x + dx * i / n, a.y + dy * i / n
    local h = trace(p, x, y, z + 60, x, y, z - 65)
    if hop and not hopped and i > 1 and (not h or h.Location.Z - z > 45 or h.Location.Z >= z + 59) then
      local up = trace(p, x, y, z + 230, x, y, z + 40)
      local rise = up and up.Location.Z - z or 999
      if rise <= 140 and not trace(p, lx, ly, z + 20, lx, ly, z + 250)
        and not trace(p, lx, ly, z + rise + 60, x + ux * 40, y + uy * 40, z + rise + 60) then
        -- The way as points: where you take off (60 cm before the step, if there's
        -- room), and where you land.
        local t = math.max(0, math.min(l, l * i / n) - 60)
        hopped = { { x = a.x + ux * t, y = a.y + uy * t, z = z, action = "walk" },
          { x = x + ux * 35, y = y + uy * 35, z = up.Location.Z, action = "jump" } }
        h, steep = up, 0
        z = up.Location.Z
        lx, ly, lz = x, y, z
      end
    end
    if not h then return false, "hole at " .. i * 20 end
    local nz = h.Location.Z
    if nz - z > 45 then return false, "step at " .. i * 20 end
    steep = (nz - z > 19.5) and steep + 1 or 0
    if steep >= 2 then return false, "steep at " .. i * 20 end
    if gentle and nz - math.min(z1, z2) > 30 then return false, "lip at " .. i * 20 end
    z2, z1 = z1, nz
    if deadly and deadly(x, y, nz) then return false, "deadly" end
    z = nz
    if i % 3 == 0 or i == n then
      for _, s in ipairs({ -22, 0, 22 }) do
        local ox, oy = -uy * s, ux * s
        if trace(p, lx + ox, ly + oy, lz + 75, x + ox, y + oy, z + 75) then return false, "wall at " .. i * 20 end
      end
      lx, ly, lz = x, y, z
    end
  end
  return math.abs(z - b.z) < 60, hopped and "jump" or "end height", hopped or nil
end

-- Whether you can drop from a to b (feet): up to 5 m down and 2.5 m ahead, with
-- free air on the way over and nothing in between to land on.
function Nav.drop_line(a, b, deadly)
  local p = World.player()
  if not p then return false end
  local dz = a.z - b.z
  local dx, dy = b.x - a.x, b.y - a.y
  local l = math.sqrt(dx * dx + dy * dy)
  if dz < 40 or dz > 500 or l > 250 then return false end
  local ux, uy = l > 1 and dx / l or 1, l > 1 and dy / l or 0
  for _, s in ipairs({ -22, 0, 22 }) do
    local ox, oy = -uy * s, ux * s
    if trace(p, a.x + ox, a.y + oy, a.z + 75, b.x + ox, b.y + oy, a.z + 75) then return false end
  end
  local h = trace(p, b.x, b.y, a.z + 75, b.x, b.y, b.z - 60)
  if not h or math.abs(h.Location.Z - b.z) > 60 then return false end
  return not (deadly and deadly(b.x, b.y, b.z))
end

-- ---------------------------------------------------------------- columns

-- Every floor in a column, scanned once from high above to far below and
-- cached: list of { z = height, room = space above it, bad = hazard }.
local columnCache = {}
local SCAN_TOP, SCAN_BOTTOM = 0, 0   -- set per search from the start height
local function column(ctx, ix, iy)
  local key = ix * 100003 + iy
  local c = columnCache[key]
  if c then return c end
  c = {}
  local x, y = ix * CELL, iy * CELL
  local top = SCAN_TOP
  local ceiling = math.huge
  local inside = false
  local stepIn = 40
  for _ = 1, 24 do
    local h = trace(ctx, x, y, top, x, y, SCAN_BOTTOM)
    if not h then break end
    -- bStartPenetrating reads wrong through UE4SS; a hit at distance 0 means we began inside.
    if (h.Time or 1) < 0.0005 then
      -- The ray began inside something solid: step down until we're out of it.
      inside = true
      top = top - stepIn
      stepIn = math.min(stepIn * 2, 640)
    else
      local z = h.ImpactPoint.Z
      if inside then ceiling = top + stepIn / 2; inside = false end
      stepIn = 40
      if h.ImpactNormal.Z >= 0.7 then
        local actor = World.class_name(safe(function() return h.Actor:Get() end, nil))
        c[#c + 1] = { z = z, room = ceiling - z, bad = actor:find("River") ~= nil or actor:find("Kill") ~= nil }
        if #c >= 6 then break end
      end
      ceiling = z
      top = z - 20
    end
    if top <= SCAN_BOTTOM then break end
  end
  columnCache[key] = c
  return c
end

-- Floors in a column between two heights, with room to stand.
local function floors_at(ctx, ix, iy, zTop, zBottom)
  local out = {}
  for _, f in ipairs(column(ctx, ix, iy)) do
    if f.z <= zTop and f.z >= zBottom and f.room >= HEAD then out[#out + 1] = f end
  end
  return out
end

local function headroom(_ctx, _x, _y, _z) return true end  -- checked by floors_at

-- Clear straight line between two standing points (at chest height)?
local function clear_between(ctx, a, b)
  local h = 70
  return trace(ctx, a.x, a.y, a.z + h, b.x, b.y, b.z + h) == nil
end

-- ---------------------------------------------------------------- climbables

-- The game's climbable shapes block collision channel 14 (GameTraceChannel1);
-- nothing else in the level does.
local climbables = nil
local function find_climbables()
  climbables = {}
  local list = FindAllOf("StaticMeshComponent") or {}
  -- Mostly meshes, but in the rafters invisible walls laid over the lichen.
  for _, c in ipairs(FindAllOf("BrushComponent") or {}) do list[#list + 1] = c end
  for _, c in ipairs(list) do
    local ok = safe(function() return c:GetCollisionResponseToChannel(14) == 2 end, false)
    if ok then
      local o, e, r = {}, {}, {}
      local okb = safe(function() kismet():GetComponentBounds(c, o, e, r); return o.X ~= nil end, false)
      if okb then
        climbables[#climbables + 1] = {
          x = o.X, y = o.Y, zMin = o.Z - e.Z, zMax = o.Z + e.Z, rx = e.X, ry = e.Y,
          name = World.name(safe(function() return c:GetOwner() end, nil)),
        }
      end
    end
  end
  Log("climbable shapes: " .. #climbables)
end
-- Each level has its own; none at all can also mean it was still loading.
local climbWorld = nil
Nav.climbables = function()
  local w = World.world_name()
  if not climbables or climbWorld ~= w or #climbables == 0 then
    find_climbables()
    climbWorld = w
  end
  return climbables
end

-- ---------------------------------------------------------------- search

local DIRS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }

local function node_key(ix, iy, z) return ix .. "," .. iy .. "," .. math.floor(z / 20) end

-- Binary heap on f.
local function heap_push(h, n)
  h[#h + 1] = n
  local i = #h
  while i > 1 do
    local p = i // 2
    if h[p].f <= h[i].f then break end
    h[p], h[i] = h[i], h[p]
    i = p
  end
end
local function heap_pop(h)
  local top = h[1]
  local last = table.remove(h)
  if #h > 0 then
    h[1] = last
    local i = 1
    while true do
      local l, r, m = 2 * i, 2 * i + 1, i
      if l <= #h and h[l].f < h[m].f then m = l end
      if r <= #h and h[r].f < h[m].f then m = r end
      if m == i then break end
      h[m], h[i] = h[i], h[m]
      i = m
    end
  end
  return top
end

local function dist3(a, b)
  local dx, dy, dz = a.x - b.x, a.y - b.y, a.z - b.z
  return math.sqrt(dx * dx + dy * dy + dz * dz)
end

-- Neighbours of a node: walk, step, drop, jump up, jump across, climb.
local function neighbours(ctx, n, out)
  for _, d in ipairs(DIRS) do
    local ix, iy = n.ix + d[1], n.iy + d[2]
    local fl = floors_at(ctx, ix, iy, n.z + JUMP_UP + 60, n.z - DROP)
    local landed = false
    for _, f in ipairs(fl) do
      if not f.bad then
        local dz = f.z - n.z
        local p = { x = ix * CELL, y = iy * CELL, z = f.z }
        local action = nil
        if math.abs(dz) <= STEP then action = "walk"
        elseif dz < -STEP then action = "drop"
        elseif dz <= JUMP_UP then action = "jump" end
        if action and headroom(ctx, p.x, p.y, p.z) and clear_between(ctx, n, p) then
          local cost = CELL * ((d[1] ~= 0 and d[2] ~= 0) and 1.414 or 1)
          if action == "drop" then cost = cost + 150 + math.abs(dz) * 0.3 end
          if action == "jump" then cost = cost + 250 end
          out[#out + 1] = { ix = ix, iy = iy, z = f.z, action = action, cost = cost }
          if action == "walk" then landed = true end
        end
      end
    end
    -- No walkable ground next to us in this direction: try jumping a gap.
    if not landed and #fl == 0 or (not landed and fl[1] and fl[1].z < n.z - 300) then
      for k = 2, JUMP_ACROSS do
        local jx, jy = n.ix + d[1] * k, n.iy + d[2] * k
        local jf = floors_at(ctx, jx, jy, n.z + 120, n.z - 300)
        local hitOne = false
        for _, f in ipairs(jf) do
          if not f.bad and f.z <= n.z + 100 then
            local p = { x = jx * CELL, y = jy * CELL, z = f.z }
            if headroom(ctx, p.x, p.y, p.z) and clear_between(ctx, { x = n.x, y = n.y, z = n.z + 60 }, p) then
              out[#out + 1] = { ix = jx, iy = jy, z = f.z, action = "jump", cost = CELL * k + 400 }
              hitOne = true
            end
            break
          end
        end
        if hitOne then break end
      end
    end
  end
  -- Climbable shape within reach: climb to its top.
  for _, c in ipairs(Nav.climbables()) do
    local dx, dy = math.abs(n.x - c.x), math.abs(n.y - c.y)
    if dx <= c.rx + 60 and dy <= c.ry + 60 and n.z >= c.zMin - 60 and n.z < c.zMax - 60 then
      local fl = floors_at(ctx, math.floor(c.x / CELL + 0.5), math.floor(c.y / CELL + 0.5), c.zMax + 200, c.zMax - 150)
      if fl[1] and not fl[1].bad then
        local ix, iy = math.floor(c.x / CELL + 0.5), math.floor(c.y / CELL + 0.5)
        out[#out + 1] = { ix = ix, iy = iy, z = fl[1].z, action = "climb", cost = (c.zMax - n.z) + 300 }
      end
    end
  end
end

-- Snap a world point to the nearest standable floor, looking at the
-- cells around it (the exact cell may be an edge or a slope).
local function snap(ctx, p)
  local cx, cy = math.floor(p.x / CELL + 0.5), math.floor(p.y / CELL + 0.5)
  local best, bestD = nil, math.huge
  for r = 0, 3 do
    for dx = -r, r do
      for dy = -r, r do
        if math.max(math.abs(dx), math.abs(dy)) == r then
          for _, f in ipairs(floors_at(ctx, cx + dx, cy + dy, p.z + 150, p.z - 400)) do
            if not f.bad then
              local fx, fy = (cx + dx) * CELL, (cy + dy) * CELL
              local d = math.sqrt((fx - p.x) ^ 2 + (fy - p.y) ^ 2) + math.abs(f.z - p.z) * 0.5
              if d < bestD then bestD, best = d, { ix = cx + dx, iy = cy + dy, x = fx, y = fy, z = f.z } end
            end
          end
        end
      end
    end
    if best then return best end
  end
  return nil
end

-- Turn a node chain into waypoints: keep every action change, and walking
-- corners where the direction turns or every 8 m.
local function simplify(chain)
  local out = {}
  local last = nil
  for i, n in ipairs(chain) do
    local keep = (i == 1 or i == #chain or n.action ~= "walk" or (chain[i + 1] and chain[i + 1].action ~= "walk"))
    if not keep and last then
      local nx = chain[i + 1]
      local a1 = math.atan(n.y - last.y, n.x - last.x)
      local a2 = math.atan(nx.y - n.y, nx.x - n.x)
      local turn = math.abs(((a2 - a1 + math.pi) % (2 * math.pi)) - math.pi)
      if turn > math.rad(25) or dist3(n, last) > 800 then keep = true end
    end
    if keep then out[#out + 1] = n; last = n end
  end
  return out
end

-- Start a search; callback(waypoints or nil, reason) runs on the game thread.
local busy = false
function Nav.find(target, callback)
  if busy then callback(nil, "busy"); return end
  local p = World.player()
  local here = p and World.location(p)
  if not here then callback(nil, "no player"); return end
  busy = true
  columnCache = {}
  local ctx = p
  SCAN_TOP = math.max(here.z, target.z) + 1500
  SCAN_BOTTOM = math.min(here.z, target.z) - 1500
  local start = snap(ctx, { x = here.x, y = here.y, z = here.z - 50 })
  local goal = snap(ctx, target)
  if not start or not goal then busy = false; callback(nil, "no ground"); return end
  start.g, start.f, start.action = 0, dist3(start, goal), "start"
  local open, best = { start }, { [node_key(start.ix, start.iy, start.z)] = start }
  local closest, closestH = start, dist3(start, goal)
  local expansions = 0
  local c0 = os.clock()
  local function step()
    local nb = {}
    local t0 = os.clock()
    for _ = 1, PER_TICK do
      if os.clock() - t0 > 0.006 then break end
      local n = heap_pop(open)
      if not n then return "fail" end
      if not n.closed then
        n.closed = true
        expansions = expansions + 1
        local h = dist3(n, goal)
        if h < closestH then closest, closestH = n, h end
        if math.abs(n.x - goal.x) <= CELL and math.abs(n.y - goal.y) <= CELL and math.abs(n.z - goal.z) < 120 then
          return "done", n
        end
        if expansions >= MAX_EXPANSIONS then return "fail" end
        for i = #nb, 1, -1 do nb[i] = nil end
        neighbours(ctx, n, nb)
        for _, m in ipairs(nb) do
          m.x, m.y = m.ix * CELL, m.iy * CELL
          local key = node_key(m.ix, m.iy, m.z)
          local g = n.g + m.cost
          local old = best[key]
          if not old or g < old.g then
            m.g, m.f, m.parent = g, g + dist3(m, goal) * 1.8, n
            best[key] = m
            heap_push(open, m)
          end
        end
      end
    end
    return "more"
  end
  local function finish(endNode, partial)
    local chain = {}
    local n = endNode
    while n do table.insert(chain, 1, n); n = n.parent end
    busy = false
    Log(string.format("route: %d steps, %d searched, %.1fs%s", #chain, expansions, os.clock() - c0, partial and " (partial)" or ""))
    callback(simplify(chain), partial and "partial" or "ok")
  end
  -- Search in slices on the game thread so the game keeps running.
  local pending, done = false, false
  local lastReport = os.clock()
  LoopAsync(40, function()
    if done then return true end
    if os.clock() - lastReport > 3 then
      lastReport = os.clock()
      Log(string.format("route search: %d searched, %.0f m to go", expansions, closestH / 100))
    end
    if pending then return false end
    pending = true
    ExecuteInGameThread(function()
      local ok, r, n = pcall(step)
      if not ok then Log("route error: " .. tostring(r)); r = "fail" end
      if r == "done" then done = true; finish(n, false)
      elseif r == "fail" then
        done = true
        if closest ~= start and closestH < dist3(start, goal) * 0.8 then finish(closest, true)
        else busy = false; callback(nil, "no route") end
      end
      pending = false
    end)
    return false
  end)
end

-- Dev: floors found in the column at a world point.
function Nav.debug_column(x, y, z)
  columnCache = {}
  SCAN_TOP, SCAN_BOTTOM = z + 1500, z - 1500
  local ctx = World.player()
  local out = {}
  for _, f in ipairs(column(ctx, math.floor(x / CELL + 0.5), math.floor(y / CELL + 0.5))) do
    out[#out + 1] = string.format("%.0f(room %.0f%s)", f.z, math.min(f.room, 99999), f.bad and " bad" or "")
  end
  return table.concat(out, " ")
end

return Nav
