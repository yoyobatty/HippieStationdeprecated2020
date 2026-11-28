#!/bin/bash
unset __COMPAT_LAYER # with this set, dm.exe leaks two kernel handles for every file it opens until the next reboot
# The kitchen sweep: how many of the game's food recipes the Cook's recipe engine (goals/recipe_engine.dm) makes come out right.
#   tools/bot_gym/kitchen_sweep.sh [hand|pantry|whole|all]     (NOCOMPILE=1 runs the hippiestation.dmb that's there; JOBS=N servers, default 3)
# hand:   120 recipes picked at even steps down the game's list of food crafting recipes (/datum/crafting_recipe/food), each with its
#         ingredients laid out across the room (gym/scenarios_bm2_kitchen.dm, "kitchen sweep 01".."10"): is it fetched, laid out on the prep
#         table, made through the crafting component, and put out on the counter.
# pantry: 20 dishes the engine sees a way to from a real kitchen's own stock only ("kitchen sweep from the pantry 1".."4"): flour and water to
#         dough to buns, cheese from milk and enzyme, steaks out of the microwave, a bowl from the vendor, water at the sink.
# whole:  every one of the dishes the pantry runs to (90 of the 230), twelve parts of about eight ("kitchen sweep of the whole pantry"): a few minutes.
# all:    hand and pantry together (140).
# Prints the totals and every dish that failed, with the reason the cook gave. Run it through the machine slot script when others are about:
#   /h/HippieStationdeprecated2020-master/bm2_slot.sh kitchen tools/bot_gym/kitchen_sweep.sh all
set -u
cd "$(dirname "$0")/../.."
WHICH="${1:-all}"
case "$WHICH" in
	hand) FILTER="kitchen sweep 0|kitchen sweep 10" ;;
	pantry) FILTER="kitchen sweep from the pantry" ;;
	whole) FILTER="kitchen sweep of the whole pantry" ;;
	all) FILTER="kitchen sweep 0|kitchen sweep 10|kitchen sweep from the pantry" ;;
	*) sed -n '3,14p' "$0"; exit 2 ;;
esac
OUT="${OUT:-data/bot_gym_kitchen_sweep}"
JOBS="${JOBS:-3}" OUT="$OUT" SPEED="${SPEED:-10}" tools/bot_gym/run_bot_gym.sh "$FILTER" 1 2>&1 | grep -E "^(PASS|FAIL|BOT GYM|Took)" | cut -c1-180
echo
tried=0
right=0
for f in "$OUT"/transcripts/*.log; do
	line=$(grep -h "SWEEP RESULT" "$f" | tail -1)
	[ -z "$line" ] && continue
	t=$(echo "$line" | sed -E 's/.*tried ([0-9]+), came out right ([0-9]+).*/\1/')
	r=$(echo "$line" | sed -E 's/.*tried ([0-9]+), came out right ([0-9]+).*/\2/')
	tried=$((tried + t))
	right=$((right + r))
done
echo "SWEEP: $right of $tried came out right"
grep -h "SWEEP [0-9]* .*FAILED" "$OUT"/transcripts/*.log | sed -E 's/^[0-9.]+s: //' | cut -c1-200
