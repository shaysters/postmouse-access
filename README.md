# Postmouse Access

Postmouse Access is a mod that makes Postmouse, the free puzzle platformer by Critters Collective, playable with a screen reader. It reads every menu, the dialogue and the stamp collection, and describes the splash screen. A scanner tells you what's around you: people, stamps, objects and your current goal. A guide leads you there with a beacon sound, along routes that know Postmouse's real jumps, drops and climbs. If you'd rather not walk a route yourself, auto-walk does it for you. If your screen reader has a braille display connected, everything the mod reads goes to braille too.

It works with NVDA, JAWS and other Windows screen readers, and falls back to Windows' built-in voices if no screen reader is running. You can play with the keyboard or a controller.

You can play the whole story, from the post office to the ending, and there's a guided route to every stamp. The mod is new, and controller support hasn't been tried with a real controller yet, so if something goes wrong, please say so on the Discord.

- Join the Discord to chat, get help or report problems: <https://discord.gg/KNDXhztGGK>
- Support shaysters on Patreon: <https://patreon.com/ShayMods626>

## Requirements

- Postmouse for Windows, free on Steam: <https://store.steampowered.com/app/2273550/Postmouse/>
- A screen reader such as NVDA or JAWS (optional; without one, the mod uses Windows' built-in speech).

## Installing

1. Close Postmouse if it's running.
2. Download **PostmouseAccessInstaller.exe** from the [latest release](https://github.com/shaysters/postmouse-access/releases/latest).
3. Run it. It finds Postmouse by itself, from Steam, the itch app, Epic, GOG, the Xbox app or another store, and also if you unpacked it in your Downloads, Desktop or Documents folder or in a folder called Games. If it can't, use the Browse button next to the game folder and choose the folder that contains `PostMouse.exe`.
4. Choose **Install**. The installer asks which keyboard you have: **Full keyboard**, or **Small keyboard** if yours has no Page Up and Page Down (see [Small keyboards](#small-keyboards)). It also installs UE4SS, the mod loader the mod needs.
5. Start Postmouse from Steam as usual. You hear "Postmouse Access loaded", with its version, within a few seconds, then a description of the splash screen, then the main menu.

If the installer won't start and mentions `VCRUNTIME140.dll`, install the [Microsoft Visual C++ Redistributable (x64)](https://aka.ms/vs/17/release/vc_redist.x64.exe) and try again.

### Updating and uninstalling

Keep the installer. Run it again to update to the newest version, or to uninstall. Close the game first. When you update, it asks for the keyboard again, with **Keep what you use now** already selected. The mod doesn't tell you when an update is out; news of updates is on the Discord.

### Installing by hand

If you'd rather not use the installer, download **PostmouseAccess.zip** from the same release and extract it into the game folder, the one that contains `PostMouse.exe`, and let it merge folders. On a default Steam install that's:

```
C:\Program Files (x86)\Steam\steamapps\common\Postmouse
```

To uninstall a manual install, delete `PostmouseAccess-README.md` and `PostmouseAccess-CHANGELOG.md` from the game folder, and these from `PostMouse\Binaries\Win64` inside it: `dwmapi.dll`, `UE4SS.dll`, `UE4SS-settings.ini`, `UE4SS.log` and the `Mods` folder.

The mod doesn't change any of the game's own files, and uninstalling it leaves your saves alone. If you already use other UE4SS mods with Postmouse, back up your `Mods\mods.txt` and `UE4SS-settings.ini` first: this mod brings its own.

## Keys

The game's own keys still work: w, a, s and d to move, space to jump, left shift to sprint, left control to walk, e to interact (talk, pick up, grab on to climb), left alt for hearing sense, c to skip a cutscene, and escape or tab for the pause menu. The mod adds these.

| Keyboard | Where | What it does |
|---|---|---|
| Up, or w | Menus | Previous item. |
| Down, or s | Menus | Next item. |
| Left, or a | Menus | The item to the left, where items are side by side, such as Yes and No. |
| Right, or d | Menus | The item to the right. |
| Left | Settings, on a drop-down | Previous value. Choose Apply afterwards. |
| Right | Settings, on a drop-down | Next value. Choose Apply afterwards. |
| Left | Settings, on a slider | Lower the value. |
| Right | Settings, on a slider | Raise the value. |
| Enter, Space or e | Menus | Select. |
| Escape or Backspace | Menus | Go back. |
| e | Dialogue | Next line. |
| r | Menus and dialogue | Repeat the focused item or the current line. |
| Page Down | Playing | Next thing in the scanner, nearest first. |
| Page Up | Playing | Previous thing in the scanner. |
| Ctrl+Page Down | Playing | Next scanner category: everything, people, stamps, objects, goals. |
| Ctrl+Page Up | Playing | Previous scanner category. |
| ] (right bracket) | Playing | Next scanner category, the same as Ctrl+Page Down. |
| [ (left bracket) | Playing | Previous scanner category, the same as Ctrl+Page Up. |
| r | Playing | Say the selected scanner item again, with fresh distance and direction. |
| / (slash) | Playing | Turn to face the selected thing. Movement follows the camera, so hold w to walk towards it. |
| g | Playing | Guide to the selected scanner item, or turn the guide off. |
| Shift+g | Playing | Auto-walk: Postmouse walks to the selected thing by himself. Any walking or turning key stops it. |
| / (slash) | Guide on | Face the next point on the route. |
| r | Guide on | How far the next point is, which way, and what comes after it. |
| Left | Playing | Turn 45 degrees left and say the compass direction. |
| Right | Playing | Turn 45 degrees right and say the compass direction. |
| Down | Playing | Turn round. |
| Up | Playing | Say which way you're facing. |
| z | Playing | Where am I: your facing and the nearest person. |
| t | Playing | Say your current task. |
| h | Playing | Where your current goal is, and whether it's in sight (with hearing sense on). |
| i | Playing | A hint for what to do next. Press it again for more detail. |
| o | Playing | Open or close the mod's settings. |
| l | Anywhere | Describe what's here: the stamp you've opened, the cutscene, the character you can talk to, or the place you're in. |
| Backspace | Playing | Back to the last safe spot, after a fall or when you're stuck. Press it again to go back further. |

### Small keyboards

The only mod keys off the main part of the keyboard, apart from the arrows, are Page Down and Page Up. Without them, use these in the scanner:

- . (period): next thing.
- , (comma): previous thing.
- ] (right bracket): next category.
- [ (left bracket): previous category.

Both sets of keys always work. The choice in the installer, or the setting **Keyboard**, only decides which keys the mod's tips and hints name. The last choice you make counts, wherever you make it.

Notes:

- Directions are clock positions from where you face: 12 is straight ahead, 3 is to your right, 6 is behind you. Heights are said as "3 meters up" or "2 meters down".
- When someone asks you something, the mod reads the question and both answers. Choose with the arrow keys (or a and d), and press e. It always starts on the first answer, so listen before you press e again.
- When something comes into reach, the mod says what e does, for example "e: talk to a tortoise" or "e: take the stamp". When you take a stamp, the mod says "Stamp taken" and how many of the 12 you have. Eleven places in the album are for stamps you find; the twelfth comes from the stamp collector, a bird, once you've found enough of the others. The game files a few stamps under the same place (the two in the rafters, the first one in the woods and the one in the lab share one), so some stamps don't add to the count. If you take a stamp whose place is already filled, the mod tells you so. You can only talk to someone from a small spot in front of their face, and Postmouse has to face them. When you stop on that spot, the mod turns Postmouse towards them, so just press e. The guide's routes to people end on that spot.
- One stamp can be missed for good: the one on a birdhouse among red mushrooms can only be reached in the first letter, before you cross the river on the way back. The mod tells you in time: after your talk with Pablo, at the crane's switch, and at the last plank before the jump across. From each of those places the guide leads you there.
- Hints (i) follow the story: the mod works out which step you're on from the game. The first hint says what to do; more presses add how to do it, then extra tips such as stamps you can only get at that point.
- The crane puzzle: near the crane, you hear "Generator on" or "Generator off" when you use the control panel switch, which crane button you're standing on, whether the crane is turning toward the bridge or away from it with the degrees left, and "The crane is in place" when it makes a bridge.
- Climbing comes later in the story; when the game gives you the ability, you hear "You can climb now". At yellow lichen, mushrooms or vines, face the wall and press e to grab on, hold w to climb up, s to climb down, and a or d to move sideways. e lets go, and space jumps off the wall. Where there's a ledge at the top, Postmouse climbs onto it by himself. Routes only use climbs once you can climb. On a route, the guide stops you on the wall at the height for the next move, and if a or d doesn't move you along the wall, it tells you to climb a little and try again.
- If you can't walk all the way to something yet, for example Pablo across the river before the bridge is built, the guide says so and takes you as close as the ground allows.
- Auto-walk takes the guide's route, jumps, climbs and all, and tells you what's happening: "Jumping", "Climbing up", "Running jump". It leaves the rest to you: talking, picking things up, switches and questions. Any walking key, e, the arrows, Backspace or Shift+g again stops it, and the guide stays on, so you can walk on from there yourself. Opening a menu or a conversation only holds it up until that's over. If Postmouse slips, it tries again, if need be from the last safe spot. In the cat chase it stays off: there, hold shift and w as before.
- The guide's beacon beeps from the direction of the next point. It's lower and duller when the point is behind you, higher when it's above you, and it beeps faster as you get closer. Before you set off, the guide says how long the route is and how many jumps, climbs and drops it has. At each one you hear "Jump", "Drop down" or "Climb". A big jump up gets "Jump: take a step back, then run and jump". On a steep slope you hear "Hold forward and keep jumping"; the beacon then ticks from point to point, and "Stop jumping, walk" tells you you're nearly at the top. If you land short of a jump, you hear "Missed the jump. Take a step back and try again".
- On a narrow stretch such as a log, the guide leads you to an exact spot, stops you there, and turns you to face straight along it. When you hear "Narrow. You're facing straight along it. Hold w, don't turn", just hold w.
- For a wide gap, the guide leads you to a run-up spot, turns you to the gap and counts you in: hold shift and w (or only w, if it says so), then jump on the high beep. You can't fall off by being too late: at the very edge, the mod jumps for you.
- After a jump or a drop on a route, Postmouse stays where he lands until you let go of the walking keys.
- You can't get stuck for good. If you've fallen or can't find your way out of somewhere, press Backspace: it puts you back on the last safe spot where you stood, and the guide goes on from there. If the guide knows no safe way back to the route from where you are, it tells you to press Backspace.
- If you stray from the route, the guide plans a new one from where you are. If you make no progress for 5 seconds, it says "Stuck. Finding another way" and plans around that spot.
- Where there's no map, the guide's beacon points in a straight line, so watch for drops and walls. It says so.
- The cat chase in the third letter works differently, because there's no time to stop and listen. Time stands still until you hold w and shift. From then on the mod turns Postmouse along the way and jumps for you, for as long as you hold both keys. Where you have to hide, it stops him and says so, and then says when to run on. When you hear "Climb", press e and keep holding w. If the cat catches you, press enter on "Try again": you start again at the last part.
- Some routes are prepared ahead and checked; the guide uses one when it ends at your target. Others are worked out live, which takes up to 20 seconds.
- The game's on-screen tips are read in the mod's words, for example "Tip: press space to jump." Your task is read when it changes, and t repeats it.
- If you're stuck below the next point, the guide says "Jump forward here".
- Hearing sense (left alt) is announced on and off. While it's on, you hear when your goal comes into sight, with its distance and direction, and when it goes out of sight. Your first goal after the opening is by the river, east of the post office.
- Settings opens on Camera sensitivity. Each setting says what it does after its value. The game has no descriptions of its own, so these are the mod's.
- The stamps in the stamp collection are spread over the page, so the arrows move to the nearest stamp in that direction. Each stamp says its number, 1 to 12 in reading order, and whether you've found it. A stamp you've found also says the place on its postmark.
- Cutscenes are described as they play: what's on screen, between the lines. The ending's lines are only subtitles on screen, and the mod reads them too. l says the cutscene so far again, for 10 seconds after it ends.
- Opening a stamp you've found describes its picture, then reads the note beside it; the note is only in the picture, so the game can't read it out. l says the description again (R3 on a controller). The descriptions are the mod's own; the game has none.
- Characters are described the first time you can talk to them. l (R3) describes the one in front of you again.
- 44 places are described the first time you stand still in them: the post office, the crane, the bedroom, the nest and so on. l (R3) describes the place you're in again. The guide always comes first: nothing is described while you're lined up for a jump or a climb.
- Show controls, in Settings, reads the game's keys. The game only shows them as a picture.
- Choosing Continue on a save made during the opening scene just shows the main menu again. That's the game, not the mod.

## Controller

Everything works with a controller too: Xbox controllers, and PlayStation controllers through Steam Input. The game itself already plays with one; the mod adds its own actions on the buttons the game leaves free while playing: the d-pad and the left stick button. Hold LT (L2) for the second use of a button. LT on its own only makes Postmouse walk slowly, so holding it while standing changes nothing.

Use the keyboard or the controller, whichever you like. The mod notices which you used last, and its tips, hints and the guide's cues name the keys or the buttons to match: "Push the stick forward and press A" instead of "Hold w and jump". What characters say is never changed.

| Xbox | PlayStation | What it does |
|---|---|---|
| Left stick | Left stick | Walk (the game's own). The guide's "hold w" means pushing the stick forward. |
| A | Cross | Jump; in menus, select (the game's own). |
| X | Square | Interact: talk, pick up, grab on to climb (the game's own). |
| B | Circle | Hearing sense; in menus, back (the game's own). |
| LT or LB | L2 or L1 | Walk slowly (the game's own). |
| RT or RB | R2 or R1 | Sprint (the game's own). In the chase, RT counts like Shift for the running help. |
| D-pad right | D-pad right | Next thing in the scanner. |
| D-pad left | D-pad left | Previous thing in the scanner. |
| LT plus d-pad right | L2 plus d-pad right | Next scanner category. |
| LT plus d-pad left | L2 plus d-pad left | Previous scanner category. |
| D-pad up | D-pad up | Guide to the selected thing, or turn the guide off. |
| LT plus right stick button | L2 plus R3 | Auto-walk on or off. Moving the stick stops it too. |
| LT plus d-pad up | L2 plus d-pad up | Face the selected thing, or with the guide on, its next point. |
| D-pad down | D-pad down | Repeat: the selected thing, or with the guide on, where its next point is. |
| LT plus d-pad down | L2 plus d-pad down | Where am I. |
| Left stick button | L3 | A hint; press again for more. In menus and conversations: repeat. |
| LT plus left stick button | L2 plus L3 | Your task. |
| LT plus B | L2 plus Circle | Where your goal is, and whether it's in sight. |
| LT plus LB | L2 plus L1 | Turn 45 degrees left. |
| LT plus RB | L2 plus R1 | Turn 45 degrees right. |
| LT plus RT | L2 plus R2 | Turn round. |
| View | Create or Share | The mod's settings. In the list, the d-pad moves and changes values; View or B closes it. |
| LT plus View | L2 plus Create or Share | Back to the last safe spot. |
| LB | L1 | In menus, on a drop-down: previous value. |
| RB | R1 | In menus, on a drop-down: next value. |
| Right stick button | R3 | Describe what's here: the stamp you've opened, the cutscene, the character you can talk to, or the place you're in. |

In menus and conversations the d-pad works the game's own choices, so the mod's d-pad actions are off there. In a cutscene, View skips it (the game's own), so the mod leaves View alone until the cutscene is over.

A PlayStation controller through Steam looks like an Xbox one to the game, so the mod can't tell them apart: choose the names in the mod's settings (**Controller button names**).

## Settings

Press o while playing to open the mod's settings, a list in the game.

- Up: previous setting.
- Down: next setting.
- Left: previous value.
- Right: next value.
- o: close it.

Changes count at once and are kept.

- The cat's speed in the chase: 40 to 100 percent of the game's own speed. The mod starts with 60.
- Running help in the chase: on or off. Off, you steer and jump yourself.
- Descriptions, of cutscenes, places, stamp pictures and characters: automatic (the mod starts with this), on a key press, or off. Automatic, cutscenes are described as they play, places the first time you stand still there, characters the first time you can talk to them, and opening a stamp describes its picture before its note. On a key press, l (R3) describes the cutscene so far, the stamp's picture, the character in front of you, or the place you're in. Subtitles are always read.
- How directions are given: clock positions ("2 o'clock", 12 is straight ahead; the mod starts with this), words ("ahead on your right"), degrees ("45 degrees right") or compass points ("north-east"). This changes the scanner, where am I, hearing sense and the guide. Clock, words and degrees go from where the camera faces; compass points stay the same as you turn, and up arrow says which way you face.
- Keyboard: full (the mod starts with this, unless you chose the small one in the installer) or small. Small, the mod's tips and hints name period and comma instead of Page Down and Page Up. Both sets of keys always work.
- Controller button names: Xbox (A, B, X, Y, LT, RT) or PlayStation (Cross, Circle, Square, Triangle, L2, R2).
- Sound glossary: Left and Right go through the mod's sounds, and each plays as it's named: the guide's beacon (ahead, to a side, behind, far, close, above, below), the wall cues, the tick when you reach a point, and the count-in for running jumps. At either end of the list, Left or Right plays the sound again.

## Troubleshooting

The mod's log is in the game folder:

```
C:\Program Files (x86)\Steam\steamapps\common\Postmouse\PostMouse\Binaries\Win64\UE4SS.log
```

It says which speech output Prism found, and what the mod did. If something goes wrong, include the log when you report it.

- **No speech at all:** make sure the mod was installed into the folder with `PostMouse.exe`, so that `dwmapi.dll` and the `Mods` folder are in `PostMouse\Binaries\Win64`. Then start the game from Steam.
- **The game crashes when you quit:** UE4SS, the mod loader, can crash as the game closes. It happens after the game has saved, so nothing is lost.

To report a problem or suggest something, ask on the Discord or open an issue on the [GitHub page](https://github.com/shaysters/postmouse-access/issues).

## Credits

This project was developed by [Shaysters](https://github.com/shaysters) with Claude Code, Anthropic's AI coding assistant, which wrote the code and the descriptions.

The scanner and guide follow the design of [Darkvision](https://github.com/bradjrenshaw/darkvision-wotr) by [Bradley Renshaw](https://github.com/bradjrenshaw).

The mod runs on [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS), the Unreal Engine scripting system, under the MIT license.

Speech is provided by [Prism](https://github.com/ethindp/prism) by Ethin Probst, under the MPL-2.0 license. The license files are in `Mods\PostmouseAccess\licenses`.

The installer is built with [Loadstone](https://github.com/bradjrenshaw/loadstone) by [Bradley Renshaw](https://github.com/bradjrenshaw).

Postmouse is made by Critters Collective and published by The Animation Workshop. This mod isn't affiliated with or endorsed by them.

The mod is under the [MIT license](https://github.com/shaysters/postmouse-access/blob/main/LICENSE): you may use, change and share it, as long as the copyright notice and the license stay with it. Parts made by other people, such as Prism, keep their own licenses.

## For developers

Build instructions and how the mod works are in [DEVELOPING.md](https://github.com/shaysters/postmouse-access/blob/main/DEVELOPING.md).
