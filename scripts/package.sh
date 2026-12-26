#!/bin/sh
# Builds the release zip: dist/PostmouseAccess.zip
# It mirrors the game folder (the one with PostMouse.exe), so extracting it there installs the mod.
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STAGE="$ROOT/dist/stage"
rm -rf "$STAGE"
sh "$ROOT/scripts/deploy.sh" --stage "$STAGE/PostMouse/Binaries/Win64" --no-dev >/dev/null
cp "$ROOT/README.md" "$STAGE/PostmouseAccess-README.md"
cp "$ROOT/CHANGELOG.md" "$STAGE/PostmouseAccess-CHANGELOG.md"
OUT="$ROOT/dist/PostmouseAccess.zip"
rm -f "$OUT"
python -I -c "
import os, sys, zipfile
stage, out = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as z:
    for d, _, files in sorted(os.walk(stage)):
        for f in sorted(files):
            p = os.path.join(d, f)
            z.write(p, os.path.relpath(p, stage))
" "$(cygpath -w "$STAGE")" "$(cygpath -w "$OUT")"
rm -rf "$STAGE"
echo "$OUT"
