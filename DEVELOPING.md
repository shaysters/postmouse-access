# Developing Postmouse Access

Postmouse is an Unreal Engine 4.26 game. The mod is written in Lua and runs in UE4SS 3.0.1. Speech and sounds go through a small DLL written in C.

## Layout

- `mod/PostmouseAccess/Scripts/`: the UE4SS Lua mod.
  - `main.lua`: start-up and keys. `pad.lua`: controller buttons. `settings.lua`: the settings list. `speech.lua`: what's said, and the pipe to the DLL. `sched.lua`: the mod's clock.
  - `menu.lua`, `dialogue.lua`, `hud.lua`: menus, dialogue, tasks and tips.
  - `scanner.lua`, `world.lua`, `hearing.lua`: the scanner, facing, directions and goals.
  - `guide.lua`, `routes.lua`, `planner.lua`, `nav.lua`, `climb.lua`, `rescue.lua`: the guide, prepared routes, routes worked out live, climbing and the last safe spot.
  - `autowalk.lua`, `steer.lua`: auto-walk.
  - `crane.lua`, `puzzle.lua`, `bed.lua`, `tower.lua`: the puzzles. `chase.lua`, `run.lua`: the cat chase.
  - `scenes.lua`, `places.lua`, `pictures.lua`: descriptions. `hints.lua`: hints by story step. `missable.lua`: the warning about the stamp that can be missed.
- `mod/PostmouseAccess/routes/`: prepared routes, one file for each area. Each line is a point (x, y and z in centimetres) and what to do there, such as walk, jump, step (an exact standing jump), drop or climb.
- `mod/PostmouseAccess/maps/`: floor heights and walls of each area, measured with the game's own line traces, for routes worked out live.
- `bridge/`: `pm_speech.dll`. It loads Prism from its own folder and listens on the named pipe `\\.\pipe\PostmouseAccess` for speech, beacon sounds and a few native calls, such as line traces and the state of keys and controllers.
- `lib/`: Prism, and the licenses that go with the release.
- `installer/`, `loadstone-packages/`: the Loadstone installer.

## Building

You need Git Bash, MinGW-w64 (64-bit `gcc`), Python 3, and UE4SS 3.0.1. Download `UE4SS_v3.0.1.zip` from the [UE4SS releases](https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/v3.0.1) and unzip it into `third_party/ue4ss`.

This builds the DLL and installs the mod into the default Steam folder:

```bash
sh scripts/deploy.sh
```

This builds `dist/PostmouseAccess.zip`, the release zip:

```bash
sh scripts/package.sh
```

## Releasing

1. Set `VERSION` in `mod/PostmouseAccess/Scripts/main.lua`, and write `CHANGELOG.md` and `changes-latest.md`. Commit and push.
2. Build the zip with `scripts/package.sh` and test it.
3. Create a draft release `vX.Y.Z` with `dist/PostmouseAccess.zip`.
4. Run the Release workflow with the same tag. It builds the installer, adds it to the release and publishes it.

The installer reads `loadstone-packages/` from the main branch each time it runs, so a fix there also reaches installers that people already have.
