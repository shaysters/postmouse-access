-- Runs all of the mod's Lua on the game thread.
--
-- In UE4SS 3.0.1, LoopAsync callbacks run on a separate thread, key binds on
-- another, and ExecuteInGameThread callbacks queued from game-thread code
-- sometimes run on a non-game thread too. The Lua state isn't thread-safe:
-- two threads in it at once corrupted it and crashed the game (2026-11-18 dump:
-- access violation in LuaMadeSimple::process_lua_function).
--
-- So the heartbeat is a hook on Blueprint widget Tick events (the pause menu,
-- which holds every menu, and the HUD), which the game calls on its own thread
-- every frame. LoopAsync, ExecuteInGameThread and RegisterKeyBind are replaced
-- so their callbacks run from that heartbeat. While no widget ticks (loading
-- screens), a small 250 ms watchdog queues the heartbeat with the real
-- ExecuteInGameThread from the async thread, which always lands on the game
-- thread (tested 2026-11-18).
local Sched = {}

local realLoop, realExec, realKey, realNotify = LoopAsync, ExecuteInGameThread, RegisterKeyBind, NotifyOnNewObject
local Log = function(m) print("[PostmouseAccess] " .. tostring(m) .. "\n") end

local clockMs = 0          -- game-thread time, from the frames' delta times
local tasks = {}           -- loops: { due, ms, fn }
local queue = {}           -- one-shot callbacks (ExecuteInGameThread, key presses)
local inTick = false
local stale = 0            -- watchdog rounds since the last heartbeat
local leader, since = nil, {}
local hooked = {}          -- widget class path -> true
local lastScan = -1e9

Sched.probe = nil          -- dev: called every heartbeat (thread checks)

function Sched.now_ms() return clockMs end

-- When another level is loaded, everything in the old one is gone, and even
-- asking such an object whether it's still valid can crash the game: its memory
-- may not be there any more (crash report of 2026-12-21, UE4SS.dll+0x4BAAAF). So
-- before anything else runs in a new level, whoever remembers objects forgets them.
local forget, levelNow = {}, nil
function Sched.on_level(fn) forget[#forget + 1] = fn end
local function live(o) return o ~= nil and o:IsValid() end
-- The loaded level: two addresses, 0 when there is none, nil when it can't be told.
local function level_id(widget)
  local ok, a, b = pcall(function()
    local w = widget and widget:get() or FindFirstOf("BP_PC_C")
    if not live(w) then return 0, 0 end
    local world = w:GetWorld()
    if not live(world) then
      if widget then return nil end
      return 0, 0
    end
    local level = world.PersistentLevel
    return world:GetAddress(), live(level) and level:GetAddress() or 0
  end)
  if ok and a then return a, b end
end
local forget_found   -- see "finding things" below
local function watch_level(widget)
  local a, b = level_id(widget)
  -- Another level, or none that can be told: nothing found in the last one counts.
  if not a or not levelNow or levelNow[1] ~= a or levelNow[2] ~= b then forget_found() end
  if not a or (levelNow and levelNow[1] == a and levelNow[2] == b) then return end
  local first = levelNow == nil
  levelNow = { a, b }
  if first then return end
  Log("another level: forgetting the old one's objects")
  for _, fn in ipairs(forget) do
    local ok, err = pcall(fn)
    if not ok then Log("forget error: " .. tostring(err)) end
  end
end

local function run_queue()
  if #queue == 0 then return end
  local q = queue
  queue = {}
  for _, f in ipairs(q) do
    local ok, err = pcall(f)
    if not ok then Log("callback error: " .. tostring(err)) end
  end
end

local function run_loops()
  local i = 1
  while i <= #tasks do
    local t = tasks[i]
    local stop = false
    if clockMs >= t.due then
      t.due = clockMs + t.ms
      local ok, r = pcall(t.fn)
      if not ok then
        t.errors = (t.errors or 0) + 1
        if t.errors <= 3 then Log("loop error: " .. tostring(r)) end
      elseif r == true then
        stop = true
      end
    end
    if stop then table.remove(tasks, i) else i = i + 1 end
  end
end

-- Hook the Tick of widget classes that have one (checked every few seconds,
-- since widgets load later than the mod).
local function scan_widgets()
  if clockMs - lastScan < 3000 then return end
  lastScan = clockMs
  for _, name in ipairs({ "WBP_PauseMenu_C", "WBP_HUD_C" }) do
    pcall(function()
      local w = FindFirstOf(name)
      if not w or not w:IsValid() then return end
      local cls = w:GetClass()
      if not cls or not cls:IsValid() then return end
      local path = cls:GetFullName():match("%s(.+)$")
      if not path or hooked[path] then return end
      local ok, err = pcall(RegisterHook, path .. ":Tick", function(self, _, dt)
        local ms = 16
        pcall(function() ms = dt:get() * 1000 end)
        Sched.beat(path, ms, self)
      end)
      if ok then
        hooked[path] = true
        Log("heartbeat on " .. path)
      else
        Log("heartbeat hook failed on " .. path .. ": " .. tostring(err))
      end
    end)
  end
end

-- ---------------------------------------------------------------- finding things
--
-- FindFirstOf and FindAllOf go through every object in the game, some 2 to 7 ms
-- each time. The mod's checks did that 150 times a second, half of it only to
-- find the player, and took up to 80% of the game's time (measured 2026-12-24:
-- 12 frames a second instead of 65). So, only inside a heartbeat (anywhere else
-- they work as before):
--   * the player's controller comes from the widget whose Tick this is: no search,
--     and never out of date;
--   * the same search twice in one heartbeat is done once;
--   * that there is none of a thing is believed for a moment;
--   * what was found is remembered by name for a moment, and looked up by that name
--     (0.02 ms). The object itself is never kept from one heartbeat to the next: the
--     game may throw it away, and then even asking whether it's still valid can crash.
--     A name that's gone just isn't found, and then it searches again.
local realFirst, realAll = FindFirstOf, FindAllOf
local NONE = {}
local memo, none, known = {}, {}, {}
local beatWidget = nil
-- How long a list (or that there's none) is believed: a new thing is noticed that much later.
local function believe_ms(cls)
  if cls == "WBP_HUD_C" then return 1000 end   -- there's one, and it stays
  if cls == "BP_CatChase_C" or not cls:find("^BP_") then return 250 end
  return 1000
end
forget_found = function() memo, none, known = {}, {}, {} end

-- The controller of the player this widget belongs to, or nil.
local function owner(cls)
  local ok, pc = pcall(function()
    local c = beatWidget:get():GetOwningPlayer()
    if not live(c) then return nil end
    if cls ~= "PlayerController" and c:GetClass():GetFName():ToString() ~= cls then return nil end
    return c
  end)
  return ok and pc or nil
end

-- The things' names, or nil when one can't be told.
local function paths_of(list)
  local out = {}
  for i, o in ipairs(list) do
    local ok, p = pcall(function() return live(o) and o:GetFullName():match("%s(.+)$") or nil end)
    if not ok or not p then return nil end
    out[i] = require("keep").name(p)
  end
  return out
end
-- The things of those names, or nil when one of them is gone.
local function by_name(paths)
  local out = {}
  for i, p in ipairs(paths) do
    local ok, o = pcall(StaticFindObject, p)
    if not ok or not live(o) then return nil end
    out[i] = o
  end
  return out
end

-- Looks for key in what's known; otherwise search() for it and remember that.
local function find(key, cls, search)
  local m = memo[key]
  if m then return m end
  local k = known[key]
  if k and k.till > clockMs then m = by_name(k.paths) end
  if not m then
    known[key] = nil
    if (none[key] or -1) > clockMs then return NONE end
    m = search()
    if #m == 0 then m = NONE none[key] = clockMs + believe_ms(cls)
    elseif #m <= 60 then
      local paths = paths_of(m)
      if paths then known[key] = { paths = paths, till = clockMs + believe_ms(cls) } end
    end
  end
  memo[key] = m
  return m
end

local function first(cls)
  if not inTick or type(cls) ~= "string" then return realFirst(cls) end
  local key = "1" .. cls
  if not memo[key] and beatWidget and (cls == "BP_PC_C" or cls == "PlayerController") then
    local pc = owner(cls)
    if pc then memo[key] = { pc } end
  end
  return find(key, cls, function() local r = realFirst(cls) return live(r) and { r } or {} end)[1]
end

local function all(cls)
  if not inTick or type(cls) ~= "string" then return realAll(cls) end
  local m = find("*" .. cls, cls, function() return realAll(cls) or {} end)
  if m == NONE then return nil end
  -- A list of its own: callers may add to it.
  local c = {}
  for i, o in ipairs(m) do c[i] = o end
  return c
end

-- One heartbeat. Several widgets can tick in one frame; only the leader (the
-- last source that kept ticking) advances the clock, so loops keep real time.
function Sched.beat(source, ms, widget)
  if inTick then return end
  stale = 0
  if ms > 250 then ms = 250 end
  if leader ~= source then
    since[source] = (since[source] or 0) + ms
    if leader and since[source] < 150 then return end
    leader = source
  end
  for k in pairs(since) do since[k] = 0 end
  inTick = true
  clockMs = clockMs + ms
  memo, beatWidget = {}, widget
  watch_level(widget)
  if Sched.probe then pcall(Sched.probe) end
  run_queue()
  run_loops()
  scan_widgets()
  inTick, memo, beatWidget = false, {}, nil
end

-- Replacements for the UE4SS globals.
function Sched.loop(ms, fn)
  tasks[#tasks + 1] = { due = clockMs + ms, ms = ms, fn = fn }
end

function Sched.later(fn)
  queue[#queue + 1] = fn
end

local function key_bind(key, a, b)
  if b then
    return realKey(key, a, function() queue[#queue + 1] = b end)
  end
  return realKey(key, function() queue[#queue + 1] = a end)
end

local function notify(cls, fn)
  return realNotify(cls, function(obj) queue[#queue + 1] = function() fn(obj) end end)
end

-- Startup only: run fn once after ms on the async thread, without waiting for
-- the heartbeat (no widget ticks during the startup movie). Only for code that
-- doesn't touch the game, such as speech, while no other mod Lua is running.
function Sched.early(ms, fn)
  realLoop(ms, function() pcall(fn); return true end)
end

function Sched.install()
  LoopAsync = Sched.loop
  ExecuteInGameThread = Sched.later
  RegisterKeyBind = key_bind
  FindFirstOf, FindAllOf = first, all
  if realNotify then NotifyOnNewObject = notify end
  -- Watchdog: only does anything when no widget has ticked for 0.5 s.
  realLoop(250, function()
    stale = stale + 1
    if stale >= 2 then
      realExec(function() Sched.beat("watchdog", 250) end)
    end
    return false
  end)
end

return Sched
