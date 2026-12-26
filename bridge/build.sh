#!/bin/sh
# Builds the speech bridge with MinGW-w64 (x86_64). Output: bridge/out/
set -e
cd "$(dirname "$0")"
# Use the short (8.3) path: the linker breaks on the space in the user folder name.
GCC="$(cygpath -u "$(cygpath -d "$(dirname "$(which gcc)")")")/gcc"
mkdir -p out
"$GCC" -O2 -Wall -DPM_BUILDING -shared -static-libgcc -o out/pm_speech.dll src/pm_speech.c src/pm_beacon.c src/pm_native.c src/pm_keys.c -lwinmm -Wl,--out-implib,out/libpm_speech.a
[ ! -f src/speech_test.c ] || "$GCC" -O2 -Wall -specs=nomanifest.specs -o out/speech_test.exe src/speech_test.c -Lout -lpm_speech
cp ../lib/prism.dll out/
echo built
