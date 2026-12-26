-- Scanner: lists what is around you by category, nearest first.
-- Ideas from Brad Renshaw's Darkvision (Pathfinder: WotR) scanner; written fresh for Postmouse.
local World = require("world")
local safe = World.safe

local Scanner = {}
local Speech, Log

-- ---------------------------------------------------------------- naming

-- People's real names come from their own dialogue (the speaker that isn't Postmouse).
local F_SPEAKER = "Speaker_23_8C9613B4427737BEE585B68BA0DA7C74"
local NPC_FALLBACK = {
  BP_NPC_ToadBoss_C = "Boss",
  BP_NPC_Stamp_C = "the stamp collector",
  BP_NPC_Pablo_C = "Pablo",
  BP_NPC_Sasha_C = "Sasha",
  BP_NPC_Tortoise_C = "a tortoise",
  BP_NPC_ToadVarient_C = "a toad",
  BP_NPC_Bagworm_C = "a bagworm",
  BP_NPC_GroundBird_C = "a bird",
  BP_NPC_Mouse_Hubmouse_C = "a mouse",
  BP_NPC_MouseEmployee_C = "a post office mouse",
  BP_Birds_C = "the baby robins",
}

local nameCache = {}

local class_name = World.class_name
local obj_name = World.name

local function speaker_in(arr)
  local found = nil
  safe(function()
    arr:ForEach(function(_, e)
      if found then return end
      local s = e:get()[F_SPEAKER]:ToString()
      if s ~= "" and s ~= "Postmouse" then found = s end
    end)
  end)
  return found
end

local function npc_name(a)
  local key = obj_name(a)
  if nameCache[key] then return nameCache[key] end
  local n = speaker_in(a.CurrentConversationArray) or speaker_in(a.Letter1_ConversationArray)
  if not n then
    n = NPC_FALLBACK[class_name(a)] or class_name(a):gsub("^BP_NPC_", ""):gsub("_C$", ""):gsub("_", " ")
  end
  nameCache[key] = n
  return n
end

-- "BP_SimpleInteract_ControlPanelSwitch_Crane_C" -> "control panel switch, crane"
local OBJECT_NAMES = {
  BP_PushButton_Crane_C = "crane button",
  BP_SimpleInteract_ControlPanelSwitch_Crane_C = "crane control switch",
  BP_Letter_C = "letter",
  BP_SimpleInteract_CrawlThroughHole_C = "hole to crawl through",
  BP_SimpleInteract_CrawlThroughHole_ChangeLevel_C = "pipe to crawl through",
  BP_Generator_C = "generator",
  BP_Crane_C = "crane",
  BP_PickUpAble_MissingButton_C = "loose button",
}
local function object_name(a)
  local c = class_name(a)
  if OBJECT_NAMES[c] then return OBJECT_NAMES[c] end
  local T = package.loaded.tower
  local own = T and T.object_name(a)
  if own then return own end
  -- The bedroom (second letter).
  if c == "BP_SimpleInteract_ControlPanelSwitch_Bedroom_C" then
    local id = safe(function() return a.ID end, nil)
    local on = safe(function() return a.bIsOn end, false) == true
    -- Standing in front of the panel, the game's number 0 is the one furthest right.
    return string.format("control panel switch %s of 5 from the left, %s", type(id) == "number" and tostring(5 - id) or "?",
      on and "on" or "off")
  end
  if c == "BP_PushButton_Bedroom_C" then
    if safe(function() return a.bIsUp end, false) ~= true then return "bed button, down" end
    return safe(function() return a.bHasButton end, false) == true and "bed button, up" or "bed button, up: its cap is missing"
  end
  local n = c:gsub("^BP_", ""):gsub("_C$", ""):gsub("SimpleInteract_", ""):gsub("_", " ")
  n = n:gsub("(%l)(%u)", "%1 %2"):lower()
  return n
end

-- ---------------------------------------------------------------- categories

local function visible(a)
  return safe(function()
    if not a:IsValid() or a.bHidden then return false end
    -- A stamp you've just taken stays on screen until the level loads again,
    -- but without collision: it's gone as far as you're concerned.
    if class_name(a) == "BP_SimpleInteract_Stamp_C" and not a:GetActorEnableCollision() then return false end
    return true
  end, false)
end

local function gather_people()
  local out = {}
  for _, a in ipairs(FindAllOf("BP_NPC_C") or {}) do
    if visible(a) and not class_name(a):find("Cutscene") and not class_name(a):find("SelfTalk") then out[#out + 1] = { actor = a, name = npc_name(a) } end
  end
  return out
end

-- Which stamp it is: the name of the route that ends at it ("the stamp on a
-- birdhouse among red mushrooms"), so you can tell them apart in the list.
local function stamp_name(a)
  return safe(function()
    local l, best, name = World.location(a), 400, "stamp"
    for _, r in pairs(require("routes").list) do
      if r.name:find("^the stamp ") and r.id:sub(1, 5) ~= "from_" and r.id ~= "stamp_collector" then
        local d = math.sqrt((r.ex - l.x) ^ 2 + (r.ey - l.y) ^ 2 + (r.ez - l.z) ^ 2)
        if d < best then best, name = d, r.name end
      end
    end
    return name
  end, "stamp")
end

local function gather_stamps()
  local out = {}
  for _, a in ipairs(FindAllOf("BP_SimpleInteract_Stamp_C") or {}) do
    if visible(a) then out[#out + 1] = { actor = a, name = stamp_name(a) } end
  end
  return out
end

local OBJECT_CLASSES = { "BP_SimpleInteract_C", "BP_PushButton_Crane_C", "BP_Letter_C", "BP_Generator_C", "BP_Crane_C",
  "BP_PushButton_Bedroom_C", "BP_PickUpAble_MissingButton_C",
  "BP_PickUpAble_Box_C", "BP_PushButton_ActivateElevator_C", "BP_PushButton_Clocktower_C" }
local function gather_objects()
  local out, seen = {}, {}
  for _, cls in ipairs(OBJECT_CLASSES) do
    for _, a in ipairs(FindAllOf(cls) or {}) do
      local key = obj_name(a)
      if not seen[key] and visible(a) and class_name(a) ~= "BP_SimpleInteract_Stamp_C" then
        seen[key] = true
        out[#out + 1] = { actor = a, name = object_name(a) }
      end
    end
  end
  return out
end

-- The game's goals in words (its own tags name the step after).
local GOAL_NAMES = {
  BP_Waymarker7 = "the tortoise by the river",
  BP_Waymarker2_2 = "Pablo",
  BP_Waymarker4_2 = "the control panel switch",
  BP_Waymarker13_6 = "the crane's cab",
  BP_Waymarker3 = "the far end of the crane bridge",
  BP_Waymarker9 = "Mert the mouse, by the post office",
  BP_Waymarker11_2 = "the lookout in the treetops",
  BP_Waymarker15_8 = "the pipe into the mansion",
  BP_Waymarker16_2 = "Pablo, at the edge of the dark woods",
  BP_Waymarker17_2 = "the cellar entrance",
}
-- Other levels use the same marker names again.
local LEVEL_GOAL_NAMES = {
  Level2_Rafters_P = { BP_Waymarker_2 = "the hole at the far end of the attic" },
  Level3_Laboratory_P = { BP_Waymarker_2 = "the way deeper into the cellar", BP_Waymarker2 = "the way out" },
}
local function goal_name(a)
  local own = LEVEL_GOAL_NAMES[World.world_name()]
  return own and own[World.name(a)] or not own and GOAL_NAMES[World.name(a)] or nil
end
-- The game's own objective markers; only the active ones point somewhere useful.
local function gather_goals()
  local out = {}
  for _, m in ipairs(World.active_markers()) do
    local a = m.actor
    local tag = safe(function() return a.TagToEnable:ToString() end, "None")
    local label = m.name and ("goal: " .. m.name) or goal_name(a) and ("goal: " .. goal_name(a)) or (tag ~= "None" and tag ~= "") and ("goal: " .. tag:gsub("(%l)(%u)", "%1 %2"):lower()) or "goal"
    out[#out + 1] = { actor = a, name = m.far and "where the letter goes: the robins on top of the clock tower" or label }
  end
  return out
end

local CATEGORIES = {
  { name = "everything", gather = nil },
  { name = "people", gather = gather_people },
  { name = "stamps", gather = gather_stamps },
  { name = "objects", gather = gather_objects },
  { name = "goals", gather = gather_goals },
}
CATEGORIES[1].gather = function()
  local out = {}
  for i = 2, #CATEGORIES do
    for _, e in ipairs(CATEGORIES[i].gather()) do out[#out + 1] = e end
  end
  return out
end

-- ---------------------------------------------------------------- state

local catIndex = 1
local items = {}
local itemIndex = 0
Scanner.selected = nil

local function refresh()
  local p = World.player()
  local here = p and World.location(p)
  if not here then items = {}; return nil end
  local list = CATEGORIES[catIndex].gather()
  for _, e in ipairs(list) do
    e.pos, e.key = World.location(e.actor), obj_name(e.actor)
    e.dist = e.pos and select(1, World.distance(here, e.pos)) or math.huge
  end
  table.sort(list, function(a, b) return a.dist < b.dist end)
  items = list
  return here
end

local function describe(e, here)
  local facing = World.facing_yaw()
  local a = World.alive(e)
  local pos = a and World.location(a) or e.pos
  if not pos then return e.name end
  local _, flat, dz = World.distance(here, pos)
  local parts = { e.name, World.meters(flat) }
  if flat >= 1 then parts[#parts + 1] = World.clock(here, pos, facing) end
  local h = World.height(dz)
  if h then parts[#parts + 1] = h end
  return table.concat(parts, ", ")
end

local function speak_item()
  if #items == 0 then
    Speech.say("No " .. CATEGORIES[catIndex].name .. " nearby.")
    return
  end
  local p = World.player()
  local here = p and World.location(p)
  if not here then return end
  local e = items[itemIndex]
  local first = Scanner.selected == nil
  Scanner.selected = World.remember(e)
  -- The first time, name the category so it's clear there are others.
  local prefix = first and (CATEGORIES[catIndex].name .. ". ") or ""
  Speech.say(prefix .. describe(e, here) .. ". " .. itemIndex .. " of " .. #items)
end

-- Keep the same thing selected after a refresh, if it's still there.
local function reselect()
  if not Scanner.selected then itemIndex = 1; return end
  local want = Scanner.selected.key
  for i, e in ipairs(items) do
    if e.key == want then itemIndex = i; return end
  end
  itemIndex = 1
end

function Scanner.next_item(delta)
  ExecuteInGameThread(function()
    pcall(function()
      if not refresh() then return end
      if #items == 0 then itemIndex = 0; speak_item(); return end
      reselect()
      if Scanner.selected then
        itemIndex = ((itemIndex - 1 + delta) % #items) + 1
      end
      speak_item()
    end)
  end)
end

function Scanner.next_category(delta)
  ExecuteInGameThread(function()
    pcall(function()
      catIndex = ((catIndex - 1 + delta) % #CATEGORIES) + 1
      Scanner.selected = nil
      if not refresh() then Speech.say(CATEGORIES[catIndex].name); return end
      itemIndex = 1
      if #items == 0 then
        Speech.say(CATEGORIES[catIndex].name .. ", none nearby.")
      else
        local p = World.player()
        Scanner.selected = World.remember(items[1])
        Speech.say(CATEGORIES[catIndex].name .. ", " .. #items .. ". " .. describe(items[1], World.location(p)))
      end
    end)
  end)
end

-- Say the selected item again with fresh distance and direction.
function Scanner.repeat_item()
  ExecuteInGameThread(function()
    pcall(function()
      if not Scanner.selected or not visible(World.alive(Scanner.selected)) then
        Speech.say("Nothing selected. Page Down picks the nearest.")
        return
      end
      local here = World.location(World.player())
      if here then Speech.say(describe(Scanner.selected, here)) end
    end)
  end)
end

-- Turn the camera (and so the walking direction) to face the selected item.
function Scanner.face_selected()
  ExecuteInGameThread(function()
    pcall(function()
      local e = Scanner.selected
      local actor = World.alive(e)
      if not actor or not visible(actor) then Speech.say("Nothing selected."); return end
      local here = World.location(World.player())
      local pos = World.location(actor)
      if not here or not pos then return end
      local yaw = World.bearing(here, pos)
      World.set_facing_yaw(yaw)
      local _, flat, dz = World.distance(here, pos)
      local h = World.height(dz)
      Speech.say("Facing " .. e.name .. ", " .. World.meters(flat) .. (h and (", " .. h) or ""))
    end)
  end)
end

-- ---------------------------------------------------------------- turning

function Scanner.turn(delta)
  ExecuteInGameThread(function()
    pcall(function()
      local yaw = World.norm(World.facing_yaw() + delta)
      -- Snap to the nearest 45 degrees so compass names stay exact.
      yaw = math.floor(yaw / 45 + 0.5) * 45
      if World.set_facing_yaw(yaw) then Speech.say(World.compass(yaw)) end
    end)
  end)
end

function Scanner.say_facing()
  ExecuteInGameThread(function()
    pcall(function() Speech.say("Facing " .. World.compass(World.facing_yaw())) end)
  end)
end

-- ---------------------------------------------------------------- where am I

function Scanner.where_am_i()
  ExecuteInGameThread(function()
    pcall(function()
      local here = World.location(World.player())
      if not here then Speech.say("Not in the world right now."); return end
      local near, best = nil, math.huge
      for _, e in ipairs(gather_people()) do
        local pos = World.location(e.actor)
        if pos then
          local d = select(1, World.distance(here, pos))
          if d < best then best, near = d, e end
        end
      end
      local parts = { "Facing " .. World.compass(World.facing_yaw()) }
      if near then
        parts[#parts + 1] = "nearest person " .. near.name .. ", " .. World.meters(best) .. ", " ..
          World.clock(here, World.location(near.actor), World.facing_yaw())
      end
      Speech.say(table.concat(parts, ". "))
    end)
  end)
end

-- ---------------------------------------------------------------- interact prompt

-- The game tracks what E would use right now; say it when it changes.
local lastInteract = nil
local faced = nil   -- the character Postmouse was last turned to face

-- E only starts a conversation when Postmouse's body faces the character
-- (tested 2026-11-18: facing 60 degrees away does nothing), and only works a
-- switch or takes a thing it faces within about 12 degrees (2026-12-20). The
-- body turns only by walking, so once you stop where e would work, turn
-- Postmouse to face it (once per stop, so it never fights your steering).
local function face(p, n, there)
  local v = safe(function() return p:GetVelocity() end, nil)
  -- Every step turns the body, so after each stop it has to be faced again.
  if not v or math.sqrt(v.X * v.X + v.Y * v.Y) > 10 then faced = nil; return end
  if faced == n then return end
  local here = World.location(p)
  if not here or not there then return end
  local yaw = math.deg(math.atan(there.y - here.y, there.x - here.x))
  safe(function() p:K2_SetActorRotation({ Pitch = 0, Yaw = yaw, Roll = 0 }, false) end)
  faced = n
end

-- What e reaches: the game looks along two lines from Postmouse's middle,
-- straight ahead, one 30 degrees down and 97 cm long, one 60 degrees down and
-- 55 cm long. Whether one of them would hit this thing if you faced it.
local RAYS = { { math.tan(math.rad(30)), 97 }, { math.tan(math.rad(60)), 55 } }
-- What e really uses: the game traces along two arrows on Postmouse
-- (LongInteractVector, InteractVector) and takes the first thing they hit.
-- Turn them to face this thing and trace them, so nothing in between and no
-- shape of the thing can fool us. Nil if the arrows can't be read.
local function game_reach(p, a, tx, ty)
  local N = package.loaded.nav or require("nav")
  local pa = World.location(p)
  local cy = safe(function() return p:K2_GetActorRotation().Yaw end, nil)
  if not pa or not cy then return nil end
  local d = math.rad(math.deg(math.atan(ty - pa.y, tx - pa.x)) - cy)
  local c, s = math.cos(d), math.sin(d)
  local name = safe(function() return a:GetFullName() end, nil)
  local read = false
  for _, arrow in ipairs({ "LongInteractVector", "InteractVector" }) do
    local hit = safe(function()
      local v = p[arrow]
      local l, f, len = v:K2_GetComponentLocation(), v:GetForwardVector(), v.ArrowLength
      read = true
      local ox, oy = l.X - pa.x, l.Y - pa.y
      local sx, sy = pa.x + ox * c - oy * s, pa.y + ox * s + oy * c
      local fx, fy = f.X * c - f.Y * s, f.X * s + f.Y * c
      local h = N.trace(p, sx, sy, l.Z, sx + fx * len, sy + fy * len, l.Z + f.Z * len)
      return h and h.Actor:Get():GetFullName() == name
    end, false)
    if hit then return true end
  end
  if not read then return nil end
  return false
end

local function in_reach(here, a)
  local o, e = {}, {}
  if not safe(function() a:GetActorBounds(true, o, e, false); return o.X ~= nil end, false) then return nil end
  local p = World.player()
  local g = p and game_reach(p, a, o.X, o.Y)
  if g ~= nil then return g and { x = o.X, y = o.Y } or nil end
  local d = math.sqrt((o.X - here.x) ^ 2 + (o.Y - here.y) ^ 2)
  local r = math.min(e.X, e.Y)
  for _, ray in ipairs(RAYS) do
    for t = math.max(10, d - r), math.min(ray[2], d + r), 4 do
      local z = here.z + 1 - (t - 10) * ray[1]
      if z >= o.Z - e.Z and z <= o.Z + e.Z then return { x = o.X, y = o.Y } end
    end
  end
  return nil
end

-- The usable thing in reach, if any, and its middle. The nearest one if there
-- are several (the switches on a panel stand side by side).
local things, thingsAt = {}, -10
local function forget()
  things, thingsAt = {}, -10
  items, itemIndex, Scanner.selected = {}, 0, nil
  lastInteract, faced = nil, nil
end
local function thing_in_reach(here)
  if os.clock() - thingsAt > 2 then
    things, thingsAt = {}, os.clock()
    for _, a in ipairs(FindAllOf("BP_SimpleInteract_C") or {}) do things[#things + 1] = a end
    for _, a in ipairs(FindAllOf("BP_PickUpAble_MissingButton_C") or {}) do things[#things + 1] = a end
    for _, a in ipairs(FindAllOf("BP_PickUpAble_Box_C") or {}) do things[#things + 1] = a end
  end
  local best, bestMid, bestD
  for _, a in ipairs(things) do
    if safe(function() return a:IsValid() end, false) then
      local l = World.location(a)
      if l and math.abs(l.x - here.x) < 300 and math.abs(l.y - here.y) < 300 and visible(a) then
        local mid = in_reach(here, a)
        if mid then
          local d = (mid.x - here.x) ^ 2 + (mid.y - here.y) ^ 2
          if not best or d < bestD then best, bestMid, bestD = a, mid, d end
        end
      end
    end
  end
  return best, bestMid
end

-- The thing you'd use at a place (within 2 m of it), for the guide's last steps.
function Scanner.thing_near(pt)
  local B = package.loaded.puzzle
  local spot, key, want = B.near_step(pt)
  if spot then return spot, key, want end
  for _, a in ipairs(FindAllOf("BP_SimpleInteract_C") or {}) do
    local l = visible(a) and World.location(a)
    if l and math.abs(l.z - pt.z) < 250 and (l.x - pt.x) ^ 2 + (l.y - pt.y) ^ 2 < 200 * 200 then return l end
  end
end
-- Whether Postmouse asks himself something near this place ("Crawl into the
-- unknown?" at the mansion's pipe): that starts by itself, before e is any use.
function Scanner.asks_near(pt)
  for _, n in ipairs(FindAllOf("BP_NPC_C") or {}) do
    if class_name(n) == "BP_SelfTalk_C" and visible(n) then
      local l = World.location(n)
      if l and math.abs(l.z - pt.z) < 250 and (l.x - pt.x) ^ 2 + (l.y - pt.y) ^ 2 < 350 * 350 then return true end
    end
  end
  return false
end
-- Whether e would do something right now (with the thing of that name).
function Scanner.offered(want) return lastInteract ~= nil and (want == nil or want == lastInteract) end
-- When that was last looked at (it's every 200 ms, so it can be out of date for someone who has just moved).
local polledAt = -1e9
function Scanner.polled_at() return polledAt end

-- The character you're talking to or could talk to here: what they look like, or nil.
function Scanner.character_picture()
  local p = World.player()
  local here = p and World.location(p)
  if not here then return nil end
  for _, n in ipairs(FindAllOf("BP_NPC_C") or {}) do
    local text = safe(function() return n:IsValid() end, false) and require("pictures").CHARACTERS[class_name(n)]
    local l = text and visible(n) and World.location(n)
    if l and math.abs(l.x - here.x) < 1500 and math.abs(l.y - here.y) < 1500
        and safe(function() return n.ConversationBounds:IsOverlappingActor(p) end, false) then return text end
  end
end

-- With the loose button or a cube in his hands e only puts it down. By its
-- place that's what you want, and it has to be in front of him.
local function carrying_thing(p, here)
  local B = package.loaded.puzzle
  local what = B.carrying()
  if what ~= "button" and what ~= "cube" then return false end
  local l, key = B.near_step({ x = here.x, y = here.y, z = here.z - 57 })
  local d = l and math.sqrt((l.x - here.x) ^ 2 + (l.y - here.y) ^ 2)
  local text, from = B.place()
  if key == "carry" and d < from then
    if d > 15 then face(p, "place", l) end
    if lastInteract ~= "place" then Speech.say(text) end
    lastInteract = "place"
  else
    faced, lastInteract = nil, nil
  end
  return true
end

local met = {}   -- characters described already, by class
local function poll_interact()
  local p = World.player()
  if not p then lastInteract = nil; return end
  local here = World.location(p)
  local talking = safe(function() return p.bIsTalking end, false)
  if here and carrying_thing(p, here) then return end
  local o = safe(function() local x = p.Interact_Object; return (x and x:IsValid()) and x or nil end, nil)
  -- The game keeps the last thing you used, not what e would use now.
  if o and class_name(o):find("SimpleInteract", 1, true) then o = nil end
  if not o and here and not talking then
    local mid
    o, mid = thing_in_reach(here)
    if o then face(p, o, mid) end
  end
  -- Characters are separate: E talks to someone when you stand inside their
  -- conversation zone (ConversationBounds, a sphere in front of their face),
  -- and the game only checks when E is pressed, so check the zone ourselves.
  if not o and not talking then
    for _, n in ipairs(FindAllOf("BP_NPC_C") or {}) do
      local l = here and World.location(n)
      -- Cutscene stand-ins have conversation zones too; skip them.
      local cutscene = class_name(n):find("Cutscene") ~= nil
      -- So do places where Postmouse talks to himself; those start on their own.
      if class_name(n):find("SelfTalk") and class_name(n) ~= "BP_SelfTalk_EndOfLetter1_C" then cutscene = true end
      if l and not cutscene and math.abs(l.x - here.x) < 1500 and math.abs(l.y - here.y) < 1500 then
        if safe(function() return n.ConversationBounds:IsOverlappingActor(p) end, false) then o = n; face(p, n, l); break end
      end
    end
  end
  if not o then faced = nil end
  local key = o and obj_name(o) or nil
  if key == lastInteract then return end
  lastInteract = key
  if not o then return end
  local name
  if class_name(o) == "BP_SelfTalk_EndOfLetter1_C" then
    -- The far end of the crane bridge: Postmouse asks whether to end the first letter.
    name = "head back to the post office"
  elseif safe(function() return o:IsA(StaticFindObject("/Game/PostMouse/Blueprints/NPC/BP_NPC.BP_NPC_C")) end, false) then
    name = "talk to " .. npc_name(o)
    -- Automatic descriptions: what they look like, the first time you meet them.
    local S, c = package.loaded.settings, class_name(o)
    local look = require("pictures").CHARACTERS[c]
    if look and not met[c] and (S and S.get("describe") or 1) == 1 then met[c] = true; name = name .. ". " .. look end
  elseif class_name(o) == "BP_SimpleInteract_Stamp_C" then
    name = "take the stamp"
  elseif class_name(o) == "BP_PickUpAble_MissingButton_C" then
    name = "pick up the loose button"
  elseif class_name(o) == "BP_PickUpAble_Box_C" then
    name = "pick up the " .. object_name(o)
  else
    name = object_name(o)
  end
  Speech.say("e: " .. name)
end

-- Taking a stamp: the game shows it only on screen, so say it, with how many you have.
local stampsHere = {}
local countBefore = nil
local function stamps_taken()
  return safe(function()
    -- The album the game is using now: with every stamp it saves and loads a
    -- new copy, and the old ones can still be around for a while.
    local a, n = FindFirstOf("BP_GameInstance_C").StampSaveData.ObtainedStamps, 0
    for i = 1, #a do
      local v = a[i]
      if type(v) == "userdata" then v = v:get() end
      if v == true then n = n + 1 end
    end
    return n
  end, nil)
end
local function poll_stamps()
  local seen, taken = {}, false
  for _, a in ipairs(FindAllOf("BP_SimpleInteract_Stamp_C") or {}) do
    local key = safe(function() return a:GetFullName() end, nil)
    if key then
      local on = safe(function() return a:GetActorEnableCollision() end, false)
      seen[key] = on
      if stampsHere[key] == true and not on then taken = true end
    end
  end
  stampsHere = seen
  if not taken then countBefore = stamps_taken() or countBefore return end
  -- The game files some stamps under the same album slot (the rafters' two,
  -- the woods' first and the lab's share one): taking the second fills nothing new.
  -- Read the album a moment later, once the game has surely written it.
  local before = countBefore
  LoopAsync(400, function()
    ExecuteInGameThread(function()
      local n = stamps_taken()
      countBefore = n or countBefore
      if n and before and n == before and n > 0 then
        Speech.say("Stamp taken, but your album already had this one: it shares a place in the album with another stamp. Still " .. n .. " of 12.")
      else
        Speech.say("Stamp taken." .. (n and n > 0 and (" You have " .. n .. " of 12.") or ""))
      end
    end)
    return true
  end)
end

function Scanner.start(speech, log)
  Speech, Log = speech, log
  require("sched").on_level(function() forget() stampsHere = {} end)
  LoopAsync(200, function()
    ExecuteInGameThread(function() pcall(poll_interact) polledAt = require("sched").now_ms() end)
    return false
  end)
  LoopAsync(500, function()
    ExecuteInGameThread(function() pcall(poll_stamps) end)
    return false
  end)
  LoopAsync(100, function()
    ExecuteInGameThread(function() pcall(World.watch_camera) end)
    return false
  end)
end

return Scanner
