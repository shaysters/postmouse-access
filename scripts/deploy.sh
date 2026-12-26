#!/bin/sh
# Builds the bridge and installs UE4SS + Postmouse Access into the game.
#   scripts/deploy.sh          install with dev tools (for testing here)
#   scripts/deploy.sh --stage DIR [--no-dev]   lay out files in DIR instead (used for zips)
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GAME_BIN="/c/Program Files (x86)/Steam/steamapps/common/Postmouse/PostMouse/Binaries/Win64"
UE4SS="$ROOT/third_party/ue4ss"
DEV=1
TARGET="$GAME_BIN"
while [ $# -gt 0 ]; do
  case "$1" in
    --stage) TARGET="$2"; shift ;;
    --no-dev) DEV=0 ;;
  esac
  shift
done

[ -f "$UE4SS/UE4SS.dll" ] || { echo "UE4SS missing: unzip UE4SS_v3.0.1.zip into third_party/ue4ss"; exit 1; }
sh "$ROOT/bridge/build.sh" >/dev/null

mkdir -p "$TARGET/Mods/PostmouseAccess/Scripts" "$TARGET/Mods/PostmouseAccess/bin"
cp "$UE4SS/dwmapi.dll" "$UE4SS/UE4SS.dll" "$TARGET/"
# Player settings: no debug console windows.
sed -e 's/^GuiConsoleEnabled = .*/GuiConsoleEnabled = 0/' \
    -e 's/^GuiConsoleVisible = .*/GuiConsoleVisible = 0/' \
    -e 's/^ConsoleEnabled = .*/ConsoleEnabled = 0/' \
    "$UE4SS/UE4SS-settings.ini" > "$TARGET/UE4SS-settings.ini"
# Only our mod and the shared UE4SS helpers.
mkdir -p "$TARGET/Mods/shared"
cp -r "$UE4SS/Mods/shared/." "$TARGET/Mods/shared/"
printf 'PostmouseAccess : 1\n' > "$TARGET/Mods/mods.txt"

cp "$ROOT/mod/PostmouseAccess/Scripts/"*.lua "$TARGET/Mods/PostmouseAccess/Scripts/"
[ "$DEV" = 1 ] || rm -f "$TARGET/Mods/PostmouseAccess/Scripts/dev.lua" "$TARGET/Mods/PostmouseAccess/Scripts/survey.lua"
cp "$ROOT/bridge/out/pm_speech.dll" "$ROOT/lib/prism.dll" "$TARGET/Mods/PostmouseAccess/bin/"
mkdir -p "$TARGET/Mods/PostmouseAccess/licenses/Prism" "$TARGET/Mods/PostmouseAccess/licenses/UE4SS"
cp "$ROOT/lib/PRISM-LICENSE.txt" "$TARGET/Mods/PostmouseAccess/licenses/Prism/LICENSE"
cp "$ROOT/lib/NOTICE" "$TARGET/Mods/PostmouseAccess/licenses/Prism/"
cp -r "$ROOT/lib/prism_licenses" "$TARGET/Mods/PostmouseAccess/licenses/Prism/LICENSES"
cp "$ROOT/lib/ue4ss/LICENSE" "$TARGET/Mods/PostmouseAccess/licenses/UE4SS/"
# Surveyed area maps for the route planner.
mkdir -p "$TARGET/Mods/PostmouseAccess/maps"
cp "$ROOT/mod/PostmouseAccess/maps/"*.pmap "$TARGET/Mods/PostmouseAccess/maps/" 2>/dev/null || true
# Prepared routes.
mkdir -p "$TARGET/Mods/PostmouseAccess/routes"
cp "$ROOT/mod/PostmouseAccess/routes/"*.txt "$TARGET/Mods/PostmouseAccess/routes/" 2>/dev/null || true
echo "deployed to $TARGET (dev=$DEV)"
