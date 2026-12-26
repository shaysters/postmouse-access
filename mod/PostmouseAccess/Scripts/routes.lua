-- Prepared routes: planned with no time limit, walked by the dev autopilot to
-- prove them, and saved per area in Mods\PostmouseAccess\routes\<area>.txt.
--
-- File format, one route per block:
--   route <id>|<name>|<targetX>,<targetY>,<targetZ>|<flags>
--   flags: partial (can't reach the target yet), before-bridge, after-bridge (only
--   while the crane isn't, or is, a bridge), bed-down, bed-up (the same with the
--   bed in the bedroom)
--   <x> <y> <z> <action>        (action: start, walk, jump, drop, climb, leap, turn, step, gap, climbdown)
--   turn = stop exactly here: a narrow straight (a log, a beam) starts, and the guide turns you along it
--   grab = a climb whose wall starts too high to reach from the ground: jump, and press e in the air
--   leapgrab = a sprint jump at a climbable wall (the point lies in front of it): the mod grabs on in the air; a climb comes next
--   hide = (chase.txt only) wait here until the cat has gone past and the way is open
--   back = (chase.txt only) stop and turn round here
--   plumb = a drop onto a narrow ledge: stopped in the air over the point, to come straight down on it
--   step = a jump that has to be a standing jump, taken from exactly the point before it (onto a small stone)
--   ...
--   end
local Routes = {}

local Log = function(m) print("[PostmouseAccess] " .. tostring(m) .. "\n") end

Routes.list = {}       -- id -> { id, name, ex, ey, ez, points = { {x,y,z,action}, ... } }
Routes.dir = nil
local loadedArea = nil

local function parse(text)
  local out, cur = {}, nil
  for line in text:gmatch("[^\r\n]+") do
    local id, name, ex, ey, ez, flags = line:match("^route ([^|]+)|([^|]*)|([%-%d%.]+),([%-%d%.]+),([%-%d%.]+)|?(.*)")
    if id then
      cur = { id = id, name = name, ex = tonumber(ex), ey = tonumber(ey), ez = tonumber(ez), points = {},
              partial = flags:find("partial", 1, true) ~= nil,
              when = flags:match("(%a+)%-bridge"), bed = flags:match("bed%-(%a+)") }
      out[id] = cur
    elseif line == "end" then
      cur = nil
    elseif cur then
      local x, y, z, a = line:match("^([%-%d%.]+) ([%-%d%.]+) ([%-%d%.]+) (%a+)")
      if x then
        cur.points[#cur.points + 1] = { x = tonumber(x), y = tonumber(y), z = tonumber(z),
          action = a == "step" and "jump" or a == "leapgrab" and "leap" or a == "grab" and "climb" or a == "plumb" and "drop" or a, stand = a == "step" or nil, plumb = a == "plumb" or nil, hop = a == "grab" or nil, wall = a == "leapgrab" or nil }
      end
    end
  end
  return out
end

local function path(area) return Routes.dir .. "routes" .. string.char(92) .. area .. ".txt" end

-- A file's routes, without making them the guide's (the chase has its own runner).
function Routes.read(area)
  local f = io.open(path(area), "r")
  if not f then return {} end
  local t = f:read("a")
  f:close()
  return parse(t)
end

function Routes.load(area)
  if loadedArea == area then return end
  loadedArea = area
  Routes.list = {}
  local f = io.open(path(area), "r")
  if not f then return end
  Routes.list = parse(f:read("a"))
  f:close()
  for _, r in pairs(Routes.list) do Routes.mark_hops(r.points) end
  local n = 0
  for _ in pairs(Routes.list) do n = n + 1 end
  Log("prepared routes for " .. area .. ": " .. n)
end

Routes.bridge = false   -- the crane is a bridge now (set by guide.lua)
Routes.bed_up = false   -- the bedroom's bed is all the way up (set by guide.lua)
Routes.carrying = false -- hands full: no jumps, no climbs (set by guide.lua)
function Routes.usable(r)
  if r.bed and (r.bed == "up") ~= Routes.bed_up then return false end
  return r.when == nil or (r.when == "after") == Routes.bridge
end

-- Dev: save a route (replaces one with the same id).
function Routes.save(area, id, name, points, target, partial)
  local f = io.open(path(area), "r")
  local all = f and parse(f:read("a")) or {}
  if f then f:close() end
  all[id] = { id = id, name = name, ex = target.x, ey = target.y, ez = target.z, points = points, partial = partial }
  os.execute('mkdir "' .. Routes.dir .. 'routes" 2>nul')
  local w = io.open(path(area), "w")
  if not w then return false end
  local ids = {}
  for k in pairs(all) do ids[#ids + 1] = k end
  table.sort(ids)
  for _, k in ipairs(ids) do
    local r = all[k]
    w:write(string.format("route %s|%s|%.0f,%.0f,%.0f|%s\n", r.id, r.name, r.ex, r.ey, r.ez, (r.partial and "partial " or "") .. (r.when and (r.when .. "-bridge") or "")))
    for _, p in ipairs(r.points) do w:write(string.format("%.0f %.0f %.0f %s\n", p.x, p.y, p.z, p.stand and "step" or p.plumb and "plumb" or p.wall and "leapgrab" or p.action)) end
    w:write("end\n")
  end
  w:close()
  loadedArea = nil
  Routes.load(area)
end

-- A hop run: two or more jump points in a row, each under 1.2 m from the one
-- before, like a steep rock slope you can't walk up. Doing them one by one you
-- slide back between jumps; holding forward and jumping again on each landing
-- works. Returns the run's last index if point i starts one, else nil.
local HOP_SEG = 120
local HOP_RISE = 100
local function hop_member(points, k)
  local q, p = points[k], points[k - 1]
  -- Only small steps up: a jump of a metre or more onto a ledge is its own
  -- move (a hop run from there walks the last 1.3 m and never makes it).
  return q and p and q.action == "jump" and not q.stand and math.sqrt((q.x - p.x) ^ 2 + (q.y - p.y) ^ 2) < HOP_SEG
    and q.z - p.z < HOP_RISE
end
-- Mark each point that is a hop-run step (from the point before it).
function Routes.mark_hops(points)
  for k = 1, #points do points[k].hopMember = hop_member(points, k) or nil end
end
function Routes.hop_run(points, i)
  if not hop_member(points, i) or not hop_member(points, i + 1) then return nil end
  local j = i + 1
  while hop_member(points, j + 1) do j = j + 1 end
  return j
end

-- A standing jump: a ledge 1.4 m or more up and within 1.4 m. Arriving at a
-- run you carry on past the take-off spot and miss it; from a stop, a jump
-- straight at it lands (tested 2026-12-20). The guide says to stop first.
-- Also a jump of 60 cm or more straight after landing from a jump or drop, within a
-- metre: you land on a small perch still moving, and jumping at once sends
-- you off the way you were going.
function Routes.standing_jump(q, prev)
  if not (q and prev and q.action == "jump") then return false end
  if q.stand then return true end
  local seg = math.sqrt((q.x - prev.x) ^ 2 + (q.y - prev.y) ^ 2)
  if q.z - prev.z >= 140 and seg <= 140 then return true end
  if (prev.action ~= "jump" and prev.action ~= "drop") or q.z - prev.z < 60 or seg > 100 then return false end
  -- Not inside a run of quick hops up a slope (those keep jumping on purpose).
  return not (q.z - prev.z < HOP_RISE and seg < HOP_SEG and prev.hopMember)
end

-- Wall jumps: holding on to a climbable wall, space jumps off it, to the right
-- with d held, to the left with a, else straight back (up and away from the
-- wall, about 3.7 m to the side). Some walls are only that: a way up to a log
-- beside them, with no way over their top (the plank by the post office).
local WALL = { wallright = "right", wallleft = "left", wallback = "back" }
function Routes.wall_jump(q) return q and WALL[q.action] or nil end
-- Other moves while holding on: sideways along the wall (sideright, sideleft),
-- and letting go (e) to drop onto a ledge right below.
local SIDE = { sideright = "right", sideleft = "left" }
function Routes.wall_side(q) return q and SIDE[q.action] or nil end
-- Any step that starts while holding on to a wall.
function Routes.on_wall(q)
  return q ~= nil and (WALL[q.action] or SIDE[q.action] or q.action == "letgo" or q.action == "climbdown") and true or false
end
-- The step after point i goes on along the same wall (up again after moving
-- sideways, say), so point i is reached while still holding on.
function Routes.wall_goes_on(r, i)
  local q, n = r[i], r[i + 1]
  if not q or not n then return false end
  return Routes.on_wall(n) or (n.action == "climb" and (SIDE[q.action] or q.action == "climbdown") and true or false)
end
-- A step where you grab the wall first (its x, y lie at the wall, so that's
-- where you're turned to): a climb, or climbing down from a "turn" spot.
function Routes.grab(q, prev)
  if not q or not prev then return false end
  if q.action == "climb" then return not Routes.on_wall(prev) and not prev.wall end
  return prev.action == "turn" and q.action == "climbdown"
end
-- Holding on at point i of a route (not standing there).
function Routes.hanging(points, i)
  local q, nxt = points[i], points[i + 1]
  if SIDE[q.action] or q.wall then return true end
  return (q.action == "climb" or q.action == "climbdown") and Routes.on_wall(nxt)
end

-- Point i is the take-off spot of a standing jump: it has to be reached
-- exactly (within 30 cm), not passed near.
function Routes.takeoff(points, i)
  local q = points[i]
  if q == nil then return false end
  if q.action == "turn" then return true end
  -- The run-up spot of a running jump over a gap: the count-in depends on it.
  if points[i + 1] and points[i + 1].action == "gap" and not Routes.on_wall(q) then return true end
  return q.action ~= "jump" and q.action ~= "drop" and not Routes.on_wall(q) and Routes.standing_jump(points[i + 1], q)
end

-- After a turn point i: the last point of the straight that starts there (all
-- walking, within 20 cm of one line). Facing that far point keeps you on a
-- narrow log; facing the next one, a metre away, would not.
function Routes.straight_end(points, i)
  local a, best = points[i], i + 1
  for j = i + 1, #points do
    local e = points[j]
    -- A jump right at the start is the hop onto the log.
    if e.action ~= "walk" and e.action ~= "turn" and not (e.action == "jump" and j == i + 1) then break end
    local dx, dy = e.x - a.x, e.y - a.y
    local l = math.sqrt(dx * dx + dy * dy)
    local ok = l > 1
    for k = i + 1, j - 1 do
      local ex, ey = points[k].x - a.x, points[k].y - a.y
      if ok and (math.abs(ex * dy - ey * dx) / l > 20 or ex * dx + ey * dy < 0) then ok = false end
    end
    if not ok then break end
    best = j
    if e.action == "turn" then break end
  end
  return best
end

-- ---------------------------------------------------------------- network
-- All prepared routes together form a network: they join where they pass close
-- to each other, and stretches that are simply walked also work backwards. A
-- trip can use parts of several routes, for example post office -> river ->
-- Pablo, so any mapped place can be reached from any other.
local LINK, LINK_UP, LINK_DOWN = 150, 25, 60   -- routes join where points are this close (cm); more up could be a ledge
local JOIN = 800                -- how far from the network you may be to join it

-- Places a route can't pass at the moment: { x, y, z, r }. A function set by guide.lua.
Routes.blocked = nil
-- Whether you can walk straight from here to a point (live ground check, set by
-- guide.lua). Without it (offline tests) every near point counts.
Routes.reach = nil
-- Whether Postmouse can climb yet (climbs are left out until then).
Routes.can_climb = nil    -- set by the guide: function telling whether climbing is unlocked

local EXTRA = { jump = 300, drop = 100, climb = 500, leap = 3000, gap = 600, turn = 200 }

-- How to do the stretch a -> b the other way round, or nil if it only works one
-- way. Walked and flat enough (no narrow log): walk. Jumped up onto a ledge or
-- stone right there: drop off it. Jumped over a gap onto level ground: jump back.
local HANDS = { jump = true, climb = true, climbdown = true, leap = true, gap = true, letgo = true }
local function reverse_action(a, b)
  if a.action == "turn" then return nil end
  local flat, dz = math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2), b.z - a.z
  if b.action == "walk" or b.action == "turn" then
    return (math.abs(dz) <= 25 or math.abs(dz) <= 0.8 * flat) and "walk" or nil
  end
  if b.action ~= "jump" then return nil end
  if dz > 25 then return (flat <= 200 or (flat <= 300 and dz <= 100)) and "drop" or nil end
  return dz > -30 and flat <= 320 and "jump" or nil
end

local function dist3(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2) end

-- The usable part of the network: nodes { p, r, k, out = { {node, action, cost, stand}, ... } }.
local function network()
  local nodes, cells = {}, {}
  local blocked = Routes.blocked and Routes.blocked() or {}
  local climb = Routes.can_climb and Routes.can_climb()
  local ids = {}
  for id, r in pairs(Routes.list) do if Routes.usable(r) then ids[#ids + 1] = id end end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local r, prev = Routes.list[id], nil
    for k, p in ipairs(r.points) do
      local free = true
      for _, b in ipairs(blocked) do
        if dist3(p, b) < b.r then free = false end
      end
      local n = nil
      if free then
        n = { p = p, r = r, k = k, out = {} }
        nodes[#nodes + 1] = n
        n.i = #nodes
        local c = math.floor(p.x / LINK) .. "," .. math.floor(p.y / LINK)
        cells[c] = cells[c] or {}
        n.hang = Routes.hanging(r.points, k)
        if not n.hang then table.insert(cells[c], n) end
        if prev and (climb or not (p.action == "climb" or p.wall or Routes.on_wall(p)))
          and not (Routes.carrying and (HANDS[p.action] or Routes.on_wall(p))) then
          local d = dist3(prev.p, p)
          prev.out[#prev.out + 1] = { n, p.action, d + (EXTRA[p.action] or 0), p.stand, p.plumb, p.wall }
          local back = reverse_action(prev.p, p)
          if back and not (Routes.carrying and HANDS[back]) then
            -- Proven directions win over reversed ones. Walked down but now up:
            -- it could hide a small ledge, so only when there's no other way.
            local up = prev.p.z - p.z
            n.out[#n.out + 1] = { prev, back, d * 1.3 + (EXTRA[back] or 0) + (up > 25 and up * 60 or 0) }
          end
        end
      end
      prev = n
    end
  end
  -- Points that have to be done exactly as their route says: a landing, a
  -- take-off spot, a stop-and-turn spot, the start of a narrow straight. A loose
  -- link there would walk straight past the jump or the narrow bit (the rafters'
  -- high beam: a 30 cm dip between two hops, walked as flat floor, 2026-12-23).
  local function exact(n)
    local q, nx, pv = n.p, n.r.points[n.k + 1], n.r.points[n.k - 1]
    if q.action ~= "walk" and q.action ~= "start" then return true end
    if nx and nx.action ~= "walk" then return true end
    return pv ~= nil and pv.action == "turn"
  end
  for _, n in ipairs(nodes) do
    local cx, cy = math.floor(n.p.x / LINK), math.floor(n.p.y / LINK)
    if not n.hang then for dx = -1, 1 do for dy = -1, 1 do
      for _, m in ipairs(cells[(cx + dx) .. "," .. (cy + dy)] or {}) do
        local d2 = (m.p.x - n.p.x) ^ 2 + (m.p.y - n.p.y) ^ 2
        local same = d2 < 30 * 30 and math.abs(m.p.z - n.p.z) < 30   -- routes joined on purpose
        if m.r ~= n.r and m.p.z - n.p.z <= LINK_UP and n.p.z - m.p.z <= LINK_DOWN and d2 <= LINK * LINK
          and (same or not (exact(n) or exact(m))) then
          -- A little extra, so a trip doesn't switch between routes for nothing.
          n.out[#n.out + 1] = { m, "walk", dist3(n.p, m.p) + 50 }
        end
      end
    end end end
  end
  return nodes
end

-- Standing points of the network near `here` (feet), nearest first, at least
-- 2 m apart: places to look for a way to when you can't walk straight onto a route.
function Routes.near_points(here, max, count)
  local all, out = {}, {}
  for _, n in ipairs(network()) do
    if not n.hang then
      local d = math.sqrt((n.p.x - here.x) ^ 2 + (n.p.y - here.y) ^ 2) + math.abs(n.p.z - here.z) * 2
      if d <= max then all[#all + 1] = { p = n.p, d = d } end
    end
  end
  table.sort(all, function(a, b) return a.d < b.d end)
  for _, a in ipairs(all) do
    local free = #out < count
    for _, o in ipairs(out) do if free and dist3(o, a.p) < 200 then free = false end end
    if free then out[#out + 1] = a.p end
  end
  return out
end

-- The best trip from `here` (feet) to `pos` over the network. Returns the
-- points (the first is you, as "start") and the route it ends on, or nil.
function Routes.trip(here, pos)
  local nodes = network()
  -- Where it can end: at the end of a route that leads to this target, else at
  -- a point right by the target.
  -- Two targets can lie close together (the tower's cube and the button for it),
  -- so of the routes that lead near this one only those that end closest count.
  -- A thing that can be carried off (pos.moves) may not be where its route ends.
  local goals, any = {}, false
  local ends, closest = {}, pos.moves and 120 or 500
  for _, n in ipairs(nodes) do
    local r = n.r
    local d = math.sqrt((r.ex - pos.x) ^ 2 + (r.ey - pos.y) ^ 2)
    if n.k == #r.points and d < closest + 100 and d < 500 and math.abs(r.ez - pos.z) < 600 then
      ends[#ends + 1] = { n.i, d }
      closest = math.min(closest, d)
    end
  end
  for _, e in ipairs(ends) do
    if e[2] <= closest + (pos.moves and 0 or 100) then goals[e[1]], any = 0, true end
  end
  local tail = false
  if not any then
    for _, n in ipairs(nodes) do
      local d = math.sqrt((n.p.x - pos.x) ^ 2 + (n.p.y - pos.y) ^ 2)
      if d < (pos.moves and 180 or 250) and pos.z - n.p.z > -60 and pos.z - n.p.z < 160 then goals[n.i], any, tail = d * 3, true, true end
    end
  end
  if not any then return nil end
  -- Where you can join: the nearest points (2 m of slack, so the first step isn't backwards).
  local near = math.huge
  local function off(n) return math.sqrt((n.p.x - here.x) ^ 2 + (n.p.y - here.y) ^ 2) + math.abs(n.p.z - here.z) * 2 end
  local join, first, via = {}, {}, {}   -- first: how you get to each joining point; via: points on the way there
  -- Never straight onto a standing jump's top ("step"): it's a jump from the point
  -- before it, even where the ground looks walkable (a crack at the foot of a
  -- ledge stops you there). Join at the point before and make the jump. Unless
  -- you're standing on it already.
  for _, n in ipairs(nodes) do
    if not n.hang then local d = off(n) if d <= JOIN and (not n.p.stand or d < 40) then join[#join + 1] = { n, d } end end
  end
  table.sort(join, function(a, b) return a[2] < b[2] end)
  -- Only points you can walk straight to: a point close by can be on another ledge.
  if Routes.reach then
    local ok = {}
    -- First without a jump, then with one.
    for _, hop in ipairs({ false, true }) do
      if ok[1] then break end
      for k, j in ipairs(join) do
        if #ok >= 8 or k > (hop and 12 or 40) or (ok[1] and j[2] > ok[1][2] + 200) then break end
        local how, way = Routes.reach(here, j[1].p, hop)
        if how then ok[#ok + 1] = j first[j[1].i], via[j[1].i] = how, way end
      end
    end
    join = ok
  end
  if not join[1] then return nil end
  -- Points you can walk to first. Dropping to one only when none of those leads
  -- there: standing at the take-off spot of a hop onto a log, a drop to a point
  -- further down the log looked shorter, and led off the edge beside it.
  local walks = {}
  for _, j in ipairs(join) do if first[j[1].i] ~= "drop" then walks[#walks + 1] = j end end
  local sets = #walks > 0 and #walks < #join and { walks, join } or { join }
  -- Standing on a take-off spot (put back there, say): go on from that spot.
  for _, j in ipairs(walks) do
    local n = j[1]
    local nx = n.r.points[n.k + 1]
    if j[2] <= 60 and math.abs(n.p.z - here.z) < 30 and nx and (nx.action ~= "walk" and nx.action ~= "turn") then
      table.insert(sets, 1, { j })
      break
    end
  end
  local cost, from, best
  for _, set in ipairs(sets) do
  if best then break end
  near = set[1][2]
  local open, done = {}, {}
  cost, from = {}, {}
  for _, j in ipairs(set) do
    if j[2] <= near + 200 then
      cost[j[1].i] = j[2] * 2
      open[j[1].i] = true
    end
  end
  local bestCost = math.huge
  while true do
    local cur, cc = nil, math.huge
    for i in pairs(open) do if cost[i] < cc then cur, cc = i, cost[i] end end
    if not cur or cc >= bestCost then break end
    open[cur], done[cur] = nil, true
    if goals[cur] and cc + goals[cur] < bestCost then best, bestCost = cur, cc + goals[cur] end
    for _, e in ipairs(nodes[cur].out) do
      local j, c = e[1].i, cc + e[3]
      if not done[j] and c < (cost[j] or math.huge) then
        cost[j], from[j], open[j] = c, { cur, e }, true
      end
    end
  end
  end
  if not best then return nil end
  local back, i, after, joinAt = {}, best, nil, nil
  while i do
    local f = from[i]
    local n = nodes[i]
    local p, action = n.p, f and f[2][2] or first[i] or "walk"
    -- A spot where you stop and get turned stays one, however you came to it,
    -- as long as you go on along its route.
    if action == "walk" and p.action == "turn" and after and after.r == n.r and after.k == n.k + 1 then action = "turn" end
    -- Dropped onto such a spot: first the drop, then the spot itself.
    local thenturn = action == "drop" and p.action == "turn" and after and after.r == n.r and after.k == n.k + 1 or nil
    back[#back + 1] = { x = p.x, y = p.y, z = p.z, action = action, stand = f and f[2][4] or nil, plumb = f and f[2][5] or nil,
      wall = f and f[2][6] or nil, hop = action == "climb" and p.hop or nil, thenturn = thenturn }
    if not f then joinAt = i end
    after, i = n, f and f[1]
  end
  local out = { { x = here.x, y = here.y, z = here.z, action = "start" } }
  if joinAt and via[joinAt] then for _, v in ipairs(via[joinAt]) do out[#out + 1] = v end end
  for k = #back, 1, -1 do
    out[#out + 1] = back[k]
    if back[k].thenturn then out[#out + 1] = { x = back[k].x, y = back[k].y, z = back[k].z, action = "turn" } end
  end
  if tail then out[#out + 1] = { x = pos.x, y = pos.y, z = out[#out].z, action = "walk" } end
  Routes.mark_hops(out)
  return out, nodes[best].r, tail
end

return Routes
