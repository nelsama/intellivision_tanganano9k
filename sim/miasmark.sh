#!/bin/bash
# Runs Miasmark's simulation benches (../ref/openFPGA-Intellivision, MIT)
# on the original RTL and on this port's modified copies in src/miasmark/.
#
#   bash sim/miasmark.sh cpu        tb_cpu --all, original RTL (baseline)
#   bash sim/miasmark.sh cpu-port   tb_cpu --all, src/miasmark/ copies
#   bash sim/miasmark.sh system      [args]  tb_system, original
#   bash sim/miasmark.sh system-port [args]  tb_system, copies
#   bash sim/miasmark.sh system-port-nofreeze [args]  copies, FREEZE = 0, straight runs only
#   bash sim/miasmark.sh timing      [args]  tb_timing, original
#   bash sim/miasmark.sh timing-port [args]  tb_timing, copies
#
# Every run works on a scratch copy of the reference checkout
# (build/miasmark_orig or build/miasmark_port), never on the checkout itself.
set -e -o pipefail

# MSYS2 programs (bash, make, perl) do not inherit the environment of a Git
# Bash shell; run everything inside MSYS2's own bash, which sets it below.
if [ -z "$MIASMARK_INNER" ]; then
	here_u="$(cd "$(dirname "$0")/.." && pwd)"
	exec /c/msys64/usr/bin/bash -c "export MIASMARK_INNER=1; cd '$here_u' && exec /c/msys64/usr/bin/bash sim/miasmark.sh $(printf '%q ' "$@")"
fi
HERE="$(cd "$(dirname "$0")/.." && pwd)"
REF="$HERE/../ref/openFPGA-Intellivision"
export PATH="/ucrt64/bin:/usr/bin:$PATH"

# Verilator 5.050 warns IMPLICITSTATIC where Miasmark's 5.040 did not; their
# benches build with -Wall, so it is switched off here (a wrapper, since
# their scripts take one binary name in VERILATOR).
mkdir -p "$HERE/build/tmp"
# g++ needs a writable temporary directory (none is set in this shell)
export TMPDIR="$HERE/build/tmp"
export TMP="$(cygpath -w "$TMPDIR")" TEMP="$(cygpath -w "$TMPDIR")"
VWRAP="$HERE/build/verilator_wrap.sh"
printf '#!/bin/bash
exec verilator "$@" -Wno-IMPLICITSTATIC
' > "$VWRAP"
chmod +x "$VWRAP"
export VERILATOR="$VWRAP"
# (Python benches start Verilator directly: it gets verilator_bin.exe, as
# Windows cannot run the wrapper script)
# the user's system ROMs (bios/, never committed)
export INTV_BIOS_DIR="$HERE/bios"
# The user's cartridge images (.int, No-Intro names), wrapped one per .zip as the
# benches expect, in build/intv_library (never committed; the originals untouched).
INTV_ROMS="${INTV_ROMS:-/d/Emuladores/Intellivision/Intellivision/roms}"
export INTV_LIBRARY="$HERE/build/intv_library"
if [ -d "$INTV_ROMS" ]; then
	mkdir -p "$INTV_LIBRARY"
	python3 -I - "$(cygpath -m "$INTV_ROMS")" "$(cygpath -m "$INTV_LIBRARY")" <<'PY'
import os, sys, zipfile
src, dst = sys.argv[1], sys.argv[2]
for f in sorted(os.listdir(src)):
    if not f.lower().endswith('.int'):
        continue
    z = os.path.join(dst, f[:-4] + '.zip')
    if not os.path.exists(z):
        with zipfile.ZipFile(z, 'w', zipfile.ZIP_STORED) as zf:
            zf.write(os.path.join(src, f), f)
PY
fi

# tree NAME [port]: a fresh copy; with "port", our modified files over it
tree() {
	local dst="$HERE/build/miasmark_$1"
	rm -rf "$dst"
	mkdir -p "$dst/sim/work"
	cp -r "$REF/src" "$REF/sim" "$REF/tools" "$REF/data" "$dst/"
	mkdir -p "$dst/sim/work"
	if [ "$2" = port ]; then
		cp "$HERE"/src/miasmark/*.sv "$dst/src/fpga/core/"
	fi
	echo "$dst"
}

cmd="$1"; shift || true
case "$cmd" in
	cpu)         cd "$(tree orig)" && bash sim/tb/run_tb_cpu.sh --all ;;
	cpu-port)    cd "$(tree port port)" && bash sim/tb/run_tb_cpu.sh --all ;;
	system)      cd "$(tree orig)" && VERILATOR="$(cygpath -m /ucrt64/bin/verilator_bin.exe)" VERILATOR_ROOT="$(cygpath -m /ucrt64/share/verilator)" python3 -I sim/tb/tb_system.py "$@" ;;
	system-port) cd "$(tree port port)" && VERILATOR="$(cygpath -m /ucrt64/bin/verilator_bin.exe)" VERILATOR_ROOT="$(cygpath -m /ucrt64/share/verilator)" python3 -I sim/tb/tb_system.py "$@" ;;
	system-port-nofreeze)
		# the board's configuration: intv_timing FREEZE = 0 by default in this copy,
		# and only the straight runs (save-state round trips need FREEZE = 1)
		d="$(tree portnf port)"
		sed -i "s/parameter bit         FREEZE    = 1'b1/parameter bit         FREEZE    = 1'b0/" "$d/src/fpga/core/intv_timing.sv"
		grep -q "FREEZE    = 1'b0" "$d/src/fpga/core/intv_timing.sv"
		python3 -I - "$d/sim/tb/tb_system.py" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
old = "        if only_runs and tag not in only_runs:\n"
assert s.count(old) == 1
s = s.replace(old, "        if os.environ.get('TB_ONLY_STRAIGHT') and tag != 'straight':\n"
                   "            continue\n" + old)
open(p, "w", encoding="utf-8").write(s)
PY
		grep -q "TB_ONLY_STRAIGHT" "$d/sim/tb/tb_system.py"
		cd "$d" && TB_ONLY_STRAIGHT=1 VERILATOR="$(cygpath -m /ucrt64/bin/verilator_bin.exe)" VERILATOR_ROOT="$(cygpath -m /ucrt64/share/verilator)" python3 -I sim/tb/tb_system.py "$@" ;;
	freeze-eq)
		# our own bench: intv_timing FREEZE = 0 against FREEZE = 1, run held high
		d="$HERE/build/freeze_eq"
		rm -rf "$d"; mkdir -p "$d"
		cd "$HERE"
		"$VERILATOR" -MAKEFLAGS OPT_FAST=-O2 -MAKEFLAGS OPT_GLOBAL=-O2 --binary --timing -Wall -Wno-PROCASSINIT -Wno-UNUSEDSIGNAL -Wno-DECLFILENAME -Wno-WIDTHTRUNC \
			-Wno-WIDTHEXPAND -Wno-BLKSEQ -Wno-MULTIDRIVEN -Wno-PINCONNECTEMPTY -Wno-TIMESCALEMOD --top-module tb_timing_freeze_eq -Mdir "$d/obj" -o tb \
			src/miasmark/intv_timing.sv sim/tb_timing_freeze_eq.sv > "$d/build.log" 2>&1 \
			|| { tail -30 "$d/build.log"; exit 1; }
		"$d/obj/tb" | tee "$d/run.log"
		grep -q "^TB_FREEZE_EQ pass$" "$d/run.log" ;;
	flash)
		# SPI flash image (EXEC, GROM, one cartridge) for the board:
		#   bash sim/miasmark.sh flash "Astrosmash (USA, Europe).int" [OUT.bin]
		# a bare name is looked up in INTV_ROMS; OUT defaults to build/flash/<name>.bin
		img="$1"; [ -f "$img" ] || img="$INTV_ROMS/$1"
		[ -f "$img" ] || { echo "no image: $1"; exit 1; }
		out="${2:-$HERE/build/flash/$(basename "${img%.*}" | tr -c 'A-Za-z0-9\n' '_').bin}"
		mkdir -p "$(dirname "$out")"
		python3 -I "$(cygpath -m "$HERE/tools/make_flash.py")" --ref "$(cygpath -m "$REF")" \
			--bios "$(cygpath -m "$HERE/bios")" "$(cygpath -m "$img")" "$(cygpath -m "$out")" ;;
	rom)
		# the ROM contents of the bitstream (build/rom/*.hex, src/tn9k/rom_cfg.vh) from bios/ and
		# the menu program:   bash sim/miasmark.sh rom [menu/menu.asm]
		python3 -I "$(cygpath -m "$HERE/tools/make_rom_hex.py")" --ref "$(cygpath -m "$REF")" 			--bios "$(cygpath -m "$HERE/bios")" --menu "$(cygpath -m "$HERE/${1:-menu/menu.asm}")" ;;
	menuflash)
		# flash image with a menu program (and optionally a game):
		#   bash sim/miasmark.sh menuflash menu/sdprobe.asm [GAME] [OUT.bin]
		asm="$1"; game=""; out="$HERE/build/flash/menu.bin"
		if [ -n "$2" ]; then game="$2"; [ -f "$game" ] || game="$INTV_ROMS/$2"; fi
		[ -n "$3" ] && out="$3"
		mkdir -p "$(dirname "$out")"
		python3 -I "$(cygpath -m "$HERE/tools/make_flash.py")" --ref "$(cygpath -m "$REF")" 			--bios "$(cygpath -m "$HERE/bios")" --menu "$(cygpath -m "$HERE/$asm")" --tables 			${game:+"$(cygpath -m "$game")"} "$(cygpath -m "$out")" ;;
	loader)
		# our own bench: memory glue (menu / game modes, SD registers, tables, DMA, launch),
		# the ROM module against build/rom/*.hex (bash sim/miasmark.sh rom) and the pad
		d="$HERE/build/tb_loader"
		rm -rf "$d"; mkdir -p "$d"
		cd "$HERE"
		"$VERILATOR" -MAKEFLAGS OPT_FAST=-O2 -MAKEFLAGS OPT_GLOBAL=-O2 --binary --timing -Wall -Wno-UNUSEDSIGNAL -Wno-DECLFILENAME \
			-Wno-WIDTHTRUNC -Wno-WIDTHEXPAND -Wno-BLKSEQ -Wno-INITIALDLY -Wno-UNUSEDPARAM -Wno-CASEINCOMPLETE -Wno-PROCASSINIT -Wno-MULTIDRIVEN -Wno-TIMESCALEMOD \
			-Isrc/tn9k --top-module tb_tn9k_loader -Mdir "$d/obj" -o tb \
			src/tn9k/intv_tn9k_rom.sv src/tn9k/intv_tn9k_mem.sv src/tn9k/intv_tn9k_pad.sv sim/tb_tn9k_loader.sv > "$d/build.log" 2>&1 \
			|| { tail -40 "$d/build.log"; exit 1; }
		"$d/obj/tb" | tee "$d/run.log"
		grep -q "^TB_LOADER pass$" "$d/run.log" ;;
	sd)
		# our own bench: the SD register interface against an SDHC card model
		d="$HERE/build/tb_sd"
		rm -rf "$d"; mkdir -p "$d"
		cd "$HERE"
		"$VERILATOR" -MAKEFLAGS OPT_FAST=-O2 -MAKEFLAGS OPT_GLOBAL=-O2 --binary --timing -Wall -Wno-UNUSEDSIGNAL -Wno-DECLFILENAME \
			-Wno-WIDTHTRUNC -Wno-WIDTHEXPAND -Wno-BLKSEQ -Wno-PROCASSINIT -Wno-MULTIDRIVEN -Wno-TIMESCALEMOD -Wno-UNUSEDPARAM \
			-Wno-INITIALDLY -Wno-CASEINCOMPLETE -Wno-PINCONNECTEMPTY -Wno-SYNCASYNCNET -Wno-UNOPTFLAT \
			--top-module tb_tn9k_sd -Mdir "$d/obj" -o tb \
			src/tn9k/intv_tn9k_sd.sv sim/tb_tn9k_sd.sv > "$d/build.log" 2>&1 \
			|| { grep -E "^%(Error|Warning)" "$d/build.log" | head -30; exit 1; }
		"$d/obj/tb" > "$d/run.log"; cat "$d/run.log"
		grep -q "^TB_SD pass$" "$d/run.log" ;;
	menu)
		# a menu program on Miasmark's CPU model with a model of the SD card:
		#   bash sim/miasmark.sh menu menu/sdprobe.asm [--frames N] [--image sd.img] [--sdsc]
		asm="$1"; shift
		python3 -I "$(cygpath -m "$HERE/sim/menu_sim.py")" --ref "$(cygpath -m "$REF")" \
			--bios "$(cygpath -m "$HERE/bios")" "$(cygpath -m "$HERE/$asm")" "$@" ;;
	report)
		# our own bench: the UART console: help text and echo
		d="$HERE/build/tb_console"
		rm -rf "$d"; mkdir -p "$d"
		cd "$HERE"
		"$VERILATOR" -MAKEFLAGS OPT_FAST=-O2 -MAKEFLAGS OPT_GLOBAL=-O2 --binary --timing -Wall -Wno-UNUSEDSIGNAL -Wno-DECLFILENAME \
			-Wno-WIDTHTRUNC -Wno-WIDTHEXPAND -Wno-BLKSEQ -Wno-PROCASSINIT -Wno-MULTIDRIVEN -Wno-TIMESCALEMOD -Wno-UNUSEDPARAM \
			--top-module tb_tn9k_console -Mdir "$d/obj" -o tb \
			src/tn9k/intv_tn9k_console.sv sim/tb_tn9k_console.sv > "$d/build.log" 2>&1 \
			|| { tail -40 "$d/build.log"; exit 1; }
		"$d/obj/tb" | tee "$d/run.log"
		grep -q "^TB_CONSOLE pass$" "$d/run.log" ;;
	timing)      cd "$(tree orig)" && bash sim/tb/run_tb_timing.sh "$@" ;;
	timing-port) cd "$(tree port port)" && bash sim/tb/run_tb_timing.sh "$@" ;;
	*) echo "usage: bash sim/miasmark.sh cpu|cpu-port|system[-port]|timing[-port] [args]"; exit 2 ;;
esac
