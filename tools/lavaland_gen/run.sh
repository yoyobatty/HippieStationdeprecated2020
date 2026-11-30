#!/bin/bash
unset __COMPAT_LAYER # with this set, dm.exe leaks two kernel handles for every file it opens until the next reboot
# Lavaland generation dump (tools/lavaland_gen/lavaland_dump.dm): boots the real round headless on the Hippie map, waits for
# the lobby build to make Lavaland, and writes what it made to data/lavaland_gen/<tag>_s<seed>/. Then render.py draws it.
# Builds its own copy (lavadump.mdme -> lavadump.mdme.dmb), so hippiestation.dmb is left alone.
#
# Usage: tools/lavaland_gen/run.sh <tag> [seed ...]      e.g. tools/lavaland_gen/run.sh before 1 2 3
#   DMM=1        also write lavaland.dmm for a sprite render (render.py --sprites)
#   NOCOMPILE=1  reuse lavadump.mdme.dmb from the last run (KEEP=1 keeps it)
#   PORT=, MAP=  (MAP is any _maps/*.json with Lavaland; default hippiestation)
# About 30 s a seed (boot + lobby build), one server at a time.
set -u
cd "$(dirname "$0")/../.."
BYOND_BIN="${BYOND_BIN:-/c/Program Files (x86)/BYOND/bin}"
PORT="${PORT:-45461}"
MAP="${MAP:-hippiestation}"
TAG="${1:?tag}"; shift
SEEDS="${*:-1}"

python tools/gpu_share.py wait "lavaland_gen build" >/dev/null 2>&1
if [ "${NOCOMPILE:-0}" != "1" ] || [ ! -f lavadump.mdme.dmb ]; then
	cp hippiestation.dme lavadump.mdme
	printf '#include "tools\\lavaland_gen\\lavaland_dump.dm"\r\n' >> lavadump.mdme
	echo "Compiling..."
	"$BYOND_BIN/dm.exe" lavadump.mdme | grep -E "error|warning|dmb -" || true
	if [ ! -f lavadump.mdme.dmb ]; then echo "Compile failed"; rm -f lavadump.mdme; exit 1; fi
fi

all_began=$(date +%s)
for seed in $SEEDS; do
	out="data/lavaland_gen/${TAG}_s$seed"
	rm -rf "$out" data/logs/lavaland_gen_logs
	python tools/gpu_share.py wait "lavaland_gen seed $seed" >/dev/null 2>&1
	began=$(date +%s)
	"$BYOND_BIN/dd.exe" lavadump.mdme.dmb "$PORT" -trusted -invisible -params "lavaland-dump=${TAG}_s$seed&lavaland-seed=$seed&log-directory=lavaland_gen_logs${DMM:+&lavaland-dmm=1}&bot-map=$MAP" > /dev/null 2>&1 &
	dd=$!
	while kill -0 $dd 2>/dev/null; do
		sleep 2
		[ -f "$out/done.txt" ] && break
		if [ $(($(date +%s) - began)) -gt 300 ]; then echo "seed $seed: still going after 300 s - stopped"; break; fi
	done
	sleep 1
	kill $dd 2>/dev/null; sleep 1; kill -9 $dd 2>/dev/null
	runtimes=$(grep -c 'runtime error' data/logs/lavaland_gen_logs/runtime.log 2>/dev/null)
	[ -f "$out/done.txt" ] || echo "seed $seed: no dump (see data/logs/lavaland_gen_logs)"
	echo "seed $seed: $(($(date +%s) - began)) s, runtimes ${runtimes:-0}"
	if [ "${runtimes:-0}" != "0" ]; then mkdir -p "$out"; cp data/logs/lavaland_gen_logs/runtime.log "$out/runtime.log"; fi
done
if [ "${KEEP:-0}" != "1" ]; then
	rm -f lavadump.mdme lavadump.mdme.dmb lavadump.mdme.rsc lavadump.mdme.int lavadump.mdme.lk lavadump.mdme.dyn.rsc lavadump.mdme.rsc.lk lavadump.mdme.dyn.rsc.lk
fi
echo "took $(($(date +%s) - all_began)) s"
