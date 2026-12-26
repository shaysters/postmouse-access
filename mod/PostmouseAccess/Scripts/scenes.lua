-- Cutscene descriptions. When one of the game's cutscenes (a LevelSequence)
-- starts, says what happens on screen, beat by beat, as set in the mod's
-- settings ("Descriptions": automatic, on a key press, or off). l (R3 on a
-- controller) says the scene so far again, or for the first time when they're
-- on a key press. Written from frames of each cutscene, not from guesses.
local World = require("world")
local Sched = require("sched")
local safe = World.safe

local Scenes = {}
local Speech, Log

-- Sequence name -> beats { at = seconds from its start, text }.
Scenes.LINES = {
  Cinematic_Level1_Intro = {
    { at = 0, text = "At the post office counter, the boss, a big toad in a red cap, dark jacket and tie, reads a letter. Postmouse waits at the end of the counter." },
    { at = 2, text = "The toad leaps high into the air and lands back behind the counter." },
    { at = 3.6, text = "He leans over to Postmouse and waves a letter at him." },
  },
  Cinematic_Level2_Intro = {
    { at = 0, text = "The boss, a big toad in a red cap and a dark jacket, leans on the post office counter." },
  },
  Cinematic_Level3_Intro = {
    { at = 0, text = "The post office counter, with its rack of letters." },
  },
  Cinematic_Level2_BedroomOutOfPipe = {
    { at = 0, text = "The pipe comes out high on the bedroom wall, above a tall wooden wardrobe." },
    { at = 3, text = "The view moves down over a big old bed, with a stained flowery blanket and a brass frame." },
    { at = 4.8, text = "By a little round table beside the bed, a yellow cable runs across the floor to a box with a round button." },
    { at = 7.8, text = "Then past a chest of drawers and open shelves of books, to a table top grown over with moss and stones, a broken pot lying on it." },
  },
  Cinematic_Level2_ClockTowerIntro = {
    { at = 0, text = "The view sweeps past the clock tower's rusty gears and pipes." },
    { at = 2.4, text = "It looks down on the elevator: a platform hanging on chains, with a control panel of red and green lights and a gear-shaped button." },
    { at = 5.4, text = "Then down the sunlit shaft to the bottom floor, all ivy and broken planks, where a yellow cable runs across the floor to a round button." },
    { at = 9.0, text = "Back to Postmouse, on the big gear." },
  },
  Cinematic_Level2_RaftersWall = {
    { at = 0, text = "The view climbs a tall wall of pale stones that stick out like rough steps, up into the warm-lit rafters." },
    { at = 3.6, text = "Ferns and moss grow on the ledges, and orange mushrooms on some of them." },
    { at = 7.8, text = "Then it comes back down to the foot of the wall." },
  },
  Cinematic_Level3_LaboratoryIntro = {
    { at = 0, text = "Darkness: stone arches in a dim cellar, a large dark shape beyond them." },
    { at = 2.4, text = "The view comes down to Postmouse, standing in a curved stone channel." },
  },
  Cinematic_Level3_ChaseStart = {
    { at = 0, text = "Postmouse walks into a dark cellar full of barrels, across a pale stone floor." },
    { at = 4.2, text = "Two glowing yellow eyes appear in the dark behind the barrels." },
    { at = 8.4, text = "Postmouse stops by some big white feathers on the floor. The eyes come closer." },
    { at = 11.4, text = "A cat climbs onto the barrel behind him and looms over him." },
    { at = 14.4, text = "Postmouse turns and looks up at it. Run!" },
  },
  Cinematic_KillCam = {
    { at = 0, text = "The cat has caught Postmouse." },
  },
  Cinematic_EndCinematic = {
    { at = 0, text = "Postmouse runs out from behind a crate in the dark cellar, and trips onto the stone floor." },
    { at = 5, text = "Lying there, he looks at the letter in his hands, then up, frightened." },
    { at = 10, text = "From above: a big shadow creeps across the floor toward him." },
    { at = 17, text = "The cat's face in the dark, with glowing yellow eyes and an earring." },
    { at = 22, text = "Postmouse stands, holds up the letter and reads it out to her as she steps closer." },
    { at = 30, text = "The cat lowers herself and lies down to listen." },
    { at = 54, text = "Her eyes go soft and wide." },
    { at = 58, text = "Postmouse holds the letter up to her." },
    { at = 62, text = "The cat sits up tall. Postmouse lays the letter on the floor in front of her." },
    { at = 70, text = "He walks away, and the letter stays on the floor by her paws." },
    { at = 74, text = "Postmouse walks out into the light, smiling." },
  },
  -- The credits are pictures (Textures/HUD/Credits); their text, page by page, as the pages show.
  Cinematic_CreditsSequence = {
    { at = 0, text = "Postmouse steps out through a bright doorway." },
    { at = 4.5, text = "The title, Postmouse, over Postmouse running through the woods, past pebbles, sticks and ferns. The credits roll beside him. "
      .. "Director, technical artist, programmer, rigger: Olivia Hjorth Axelsen. Art director, concept artist: McKinzy Mason. "
      .. "Technical director, CG artist: Asim Cizmic. Pipeline supervisor, CG artist: Julia Forsman. Animation lead: Andrej Rapos. "
      .. "Production manager, technical animator, character animator: Katarina Ankjær Helstrup." },
    { at = 10.5, text = "Environment artist: Rasmus Thomsen. Technical artist, game designer: Frederik Michaelsen. CG artists: Anne Schulin, Anne Sofie Myllerup. "
      .. "Character designer, UI designer, CG artist: Jonathan Max Moltke. Story consultant: Hannibal Sachse. "
      .. "Environment artist, concept artist, level designer: Troels Schepeler. Pre-production manager: Elena Tritean." },
    { at = 15, text = "Character animators: Inês Rodrigues, Martin J. Hansen. CG artist: Kristina Maria Skaú Jepsen. Concept artist: Viðar Thanh Du Karlsson. "
      .. "Composer: Carl Lindegaard. Sound designers: Simon Ulsøe Dyrn, Simon Kærslund." },
    { at = 16.5, text = "The old tortoise sits in front of his house in the evening sun." },
    { at = 21, text = "Production supervisors: Martin Holm Agersnap-Grevy and Kristina Sletting. Presskit and marketing: Rasmus Folsø Jensen. "
      .. "Animation supervisor: Philip Piaget. Visual design and art direction supervisor: DJ Cleland-Hura. Technical support: Svend Ghani Norby and team. "
      .. "Rigging consultant: Lasse Steinbeck. Level design consultant: Sebastian Trelles. Unreal Engine consultant: Samat Algozhin. "
      .. "Story consultants: Luis Cook and Uri Kranot. Technical animation and pipeline consultant: Mikkel Brøns-Frandsen." },
    { at = 25.5, text = "A toad sits in the reeds at dusk, a firefly glowing nearby. Special thanks to Kasper Kruse, Lotte Kronborg, the staff of The Animation Workshop, "
      .. "the lovely students of ANIM19, all the playtesters, Nicolaj Kristiansen, Hannibal Glaser, Jesper Aagaard Jensen, Storm Søndergaard, Roberto Costas, "
      .. "Sille Colbjørn Nielsen, Mikkel Rasmussen and Oskar Lemke. The courtyard fountain is a derivative of Plant Fountain by Phil Devine, used under CC BY." },
    { at = 30, text = "Two mice chat by red mushrooms while another lies back on the ground." },
    { at = 34.5, text = "Postmouse stands outside the post office at sunset." },
    { at = 36, text = "Thanks for playing." },
  },
}

local cur = nil          -- { addr (the sequence actor's address, never the object), name, t0, said, ended }
local wasPlaying = false
local ticks = 0

local function mode()
  local S = package.loaded.settings
  return S and S.get("describe") or 1
end

local function playing()
  for _, a in ipairs(FindAllOf("LevelSequenceActor") or {}) do
    if safe(function()
      if not a:IsValid() then return false end
      local sp = a.SequencePlayer
      return sp ~= nil and sp:IsValid() and sp:IsPlaying()
    end, false) then return a end
  end
  return nil
end

local function seq_name(a)
  return safe(function()
    local s = a:GetSequence()
    if s and s:IsValid() then return s:GetFName():ToString() end
    return nil
  end, nil) or safe(function()
    local s = a.SequencePlayer:GetSequence()
    if s and s:IsValid() then return s:GetFName():ToString() end
    return nil
  end, nil) or "?"
end

local function in_cutscene()
  local p = World.player()
  if not p then return true end   -- the ending and the credits have no Postmouse to steer
  return safe(function() return p.bIsInCutscene == true end, false)
end

-- Subtitles (the ending's lines are only on screen, in WBP_Subtitles): read each new one, like dialogue,
-- whatever the descriptions setting.
local lastSub = ""
local function subtitles()
  for _, w in ipairs(FindAllOf("WBP_Subtitles_C") or {}) do
    local text = safe(function()
      if not w:IsValid() or not w:IsInViewport() then return nil end
      local t = w.SubtitleText
      if not t or not t:IsValid() or not t:IsVisible() then return "" end
      return t:GetText():ToString()
    end, nil)
    if text then
      text = text:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
      if text ~= lastSub then
        lastSub = text
        -- The widget's own placeholder ("Subtitle subtitle subtitle") shows for a moment first.
        if text ~= "" and not text:lower():match("^subtitle[ subtile]*$") then Speech.queue(text) end
      end
      return
    end
  end
  lastSub = ""
end

local function tick()
  ticks = ticks + 1
  subtitles()
  -- Looking for a playing sequence costs a search of every object: only while
  -- the game says it's a cutscene, and once a second otherwise.
  if not in_cutscene() and not wasPlaying and ticks % 4 ~= 0 then return end
  local a = playing()
  if not a then
    if wasPlaying and cur then cur.ended = Sched.now_ms() end
    wasPlaying = false
    return
  end
  local addr = safe(function() return a:GetAddress() end, 0)
  if not wasPlaying or not cur or cur.addr ~= addr then
    local name = seq_name(a)
    cur = { addr = addr, name = name, t0 = Sched.now_ms(), said = 0 }
    Log("cutscene: " .. name)
  end
  wasPlaying = true
  local beats = Scenes.LINES[cur.name]
  if not beats or mode() ~= 1 then return end
  local t = (Sched.now_ms() - cur.t0) / 1000
  while beats[cur.said + 1] and t >= beats[cur.said + 1].at do
    cur.said = cur.said + 1
    Speech.queue(beats[cur.said].text)
  end
end

-- The cutscene playing now, or the one that ended in the last 10 seconds: all
-- of it said so far (on a key press: all of it up to now). False when there's
-- none, or descriptions are off.
function Scenes.describe()
  if mode() == 0 or not cur then return false end
  if cur.ended and Sched.now_ms() - cur.ended > 10000 then return false end
  local beats = Scenes.LINES[cur.name]
  if not beats then return false end
  local t = ((cur.ended or Sched.now_ms()) - cur.t0) / 1000
  local out = {}
  for _, b in ipairs(beats) do
    if b.at <= t then out[#out + 1] = b.text end
  end
  if not out[1] then out[1] = beats[1].text end
  if mode() == 2 then cur.said = #out end
  Speech.say(table.concat(out, " "))
  return true
end

-- Whether a described cutscene is on now (for the key help).
function Scenes.current()
  return cur and not cur.ended and Scenes.LINES[cur.name] and cur.name or nil
end

function Scenes.start(speech, log)
  Speech, Log = speech, log or function() end
  -- Another level: the old one's sequences are gone; don't keep or compare them.
  Sched.on_level(function() cur, wasPlaying, lastSub = nil, false, "" end)
  Sched.loop(250, function() safe(tick) return false end)
end

return Scenes
