#!/bin/bash
# Bot Gym and Bot Shifts in our own engine (H:\SS13App, ss13_server) instead of BYOND. Same scenarios and results, no dm.exe needed: it
# compiles the .dme by itself (4 s), and only when something changed since the last run.
# Usage:
#   tools/bot_gym/run_ss13app.sh gym [name filter|all] [runs per scenario]
#   tools/bot_gym/run_ss13app.sh shift [shifts] [minutes] [crew]
# Measured 2026-12-17: the full gym on 8 servers 21 s (BYOND 54 s), a 40 minute shift with 30 bots 1:46 on average (BYOND 4:51).
#
# It's for quick tries while you work. The game runs in BYOND, so run the last check before a commit with run_bot_gym.sh.
# Doesn't work in there: hippie_prof.dll (profiles, census, crash log) and timewarp.dll. --fast does what timewarp does, so "Took 40m of
# real time (1x)" in a shift's summary is the game's clock. The real time is what this script prints.
#
# Environment:
#   SS13APP=path    another ss13_server.exe. The default is the 64-bit one in data/ss13app/x64, which has 64-bit copies of our DLLs next to it
#                   (hippie_atmos64.dll and so on). If one of our DLLs got rebuilt after its copy, it takes the 32-bit data/ss13app/ss13_server.exe
#                   For new copies: cargo build --release --target x86_64-pc-windows-msvc in tools/atmos_engine and the others
#   JOBS=N          servers at a time (default 8 for the whole gym, 1 for a filter, 6 for shifts)
#   OUT=dir         where the results go (default data/bot_gym_ss13app, data/logs/shift_ss13app)
#   DME=file        another .dme
#   EXTRA_PARAMS="a=1&b=2"
#   BASE_PORT=48300  keep it on ports BYOND never ran on here. The game opens tmp/iconCache<port>.sav, and our engine can't read one BYOND made.
set -u
cd "$(dirname "$0")/../.."
MODE="${1:-gym}"
DME="${DME:-hippiestation.dme}"
BASE_PORT="${BASE_PORT:-48300}"
EXTRA="${EXTRA_PARAMS:+&$EXTRA_PARAMS}"
if [ -z "${SS13APP:-}" ]; then
	SS13APP=data/ss13app/x64/ss13_server.exe
	for lib in atmos dashboard lighting log map path; do
		if [ ! -f "data/ss13app/x64/hippie_${lib}64.dll" ] || [ "hippie_$lib.dll" -nt "data/ss13app/x64/hippie_${lib}64.dll" ]; then
			echo "The 64-bit hippie_$lib is missing or older than hippie_$lib.dll, taking the 32-bit engine"
			SS13APP=data/ss13app/ss13_server.exe
			break
		fi
	done
fi
if [ ! -f "$SS13APP" ]; then echo "No $SS13APP. Build it in H:\\SS13App with data/ss13app/fast_forward.patch on top: python tools/build.py --config release"; exit 1; fi
if ! "$SS13APP" --help 2>&1 | grep -q -- "--fast"; then echo "$SS13APP has no --fast yet (data/ss13app/fast_forward.patch)"; exit 1; fi

# dk.py only counts dd.exe and UCC.exe, so ask for the slots by hand and give them back at the end
DK="${USERPROFILE//\\//}/devkit/dk.py"
take_slots() {
	python "$DK" slots ok ss13app-bots "$1" --share --who "${WHO:-ss13app-bots}" || exit 1
	trap 'kill $(jobs -p) 2>/dev/null; python "$DK" slots done ss13app-bots > /dev/null' EXIT
}
# serve <port> <log> <params>
serve() {
	# The engine keeps the compiled game in its folder in LOCALAPPDATA, 50 MB for each version of the engine
	LOCALAPPDATA="$KEEP" timeout "${LIMIT:-1200}" "$SS13APP" --port "$1" --trusted --fast --times 10 "--params=$3$EXTRA" "$DME" > "$2" 2>&1
}
KEEP="$(cygpath -w "$PWD/data/ss13app")"
STARTED=$SECONDS

if [ "$MODE" = "gym" ]; then
	FILTER="${2:-all}"
	RUNS="${3:-1}"
	if [ "$FILTER" = "all" ]; then JOBS="${JOBS:-8}"; else JOBS="${JOBS:-1}"; fi
	OUT="${OUT:-data/bot_gym_ss13app}"
	take_slots "$JOBS"
	rm -rf "$OUT"
	mkdir -p "$OUT/work"
	for ((i = 1; i <= JOBS; i++)); do
		mkdir -p "$OUT/work/shard$i"
		serve $((BASE_PORT + i)) "$OUT/work/shard$i.log" "bot-gym=$FILTER&bot-gym-runs=$RUNS&bot-map=${MAP:-testbench}&bot-gym-shard=$i/$JOBS&bot-gym-seed=$(( (RANDOM << 15 | RANDOM) + 1 ))&log-directory=bot_gym/ss13app-$$/shard$i&bot-results=$OUT/work/shard$i/" &
	done
	wait
	python tools/bot_gym/merge_gym_shards.py "$OUT" "$OUT/work" --wall $((SECONDS - STARTED)) --at-once "$JOBS"
	if [ ! -s "$OUT/results.json" ]; then echo "No results, see $OUT/work/"; tail -15 "$OUT/work/shard1.log"; exit 1; fi
	head -3 "$OUT/summary.txt"
	grep -E "^(FAIL|PENDING) " "$OUT/summary.txt"
	grep -q "^FAILED: 0$" "$OUT/summary.txt"
elif [ "$MODE" = "shift" ]; then
	SHIFTS="${2:-6}"
	MINUTES="${3:-40}"
	CREW="${4:-fill:30}"
	JOBS="${JOBS:-6}"
	[ "$JOBS" -gt "$SHIFTS" ] && JOBS=$SHIFTS
	OUT="${OUT:-data/logs/shift_ss13app}"
	take_slots "$JOBS"
	rm -rf "$OUT"
	read -r -a MAP_LIST <<< "${MAPS:-hippiestation metastation}"
	for ((n = 1; n <= SHIFTS; n++)); do
		while [ "$(jobs -rp | wc -l)" -ge "$JOBS" ]; do wait -n; done
		mkdir -p "$OUT/run$n"
		(
			began=$SECONDS
			map="${MAP_LIST[$(( (n - 1) % ${#MAP_LIST[@]} ))]}"
			serve $((BASE_PORT + n)) "$OUT/run$n/dd_out.log" "bot-shift=$MINUTES&bot-crew=${CREW// /_}&bot-map=$map&bot-events=1&bot-antags=traitor*2&bot-chaos=1&bot-explorers=2&log-directory=${OUT#data/logs/}/run$n&bot-results=$OUT/run$n/"
			echo "run $n ($map) took $((SECONDS - began)) s: $(grep -m1 '^FAILED:' "$OUT/run$n/summary.txt" 2>/dev/null || echo "no results, see $OUT/run$n/dd_out.log")"
		) &
	done
	wait
	echo "$SHIFTS shifts in $((SECONDS - STARTED)) s. Next: python tools/bot_gym/batch_digest.py $OUT"
else
	echo "gym or shift? See the top of this file."
	exit 1
fi
