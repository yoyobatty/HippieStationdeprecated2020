# Bots in Science

Written for the 2026-12-01 bot review (branch `bm5/science`). Covers Scientists, the Research Director, Roboticists and
Geneticists, plus the engineers, medics and cooks who join the upgrade rounds. The code is `hippiestation/code/modules/bots_ai/goals/`.

## What it looks like in play

A shift in Science, as a player watching would see it:

- The Scientist unlocks the tech tree at the R&D console, node by node. What somebody asked for on the radio comes first, then
  better machine parts and the bluespace RPED, then the rest, cheapest first.
- It stocks the protolathe with sheets, prints stock parts and an RPED, then goes round the station fitting better parts into
  machines: Science's own lathes first, then Medbay, then everyone else. Engineers do the same at Engineering's techfab, and
  put better cells in the APCs.
- It takes the experiment scanner round for the research experiments, puts spare parts through the E.X.P.E.R.I-MENTOR, and
  puts what is worth points through the destructive analyzer.
- It runs the slime pens from the console (cubes, feeding, thinning out the commonest colour), sets off the useful extracts
  with plasma or water, and gives slimes the potions.
- It gets people into the nanite chamber and puts programs on the cloud; stops anomalies with an analyser and a signaller; and
  builds the toxins bomb from the burn chamber (about two minutes of game time once started; the user's ruling: "I've seen people
  do it quicker so they are perfect").
- The Roboticist builds medibots, cleanbots and one Ripley a shift, fits better cells to cyborgs and exosuits, and welds them up
  (`goals/robot_repairs.dm`, outside this area). The Geneticist works genes at the DNA console.

## Files

| File | What it holds |
|---|---|
| `goals/science.dm` | The research duty and goal, the node picker, the "research X" radio request, letting a visitor into R&D |
| `goals/rnd_bench.dm` | The bench: stock the lathe, print, collect, plan an upgrade round, fit it, the bluespace RPED, the departments' own rounds |
| `goals/rnd_analysis.dm` | The destructive analyzer for research, and the hand-outs printed for other departments |
| `goals/science_evidence.dm` | Asking Security for hidden-node items out of the evidence locker |
| `goals/rped_rounds.dm` | The RPED beyond machines: APC cells (engineers), cyborg and exosuit cells (roboticists), restocking vendors (cargo) |
| `goals/experimentor.dm` | The E.X.P.E.R.I-MENTOR: one trip, one sitting, a rest |
| `goals/experiment_rounds.dm` | The experiment scanner (the research experiments) |
| `goals/xenobiology.dm` | Slime pens: cubes, feeding, thinning, the processor |
| `goals/xeno_extracts.dm` | Extracts: set off with plasma or water, potions on slimes, what they made delivered. Also the staged-step base used by anomalies and others |
| `goals/nanites.dm` | The nanite chamber and its volunteers; programs to the cloud |
| `goals/genetics.dm` | The DNA console: monkey in the scanner, a gene worked out letter by letter, the activator |
| `goals/toxins.dm` | The tank transfer valve bomb, 21 stages, one shared record for every scientist |
| `goals/anomalies.dm` | Anomalies and reactive armour; also space vines, the Brand Intelligence machine and the traitor plasma fill |
| `goals/robotics.dm` | Medibots and cleanbots; also the shared `take_item/exact` and `walk_up_to` goals |
| `goals/mech_build.dm` | Building a Ripley |
| `goals/mech_upgrade.dm` | The diamond drill, by way of Science |
| `gym/scenarios_science.dm`, `gym/scenarios_bm5_science.dm` | The gym scenarios (older ones, and this review's) |

## How a bot comes to do this work

Nothing here is a reflex. It all starts from **duties** (`bot_duties.dm`): a duty is asked once its interval is up while the bot
has no goal, and its `try_start()` hands the bot a goal when there is something to do. Goals chain back to their duty when they
finish (`continue_goal_chain()`), so one errand runs into the next without waiting for the interval.

| Duty (name) | Who | Look every | Starts |
|---|---|---|---|
| research | Scientist, RD | 60-150 s | `research` |
| R&D bench | Scientist, RD | 15-40 s | the bench errands (below) |
| department_upgrades | most department staff | see `rnd_bench.dm` | `fit_upgrades` at the department techfab |
| analysing for research | Scientist, RD | 40-90 s | `science_handout`, `analyse_for_research`, `print_design/handout` |
| the research experiments | Scientist, RD (with the scanner) | 90-180 s | `scan_for_experiment` |
| experimentor | Scientist, RD | 40-90 s, then a 6 minute rest per sitting | `run_experiment` |
| xenobiology | Scientist, RD | 20-50 s | `xeno_work/*` |
| using the slime extracts | Scientist, RD | 30-70 s | `xeno_extract/*` |
| nanites, the first nanites | Scientist, RD | 30-70 s, 20-40 s | `run_nanite_chamber`, `upload_nanite_program`, `get_nanites` |
| the toxins lab | Scientist, RD | 6-15 s | the next stage of the bomb |
| dealing with an anomaly | Scientist, RD (urgent) | 10-30 s | `stop_anomaly`, `anomaly_armour` |
| asking Security for something to research | Scientist, RD | 3-6 min | the radio ask |
| robotics; better cells; building a Ripley; the diamond drill | Roboticist | 40-90 s; 20-60 s; see the file |  `build_medibot`/`build_cleanbot`, `fit_robotics_cell`, `build_ripley`, `build_ripley/diamond_drill` |
| putting better cells in the APCs | Engineers (keen) | 1.5-4 min | `apc_cell` |
| restocking the vending machines | Cargo | 30-90 s | `restock_vendor` |
| genetics research | Geneticist | 60-120 s | `research_genes` |

Intervals are `interval_min`/`interval_max` on each duty, in deciseconds in the code. A work duty is looked at sooner by a keen bot and
later by a slacker (x0.6 to x1.6, `next_look()`). The one **request** is "research X" (`/datum/bot_request_kind/research` in `science.dm`): a keen scientist puts it
first, a lazy one says "come and do it yourself" and lets the asker in.

## The main goals

- **Bench** (`rnd_bench.dm`): shut an open panel, sync the console, stock the lathe, print an RPED, collect prints, plan a round of
  up to 8 machines, print what it needs, fit nearest first. Each machine is `take_rped`, `move_to`, then three clicks
  (screwdriver, RPED, screwdriver). The RPED is one per department at a time (`department_rped_in_use()`), carried in a hand, and
  left on the table at the end, or wherever in the department its holder is once there's no round on (`leaves_behind()`). What's in the
  other hand and has no room in the bag goes down before the round, not the RPED at each machine.
- **Experimentor** (`experimentor.dm`): `carry_subject` takes up to 3 different parts lying within 8 tiles of each other (the first
  goes in the bag), the paced step loads each, runs up to 3 of the 6 tests, ejects it, loads the next; then the machine is left alone
  for 6 minutes. A strange object only ever has the "discover" test.
- **Toxins** (`toxins.dm`): `next_goal()` lists the 21 stages. A failed stage is tried 3 times, then the lab rests 5, 10, 20 minutes
  and the fourth round gives it up for the shift.
- **Slime extracts** (`xeno_extracts.dm`): stages reagent, dropper, extract, drop, collect. The grinder comes with its own beaker, so
  it grinds into that. A bot with full hands puts the spares in the bag or down for a moment before starting.
- **Xenobiology** (`xenobiology.dm`): the console moves slimes; nobody goes in a pen. A live slime never leaves it.
- **Nanites** (`nanites.dm`): two people: the operator asks round the department, the volunteer steps in; or the scientist steps in
  itself and asks on the radio.
- **Genetics** (`genetics.dm`): the gene is read the way a player reads it, pairs A-T or G-C; both letters hidden is a guess or the joker.

## Knobs

Defines at the top of each file (`#undef` at the bottom). The ones worth turning:

- `science.dm`: `BOT_RESEARCH_WANTED_FOR` (how long a radio request stays at the front); `GLOB.bot_parts_research`,
  `GLOB.bot_research_priorities` (the order).
- `rnd_bench.dm`: `BOT_ROUND_MACHINES` (8), `BOT_RPED_KEEP_SPARES`, `BOT_RPED_LOW_ROOM`, `BOT_RND_LOW_SHEETS`, `BOT_BRPED_RANGE`;
  `GLOB.bot_upgrade_order` (what gets upgraded first).
- `experimentor.dm`: `BOT_EXPERIMENT_BATCH` (3), `BOT_EXPERIMENT_PILE` (8), `BOT_EXPERIMENT_SITTING` (3), `BOT_EXPERIMENT_REST` (6 min).
- `toxins.dm`: `BOT_TOXINS_SETTLE_IN` (5 min into the round), `BOT_TOXINS_TRIES` (3), `BOT_TOXINS_REST`, `BOT_TOXINS_ROUNDS` (4),
  and the pressures and temperatures the bomb is built to (they are measured, see the header and `gym/ttv_bench.dm`).
- `xenobiology.dm`: `BOT_XENO_PENS_FULL` (5), `BOT_XENO_LOW_CUBES`, `BOT_XENO_FEED_GAP`.
- `nanites.dm`: `BOT_NANITE_HOSTS` (8), `GLOB.bot_nanite_programs` (what goes on the cloud, in order).
- `robotics.dm`: `BOT_ROBOTICS_PER_SHIFT` (3), the "enough medibots/cleanbots" counts. `mech_build.dm`: `BOT_RIPLEY_AFTER`, `BOT_RIPLEY_REST`.

There are no config entries or world params of its own. `-params` for Bot Shifts are in the bot-ai-testing skill; `bot_shift.dm` has the
per-shift checks for this area (`counted` checks such as "experiments run", "slime extracts used").

## Gym scenarios

Science scenarios are in `gym/scenarios_science.dm` (older), `gym/scenarios_bm5_science.dm` (this review), `scenarios_robotics.dm`,
`scenarios_mech.dm`, `scenarios_genetics.dm`, `scenarios_capstone.dm` (diamond drill), and a few bomb ones in `scenarios_bm_antags.dm`.

```
NOCOMPILE=1 tools/bot_gym/run_bot_gym.sh "science:|scientist|xenobiology|upgrades:|roboticist|nanite|geneticist|anomaly|experiment|toxins|slime|research" 1
tools/bot_gym/ab_gym.sh "spare parts lying together" 3 hippiestation/code/modules/bots_ai/goals/experimentor.dm
```

This review's scenarios (all fail on the code before, pass after):

| Scenario | What it proves |
|---|---|
| science: spare parts lying together all go to the experimentor in one trip and one sitting | the batch, not three trips |
| xenobiology: hands and bag full, it still sets off the extract ... | no juggling three things in two hands |
| upgrades: a wrench in its other hand is put away ... | the RPED isn't put on the floor for each machine |
| toxins: a stage that keeps failing is rested longer each round ... | the back-off and the give-up |
| robotics: the Ripley chassis printed into a nook is dragged out into the lab before it's built | the chassis ends on a tile with three or four open sides (0 of 2 before, 2 of 2 after) |

Wrap every dm.exe and dd.exe run in the shared slot script when other agents are working. Thirty-odd scenarios on one server share
globals and the heavy ones ("an RPED full of old parts", "upgrades: ... bluespace RPED ...") can time out under that load: they pass alone.

## Known limits and open items

- **The toxins chamber isn't in the gym.** Only a Bot Shift proves the bomb (`tools/bot_gym/run_shift_batch.sh`). A one-off run of the
  whole duty on the Hippie map (a station-wide scenario, `MAP=hippiestation`) gets through stage 12 in 45 seconds.
- **Toxins stage 10 in a shift** (`bm5_ev1` run1: the hauled plasma canister, nine failures): the route from Toxins Storage back to the
  Mixing Lab came back empty at once ("pass 1 ... 0 nodes", for the port tile and all four tiles round it) half a second after the same
  bot, with the same ID, had walked out of the lab. The gym run, with the same canister and port, places it in ten seconds in both the
  old and the new code, so it is something in a shift's state (a door, a path cache) and not the toxins code. Not found. The canister
  is now the one nearest the port, and the stage gives up after four rounds.
- **Lathe fires.** Upgraded lathes can malfunction into a 4-tile fire (Hippie's `process_malfunction`, a roll per item printed): scientists
  stand by the lathe while it prints and burn (9 of 19 `collect_prints` give-ups in the review batch). Only engineers have the boot that
  prevents it. Not addressed.
- **Barefoot loop (core, not this area).** A scientist went barefoot-and-back 31 times in 2.5 minutes (`bm5_ev1` run12, Nico Faulkner):
  `goals/own_upkeep.dm`'s shoe fetch picks a pair up, `tidy_hands()` leaves clothing it has no bag room for, the duty fetches it again.
- **Traitor scientists** whose health sensor is behind Medbay's doors take a timer instead (item 9 below); one that can't get any trigger
  gives Toxins up after four rounds.
- **Metal.** Printing in Robotics and Science draws on one silo; when it runs short the roboticist now doesn't start limb prints it can't finish,
  but it still doesn't ask Mining for metal the way the lathe's bench does.
- **Roboticists** spend about 70% of a shift with no goal: three robots a shift each, one Ripley, and the cell round. Cyborg building
  from parts, and Odysseus/Gygax/Durand, are not done.
- **Geneticist** monkeys wander off while dragged and block each other (five give-ups in eight minutes in one shift, then it works).
- `anomalies.dm` holds space vines, the Brand Intelligence machine and the plasma-tank fill because they were added there. They
  belong with other departments' files and weren't moved (the review forbids moving code between files).
- The experimentor's tests are chosen at random per item type and remembered globally (`GLOB.bot_experiment_notes`); a part tried by one
  scientist isn't tried again by another until its six tests are gone. Machine mishaps (fire, shock) still happen to whoever is by it.

## What changed in the 2026-12-01 review

1. Experimentor: one trip and one sitting for up to 3 parts, then a 6 minute rest (was a part a trip, seven or eight trips in nine minutes).
2. Slime extracts: the stage order and the grinder's own beaker (was three things in two hands, given up four times in 12 minutes).
3. RPED rounds: the other hand's item put away (was the RPED on the floor for each machine, 33 pickups in four minutes).
4. Toxins: a stage that keeps failing rests longer each round and is given up after four (was every five minutes, forever).
5. Reach checks: the anomaly, nanite, experimentor and xenobiology duties don't start on something the bot has no way to walk to (each was
   a give-up loop in the batch; the anomaly one also sent the scientist for a signaller from Technical Storage, setting its alarm off).
6. Nanite volunteers let themselves out after a minute if the operator never comes (they sat shut in); destroyed vending machines leave
   the restock list (a hard delete).
7. Limbs for Medbay (`bot_collabs.dm`, the social agent's file): one set between all the roboticists (skip a limb Medbay has or another
   roboticist has claimed), no print started without metal for it, a longer rest after each give-up.
8. Readability: entry-point headers, doc comments where the name doesn't say it (units, caps, traps, evidence), named defines in
   `toxins.dm`, `rnd_bench.dm` and `rped_rounds.dm`; the robotics assembly steps catch runtimes.
9. Toxins: a traitor scientist who can't lawfully reach the Medbay health sensor builds the bomb on a timer, the way a player would (was a
   give-up every round); canisters are taken from the one nearest the port they go on.
10. Ripley chassis: a frame that comes out of the fabricator in a nook (fewer than three open sides) is dragged to open floor in the lab
    before the first part goes on (`open_spot_for_chassis()`, `/datum/bot_goal/move_chassis`). The finished frame is dense, and a
    roboticist on the wrong side of it was shut in (14 "can't get past the Ripley chassis" events, 8 give-ups in the batch).
11. Waits that never ended: the analyzer scrap step, the bluespace RPED walk, vine cutting and the rogue-machine smash waited with no limit
    (`max_clicks` doesn't count a step's waits). Each now gives up after a minute (`BOT_RND_WAIT_LIMIT`, `BOT_CHASE_WAITS`).
12. Spacevine (`code/modules/events/spacevine.dm`, a tg file, marked `// hippie` and listed in `changes.md`): a vine is deleted by heat only.
    It was deleted by any air processing at any temperature, which also made the three "vines:" gym scenarios pass at 0 seconds.
13. Robotics: the medibot and cleanbot assembly steps share `assemble_robot` (no behaviour change).

The scenarios for 5-7 are in `gym/scenarios_bm5_science.dm` too: "a flux anomaly it has no way to ...", "a nanite console it has no way to
...", "a spare part in a room it has no way into ...", "a slime console it has no way to ...", "asked into the nanite chamber and the operator
never comes ...", "a vending machine on the restock list that's destroyed leaves the list", and the three limb ones ("Medbay already has the
limbs lying there", "another roboticist is already printing Medbay's right arm", "no metal for a limb").
