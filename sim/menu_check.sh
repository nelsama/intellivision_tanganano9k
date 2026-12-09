#!/bin/bash
# The menu on the CPU model, one game per card image: lists the root folder, starts the
# only file and compares what it streamed to the PSRAM with Miasmark's mapper.
#   bash sim/menu_check.sh "GAME.int" [spc]      (a bare name is looked up in INTV_ROMS)
set -e
HERE="$(cd "$(dirname "$0")/.." && pwd)"
game="$1"; spc="${2:-8}"
[ -f "$game" ] || game="$INTV_ROMS/$1"
[ -f "$game" ] || { echo "no image: $1"; exit 1; }
d="$HERE/build/menucheck"; rm -rf "$d"; mkdir -p "$d/card"
cp "$game" "$d/card/"
"/c/msys64/ucrt64/bin/python3.exe" -I "$HERE/tools/make_sdimg.py" "$d/card.img" "$d/card" --spc "$spc" > /dev/null
bash "$HERE/sim/miasmark.sh" menu menu/menu.asm --image "build/menucheck/card.img" --tables --frames 600 \
	--keys "20:sel:3" --verify "$(cygpath -m "$game")" 2>&1 | grep "^verify\|MISMATCH\|MISSING\|Error\|Traceback" | sed "s|^|$(basename "$game") spc $spc: |"
