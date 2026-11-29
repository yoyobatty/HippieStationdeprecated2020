# Bot work while you slept (2026-11-28)

**Where it ends (00:15, 11-29):** origin/fast-atmos = **f0ba307e**, which holds everything below: bm2/merge, the overnight and afternoon commits, and four small follow-ups (drinking pace, tools away before a round, the bounty-dish race, rounds walked nearest first). Turing humanness went from **0.399** (bm2/merge, this morning) to **0.445-0.465** on the landed code across today's paired batches. Nothing is left uncommitted. Tried and dropped, each measured: walk pauses more often, the cook's prep-table lay-out (reverted), stow before visits and patrols, stow before sitting.


**Update, afternoon: everything below is now on origin/fast-atmos (07309c95).** It was:

- `bm2/merge` (936a5e72): the five agents' content push (chem/bar reaction planner, kitchen recipe engine, botany breeding, quiet jobs, engineering projects) plus the breach perf fix, merged with origin/fast-atmos d62b4b36.
- `bm3/night` (worktree `hb3_night`, off `bm2/merge`): twelve commits, below (ten overnight, two this afternoon).
- `origin/fast-atmos` moved overnight to 6dee43b8 (the code-review session's perf and gc merges: roundstart, explosion blocks, lobby recursion, five hard-delete leaks, atmos write, lighting draw, new DLLs). `git merge-tree` of `bm3/night` onto 6dee43b8 is clean, with no conflicts. Under bots_ai it changed only bot_hopping.dm, goals/unweld_doors.dm and gym/stress_bench.dm, and none of those are touched tonight. The batches below were run on builds without those merges.

## Shift batch: bm2/merge vs tonight (6 shifts each, Hippie + Meta, events, 2 traitors)

The "after" build is e142d7f6. It has the first five commits below, not the hand beats or the two later chem fixes.

| | bm3_before (bm2/merge) | bm3_after (night) |
|---|---|---|
| Turing humanness (mean P(human)) | 0.399 ± 0.013 | **0.421 ± 0.017**: +0.022, 95% CI [−0.000, +0.044], borderline |
| calm windows | 0.384 | 0.413 |
| judged human | 34.7% | 37.7% |
| Bartender / Botanist / Cook humanness | 0.394 / 0.634 / 0.478 | 0.488 / 0.687 / 0.512 |
| goals done / given up per shift | 1988 / 162 | 2274 / 167 |
| Botanist work share | 61% | **73%** |
| Chemist work share (synthesize_medicine) | 35% (14%) | **48% (31%)** |
| Cook / Bartender work share | 43% / 32% | 48% / 29% (mix_drink 12% -> 17%) |
| drinks put out on the bar | 193 | **247** |
| bar sign put on | 0 | **6 (every shift)** |
| chemistry bag emptied into the fridge | 0 | 65 |
| pills set down "for a moment" | 93 | 78 (fixed after the batch: b31e95b6) |
| flat dispenser read and left to charge | 0 | 57 |
| synthesize_medicine give-up loops | 12 loops, 75 give-ups | 8 loops, 50 give-ups |
| give-up loops, all goals | 26 (256 min) | 26 (248 min) |

### Second paired batch: e142d7f6 vs HEAD b31e95b6 (adds the hand beats, the eject button and no-bag pickups)

| | bm3_pairA (e142d7f6) | bm3_pairB (HEAD) |
|---|---|---|
| Turing humanness | 0.398 ± 0.013 | **0.420 ± 0.020**: +0.021, 95% CI [−0.003, +0.045] |
| calm windows | 0.388 | 0.413 |
| Botanist / Chemist / Bartender | 0.625 / 0.389 / 0.445 | 0.747 / 0.470 / 0.517 |
| goals done / given up per shift | 2090 / 192 | 1898 / 164 |

The beats cost about 9% of goals done per shift and saved 15% of give-ups. The biggest gains are in the jobs whose tells they fixed (botany tool swaps, chem beaker eject).

Caution: the same build e142d7f6 scored 0.421 in the first batch and 0.398 in this one, so batch-to-batch noise for one build is about ±0.02. Trust the paired comparisons only: +0.022 for bm2 -> e142d7f6, then +0.021 for e142d7f6 -> HEAD. Each alone is borderline. A HEAD-only batch run alone (bm3_after2, not paired, ignore it) scored 0.403.

## Tonight's commits (bm3/night)

| Commit | What | Measured |
|---|---|---|
| f5e85603 | A chem dispenser too flat for a batch is read on its screen and left to charge. Before this, chemists poured until it refused, gave up, and came back two minutes later. | Gym flat_dispenser 0/2 -> 2/2 |
| e629d70a | The bartender puts the bar sign on: a name off the sign's own list, once a shift, at the sign. A talker says the bar's open. Bots now answer tgui pick lists (`use_atom_answering()`). Renamed bars still count as the Bar for drink orders, entertainers and patrols (`bot_area_kind_name()`). | Bar A/B 13/14 -> 14/14 |
| 58a990fd | Chemists fetch a chemistry bag from the ChemDrobe, gather their pills into it, and empty it into the smart fridge with one click. | "every pill into the fridge": fails before (a pill left on the floor), passes after |
| a75502e8 | Botany plants the crop the cook asked for over the radio, and says so. `GLOB.bot_kitchen_wants` used to be written and never read. | Gym: before 1/4 (luck), after 4/4 |
| e142d7f6 | Kitchen census: the cook's planning looks over the kitchen once a tick, not every item on the station per ingredient. | Stress bench spike lines 22 -> 3, none of the 3 bot code. Before, 70-160 ms stalls: in_kitchen 161 ms |
| 9daf778e | New tool: `tools/bot_gym/tell_sources.py` counts each robotic tell by the goal and step it came from. `telemetry_flag()` now writes a trace line per tell. | Found the next two |
| 15ca746e | A beat between a thing coming into the hand and the next click, or a thing let go of and the next taken, wherever the caller did the first. This fixes botany tool swaps and the cook serving a crafted dish in the same tick. | Gym (72 scenarios): instant_swap 164 -> 29, instant_click 80 -> 0, pickup_burst 13 -> 2; total time 5116 -> 4800 s |
| a92b96ae | The cook says dish names mid-sentence in lower case ("out of what chicken nugget takes"). | |
| c05cfe91 | The dispenser's beaker comes back by its eject button after a pause, not `replace_beaker()` in the same tick. Sabotage brews still hurry. | Chem instant_swap 58 -> 34 |
| b31e95b6 | Without a chemistry bag, a medic takes only the pills it has room for and never sets one down to pick up the next. | New scenario: before 0/2, after 2/2 |

### Added after you woke (2026-11-28 afternoon: "do them, don't ask me")

| Commit | What | Measured |
|---|---|---|
| 6378628b | A chem order whose plan is still being worked out in the background is waited for and retried every 10 s, not dropped and followed by a 5-minute lab block. | Chem picks 3/5 -> 5/5 |
| be1ef3af | Gym only: a chemist takes chem orders only from its own arena. A bm2 botany order leaked into every later chem scenario on the same server. | 165-scenario A/B 155 -> 164 |
| 20777cbe | ChemMaster rinse: drain and eject buttons a moment apart, not in one tick. | Chem instant_swap 65 -> 13 |
| c6ffcd65 | **tg fix (hippie-marked, in changes.md):** pills go into a loaded pill bottle. | New check: before 0/3 in the bottle, after 3/3 |
| 58e2bdd2 | A dish Cargo asked for for a bounty (order from a Cargo caller, live bounty plan wants it) goes round to the Cargo desk, not the kitchen counter. | Before 2/4, after 4/4; kitchen+bounty 34/34 |
| 6ccd2ba4 | Clowns honk their horn at whoever passes within 3 tiles (a pastime, every 30-90 s) and put it away after. | New scenario 2/2 |
| 1992303a | A stroll picks up a radio or clothing only if the bot would use it: a headset with none on, or gloves/glasses/mask/shoes/tie for an empty slot. | Before "went for the station bounced radio", after pass |
| acc7fac0 | Roboticists build cleanbots: sensor on a bucket, then a printed robot arm (bucket fetched if the lab has none). | New scenario passes in 28 s |
| 1b55b189, afcdecc7, 4f84de9d, bff37e32 | Desk posts: Security Officers at department checkpoints; Cargo Technicians in Cargo's office; Roboticists in the robotics lab; Chemists in the chem lab; Doctors on Medbay's central floor; Engineers in Engineering. Stools (can't be sat on) are never picked as the chair. | Station-map checks: before "doesn't apply", after pass |
| c2e45a4a | With the drinks out and nobody waiting, the bartender goes back behind the bar by its machines and stays 1-3 min. | Bar A/B 13/15 -> 15/15 |
| c053b6c6 | The first medic to find the chem dispenser flat says so on the medical channel, and medics with a headset leave it to charge. | Before fail, after pass |
| dd6dbf99 | Clearing out a full bag also leaves spare empty beakers, empty grenade casings, a second stack, a stray bucket and a botanist's extra nutrient on a table. | Before 0 on the table, after 6 |
| 3094608b | **Bug:** `var/staff = work_role() in list(...)` is `(staff = work_role()) in list(...)` in DM, so every bot counted as medical staff for Medbay's fridge and the 20-tile rule (ruling 5) never applied. Bracketed. | Fridge scenarios pass in both |
| 3d8de4d5 | Botanists put seed packets in the plant bag on them before the backpack. | Check: before 3/5, after 5/5 |
| 77ed572a, reverted in d7f37b50 | The cook laying what it carries on the prep table when its hands are full. **Reverted:** in a shift (batch pairF) it looped on machine recipes, which only count what's carried, and dishes fell 69 -> 25. The fried-egg errand loop it targeted is still open. | |

**Batches this afternoon** (paired, 6 shifts each):
- **b31e95b6 -> 1992303a: humanness +0.027, 95% CI [+0.006, +0.047], significant.** 0.406 -> 0.433. Give-ups per shift 267 -> 193, hands between jobs 41.5% -> 32.7%.
- **1992303a -> 3094608b: +0.003, CI [-0.014, +0.019], flat.** Goals done 2280 -> 1944, give-ups 134 -> 192. That was mostly the lay-out loop, now reverted.
- **Walk pauses more often** (every 14-40 steps, not 40-120, aiming at the judge's move_len_mean: player 2.5 s vs bot 4.25 s): +0.005, CI [-0.013, +0.023]. Walk bursts 3.6 -> 3.4 s, but goals done 2117 -> 2057, give-ups 135 -> 156, dishes 80 -> 49. **Dropped, not committed** (patch kept in bm3_runs/walk_pause_more_often.patch).
- The control in that pair is the landed code (d7f37b50): humanness **0.445**, the highest any build scored today (bm2/merge's was 0.399). Dishes 80, so the lay-out revert worked.

## Landing

`bm3/land` (worktree hb3_land) = origin/fast-atmos 6dee43b8 + `git merge --no-ff bm3/night` (07309c95). Clean merge, compiles 0/0, lint 0 new.

**Full gym on the merged tree: 1135 passed, 20 failed** (last night's run on this machine: 1114/25). The 13 failures not in last night's list all passed 2/2 when rerun on their own, so they were load flakes.

**Pushed: origin/fast-atmos 6dee43b8 -> 07309c95** (fast-forward). The code-review session was told so it pulls before its next push.

After the landing, the work goes on in hb3_land (bm3/land, which tracks origin), each change measured in a paired batch before it's pushed:
- **12ee5ca7: drinks in a gulp every 1-2 s, not every 3-8 s with the glass held a minute.** Overall +0.004 (CI [-0.018, +0.026]); have_drink windows 0.257 -> 0.336 (1219 windows); throughput unchanged (2037/153 -> 2028/146). **Pushed** (07309c95 -> 12ee5ca7).
- **b058d4bf: before a job round, the last job's tool goes on the belt or in the bag.** Overall +0.002 (CI [-0.028, +0.032]); job_round windows 0.362 -> 0.380 (1230 windows); goals done/given up 2087/166 -> 2215/143. **Pushed** (12ee5ca7 -> b058d4bf).
- Tried and dropped: the same stow-up before department visits and Security patrols. Visit windows +0.005, patrol -0.002, overall -0.013 (CI [-0.044, +0.018]), goals done 2408 -> 2080. Not committed; patch in bm3_runs/stow_visit_patrol.patch. The control in that pair (b058d4bf, what's on origin) scored **0.465**, the best of the day.
- **932b5774: the cook takes a bounty dish round to Cargo before starting another.** The carry was chained after the dish, and the cook duty's next look could start a new dish first, the burger still in hand. The gym scenario timed out that way alone; now 2/2. **Pushed.**
- Kept: a job round walks its three stops nearest first (c1af3706), where it used to walk them in shuffled order. New tool tools/bot_gym/goal_hops.py (distance to each goal's target at its start, per goal type) found it: rounds were the longest walks of any everyday goal, 32 tiles to the first stop on the median. Batch pairQ (control) vs pairR: first-stop median 26 -> 16 tiles, over 30 tiles 45% -> 32%. Humanness +0.004, interval [-0.018, +0.027], so the judge can't tell them apart. job_round windows 0.405 -> 0.383, inside the 0.362-0.405 spread of today's controls. Kept because the walking is shorter and saner and the judge is neutral. Gym: the new "rounds: the stops are walked nearest first" scenario fails 6/6 before and passes 6/6 after.
- Kept, evening (67023133), janitor. Janitor was the judge's second least human job (0.32-0.35) and mop_mess its least human everyday goal (0.21). New turing.py options found it: `score --job Janitor` (one job's windows) and `--pulls mop_mess` (what pulls a whole group toward bot on average). Three causes:
  - Galoshes late: the JaniDrobe was looked for only within 60 tiles, and a janitor off the arrivals shuttle is further, so the next look came 5 min later. 10 of 12 janitors got galoshes 5.4-16 min in, mopping at a walk and slipping until then. Fix: the nearest JaniDrobe it can walk to, anywhere on the level.
  - Both hands full: the bucket stayed in the off hand from the first dunk to the last stroke (41% of mopping), plus leftovers from other jobs. Fix: the bucket goes back in the bag once the mop is wet, and leftovers go away.
  - Patrol stops lasted 1-2 s. Fix: 3-8 s.
  - Batch janA (control) vs janB, crew `Janitor*2,fill:28`. Janitor humanness 0.377 -> 0.417 (+0.040, interval [-0.06, +0.14]). mop_mess windows 0.235 -> 0.337. Bucket in the off hand 12-54% -> 1-3% of mopping. Galoshes within 0.5 min for 8 of 12 janitors (control: 4). Mops done 615 -> 634, slips 328 -> 282. Overall -0.007 [-0.026, +0.011], noise (janitors are 7% of windows).
  - Gym: two new scenarios fail 3/3 before and pass 3/3 after; all 66 janitor runs pass.
  - Still open: with two janitors, the second often never gets galoshes in either build. The JaniDrobe seems to run out, and the janitor closet isn't searched.
- **Open items, evening (d76c472f, 82d53a39, 10e208f5).** You said to address all of them.
  - Second janitor's galoshes: each station has one pair (the JaniDrobe stocks 1, and neither map has a custodial closet). A janitor without galoshes now runs, and walks only over wet floor. Tiles it mops count as seen wet for 2 min, so it always walks over its own.
  - The far-off-galoshes gym flake was a race. The 5-min "next look" was set before the route search, which can sleep, so a second call took a mess and the galoshes waited 5 min. Fixed. HEAD failed it 3/3 under ab_gym twice; it now passes 6/6.
  - Hoarding: clear_bag now takes out spare jumpsuits, labcoats and aprons, a second extinguisher, toys and flowers, non-cooks' ingredients, more than 2 snacks, and a medic's beakers with under 5u left (over 3). Bags full at shift end: 68/165 -> 52/167.
  - Fried-egg loop: a cook with no room on it clears its bag before the next fetch. The dish's own things stay, so machine recipes are safe. "More errands than it's worth" 18 -> 11; dishes within batch noise (64 vs 53; same-code batches gave 54 vs 67).
  - Pills set down by fill_syringes: 0 in the janitor batch. Resolved.
  - Brig care (0.19): the officer held an unused epinephrine medipen through the wait. Hands are now cleared, weapons and cuffs kept. Medipen samples 112 -> 10.
  - Atmos chair "unreachable": the check had put the bot in a sealed gas chamber; from the hallway, both maps' chairs are found. Atmos techs now have a desk post (42 sittings in a batch). find_desk_chair no longer lets stools use up its 4 tries.
  - The doctor's Security-door flake didn't recur: passes alone 4/4, under two-server load, and in the full gym.
  - Gym failures from the report: perfluorodecalin, ammonia, knockout syringe and both suit grenades pass now (7-78 s against 60-200 s limits), as do the burger and bluespace tomatoes.
  - Batch openA (control 67023133) vs openB: humanness +0.011 [-0.006, +0.029]. Janitor 0.387 -> 0.452. mop_mess 0.291 -> 0.427.
  - Full gym on HEAD: 1150 passed, 13 failed (this morning 1135/20). All 13 pass on their own, on both builds.
  - New tool tools/bot_gym/map_tiles.py: a map region as a grid and legend, no boot needed.
  - Not changed: Botany's set-downs (bucket 204, Robust Harvest 165 in a batch) and the engineers' RPED 103. Botany is already the most human job.
  - Not changed: two station map checks fail on Hippie (2 wrecked machines and a cracked fitting at round start). That's map content, not bot code.
- **Botany and engineer set-downs, late evening (a655003e pushed; hand-swap dropped).** Full gym on a655003e: 1147 passed, 18 failed, and all 18 passed on the runner's rerun.
  - a655003e: a botanist clears a nearly full bag between trays (the leisure duty hardly ever runs for one), and empty nutrient bottles go in the bin. The department RPED goes on the table by the techfab after a round, where it used to stay in hand all shift.
  - 8650ed7d: free_hand_for() empties the hand whose item has somewhere to go, keeping the RPED for the screwdriver.
  - Mechanism: set-downs per batch 1533 -> 1055, 2288 -> 1568, 2919 -> 1650. Bucket 208 -> 43, Robust Harvest 123 -> gone. The gym scenarios fail before and pass after.
  - Judge: three pairs gave -0.024, -0.004 and -0.023; pooled **-0.017 [-0.030, -0.004]**, a regression. It's all hands: active_full 0.244 -> 0.271, inactive_full 0.265 -> 0.315, both_full 0.135 -> 0.155. Every other feature nets about 0.
  - Almost all of that hand loss is in jobs the changes don't touch: heads, Security, Assistants (-0.10, -0.04 and -0.13 per pair). The jobs they do touch net about 0.
  - The hand-swap has a clear path to harm: it keeps whatever won't fit a bag in hand, and toolboxes (too big for a backpack) were held 2-3 times as often. **Reverted (f9a45c98).**
  - a655003e has no code path to the heads. The ablation pair (control vs a655003e alone) scored **+0.007 [-0.018, +0.032]**, its hands pull +0.10 where pair 1's was -0.12. The hands term swings about +-0.1 from batch to batch with which bots pick up toolboxes.
  - Pooled over its two pairs, a655003e is -0.009 [-0.025, +0.008], which the judge can't tell from the control. Set-downs halved again (2553 -> 1326). **Kept.** The hand-swap is dropped, and its patch is in bm3_runs/hand_swap_keep_unstowable.patch.
  - Underlying finding: things set down on the floor empty a bot's hands, and empty hands are what the judge rewards. Every fix that stops set-downs (stowing instead) gives fuller hands unless the item really fits somewhere. The real lever is bots carrying bulky things they don't need (toolboxes, extinguishers, a multitool), and heads wander with them in the control too (a Captain held an emergency toolbox 27% of the time).
- **Toolboxes carried between jobs (f0ba307e, pushed).** leaves_behind() kept anything that was storage, so with a full bag a toolbox or toolbelt went round in a hand from job to job: 6.6% of between-jobs time in batch setI, and a Captain held an emergency toolbox for a quarter of a shift.
  - Now a toolbox or utility belt is left like a desk lamp, on an adjacent table if there is one, unless the job works out of one (Engineering, Robotics). Engineers keep theirs.
  - Two pairs (control a655003e): toolbox and toolbelt time between jobs 6.6% -> under 0.3% and 3.0% -> under 0.3%. Anything in a hand between jobs 27.6% -> 23.8% and 22.8% -> 21.6%.
  - Humanness pooled +0.000 [-0.017, +0.017], hands pull +0.011. Tool fetches and give-ups mixed, within noise.
  - Gym: the new assistant scenario fails 2/2 before and passes after; hands 34/34. Full gym 1152 passed, 14 failed, all 14 passed on the runner's rerun.
- Tried and dropped: putting things away before sitting at a desk. sit_at_desk windows went 0.420 -> 0.394, worse; overall -0.010. Patch in bm3_runs/stow_before_sit.patch.
- Per-goal humanness on the landed build (batch pairJ): the biggest deficits are job_round 0.366 (1066 windows), have_drink 0.336, mop_mess 0.233 (333), sit_at_desk 0.385 (456). Wandering is 0.443. The new desk posts score a little under wandering, about -0.001 overall: kept as a job behaviour, noted here.

## Findings

- **The bartender's drop (work 34% -> 24% in bm2) was mostly run 6's explosion**, which wrecked the bar: 1189 "no path to the floor (Bar)" lines and 7 drinks. The other five runs served 193 drinks before and 168 after. Bartenders are idle 55-60% of the shift; the bar sign is the first new task for that.
- **The stress bench for the breach fix** (sent to the Off-tick subsystems session): spike lines 52 -> 24, and choose_breach_weapon/is_carried are gone from the spikes. The new spikes came from the recipe engine, fixed in e142d7f6.
- **Chemists hoard.** Mid-shift one carried a syringe gun, grenade casings, five beakers, a box of syringes, a cable coil and a cigarette butt. The chemistry bag works around it for pills; the hoarding itself is still open.
- **tg bug, not fixed:** the ChemMaster ignores a loaded pill bottle. In chem_master.dm ("create" for pills), `target_loc = drop_location()` should be the bottle.
- **Fit-upgrades share fell in bm2** (Scientist 62% -> 49%, fit_upgrades 9% -> 2%): 150 starts -> 97 over six shifts, with about the same parts fitted (11 -> 9). In bm3 Scientists are back at 52-53%. Not explained.
- **Cargo bounty dishes:** Cargo does ask the cook (2 asks in bm2_after), but both failed for lack of meat. When the cook does make one, it puts it on the kitchen counter ("for Ash, on the counter"). Only the bounty-help duty would carry it to Cargo, and hungry crew can eat it first. Not changed: rare, and it needs a two-bot scenario.
- **Another path still sets pills down:** chem_lab's `fill_syringes` in a later brew, with both hands and the bag full.
- **What fills a medic's backpack is beakers.** Per run, medics picked up 98 beakers and 24 large beakers in six shifts, mostly through `acquire_item_type` when `ensure_beaker` finds no empty one on it. That's about 6 or 7 per medic per shift, and the dirty ones stay in the bag. A rinse-before-fetch would fix it, but a carried dirty beaker can be a kept brew or a beaker order waiting to be delivered, so I didn't change it blind.
- **Not done: putting drinks in front of a customer sitting at the bar.** Bar stools can't be buckled (`can_buckle = 0`), so bot crew never sit at the bar, and only human players would trigger it.
- **Tried and dropped: the bartender wiping down the bar with the rag.** In this tg version a rag clicked on a table is put down on it (table attackby, any intent but harm). The wipe only happens on harm intent, as an attack on the table. That's not something a player does, so it isn't in.

## Gym failures that are not from tonight (fail in both builds)

- "chem picks: ... perfluorodecalin" times out.
- "collab: Botany asks for ammonia" times out.
- "chem: a knockout syringe in somebody it's fighting" times out.
- The two suit-grenade chem scenarios time out.
- Flakes under load: the burger order; "mutates bluespace tomatoes" (passes alone in 194 s).

## Rulings (you said "do them, don't ask me": decided as below)

1. **Security patrol of halls and common rooms:** kept. Players patrol a quiet shift.
2. **Lawyer's plea:** kept as dialogue only. Ending a brig timer early flushes the cell's trapdoor, and players' pleas rarely change a sentence.
3. **Medicine stock counts and forms** (GLOB.bot_medicine_uses): kept as built.
4. **Isopropyl's tox side effect** (from the Ethanol fix): kept.
5. **Non-medical crew taking from the medicine fridge within 20 tiles:** kept. Players do it.
6. **Engineering:**
   - Hippie's 3 mapped door frames: left as they are, as part of the map.
   - Open-access electronics on a rebuilt door with no recorded access: kept.
   - The 10-minute cut-off for a deliberate teardown: kept.
   - Room building: stays out. There's no free site on any map.
7. **Hungry crew asking the cook out loud:** kept.
8. **Botany handing out produce by setting it down:** kept.
9. **Crazy drug plants on the counter:** kept. Botanists put weed out.
10. **Bar sign names renaming the Bar area:** kept. It's the game's own sign behaviour, and bots read a renamed bar as the Bar.
11. **Chemistry bags:** the chemist's outfit is unchanged. Bags still come from the ChemDrobe.
12. **ChemMaster pill-bottle bug:** fixed (a tg change with hippie markers, see the commits).
13. **Landing:** bm2/merge + bm3/night go onto the latest origin/fast-atmos at the end of this session, after a full gym run, then pushed.

Files: batch logs in `hb3_night/data/logs/shift_batch/bm3_{before,after}`, numbers in `H:/HippieStationdeprecated2020-master/bm3_runs/` (turing.txt, loops_*.txt, ab_*.out).
