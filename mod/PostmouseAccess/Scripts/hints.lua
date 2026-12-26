-- Hints: the i key says what to do next for the current story step. Press it
-- again within 30 seconds for the next, more detailed hint; after the last
-- one it starts over. The step comes from the game's state (which goal
-- marker is active, who you've talked to), so hints follow your progress.
-- Hints are the mod's own words, written from playing the game.
local World = require("world")
local Hints = {}
local Speech
local safe = World.safe

local function active_marker()
  local m = World.active_markers()[1]
  return m and World.name(m.actor)
end

-- Steps in story order. Each matches story stages (the game's EQuestStage,
-- from the save) or, as a fallback, the active goal marker. Hints go from
-- least detail to most; a hint can be a function for live details.
local function crane_now()
  local C = package.loaded.crane
  local d = C and C.degrees_to_bridge and C.degrees_to_bridge()
  if not d then return "" end
  return " Right now the crane is " .. d .. " degrees from the bridge position."
end

-- The stamp you can miss for good, while it still can be taken.
local function stamp_now()
  local M = package.loaded.missable
  return M and M.hint and M.hint() or ""
end

local STEPS = {
  {
    id = "find_tortoise",
    stages = { TaskGotten = true, SpeakToTortoise = true },
    check = function(m) return m == "BP_Waymarker7" end,
    hints = {
      "Your letter is for a tortoise who lives by the river. The way there starts west of the post office, over rocks and mushroom caps, then goes down to the river. Press ] until you hear goals, then press g, and the guide leads you there.",
      "The guide's route ends on a rock in front of the tortoise's face. When you're there, the mod says e: talk to Tortoise. Press e to give him the letter.",
      "On the way, you jump onto rocks and mushrooms, and drop off ledges. Listen for the guide's cues, Jump, Drop down and Hold forward and keep jumping, and do just that.",
      "Stamps: one of the stamps in this first area, the one on a birdhouse among red mushrooms, can only be collected before you cross the river on the way back from the crane. Press ] until you hear stamps, and use g to go to each one, then press e to take it.",
    },
  },
  {
    id = "to_pablo",
    stages = { WrongTortoise = true },
    check = function(m) return m == "BP_Waymarker2_2" end,
    hints = {
      "That tortoise was Pablo's cousin. The real Pablo lives upstream, by the Great Crane. His cousin said you can cross the river where it's narrow.",
      "Press ] until you hear goals, then g. If the guide says you can't walk all the way yet, it takes you as close as it can; listen for what's around you there with Page Down.",
    },
  },
  {
    id = "power_crane",
    stages = { RescuePablo = true, GeneratorHint = true },
    check = function(m) return m == "BP_Waymarker4_2" end,
    hints = {
      function() return "Pablo is stuck: the old bridge is gone, and the rumbling of the Great Crane has stopped. The crane needs power. Your goal is the crane's control panel switch, by the crane near a big generator wheel." .. stamp_now() end,
      "Press ] until you hear goals, then g, and the guide leads you to the switch. When you're there the mod says what e does. Press e once to switch the generator on. The mod says Generator on.",
      "The switch turns the generator on and off, so press e only once. If you hear Generator off, press e again.",
    },
  },
  {
    id = "turn_crane",
    stages = { EnabledGenerator = true },
    check = function(m) return m == "BP_Waymarker13_6" end,
    hints = {
      function() return "The generator is running, so the crane has power. Now go up to the crane's cab, about 20 meters up, and turn the crane so that it makes a bridge across the river." .. crane_now() .. stamp_now() end,
      "Press ] until you hear goals, then g, and the guide leads you up to the cab. In the cab are two buttons on the floor, a left one and a right one. Stand on one, and the crane swings while you stay on it.",
      "The mod tells you which button you're on, whether the crane is turning toward the bridge or away from it, and how many degrees are left. If it turns away, step off and stand on the other button. Stay on until you hear The crane is in place.",
    },
  },
  {
    id = "cross_bridge",
    stages = { CraneInPlace = true },
    check = function(m) return m == "BP_Waymarker3" end,
    hints = {
      "The crane now makes a bridge across the river. At its far end, Postmouse asks whether to head back to the post office. That finishes the first letter, so go and tell Pablo the way is clear first.",
      "Press ] until you hear people, pick Pablo, and press g. The way from the crane takes one sprint jump down onto the bridge. When the mod says e: talk to Pablo, press e. After that, press ] until you hear goals, then g, and the guide leads you over the bridge. When Postmouse asks about heading back, the answer starts on No: press right arrow to hear Yes, then e. If you answered no, press e there to hear the question again.",
    },
  },
  {
    id = "back_to_post_office",
    stages = { TaskGotten_02 = true },
    check = function(m) return m == "BP_Waymarker9" end,
    hints = {
      "You've helped Pablo. Your next goal is back at the post office, near where you started the day.",
      "Press ] until you hear goals, then g, and the guide leads you back. Press t to hear your task.",
    },
  },
}

-- Second letter.
STEPS[#STEPS + 1] = {
  id = "to_treetops",
  stages = { ClimbingUnlocked = true },
  check = function(m) return m == "BP_Waymarker11_2" end,
  hints = {
    "Your second letter goes to the mansion. The way there leads through the treetops, south of the river. You can climb now, and the first climb is right outside the post office, because a boulder blocks the old way.",
    "Press ] until you hear goals, then g, and the guide leads you: up a lichen plank and off it with a wall jump, over stepping stones in the river, and up the big tree. When it says Facing the wall, press e to grab on and hold w.",
    "On a wall, w goes up, s goes down, a and d go sideways, and e lets go. The branches are narrow: let the guide turn you, then hold only w. If you fall, press Backspace to go back up.",
  },
}
STEPS[#STEPS + 1] = {
  id = "to_pipe",
  stages = { ClientsAreBirds = true },
  check = function(m) return m == "BP_Waymarker15_8" end,
  hints = {
    "The letter's birds live at the mansion. Go on through the treetops, down to the ground, and up the mansion's wall to a pipe that leads inside.",
    "Press ] until you hear goals, then g. The wall goes up in stretches: climb, move sideways, let go onto a ledge, and jump to the next one. The guide says each move when it's time.",
    "At the pipe, Postmouse asks whether to crawl into the unknown. Answer yes to go into the bedroom.",
  },
}

-- The bedroom, one step of its puzzle after the other (see bed.lua).
local function bed_step(key)
  return function()
    local B = package.loaded.bed
    local now = B.step()
    return now ~= nil and now.key == key
  end
end
STEPS[#STEPS + 1] = {
  id = "bed_buttons", check = bed_step("visit"),
  hints = {
    "You came out of a pipe into a large, old bedroom, and the pipe goes on somewhere up in the ceiling. Look around on the floor first: there's something like the contraption in the crane's cab.",
    "Press ] until you hear goals, then g, and the guide leads you down to the floor, to two buttons by the bed.",
  },
}
STEPS[#STEPS + 1] = {
  id = "bed_power", check = bed_step("power"),
  hints = {
    "The two buttons move the bed, but they have no power. Somewhere in the room is the control panel for it.",
    "The control panel is high up at the other end of the room. Press ] until you hear goals, then g, and the guide leads you up there.",
    "Of its five switches only the fourth from the left gives power to the buttons. Stand in front of it, and press e when the mod says switch 4 of 5. Turning one on turns the others off.",
  },
}
STEPS[#STEPS + 1] = {
  id = "bed_cap", check = bed_step("cap"),
  hints = {
    "There's power now, but the button for up has lost its cap. It must be lying around somewhere.",
    "The loose button is on a shelf across the room. Press ] until you hear goals, then g. When the mod says e: pick up the loose button, press e.",
  },
}
STEPS[#STEPS + 1] = {
  id = "bed_carry", check = bed_step("carry"),
  hints = {
    "Take the loose button back to the bed, where its place is empty. While you carry it you can't jump or climb, and e puts it down.",
    "Press ] until you hear goals, then g. The guide leads you a way without jumps: up a ramp, over the bed, and down to the buttons. When the mod says e: put the button in its place, press e.",
    "If you put it down somewhere else, step towards it until the mod says e: pick up the loose button.",
  },
}
STEPS[#STEPS + 1] = {
  id = "bed_ride", check = bed_step("ride"),
  hints = {
    "The buttons are complete and have power. One moves the bed up, the other one down, as long as you stand on it.",
    "Stand on the up button and stay there until you hear The bed is all the way up. If it goes down, step off and onto the other button.",
  },
}
STEPS[#STEPS + 1] = {
  id = "bed_exit", check = bed_step("exit"),
  hints = {
    "The bed now stands up steeply and reaches the pipe in the ceiling. Its mattress can be climbed.",
    "Press ] until you hear goals, then g. The guide leads you around and up a slanting board onto the foot of the bed, up the mattress, and along its top to the pipe. The jump into the pipe is counted in with beeps.",
    "Stay away from the down button, it lowers the bed again.",
  },
}

-- The rafters.
STEPS[#STEPS + 1] = {
  id = "rafters", check = function() return World.world_name() == "Level2_Rafters_P" end,
  hints = {
    "You're above the mansion's ceilings now, in the rafters. The robins live on top of the clock tower, and the way there leads through the attic to a hole at its far end.",
    "Press ] until you hear goals, then g, and the guide leads you. It starts with a narrow shaft full of ledges: up, back over your head once, and up a wall of lichen at the end. The game shows Postmouse from the side in there, but the mod keeps w forward for you.",
    "After the shaft come long pipes, beams and planks high above the ceiling. Some gaps are counted in with beeps. If you fall, press Backspace to go back to where you last stood safely.",
    "At the hole, Postmouse asks whether to move into the vast unknown. Answer yes to go on to the clock tower.",
  },
}

-- The clock tower, one step after the other (see tower.lua).
local function tower_step(key)
  return function()
    local T = package.loaded.tower
    local now = T.step()
    return now ~= nil and now.key == key
  end
end
STEPS[#STEPS + 1] = {
  id = "tower_cube", check = tower_step("cube"),
  hints = {
    "You're at the bottom of the clock tower, and the robins live at the very top. There's an old elevator, but it has no power. Between here and there lie wooden cubes, and a button on the floor.",
    "The button gives the elevator power while something lies on it. Fetch a cube: press ] until you hear goals, then g. When the mod says e: pick up the wooden cube, press e.",
  },
}
STEPS[#STEPS + 1] = {
  id = "tower_carry", check = tower_step("carry"),
  hints = {
    "The cube is heavy enough to hold the button down. While you carry it you can't jump or climb, and e puts it down.",
    "The button is only a few steps away. Press ] until you hear goals, then g. When the mod says e: put the cube on the button, press e.",
  },
}
STEPS[#STEPS + 1] = {
  id = "tower_lever", check = tower_step("lever"),
  hints = {
    "Now the elevator has power. It stands across the hall, and there are three levers in it. Only the first one works, and it takes you up to floor 1.",
    "Press ] until you hear goals, then g. The guide leads you around and over some pipes into the elevator. When the mod says e: elevator lever 1 of 3, press e and stay where you are until the elevator stops.",
  },
}
STEPS[#STEPS + 1] = {
  id = "tower_stop", check = tower_step("stop"),
  hints = {
    "A cube lies on the big button in the elevator, so all the gear wheels turn. You need them still to climb over them. Take the cube off the button with e, and put it down somewhere else.",
  },
}
STEPS[#STEPS + 1] = {
  id = "tower_nest", check = tower_step("nest"),
  hints = {
    "The robins' nest is at the top of the tower. From the elevator the way leads over the clockwork: gear wheels, planks and pipes, through the clock's face, and up a brick wall to the beams under the roof.",
    "Press ] until you hear goals, then g, and the guide leads you all the way. The wheels stand still as long as nobody stands on the big button in the elevator. Levers 2 and 3 aren't needed.",
    "It's a long way with many jumps and climbs. The guide counts the longer jumps in with beeps, and says Facing the wall when it's time to press e and climb. If you fall, press Backspace to go back to where you last stood safely.",
  },
}

-- Third letter.
STEPS[#STEPS + 1] = {
  id = "night_woods", check = function(m) return m == "BP_Waymarker16_2" end,
  hints = {
    "It's night, and there's one more letter, addressed to Irene. Nobody has told you where she lives, so ask around. Pablo is up too: he sits at the edge of the dark woods, south-east of the river.",
    "Press ] until you hear goals, then g, and the guide leads you to Pablo, onto the stone in front of him. Press e there to talk to him.",
  },
}
STEPS[#STEPS + 1] = {
  id = "cellar_entrance", check = function(m) return m == "BP_Waymarker17_2" end,
  hints = {
    "The letter goes to the mansion's cellar. The way in is a hole in the ground, south of here, past thorny rocks and dead logs.",
    "Press ] until you hear goals, then g. At the hole, press e to crawl in.",
  },
}
STEPS[#STEPS + 1] = {
  id = "cellar", check = function(m) return World.world_name() == "Level3_Laboratory_P" and m == "BP_Waymarker_2" end,
  hints = {
    "You're in the cellar, an old laboratory full of glass and bottles. Go on, deeper into it.",
    "Press ] until you hear goals, then g, and the guide leads you.",
    "Further down a cat will chase you. You hold w and shift, and the mod steers and jumps for you. Press o for the mod's settings: there you choose how fast the cat is.",
  },
}
STEPS[#STEPS + 1] = {
  id = "chase", check = function(m) return World.world_name() == "Level3_Laboratory_P" and m == "BP_Waymarker2" end,
  hints = {
    "A cat is after you. Hold w and shift: the mod steers and jumps for you, and stops you where you have to hide. When you hear climb, press e and keep holding w.",
    "If the cat catches you, press enter on Try again. Only the part you were in starts again.",
    "Is it too fast? Press o, and make the cat slower with the left arrow.",
  },
}

local GENERIC = {
  "Press t to hear your task. Then press ] until you hear goals, and g to be guided to your goal.",
  "Hold left alt for your hearing sense: the mod tells you when your goal is in sight, and how far it is. Press h to ask again.",
  "Talk to anyone nearby: Page Down lists what's around you. When you're close enough to talk to someone or use something, the mod says what e does.",
}

local lastStep, level, lastPress = nil, 0, -1e9

local function by_id(id)
  for _, s in ipairs(STEPS) do if s.id == id then return s end end
end

-- The active goal marker says best what the game shows; the stored stage
-- lags behind it (switching the generator on moves the marker to the crane
-- cab but leaves the stage at RescuePablo). The puzzle flags fill the gaps.
local function current_step()
  local stage = World.quest_stage()
  local m = active_marker()
  local found
  for _, s in ipairs(STEPS) do
    if s.check and safe(function() return s.check(m) end, false) then found = s; break end
  end
  -- During the crane puzzle the flags are ahead of both marker and stage.
  local puzzle = (found and (found.id == "power_crane" or found.id == "turn_crane"))
    or stage == "RescuePablo" or stage == "GeneratorHint" or stage == "EnabledGenerator"
  if puzzle then
    local save = World.save_data()
    if safe(function() return save.bBridgeInPlace end, false) == true then return by_id("cross_bridge") end
    if safe(function() return save.bGeneratorOn end, false) == true then return by_id("turn_crane") end
  end
  if found then return found end
  if stage then
    for _, s in ipairs(STEPS) do
      if s.stages and s.stages[stage] then return s end
    end
  end
  return nil
end

function Hints.say()
  local step = current_step()
  local id = step and step.id or "generic"
  local list = step and step.hints or GENERIC
  local now = require("sched").now_ms()
  if id ~= lastStep or now - lastPress > 30000 then level = 0 end
  lastStep, lastPress = id, now
  level = level % #list + 1
  local more = level < #list and " Press i again for more." or ""
  local text = list[level]
  if type(text) == "function" then text = safe(text, "") or "" end
  Speech.say("Hint " .. level .. " of " .. #list .. ": " .. text .. more)
end

-- For tests: which step the hints think you're on, and the game's stage.
function Hints.step_id()
  local s = current_step()
  return (s and s.id or "generic") .. " (stage " .. tostring(World.quest_stage()) .. ")"
end

function Hints.start(speech)
  Speech = speech
end

return Hints
