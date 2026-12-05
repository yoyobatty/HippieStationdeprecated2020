#!/bin/bash
unset __COMPAT_LAYER # with this set, dm.exe leaks two kernel handles for every file it opens until the next reboot
# The atlas self-check (atlas_check.dm), headless on a real station: tools/atlas/run.sh <hippiestation|metastation>
# Writes data/atlas/<map>_check.txt and data/atlas/<map>_z<z>.txt; then: python tools/atlas/render.py <map> for the picture.
# Builds its own dmb, so hippiestation.dmb is left alone. Asks gpu_share and the PC's slots first.
set -u
MAP="${1:-hippiestation}"
PORT="${PORT:-45331}"
BYOND_BIN="${BYOND_BIN:-/c/Program Files (x86)/BYOND/bin}"
START=$(date +%s)
HERE="$(cd "$(dirname "$0")" && pwd -W)"
cd "$(dirname "$0")/../.."
python tools/gpu_share.py wait atlas-check >/dev/null 2>&1
python "C:/Users/Keegan Eaton/devkit/dk.py" slots ok atlas-check 1 --share >/dev/null 2>&1
mkdir -p data/atlas
B="atlascheck_$MAP"
sed 's/^#include "hippiestation\\code\\modules\\bots_ai\\bot_brain.dm"/#include "atlas_check_tmp_'"$MAP"'.dm"\r\n&/' hippiestation.dme > "$B.dme"
grep -q "atlas_check_tmp_$MAP" "$B.dme" || { echo "the harness include didn't go in"; rm -f "$B.dme"; exit 1; }
cp "$HERE/atlas_check.dm" "atlas_check_tmp_$MAP.dm"
# EXTRA_DM=tools/gc_hunt/gc_hunt.dm builds another harness in with it: its search then names whatever still holds a door the check
# destroyed (data/ref_stall.txt). Its own copy of the master's sleep setting is left out: the check has one.
[ -n "${EXTRA_DM:-}" ] && sed '/^\/datum\/controller\/master\r\?$/,+1d' "$EXTRA_DM" >> "atlas_check_tmp_$MAP.dm"
"$BYOND_BIN/dm.exe" "$B.dme" | grep -E "error|warning|dmb -"
rm -f "atlas_check_tmp_$MAP.dm" "$B.dme"
[ -f "$B.dmb" ] || { echo "Build failed"; exit 1; }
echo "built after $(( $(date +%s) - START )) s"
rm -rf "data/atlas/config_$MAP"
cp -r config "data/atlas/config_$MAP"
sed -i '/^BOT_CREW/d' "data/atlas/config_$MAP/hippiestation_config.txt"
OUT="data/atlas/${MAP}_check.txt"
rm -f "$OUT"
touch "data/atlas/config_stamp_$MAP" # the round dir made after this is this run's
"$BYOND_BIN/dd.exe" "$B.dmb" "$PORT" -trusted -invisible -params "config=data/atlas/config_$MAP&bot-map=$MAP${EXTRA_PARAMS:+&$EXTRA_PARAMS}" > "data/atlas/dd_$MAP.log" 2>&1 &
DD=$!
for i in $(seq 1 ${WAIT_SECONDS:-480}); do
	kill -0 "$DD" 2>/dev/null || break
	tail -1 "$OUT" 2>/dev/null | grep -q "^done" && break
	sleep 1
done
sleep 1
kill "$DD" 2>/dev/null
wait "$DD" 2>/dev/null # the server lets go of its rsc only once it is gone
rm -f "$B.dmb" "$B.rsc" "$B.dyn.rsc" "$B.lk" "$B.int" "$B.rsc.lk" "$B.dyn.rsc.lk"
rm -rf "data/atlas/config_$MAP"
cat "$OUT" 2>/dev/null || { echo "No results"; tail -20 "data/atlas/dd_$MAP.log"; }
echo "--- runtimes in the server log: $(grep -c "runtime error" "data/atlas/dd_$MAP.log")"
grep -A6 "runtime error" "data/atlas/dd_$MAP.log" | head -40
# The game's own runtime log (tg writes runtimes there, not to the server's output): the round this run made
ROUND=$(find data/logs -maxdepth 4 -type d -name "round-*" -newer "data/atlas/config_stamp_$MAP" 2>/dev/null | sort | tail -1)
rm -f "data/atlas/config_stamp_$MAP"
echo "--- runtimes in ${ROUND:-no round dir}/runtime.log: $([ -n "$ROUND" ] && { grep -c "runtime error" "$ROUND/runtime.log" 2>/dev/null; true; } || echo "?")"
[ -n "$ROUND" ] && grep -A8 "runtime error" "$ROUND/runtime.log" 2>/dev/null | head -40
echo "took $(( $(date +%s) - START )) s"
