#!/bin/bash
unset __COMPAT_LAYER # with this set, dm.exe leaks two kernel handles for every file it opens until the next reboot
# Chem and bar sweeps: how much of the game's own recipe list the bot crew makes right, as numbers ("84 of 120 drinks").
#   Coverage (no bot, one second): of every reagent a usable reaction makes and every drink recipe the game has, how many the planner
#   (goals/reaction_planner.dm) has a way to make from a stock chem dispenser / the booze and soda dispensers, and for how many a real
#   beaker or glass given the plan's pours comes out with what the plan said. What stops the rest, by name.
#   Sweeps (a bot at the real machines, one run per reagent or drink, in a fixed scramble): the share that comes out right.
# Usage: tools/bot_gym/chem_sweep.sh [chem|bar|all]       (default all)
#   NOCOMPILE=1 runs the hippiestation.dmb that's there; JOBS=N servers at once (default 3: more makes the long heating runs slow in
#   game time); a scenario takes at most 50 runs, so the sweeps are run in slices of 50 with chem-sweep-start / bar-sweep-start.
# Results in data/chem_sweep/<what>/ (the gym's summary.txt and transcripts); the numbers are printed at the end.
# On the shared machine wrap it: /h/HippieStationdeprecated2020-master/bm2_slot.sh <area> tools/bot_gym/chem_sweep.sh
set -u
cd "$(dirname "$0")/../.."
WHAT="${1:-all}"
JOBS="${JOBS:-3}"
OUT_ROOT="data/chem_sweep"
rm -rf "$OUT_ROOT"
mkdir -p "$OUT_ROOT"

# One gym run: name, filter, runs, extra params. The first run compiles (unless NOCOMPILE=1), the rest don't.
COMPILED="${NOCOMPILE:-0}"
run() {
	local name="$1" filter="$2" runs="$3" extra="${4:-}"
	NOCOMPILE="$COMPILED" JOBS="$JOBS" OUT="$OUT_ROOT/$name" EXTRA_PARAMS="$extra" tools/bot_gym/run_bot_gym.sh "$filter" "$runs" > "$OUT_ROOT/$name.out" 2>&1
	COMPILED=1
}

# The number that follows a phrase in the coverage transcript
coverage_line() { grep -h "$1" "$OUT_ROOT/coverage/transcripts/"*_1.log 2>/dev/null | head -1 | sed 's/^[0-9.]*s: //'; }

run coverage "chem sweep: the planner|bar sweep: the planner" 1
echo "== Coverage"
coverage_line "reagents a usable reaction makes"
coverage_line "planned from a stock chem dispenser"
coverage_line "beaker agrees with the plan"
coverage_line "made in several beakers"
coverage_line "planning cost"
coverage_line "too costly for one tick"
coverage_line "drinks a reaction makes"
coverage_line "drinks on the bar"
coverage_line "a glass agrees with the plan"
coverage_line "what stops the rest"

# "N passed" of a gym summary
passed() { grep -h "^BOT GYM" "$OUT_ROOT/$1/summary.txt" | sed 's/BOT GYM  //'; }

if [ "$WHAT" = "bar" ] || [ "$WHAT" = "all" ]; then
	DRINKS=$(coverage_line "drinks on the bar" | sed 's/^\([0-9]*\) drinks.*/\1/')
	DRINKS="${DRINKS:-0}"
	start=0
	n=0
	while [ "$start" -lt "$DRINKS" ]; do
		take=$(( DRINKS - start )); [ "$take" -gt 50 ] && take=50
		run "bar_$start" "bar sweep: a drink picked" "$take" "bar-sweep-start=$start"
		echo "== Bar sweep, drinks $((start + 1))-$((start + take)) of $DRINKS: $(passed "bar_$start")"
		start=$((start + take))
	done
fi

if [ "$WHAT" = "chem" ] || [ "$WHAT" = "all" ]; then
	REAGENTS=$(coverage_line "planned from a stock chem dispenser" | sed 's/.*dispenser: \([0-9]*\).*/\1/')
	REAGENTS="${REAGENTS:-0}"
	start=0
	while [ "$start" -lt "$REAGENTS" ]; do
		take=$(( REAGENTS - start )); [ "$take" -gt 50 ] && take=50
		run "chem_$start" "chem sweep: a reagent" "$take" "chem-sweep-start=$start"
		echo "== Chem sweep, reagents $((start + 1))-$((start + take)) of $REAGENTS: $(passed "chem_$start")"
		start=$((start + take))
	done
fi
echo "Details: $OUT_ROOT/*/summary.txt; transcripts in $OUT_ROOT/*/transcripts/"
