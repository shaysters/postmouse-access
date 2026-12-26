-- Route planner on a surveyed map (.pmap, see survey.lua).
-- A* over 50 cm cells, using Postmouse's real movement limits:
--   step 45 cm (CharacterMovement.MaxStepHeight), jump about 1.8 m up and
--   3 m across (JumpZVelocity 1200, gravity x4), climbs on the game's
--   climbable shapes (collision channel 14).
local Planner = {}
-- Extra wall checks along a found route. Off: the survey's wall data and the
-- guide's stuck recovery do better; the extra checks sealed off real paths.
Planner.WALL_CHECK = false
-- Seconds a live plan may take in play (prepared routes are planned with no cap).
Planner.TIME_CAP = 20
-- Sprint-jump run-up speed (cm/s), or nil for no sprint jumps.
Planner.SPRINT_SPEED = nil
-- How far below a jump's arc a landing must be (cm). Higher = only easier jumps.
Planner.ARC_MARGIN = 20

local STEP, JUMP_UP, DROP_MAX = 45, 160, 1200
local HEAD = 110            -- headroom needed, cm
-- Falling from height z onto floor f: everything above it has to be free that far
-- up. Else there's something in between that's too steep to stand on (a rim, a
-- shelf's edge), and not on the map.
local function free_fall(f, z) return z - f.z <= STEP or f.room >= 2500 or f.room >= z - f.z + 60 end
local GAP_CELLS = 6         -- 3 m jump across (unused: arc jumps below)
-- Search size cap: big searches with many jump moves ran the game out of memory.
local MAX_EXPAND = 120000
-- Carrying something, Postmouse can't jump (tested) and e, which grabs a wall,
-- puts the thing down instead: only walking, steps and drops.
Planner.CARRYING = false
Planner.INDOOR = false     -- floors above each other (set per map)
function Planner.set_max_expand(n) MAX_EXPAND = n end
local JUMP_V, HALF_G, RUN_SPEED = 1200, 1960, 550   -- JumpZVelocity, half of gravity x4, a take-off speed you can count on
local Log = function(m) print("[PostmouseAccess] " .. tostring(m) .. "\n") end

local M = nil  -- loaded map

-- ---------------------------------------------------------------- loading

function Planner.load(path)
  local f = io.open(path, "rb")
  if not f then return false end
  local data = f:read("a")
  f:close()
  if data:sub(1, 5) ~= "PMAP2" then return false end
  local cell, minX, minY, nx, ny = string.unpack("<i2i4i4i4i4", data, 6)
  -- Offsets of each row's first column.
  local rowOff = {}
  local off = 6 + 18
  local byte = string.byte
  for iy = 0, ny - 1 do
    rowOff[iy] = off
    for _ = 1, nx do off = off + 1 + byte(data, off) * 5 end
  end
  M = { data = data, cell = cell, minX = minX, minY = minY, nx = nx, ny = ny, rowOff = rowOff, rows = {}, path = path }
  -- Surface names.
  M.surfaces = {}
  local s = data:find("SURFACES\n", off, true)
  if s then
    for name in data:sub(s + 9):gmatch("[^\n]+") do M.surfaces[#M.surfaces + 1] = name end
    for i, name in ipairs(M.surfaces) do if name:find("Mushroom") then M.mushroomId = i end end
    -- Natural ground (grass, dirt, mud) can be walked up in 30 cm rises;
    -- rock, wood, mushroom and the rest need a jump for anything over 15 cm.
    M.natural = {}
    for i, name in ipairs(M.surfaces) do
      if name:find("Grass") or name:find("Dirt") or name:find("Mud") then M.natural[i] = true end
    end
  end
  Log(string.format("map %s: %d x %d cells", path:match("[^\\/]+$"), nx, ny))
  return true
end

-- Lay a smaller survey over the loaded map: the same place after the game moved
-- something big (the crane as a bridge). Same cell size, whole cells apart.
function Planner.patch(path)
  if not M then return false end
  local f = io.open(path, "rb")
  if not f then return false end
  local data = f:read("a")
  f:close()
  if data:sub(1, 5) ~= "PMAP2" then return false end
  local cell, minX, minY, nx, ny = string.unpack("<i2i4i4i4i4", data, 6)
  local ox, oy = (minX - M.minX) / M.cell, (minY - M.minY) / M.cell
  if cell ~= M.cell or ox % 1 ~= 0 or oy % 1 ~= 0 then return false end
  ox, oy = math.floor(ox), math.floor(oy)
  local cols, off = {}, 24
  for iy = 0, ny - 1 do
    local r = {}
    for ix = 0, nx - 1 do
      local n = data:byte(off)
      local fl = {}
      for k = 0, n - 1 do
        local z, room, sid, w = string.unpack("<i2BBB", data, off + 1 + k * 5)
        fl[k + 1] = { z = z, room = room * 10, s = sid, w = w }
      end
      r[ix + ox] = n > 0 and fl or false
      off = off + 1 + n * 5
    end
    cols[iy + oy] = r
  end
  -- The patch numbers its surfaces its own way: translate them to the map's.
  local ids, known = {}, {}
  for i, name in ipairs(M.surfaces) do known[name] = i end
  local s = data:find("SURFACES\n", off, true)
  local n = 0
  for name in (s and data:sub(s + 9) or ""):gmatch("[^\n]+") do
    n = n + 1
    if not known[name] then
      M.surfaces[#M.surfaces + 1] = name
      known[name] = #M.surfaces
      if name:find("Grass") or name:find("Dirt") or name:find("Mud") then M.natural = M.natural or {}; M.natural[known[name]] = true end
    end
    ids[n] = known[name]
  end
  for _, r in pairs(cols) do
    for _, fl in pairs(r) do
      if fl then for _, c in ipairs(fl) do c.s = ids[c.s] or c.s end end
    end
  end
  M.patch, M.rows = cols, {}
  Log(string.format("map patch %s: %d x %d cells", path:match("[^\\/]+$"), nx, ny))
  return true
end

function Planner.loaded() return M ~= nil end
function Planner.contains(x, y)
  if not M then return false end
  local ix, iy = math.floor((x - M.minX) / M.cell + 0.5), math.floor((y - M.minY) / M.cell + 0.5)
  return ix >= 0 and iy >= 0 and ix < M.nx and iy < M.ny
end

-- Floors of one column: array of { z, room, surface }. Rows decode on demand.
local function row(iy)
  local r = M.rows[iy]
  if r then return r end
  r = {}
  local data, off, byte, unpack = M.data, M.rowOff[iy], string.byte, string.unpack
  for ix = 0, M.nx - 1 do
    local n = byte(data, off)
    if n > 0 then
      local fl = {}
      for k = 0, n - 1 do
        local z, room, sid, w = unpack("<i2BBB", data, off + 1 + k * 5)
        fl[k + 1] = { z = z, room = room * 10, s = sid, w = w }
      end
      r[ix] = fl
    end
    off = off + 1 + n * 5
  end
  local pr = M.patch and M.patch[iy]
  if pr then for ix, fl in pairs(pr) do r[ix] = fl or nil end end
  M.rows[iy] = r
  return r
end

local function floors(ix, iy)
  if ix < 0 or iy < 0 or ix >= M.nx or iy >= M.ny then return nil end
  return row(iy)[ix]
end

-- Spots tested standable in the game that the survey marked with no room
-- (its hollow-rock check misfires under some overhangs).
function Planner.open(x, y, z)
  if not M then return end
  local ix, iy = math.floor((x - M.minX) / M.cell + 0.5), math.floor((y - M.minY) / M.cell + 0.5)
  for _, f in ipairs(floors(ix, iy) or {}) do
    if math.abs(f.z - z) < 30 then f.room = 2550 end
  end
end

function Planner.surface_at(x, y, z)
  if not M then return nil end
  local ix, iy = math.floor((x - M.minX) / M.cell + 0.5), math.floor((y - M.minY) / M.cell + 0.5)
  for _, f in ipairs(floors(ix, iy) or {}) do
    if math.abs(f.z - z) < 60 then return M.surfaces[f.s] end
  end
  return nil
end

-- ---------------------------------------------------------------- hazards

-- Boxes where the route must not stand (kill planes, water). Filled by caller.
local hazards = {}
function Planner.set_hazards(list) hazards = list or {} end
local function in_box(h, x, y)
  if h.cos then   -- a box turned around its middle
    local dx, dy = x - h.cx, y - h.cy
    return math.abs(dx * h.cos + dy * h.sin) <= h.ex and math.abs(dy * h.cos - dx * h.sin) <= h.ey
  end
  return x >= h.x0 and x <= h.x1 and y >= h.y0 and y <= h.y1
end
-- Ground at x, y, z is deadly. from: { x, y, z } of the take-off when you'd get
-- there through the air: "kill on landing" zones (h.land) are safe to walk
-- through, but falling into one makes the landing deadly.
local function hazardous(x, y, z, from)
  for _, h in ipairs(hazards) do
    if h.land then
      if from and z <= h.z1 and math.max(from.z, z) > h.z0 - 114 and in_box(h, x, y)
         and not (in_box(h, from.x, from.y) and from.z <= h.z1 and from.z > h.z0 - 114) then return true end
    elseif z >= h.z0 and z <= h.z1 and in_box(h, x, y) then return true end
  end
  return false
end

function Planner.deadly(x, y, z) return hazardous(x, y, z) end

-- Spots found impassable while walking (stuck detection in guide.lua).
function Planner.avoid(x, y, z, r)
  hazards[#hazards + 1] = { x0 = x - r, x1 = x + r, y0 = y - r, y1 = y + r, z0 = z - 150, z1 = z + 150 }
end

-- Climbable shapes: { x, y, rx, ry, zMin, zMax }.
local climbs = {}
function Planner.set_climbs(list) climbs = list or {} end

-- ---------------------------------------------------------------- search

local DIRS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }
-- Wall bits from the survey, per orthogonal direction (and the opposite one).
local WALL = { 1, 2, 4, 8 }
local OPP = { 2, 1, 4 * 2, 4 }
local function has(w, bit) return w and (w // bit) % 2 == 1 end

local function world(ix, iy) return M.minX + ix * M.cell, M.minY + iy * M.cell end

-- Standable floor in column within [zLo, zHi]; returns index and floor.
local function floor_near(ix, iy, zLo, zHi)
  local fl = floors(ix, iy)
  if not fl then return nil end
  for i, f in ipairs(fl) do
    if f.z >= zLo and f.z <= zHi and f.room >= HEAD then return i, f end
  end
  return nil
end

local function snap(x, y, z)
  local cx, cy = math.floor((x - M.minX) / M.cell + 0.5), math.floor((y - M.minY) / M.cell + 0.5)
  for r = 0, 4 do
    local best, bd = nil, math.huge
    for dx = -r, r do
      for dy = -r, r do
        if math.max(math.abs(dx), math.abs(dy)) == r then
          local fl = floors(cx + dx, cy + dy)
          for i, f in ipairs(fl or {}) do
            if f.room >= HEAD and f.z <= z + 150 and f.z >= z - 500 then
              local d = math.abs(dx) + math.abs(dy) + math.abs(f.z - z) / 50
              if d < bd then bd, best = d, { ix = cx + dx, iy = cy + dy, fi = i, z = f.z } end
            end
          end
        end
      end
    end
    if best then return best end
  end
  return nil
end

local function key(ix, iy, fi) return (fi * M.ny + iy) * M.nx + ix end

-- Steps found blocked by walls the 50 cm survey missed (thin planks, rocks).
local blocked = {}
local sealed = {}    -- landings with something right above them: no falls onto them
local function edge(a, b) return key(a.ix, a.iy, a.fi) .. ">" .. key(b.ix, b.iy, b.fi) end

-- Mushroom caps from the level: { x, y, top, r }. A route point that lands on
-- a cap moves to the cap's centre, where the dome is flat enough to stand.
local caps = {}
function Planner.set_caps(list) caps = list or {} end
local function cap_centre(x, y, z, k)
  k = k or 0.95
  for _, c in ipairs(caps) do
    if (x - c.x) ^ 2 + (y - c.y) ^ 2 <= (c.r * k) ^ 2 and math.abs(z - c.top) < 120 then return c end
  end
  return nil
end

-- Caps overhang their stalks: a jump from under the rim hits the underside.
-- A jump onto a cap must take off outside the rim, far enough out that the
-- arc is above the cap's top (plus a little) when it reaches the rim.
local function cap_jump_ok(sx, sy, sz, c)
  local D = math.sqrt((sx - c.x) ^ 2 + (sy - c.y) ^ 2)
  local e = D - c.r
  if e < 30 then return false end
  local t = e / RUN_SPEED
  return JUMP_V * t - HALF_G * t * t >= (c.top - sz) + 15
end

-- Landing room after a fall: you keep moving forward while you fall, so a
-- drop needs ground at the landing level for as far as the fall carries you
-- (less a little you can steer back in the air), or you sail past a narrow
-- ledge to whatever is below it.
local function runway_ok(n, m)
  local h = m.z - n.z
  if h >= -STEP then return true end
  local remaining
  if m.arcT then
    local tl = (JUMP_V + math.sqrt(JUMP_V * JUMP_V - 4 * HALF_G * h)) / (2 * HALF_G)
    remaining = (m.speed or RUN_SPEED) * (tl - m.arcT)
  else
    remaining = RUN_SPEED * math.sqrt(-h / HALF_G) - ((m.k or 1) - 0.5) * M.cell
  end
  remaining = remaining * 0.8
  local sx = m.ix > n.ix and 1 or (m.ix < n.ix and -1 or 0)
  local sy = m.iy > n.iy and 1 or (m.iy < n.iy and -1 or 0)
  local stepLen = M.cell * ((sx ~= 0 and sy ~= 0) and 1.414 or 1)
  for j = 1, math.ceil(remaining / stepLen) do
    local ok = false
    for _, f in ipairs(floors(m.ix + sx * j, m.iy + sy * j) or {}) do
      if f.z >= m.z - 60 and f.z <= n.z then ok = true; break end
    end
    if not ok then return false end
  end
  return true
end

-- A jump's flight must not pass through another cap's rim: clipping one
-- mid-air knocks you sideways. Samples the arc (at RUN_SPEED) every 25 cm;
-- the body is about 25 cm wide and 115 cm tall.
local function arc_hits_cap(sx, sy, sz, tx, ty, skipA, skipB)
  local dx, dy = tx - sx, ty - sy
  local L = math.sqrt(dx * dx + dy * dy)
  if L < 1 then return false end
  for dist = 25, L, 25 do
    local t = dist / RUN_SPEED
    local feet = sz + JUMP_V * t - HALF_G * t * t
    local x, y = sx + dx * dist / L, sy + dy * dist / L
    for _, c in ipairs(caps) do
      if c ~= skipA and c ~= skipB and feet < c.top and feet + 115 > c.top - 40
         and (x - c.x) ^ 2 + (y - c.y) ^ 2 < (c.r + 25) ^ 2 then
        return true
      end
    end
  end
  return false
end

-- Expand a node into its moves.
local moves_raw, through_wall
local function moves(n, out)
  local count = moves_raw(n, out)
  local here = floors(n.ix, n.iy)
  local src = here and here[n.fi]
  local sx, sy = world(n.ix, n.iy)
  local srcCap = src and src.s == M.mushroomId and cap_centre(sx, sy, n.z, 1.1)
  local kept = 0
  for i = 1, count do
    local m = out[i]
    local ok = runway_ok(n, m) and not through_wall(n, m)
    -- The survey can miss a cap's thin rim: a drop or jump that lands below a
    -- cap's footprint would really land on the cap.
    if ok and m.action ~= "walk" and m.action ~= "climb" then
      local wx, wy = world(m.ix, m.iy)
      for _, c in ipairs(caps) do
        if m.z < c.top - 60 and (wx - c.x) ^ 2 + (wy - c.y) ^ 2 <= (c.r + 25) ^ 2 then ok = false; break end
      end
    end
    if ok and m.action == "jump" then
      local fl = floors(m.ix, m.iy)
      local f = fl and fl[m.fi]
      if f and f.s == M.mushroomId then
        local wx, wy = world(m.ix, m.iy)
        local c = cap_centre(wx, wy, m.z, 1.1)
        if c and c ~= srcCap and c.top > n.z + 30 then ok = cap_jump_ok(sx, sy, n.z, c) end
      end
    end
    if ok and (m.action == "jump" or m.arcT) and #caps > 0 then
      local wx, wy = world(m.ix, m.iy)
      local tc = cap_centre(wx, wy, m.z, 1.1)
      -- Landing on a cap: you steer to its centre, so check the flight to there.
      if tc and tc ~= srcCap then wx, wy = tc.x, tc.y end
      if arc_hits_cap(sx, sy, n.z, wx, wy, srcCap, tc) then ok = false end
    end
    if ok then kept = kept + 1; out[kept] = m end
  end
  for i = kept + 1, count do out[i] = nil end
  return kept
end

-- Invisible walls (the game's blocking volumes): the survey's rays go right through
-- them, Postmouse doesn't. Boxes, possibly turned and tilted:
-- { x, y, z, f = {x,y,z}, r = {..}, u = {..} (unit axes), hf, hr, hu (half sizes) }.
local walls, wallCells = {}, nil
function Planner.set_walls(list) walls = list or {}; wallCells = nil end
local BODY = 17
local function build_wall_cells()
  wallCells = {}
  for _, w in ipairs(walls) do
    local ex = math.abs(w.f[1]) * w.hf + math.abs(w.r[1]) * w.hr + math.abs(w.u[1]) * w.hu + BODY
    local ey = math.abs(w.f[2]) * w.hf + math.abs(w.r[2]) * w.hr + math.abs(w.u[2]) * w.hu + BODY
    for ix = math.max(0, math.ceil((w.x - ex - M.minX) / M.cell)), math.min(M.nx - 1, math.floor((w.x + ex - M.minX) / M.cell)) do
      for iy = math.max(0, math.ceil((w.y - ey - M.minY) / M.cell)), math.min(M.ny - 1, math.floor((w.y + ey - M.minY) / M.cell)) do
        local k = iy * M.nx + ix
        local l = wallCells[k]
        if not l then l = {}; wallCells[k] = l end
        l[#l + 1] = w
      end
    end
  end
end
-- Body with its feet at height z over this cell inside an invisible wall?
local function walled_in(ix, iy, z)
  local l = wallCells[iy * M.nx + ix]
  if not l then return false end
  local x, y = world(ix, iy)
  for _, w in ipairs(l) do
    for h = 15, 100, 40 do
      local dx, dy, dz = x - w.x, y - w.y, z + h - w.z
      if math.abs(dx * w.f[1] + dy * w.f[2] + dz * w.f[3]) < w.hf + BODY
         and math.abs(dx * w.r[1] + dy * w.r[2] + dz * w.r[3]) < w.hr + BODY
         and math.abs(dx * w.u[1] + dy * w.u[2] + dz * w.u[3]) < w.hu + 12 then return true end
    end
  end
  return false
end
through_wall = function(n, m)
  if #walls == 0 or m.action == "climb" then return false end
  if not wallCells then build_wall_cells() end
  local dx, dy = m.ix - n.ix, m.iy - n.iy
  local steps = math.max(math.abs(dx), math.abs(dy))
  for k = 1, steps do
    local h = m.z
    if k < steps then
      h = n.z
      if m.arcT then local t = m.arcT * k / steps; h = n.z + JUMP_V * t - HALF_G * t * t end
    end
    if walled_in(n.ix + math.floor(dx * k / steps + 0.5), n.iy + math.floor(dy * k / steps + 0.5), h) then return true end
  end
  return false
end

-- Something in the way of a body whose feet pass at height h over this column?
-- Outdoors (hollow rocks, ceilings not known exactly) anything within 20 m above
-- counts. Indoors (Planner.INDOOR, maps made with exact ceilings) floors lie above
-- each other: only what's really between his feet and just over his head counts.
local function in_the_way(ix, iy, h)
  local fl = floors(ix, iy)
  if not fl then return false end
  if not Planner.INDOOR then
    for _, f in ipairs(fl) do if f.z > h - 10 and f.z < h + 2000 then return true end end
    return false
  end
  local above = nil
  for _, f in ipairs(fl) do
    if f.z > h - 10 then above = f.z
    else
      if f.room > 0 and f.room < 2550 then return h + 125 > f.z + f.room end
      break
    end
  end
  return above ~= nil and above < h + 145
end

moves_raw = function(n, out)
  local count = 0
  local walkable = {}
  local here = floors(n.ix, n.iy)
  local myWalls = here and here[n.fi] and here[n.fi].w or 0
  local offX, offY = world(n.ix, n.iy)
  local off = { x = offX, y = offY, z = n.z }
  for d = 1, 8 do
    local dx, dy = DIRS[d][1], DIRS[d][2]
    local jx, jy = n.ix + dx, n.iy + dy
    local diag = dx ~= 0 and dy ~= 0
    local fl = floors(jx, jy)
    local walked = false
    if fl then
      -- Walking into this column you end up on the highest floor at or below
      -- step height, headroom or not; you can only drop if nothing catches you.
      local land, landI = nil, nil
      for i, f in ipairs(fl) do
        if f.z <= n.z + STEP then land, landI = f, i; break end
      end
      local base = M.cell * (diag and 1.414 or 1)
      -- A wall between the two cells (either side saw it) blocks walking and dropping.
      local walled = d <= 4 and (has(myWalls, WALL[d]) or has(land and land.w, OPP[d]))
      if land and land.room >= HEAD and not walled and free_fall(land, n.z) then
        local dz = land.z - n.z
        local action, cost = nil, base
        -- Rises over 30 cm get a jump: a mushroom rim or rock edge can be too
        -- high to step onto even when the survey sees small steps.
        local walkRise = M.natural[land.s] and 30 or 15
        if Planner.CARRYING then walkRise = STEP - 3 end
        if dz >= -STEP and dz <= walkRise then action = "walk"
        elseif dz > walkRise and dz <= STEP then action, cost = "jump", base + 150
        elseif dz >= -DROP_MAX then action, cost = "drop", base + 150 + (-dz) * 0.2 end
        if action == "walk" and diag and not (walkable[dx .. ",0"] and walkable["0," .. dy]) then action = nil end
        -- Mushroom caps are domes with gaps between them: hop onto a cap from
        -- anything else, and between caps at different heights.
        if action == "walk" and M.mushroomId and land.s == M.mushroomId then
          local src = here and here[n.fi]
          if not src or src.s ~= M.mushroomId or math.abs(land.z - n.z) > 15 then
            action, cost = "jump", base + 150
          end
        end
        if action then
          local wx, wy = world(jx, jy)
          if not hazardous(wx, wy, land.z, action ~= "walk" and off or nil) then
            count = count + 1
            out[count] = { ix = jx, iy = jy, fi = landI, z = land.z, action = action, cost = cost, k = 1 }
            if action == "walk" then walked = true end
          end
        end
      end
      -- Jumping up onto something higher than a step.
      if not diag and not Planner.CARRYING then
        for i, f in ipairs(fl) do
          local dz = f.z - n.z
          if dz > STEP and dz <= JUMP_UP - (Planner.ARC_MARGIN - 20) and f.room >= HEAD
             and not (Planner.INDOOR and in_the_way(n.ix, n.iy, n.z + dz)) then
            local wx, wy = world(jx, jy)
            if not hazardous(wx, wy, f.z, off) then
              count = count + 1
              out[count] = { ix = jx, iy = jy, fi = i, z = f.z, action = "jump", cost = base + 300 }
            end
          end
        end
      end
    end
    if walked and not diag then walkable[dx .. "," .. dy] = true end
    -- Jumps along a real arc: launch at JUMP_V up with gravity x4 while moving
    -- at about RUN_SPEED, so at each distance there's a highest point you can
    -- land on. This covers jumping onto mushrooms and logs, across gaps and down.
    -- Anything in between that pokes above the arc blocks the jump.
    if not Planner.CARRYING then
      local step = M.cell * (diag and 1.414 or 1)
      for k = 2, Planner.INDOOR and 400 // M.cell or 8 do   -- finer cells indoors: more of them for the same 4 m
        local gx, gy = n.ix + dx * k, n.iy + dy * k
        local t = step * k / RUN_SPEED
        local arc = JUMP_V * t - HALF_G * t * t
        -- Is the arc clear over the cell just before this one?
        local px, py = n.ix + dx * (k - 1), n.iy + dy * (k - 1)
        local tp = step * (k - 1) / RUN_SPEED
        local arcPrev = JUMP_V * tp - HALF_G * tp * tp
        if in_the_way(px, py, n.z + arcPrev) then break end
        local best, bestI = nil, nil
        for i, f in ipairs(floors(gx, gy) or {}) do
          local dz = f.z - n.z
          if dz <= arc - Planner.ARC_MARGIN and dz >= -DROP_MAX and f.room >= HEAD and free_fall(f, n.z) then best, bestI = f, i; break end  -- needs a run-up; the guide says so
        end
        -- Skip jumps that only do what walking does (same level, nothing to cross).
        local useful = best and (math.abs(best.z - n.z) > STEP or not walked)
        if useful then
          local wx, wy = world(gx, gy)
          if not hazardous(wx, wy, best.z, off) then
            count = count + 1
            out[count] = { ix = gx, iy = gy, fi = bestI, z = best.z, action = best.z < n.z - STEP and "drop" or "jump", arcT = t,
                           -- Long or high jumps are the riskiest moves for a blind player.
                           cost = step * k + 450 + k * 150 + math.max(0, best.z - n.z) * 3 }
          end
        end
        if arc < -DROP_MAX then break end
      end
    end
    -- Sprint jumps (left shift held): the run-up is twice as fast, so the same
    -- arc carries about twice as far. Only gaps a normal jump can't make, and
    -- they cost a lot, so routes use them only where the game needs them.
    if Planner.SPRINT_SPEED and not Planner.CARRYING then
      local SP = Planner.SPRINT_SPEED
      local step = M.cell * (diag and 1.414 or 1)
      local kmin = 450 // M.cell
      for k = 2, 900 // M.cell do
        local gx, gy = n.ix + dx * k, n.iy + dy * k
        local t = step * k / SP
        local arc = JUMP_V * t - HALF_G * t * t
        local px, py = n.ix + dx * (k - 1), n.iy + dy * (k - 1)
        local tp = step * (k - 1) / SP
        local arcPrev = JUMP_V * tp - HALF_G * tp * tp
        if in_the_way(px, py, n.z + arcPrev) then break end
        if k >= kmin then
          local best, bestI = nil, nil
          for i, f in ipairs(floors(gx, gy) or {}) do
            local dz = f.z - n.z
            if dz <= arc - 30 and dz >= -DROP_MAX and f.room >= HEAD and free_fall(f, n.z) then best, bestI = f, i; break end
          end
          if best then
            local wx, wy = world(gx, gy)
            if not hazardous(wx, wy, best.z, off) then
              count = count + 1
              out[count] = { ix = gx, iy = gy, fi = bestI, z = best.z, action = "leap", arcT = t, speed = SP,
                             cost = step * k + 2000 + k * 200 + math.max(0, best.z - n.z) * 3 }
            end
          end
        end
        if arc < -DROP_MAX then break end
      end
    end
    if not walked and not diag then
      -- Walking off an edge or down a slope too steep to stand on: you land on
      -- the first floor below, up to 4 m out and DROP_MAX down.
      for k = 2, 8 do
        local gx, gy = n.ix + dx * k, n.iy + dy * k
        local fl = floors(gx, gy)
        local blocked = false
        if Planner.INDOOR then blocked = in_the_way(gx, gy, n.z)
        else
          for _, f in ipairs(fl or {}) do
            if f.z > n.z + 60 and f.z < n.z + 2000 then blocked = true; break end
          end
        end
        if blocked then break end
        local i, f = floor_near(gx, gy, n.z - DROP_MAX, n.z - 60)
        if i and free_fall(f, n.z) then
          local wx, wy = world(gx, gy)
          if not hazardous(wx, wy, f.z, off) then
            count = count + 1
            out[count] = { ix = gx, iy = gy, fi = i, z = f.z, action = "drop", cost = M.cell * k + 200 + (n.z - f.z) * 0.2, k = k }
          end
          break
        end
      end
    end
  end
  -- Climbs.
  local x, y = world(n.ix, n.iy)
  for _, c in ipairs(Planner.CARRYING and {} or climbs) do
    if math.abs(x - c.x) <= c.rx + 75 and math.abs(y - c.y) <= c.ry + 75 and n.z >= c.zMin - 80 and n.z < c.zMax - 80 then
      local best = nil
      local cx, cy = math.floor((c.x - M.minX) / M.cell + 0.5), math.floor((c.y - M.minY) / M.cell + 0.5)
      for r = 0, 3 do
        for dx = -r, r do
          for dy = -r, r do
            local i, f = floor_near(cx + dx, cy + dy, c.zMax - 150, c.zMax + 150)
            if i and not best then best = { ix = cx + dx, iy = cy + dy, fi = i, z = f.z } end
          end
        end
        if best then break end
      end
      if best then
        count = count + 1
        out[count] = { ix = best.ix, iy = best.iy, fi = best.fi, z = best.z, action = "climb", cost = (best.z - n.z) + 400 }
      end
    end
  end
  return count
end

-- Extra cost for shaky footing, so routes take steady ground when there's a choice:
-- mushroom tops are domed and easy to slide off; spots next to an edge are easy
-- to fall from.
local function penalty(m)
  local fl = floors(m.ix, m.iy)
  local f = fl and fl[m.fi]
  if not f then return 0 end
  local p = 0
  if M.mushroomId and f.s == M.mushroomId then p = p + 250 end
  for d = 1, 4 do
    local nf = floors(m.ix + DIRS[d][1], m.iy + DIRS[d][2])
    local level = false
    for _, g in ipairs(nf or {}) do
      if math.abs(g.z - f.z) <= STEP and g.room >= HEAD then level = true; break end
    end
    if not level then p = p + 80 end  -- keep to the middle: a step off line from an edge is a fall
  end
  return p
end

-- Heap on f.
local function push(h, n)
  local i = #h + 1
  h[i] = n
  while i > 1 do
    local p = i // 2
    if h[p].f <= h[i].f then break end
    h[p], h[i] = h[i], h[p]
    i = p
  end
end
local function pop(h)
  local top, n = h[1], #h
  h[1] = h[n]; h[n] = nil
  local i = 1
  n = n - 1
  while true do
    local l, r, m = 2 * i, 2 * i + 1, i
    if l <= n and h[l].f < h[m].f then m = l end
    if r <= n and h[r].f < h[m].f then m = r end
    if m == i then break end
    h[m], h[i] = h[i], h[m]
    i = m
  end
  return top
end

local function hdist(a, b)
  local dx, dy = (a.ix - b.ix) * M.cell, (a.iy - b.iy) * M.cell
  return math.sqrt(dx * dx + dy * dy) + math.abs(a.z - b.z) * 0.5
end

-- Waypoints: every action, plus walking corners (turn > 15 degrees) and every 3 m.
local function simplify(chain)
  local out, last = {}, nil
  for i, n in ipairs(chain) do
    local nx = chain[i + 1]
    local keep = i == 1 or i == #chain or n.action ~= "walk" or (nx and nx.action ~= "walk")
    if not keep and last and nx then
      local a1 = math.atan(n.iy - last.iy, n.ix - last.ix)
      local a2 = math.atan(nx.iy - n.iy, nx.ix - n.ix)
      local turn = math.abs(((a2 - a1 + math.pi) % (2 * math.pi)) - math.pi)
      local dl = math.sqrt((n.ix - last.ix) ^ 2 + (n.iy - last.iy) ^ 2) * M.cell
      -- Close enough that walking straight between points stays on the checked path.
      if turn > math.rad(15) or dl > 300 then keep = true end
    end
    if keep then
      local wx, wy = world(n.ix, n.iy)
      local fl = floors(n.ix, n.iy)
      local f = fl and fl[n.fi]
      local c = f and M.mushroomId and f.s == M.mushroomId and cap_centre(wx, wy, n.z)
      if c then
        -- Height: the surveyed floor at the centre (the mesh bounds sit higher
        -- than where you stand), else a little under the top.
        local cz = c.top - 30
        local cix, ciy = math.floor((c.x - M.minX) / M.cell + 0.5), math.floor((c.y - M.minY) / M.cell + 0.5)
        for _, cf in ipairs(floors(cix, ciy) or {}) do
          if math.abs(cf.z - c.top) < 80 then cz = cf.z; break end
        end
        out[#out + 1] = { x = math.floor(c.x + 0.5), y = math.floor(c.y + 0.5), z = math.floor(cz), action = n.action }
      else
        out[#out + 1] = { x = wx, y = wy, z = n.z, action = n.action }
      end
      last = n
    end
  end
  return out
end

-- Plan from a to b (world points). Runs in slices; callback(waypoints|nil, info).
local busy = false
local drop = nil   -- ends the running search without a result
function Planner.cancel() if drop then drop() end end
function Planner.plan(a, b, callback)
  if not M then callback(nil, "no map for this area"); return end
  if busy then callback(nil, "busy"); return end
  local s, g = snap(a.x, a.y, a.z - 57), snap(b.x, b.y, b.z)
  if not s then callback(nil, "can't find ground where you are"); return end
  if not g then callback(nil, "can't find ground at the target"); return end
  busy = true
  local cap = Planner.TIME_CAP
  sealed = {}
  blocked = {}   -- wall-check results apply to this plan only
  s.g, s.action = 0, "start"
  s.f = hdist(s, g) * 1.3
  local open, best = { s }, { [key(s.ix, s.iy, s.fi)] = 0 }
  local closest, closestH = s, hdist(s, g)
  local expanded, c0 = 0, os.clock()
  local out = {}
  local done = false
  drop = function() if not done then done, busy = true, false end drop = nil end
  local rounds = 0
  local function restart()
    s.g, s.closed, s.parent = 0, nil, nil
    open, best = { s }, { [key(s.ix, s.iy, s.fi)] = 0 }
    closest, closestH = s, hdist(s, g)
    expanded = 0
    collectgarbage("collect")  -- free the last round's search before the next
  end
  -- Check each walking or jumping step for walls with sideways traces
  -- (knee and chest height, and both sides of Postmouse's 35 cm width).
  local function wall_check(chain)
    local Native = package.loaded.native
    if not Native then return {} end
    local tracer = Native.tracer_args()
    if not tracer then return {} end
    local segs, owner = {}, {}
    for i = 1, #chain - 1 do
      local a, b = chain[i], chain[i + 1]
      -- Jumps and drops are always checked: they cross cells the survey can't
      -- vouch for, and a wall face there has no floor to give it away.
      -- Walking steps only with WALL_CHECK on.
      local leap = b.action == "jump" or b.action == "drop"
      if leap or (Planner.WALL_CHECK and b.action == "walk") then
        local ax, ay = world(a.ix, a.iy)
        local bx, by = world(b.ix, b.iy)
        local dx, dy = bx - ax, by - ay
        local l = math.sqrt(dx * dx + dy * dy)
        local px, py = -dy / l * 15, dx / l * 15
        local top = math.max(a.z, b.z)
        -- Same heights as the survey's wall rays (knee 50, chest 95); lower rays
        -- catch grass and small bumps you can walk over.
        local hz = { { 0, 0, 50 }, { 0, 0, 95 } }
        for _, o in ipairs(hz) do
          -- Drops: level from the edge you leave. Jumps: level at the higher side.
          local base = b.action == "walk" and nil or (b.action == "drop" and a.z or top)
          local z1 = (base or a.z) + o[3]
          local z2 = (base or b.z) + o[3]
          segs[#segs + 1] = string.format("%.0f,%.0f,%.0f,%.0f,%.0f,%.0f", ax + o[1], ay + o[2], z1, bx + o[1], by + o[2], z2)
          owner[#segs] = i
        end
        -- And straight down onto the landing: a rim too steep to stand on isn't on
        -- the map, and the planner would fall right through it.
        if leap then
          for _, o in ipairs({ { 0, 0 }, { px, py }, { -px, -py } }) do
            segs[#segs + 1] = string.format("%.0f,%.0f,%.0f,%.0f,%.0f,%.0f", bx + o[1], by + o[2], top + 60, bx + o[1], by + o[2], b.z + 30)
            owner[#segs] = o[1] == 0 and o[2] == 0 and -i or i
          end
        end
      end
    end
    local bad = {}
    if #segs == 0 then return bad end
    local r = Native.job("S" .. tracer .. ";" .. table.concat(segs, ";"))
    for idx in (r or ""):gmatch("%d+") do
      local i = owner[tonumber(idx) + 1]
      if i and i < 0 then
        -- Something right above the landing: nobody falls onto it from anywhere.
        i = -i
        sealed[key(chain[i + 1].ix, chain[i + 1].iy, chain[i + 1].fi)] = true
      end
      if i then bad[i] = true end
    end
    return bad
  end
  local function finish(n, partial)
    local chain = {}
    while n do table.insert(chain, 1, n); n = n.parent end
    local bad = wall_check(chain)
    local nbad = 0
    for i in pairs(bad) do blocked[edge(chain[i], chain[i + 1])] = true; nbad = nbad + 1 end
    if nbad > 0 and rounds < 80 then
      rounds = rounds + 1
      Log(string.format("plan: %d steps blocked by walls, searching again (round %d)", nbad, rounds))
      restart()
      return
    end
    Planner.last_best = best
    done, busy = true, false
    Log(string.format("plan: %d cells, %d searched, %.2f s, %d wall rounds%s", #chain, expanded, os.clock() - c0, rounds, partial and " (partial)" or ""))
    callback(simplify(chain), partial and "partial" or "ok")
  end
  local pending = false
  LoopAsync(10, function()
    if done then return true end
    if pending then return false end
    pending = true
    ExecuteInGameThread(function()
      if done then return end   -- cancelled meanwhile
      local ok, err = pcall(function()
        local t0 = os.clock()
        while #open > 0 and os.clock() - t0 < 0.008 do
          local n = pop(open)
          local k = key(n.ix, n.iy, n.fi)
          if best[k] == n.g and not n.closed then
            n.closed = true
            expanded = expanded + 1
            local h = hdist(n, g)
            if h < closestH then closest, closestH = n, h end
            if math.abs(n.ix - g.ix) <= 1 and math.abs(n.iy - g.iy) <= 1 and math.abs(n.z - g.z) < 120 then
              finish(n, false); return
            end
            if expanded > MAX_EXPAND then break end
            local c = moves(n, out)
            for i = 1, c do
              local m = out[i]
              local mk = key(m.ix, m.iy, m.fi)
              if blocked[edge(n, m)] or (sealed[mk] and m.action ~= "walk") then goto continue end
              local ng = n.g + m.cost + penalty(m)
              if not best[mk] or ng < best[mk] then
                best[mk] = ng
                push(open, { ix = m.ix, iy = m.iy, fi = m.fi, z = m.z, action = m.action, g = ng, f = ng + hdist(m, g) * 1.6, parent = n })
              end
              ::continue::
            end
          end
        end
        -- Never keep the player waiting more than 20 seconds: use the best so far.
        if not done and cap and os.clock() - c0 > cap and closest ~= s then finish(closest, true); return end
        if not done and (#open == 0 or expanded > MAX_EXPAND) then
          if closest ~= s then finish(closest, true) else done, busy = true, false; callback(nil, "no way found") end
        end
      end)
      if not ok then done, busy = true, false; Log("plan error: " .. tostring(err)); callback(nil, "error") end
      pending = false
    end)
    return false
  end)
end

-- Dev: the map's floors at a world point.
function Planner.debug_floors(x, y)
  if not M then return "no map" end
  local ix, iy = math.floor((x - M.minX) / M.cell + 0.5), math.floor((y - M.minY) / M.cell + 0.5)
  local out = {}
  for _, f in ipairs(floors(ix, iy) or {}) do out[#out + 1] = string.format("%d(r%d w%d)", f.z, f.room, f.w or 0) end
  return table.concat(out, " ")
end

-- Dev: world x, y of every cell the last search reached.
function Planner.debug_reached(path)
  local f = io.open(path, "w")
  if not f or not M then if f then f:close() end return end
  for k in pairs(Planner.last_best or {}) do
    local ix = k % M.nx
    local iy = (k // M.nx) % M.ny
    local fl = floors(ix, iy)
    local g = fl and fl[k // M.nx // M.ny]
    f:write(string.format("%.0f %.0f x %.0f", M.minX + ix * M.cell, M.minY + iy * M.cell, g and g.z or 0), string.char(10))
  end
  f:close()
end

return Planner
