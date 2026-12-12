#!/bin/bash
unset __COMPAT_LAYER # with this set, dm.exe leaks two kernel handles for every file it opens until the next reboot
# Before and after from two builds you already have: the gym scenarios matching a filter, N runs each, on both builds at once, each
# into its own folder. Unlike ab_gym.sh nothing in the working tree is swapped or compiled, so you can keep editing while it runs, and
# nothing lands in data/bot_gym or data/bot_gym_before where another session's gym may be writing.
# Usage: tools/bot_gym/ab_dmbs.sh <tag> "<name filter>" <runs> <before dmb> <after dmb>
#   tools/bot_gym/ab_dmbs.sh drake1 "fights it from range dodging" 16 data/boss_builds/base data/boss_builds/drake1
# A dmb is given without its extension, with its .rsc beside it (cp hippiestation.dmb and .rsc after a compile).
# JOBS=N servers a side (default 2). It waits for room in devkit's slot pool (dk.py slots ok ... --share) and gives it back at the end;
# WHO="<session title>" counts them toward that session's even share. Results: data/bot_gym_ab/<tag>/before and after (transcripts in
# each), the pass counts per scenario side by side, and boss_fights.py's table when the scenarios are megafauna fights.
# REPO=<repo root> when running a copy of this script from elsewhere (a copy, so the file can be edited while a run is going).
set -u
cd "${REPO:-$(dirname "$0")/../..}"
if [ $# -lt 5 ]; then
	sed -n '3,11p' "$0"
	exit 2
fi
TAG="$1"; FILTER="$2"; RUNS="$3"; BEFORE="$4"; AFTER="$5"
JOBS="${JOBS:-2}"
WHO="${WHO:-HippieStation}"
DK="${DEVKIT_ROOT:-$HOME/devkit}/dk.py"
for d in "$BEFORE" "$AFTER"; do
	if [ ! -f "$d.dmb" ] || [ ! -f "$d.rsc" ]; then echo "No $d.dmb and .rsc"; exit 1; fi
done
DIR="data/bot_gym_ab/$TAG"
if [ -e "$DIR" ]; then DIR="${DIR}_$(date +%H%M%S)"; fi
mkdir -p "$DIR"
NEED=$((JOBS * 2))
SLOT="ab-$TAG"
while true; do
	python "$DK" slots ok "$SLOT" "$NEED" --share --who "$WHO" > /dev/null 2>&1
	case $? in
		0) break ;;
		*) echo "$(date +%T) waiting for $NEED slots"; sleep 30 ;;
	esac
done
trap 'python "$DK" slots done "$SLOT" > /dev/null 2>&1' EXIT
python tools/gpu_share.py wait "gym A/B $TAG" > /dev/null 2>&1
REPEAT="${REPEAT:-1}"
echo "$(date +%T) $TAG: \"$FILTER\" x$RUNS, $JOBS server(s) a side, $REPEAT time(s), results in $DIR"
START=$(date +%s)
# REPEAT=N runs the pair N times over and pools them. Bots on a server with many arenas react late (the drake was won 10 times in 16 with
# 16 arenas on the server and 18 in 48 with 48), so many fights are better got as a few light runs than one heavy one.
for rep in $(seq 1 "$REPEAT"); do
	R="$DIR"
	if [ "$REPEAT" -gt 1 ]; then R="$DIR/rep$rep"; mkdir -p "$R"; fi
	DMB="$BEFORE" NOCOMPILE=1 OUT="$R/before" JOBS="$JOBS" RERUN=0 tools/bot_gym/run_bot_gym.sh "$FILTER" "$RUNS" > "$R/before.out" 2>&1 &
	DMB="$AFTER" NOCOMPILE=1 OUT="$R/after" JOBS="$JOBS" RERUN=0 tools/bot_gym/run_bot_gym.sh "$FILTER" "$RUNS" > "$R/after.out" 2>&1 &
	wait
	[ "$REPEAT" -gt 1 ] && echo "$(date +%T) run $rep of $REPEAT done"
done
# Pooled: each run's transcripts renumbered (name_N.log becomes name_<rep>0N.log) so the tools see one set of fights per scenario
if [ "$REPEAT" -gt 1 ]; then
	for side in before after; do
		mkdir -p "$DIR/$side/transcripts"
		: > "$DIR/$side.out"
		for rep in $(seq 1 "$REPEAT"); do
			cat "$DIR/rep$rep/$side.out" >> "$DIR/$side.out"
			for f in "$DIR/rep$rep/$side/transcripts/"*.log; do
				[ -f "$f" ] || continue
				b=$(basename "$f" .log)
				n="${b##*_}"
				cp "$f" "$DIR/$side/transcripts/${b%_*}_${rep}0$(printf %02d "$n").log"
			done
		done
	done
fi
echo "Took $(( $(date +%s) - START )) s"
# Pass counts per scenario, the run number cut off the name
python - "$DIR/before.out" "$DIR/after.out" <<'PY'
import re, sys, collections
sides = []
for path in sys.argv[1:]:
	counts = collections.OrderedDict()
	for line in open(path, encoding="utf-8", errors="replace"):
		# "PASS   <name> #3121s   [notes]": the run number and the seconds run together, and the first run has no number
		m = re.match(r"^(PASS|FAIL|XFAIL|XPASS)\s+(.*?)(?: #\d+)?\d+(?:\.\d+)?s(?:\s{2,}.*)?$", line.rstrip())
		if not m:
			continue
		name = m.group(2).strip()
		c = counts.setdefault(name, [0, 0])
		c[1] += 1
		if m.group(1) in ("PASS", "XPASS"):
			c[0] += 1
	sides.append(counts)
names = list(sides[0].keys()) + [n for n in sides[1] if n not in sides[0]]
print("%-9s %-9s scenario" % ("before", "after"))
for n in names:
	b = sides[0].get(n, [0, 0]); a = sides[1].get(n, [0, 0])
	print("%-9s %-9s %s" % ("%d/%d" % tuple(b), "%d/%d" % tuple(a), n[:150]))
PY
if grep -q "MEGAFAUNA:" "$DIR"/before/transcripts/* 2>/dev/null; then
	echo
	python tools/bot_gym/boss_fights.py "$DIR/before" "$DIR/after" 2>&1 | grep -v "^$"
fi
