# Engineering and the silicons

Engineers keep the station running and put it back together: they start the engine, look after the power, the pipes and the doors,
and rebuild what a bomb took. Atmospheric Technicians do the air. Roboticists weld cyborgs. The AI and the cyborgs are a separate,
smaller kind of bot (no brain, no goals) that does what a player AI and a player cyborg do from their own consoles and modules.

This file is for a casual reader and for the next maintainer. The code is in `hippiestation/code/modules/bots_ai/goals/`; the
header of each file says the same things more briefly, and what a bot is allowed to do is in `GOAP_REFERENCE.md` and the user's
rulings (`project_bot_playstyles.md`).

## What you see in play

- At round start the engineers kit up (insulated gloves, the Chief Engineer's cloak), then work the engine's checklist in the order a
  guide gives it. On a **supermatter** map: nitrogen on the loop, the pumps up, the chamber's air alarm, the collectors loaded, then
  the emitters. On the **tesla** maps (Hippie Station, Ministation): the accelerator's parts, the SMES units, the emitters, coils and grounding
  rods, the field generators, and only then the accelerator, with the shutters shut behind them.
- Atmospheric Technicians switch the room's air loop on and keep it that way (a saboteur's flicked pump is put back).
- Through the shift, whoever's free sees to what's broken, nearest first and one engineer to a thing: APCs, wrecked machines and
  consoles, pipes, floor tiles, cameras, door and firelock frames, fire alarms, telecomms, windows, walls, holes in the hull (then
  the room's air is brought back with a canister), the gravity generator, the solars. They ask the AI, or call for somebody with
  access, to be let into a room their ID doesn't open.
- A few Assistants (about one in twelve) pitch in on hull holes, windows and fires, and bring metal and glass to where an engineer
  is at work.
- The AI answers doors, calls out wanted people it can see on camera, reports bodies and criticals on the crew monitor, calls fires,
  breaches, low pressure and fights, and bolts a killer in a room. It turns a satellite room's turrets off for somebody coming in whose
  ID opens the room's doors (MiniSat access, or the door's own: MetaStation's Antechamber opens for engineers on their way to telecomms),
  and back on half a minute after they've gone (the core's and the upload's stay on). Cyborgs do their module's work (a medical one hurries to the
  hurt, an engineering one patches the hull and mends windows, a janitor one cleans, a security one stops the wanted) and go to a
  charging station when they run low.
- Rarer: a bot in a bin to escape (disposals), a Scientist building a motion alarm or a drone (circuits), a traitor's drone.

## Files

| File | What it holds |
| --- | --- |
| `engineering_projects.dm` | The upkeep duties: APCs, wrecked machines, pipes, floors, cameras, door and firelock frames, telecomms, fire alarms, the wiring walk |
| `setup_tesla_engine.dm` | The tesla engine's checklist (accelerator, emitters, coils, rods, field generators, SMES), and the stray singularity generator |
| `setup_supermatter.dm` | Starting the supermatter in the guide's order, and answering a crystal in trouble (emitters off, the loop back on, the vents open) |
| `setup_atmospherics.dm` | The Atmospherics pumps kept in the state the air loop wants |
| `atmos_reair.dm` | Bringing a canister of air to a room whose hole has just been shut |
| `repair_damage.dm` | Windows, walls (and reinforcing them), the way in behind a door, the blue alert, the gravity generator |
| `repair_hull.dm` | Holes in the hull: a rod, then a tile, suited up first |
| `repair_cables.dm` | Broken power cables: the bit left behind, the coil's layer, the plating |
| `team_repairs.dm` | Helpers (Assistants) and the call for engineers that goes to a team |
| `solars.dm` | Setting the solar consoles to track the sun; the PDA light in the dark |
| `engineer_gear.dm` | Insulated gloves, the Chief Engineer's cloak, Security's belt: worn early |
| `disposals.dm` | Getting out of a room by the disposal bin, and putting somebody in one |
| `circuits.dm` | Science's integrated circuits: a printer, designs as save strings, a motion alarm, a greeter, a pocket pal |
| `circuit_drones.dm` | A traitor Scientist's special delivery and hunter drones, and the crew's answer to an armed one |
| `silicon.dm` | The AI and the cyborgs: bodies, the think loop, speech, doors, laws, a cyborg's walking and its module's jobs |
| `silicon_work.dm` | The rest of a cyborg's work: posts and rounds, charging, hull and windows, fires, litter, lights, and the subverted |
| `silicon_ai_watch.dm` | What the AI watches for between requests: fires, breaches, pressure, fights, the crew monitor, the shuttle |
| `silicon_ai_turrets.dm` | The satellite's turrets: off for visitors with business there, back on after; a bot holds short of live ones |
| `robot_repairs.dm` | A roboticist's welder on a cyborg or exosuit, and the cyborg's trip to Robotics |

## How a bot comes to do this work

There are four ways in. None of them knows anything a player at the same place wouldn't (alarms have a delay; a thing in sight is
known at once).

1. **A duty** (`/datum/bot_duty`, `bot_duties.dm`): a job list and a timer. When the bot is idle and the timer is up, `try_start()`
   asks a `find_*()` proc for the nearest thing it has heard of and can get to, and assigns a goal. The engineering ones are:
   `apc_upkeep`, `rebuild_machines`, `fit_pipes`, `lay_floors`, `fix_cameras`, `finish_doors`, `finish_firelocks`,
   `fix_firealarms`, `telecomms_upkeep`, `wiring_walk` (engineering_projects.dm); `supermatter` (setup_supermatter.dm);
   `repair_windows`, `rebuild_walls` (repair_damage.dm); `patch_hull`; `reair_room`; `solars`; `fetch_for_engineers` (helpers);
   `repair_robots` (urgent); `circuitry` and `circuit_gadget`; `stuff_in_bin`. Each repair goal is `lawful` (the ID's doors only)
   and `exclusive` (one engineer per target), fetches what it lacks once each, and a thing it can't reach is let be for three or
   five minutes. A wreck wanting a part that's nowhere to be had is let be ten (`rebuild_machine`'s `missing_part`,
   `BOT_UPKEEP_NO_PART_REST`), and the log names the part.
2. **An urgent duty that interrupts** whatever the bot is doing: `crystal_emergency` (a failing crystal), `engine_alarm` (the
   tesla's emitters down), `gravity` (the generator off), `raise_alert` (the heads, blue alert).
3. **The brain's idle checks** (`bot_brain.dm`): `try_engineer_gear_round()` every 30-60 s, `try_cable_repair_round()`,
   `try_engineering_round()` and `try_atmos_round()` every 5-15 s, and `mind_the_dark()` for everybody. These hand the bot the
   first goal that has a target and chain the next one when it's done (`continue_*_round()`).
4. **A request**: an engineers' call (`/datum/bot_request_kind/engineer`) goes to every free engineer and the two nearest
   helpers (`bot_offer_team()`); a "let me in" call is what an engineer makes at a door its ID doesn't open.

A silicon is different. `bot_spawn_silicons()` makes the AI and the cyborgs at round start; each has a `think_loop()` of its own,
runs `think()` every two seconds (a walking cyborg: once a step), and hears through `/mob/living/silicon/Hear()`. A cyborg's
`think()` goes through, in order: out of a beam or a pool, the tube, charge, repairs, its master (if emagged), its laws, a flee, a
follow, a carry, its module's job, its rounds. There are none in a Bot Shift unless asked (`bot-silicons=N`, or `BOT_CREW_SILICONS`
in a live round).

## The main goals and their steps

- **Start the supermatter** (`setup_supermatter`): `next_sm_job()` gives the first of: emitters off for a crystal in trouble;
  a nitrogen canister wrenched on its port (dragged there if it must); the loop's pumps on and turned up; the bypasses shut; the
  filters up; the chamber's air alarm set, its vents opened again if a siphon or a cycle has shut them (never a purge: it kept the cold gas out); each collector given a plasma
  tank and switched on; and last the emitters, which `engine_room_ready()` won't let anybody fire until the rest is done. Steps:
  walk to it, stand clear of an emitter's muzzle, do the one thing (`sm_work`), then the next job at once.
  For a crystal in trouble with the part in bad air, an engineer goes in in the engineering hardsuit they have on (`goes_in_hardsuit()`),
  not a radiation suit, which has no path through a room without air.
- **Start the tesla**: remove the stray singularity generator (behind a poddoor, by its button), SMES to full, assemble the
  accelerator part by part with the real tools, emitters, coils and rods wrenched (a rod shoved on to lattice is dragged back to
  the floor), field generators, then the accelerator once `containment_steady()` has held for 20 s; the shutters last.
- **Emitters and their beams**: a bot switches an emitter through the emitter's own switch (`switch_emitter()`, `bot_hazards.dm`), so
  the singulo investigate log, game.log and the admins see who turned it on or off and the prints are on it. They set `active`
  themselves before, and a traitor that switched off the tesla's four emitters left nothing but "lost power" (Bot Shift watch5 run9:
  the field failed five minutes on and the ball took the SMESes and gravity). The routes to work go across lines of fire (the top of
  `bot_hazards.dm`): about to step on to one from outside it, a bot waits at the edge for a shot to go by and crosses behind it
  (`beam_wait()`, 12 s at most), and the way out of a tesla's reach never ends on a beam (`bot_way_out_of_zap()`). 131 beams were taken
  in the 60 shifts of watch1-5, two a shift, most on the tiles in front of Hippie Station's two south emitters.
- **Floors**: tiles it can walk to lawfully, else metal to make them from. With neither, floors rest (`none_to_be_had()`,
  `floor_work_blocked_until`) rather than the next tile of the same hole being tried.
- **Windows**: walked to and put in from the side `window_side()` picks: not space, and not a pocket the window would shut the bot
  up in. With no such side, or no way to it, the window's left.
- **APC, machine, floor, door and the like**: read the thing's state before every click and do what a player does next
  (`apc_next_action()`, `machine_next_action()`, ...), so a job picks up wherever somebody left off. A click that isn't taking
  (the same one four times) is left.
- **Hull hole** (`patch_hull`): suit up if the air's gone, make a rod and a tile from metal (or fetch ready-made ones), a rod on the
  space tile for a lattice, a tile on that. The room's air is then brought back (`reair_room`).
- **Cable break** (`repair_cable`): a bit of cable on the plating, the coil's layer set, a click. Engineers hear of a break 30-90 s
  after it, at once if it's near the tesla.
- **Out by the bin** (`flush_self`): shut in and asking a few minutes, or running from a fight with a bin right there: climb in, wait
  for the flush, walk out where it lands. Only to a bin whose pipes end on a floor with a way on.
- **The AI**: `door_requested()` / `consider_door_for()` (Law 1, then the AI's own strictness, then restricted areas), `watch_*()`
  for what it sees, `lock_down_around()` for a nanosuit or a killer, `watch_shuttle()` for a crew gone.

## The knobs

Defines at the top of each file (all `#undef`'d at the bottom): the timings, ranges, counts and thresholds are named there, each with a line on what it is. The ones worth knowing:

| Define | File | What |
| --- | --- | --- |
| `BOT_SM_REACH`, `BOT_SM_EMITTERS_NEEDED`, `BOT_SM_COLLECTORS_NEEDED`, `BOT_SM_CANISTERS_WANTED` | `setup_supermatter.dm` | How far from the crystal its parts are, and how many are wanted |
| `BOT_EMITTER_SIDESTEP_MAX` | `setup_tesla_engine.dm` | The longest walk from an emitter's muzzle round to its side (6 steps) |
| `BOT_SM_RETRY_MIN/MAX/STEPS` | `setup_supermatter.dm` | The wait after a give-up on a part (1-2 minutes, times the number of give-ups, up to four) |
| `BOT_SM_EMERGENCY_REACH` | `setup_supermatter.dm` | How far a failing crystal calls an engineer |
| `BOT_CAGE_PATIENCE` | `code/__DEFINES/~hippie_defines/bots_ai.dm` | How long the accelerator waits for a loose coil or rod (5 minutes) |
| `BOT_APC_NOTICE_MIN/MAX`, `BOT_WRECK_NOTICE_MIN/MAX`, `BOT_CABLE_NOTICE_DELAY_*` | `engineering_projects.dm`, `repair_cables.dm` | How long before the engineers hear of a break they can't see |
| `BOT_REAIR_WINDOW/BELOW/UP_TO` | `atmos_reair.dm` | A hole shut within 10 minutes, a room under 80 kPa is aired to 95 |
| `BOT_CIRCUIT_SETTLE_IN`, `BOT_CIRCUIT_REST`, `BOT_CIRCUIT_MAX_*` | `circuits.dm` | When a Scientist starts on circuits, and how many of each there are |
| `BOT_SILICON_TICK`, `BOT_AI_WATCH_GAP`, `BOT_AI_REPEAT` | `silicon.dm`, `silicon_ai_watch.dm` | How often a silicon looks, and how soon it calls the same thing out again |
| `BOT_BORG_REPAIR_WAIT/REST` | `robot_repairs.dm` | A dented cyborg waits five minutes in Robotics for a welder, then works for ten before it asks again |
| `BOT_SHUT_IN_BIN_AFTER`, `BOT_BIN_RIDE_WAIT`, `BOT_BIN_ESCAPE_REST` | `disposals.dm` | The bin as a way out |

Config and world params: `BOT_CREW_SILICONS` (config) and `bot-silicons=N` (a Bot Shift) set how many silicons there are. Nothing
else here is configurable.

## The gym

Scenarios that cover this area (all in `hippiestation/code/modules/bots_ai/gym/`): `scenarios_engineering.dm`,
`scenarios_bm2_engineering.dm`, `scenarios_bm5_engineering.dm` (this review), `scenarios_silicon.dm`, `scenarios_silicon_work.dm`,
`scenarios_disposals.dm`, `scenarios_circuits.dm`, `scenarios_solars.dm`, `scenarios_robotics.dm`, `scenarios_sabotage.dm`, and some
in `scenarios_blob.dm` (the engineers' blob emitter).

```
NOCOMPILE=1 tools/bot_gym/run_bot_gym.sh "cyborg:|supermatter|tesla|emitter|atmos|solar|disposal|circuit|drone|hull|window|wall|APC|cable|gravity" 1
```

About 260 scenarios, under a minute. A fix is proved with `tools/bot_gym/ab_gym.sh "<name>" N <the fix's files>` (before from HEAD,
or `REV=<commit>`). The scenarios the 2026-12-01 review added (`scenarios_bm5_engineering.dm`): an emitter whose only open side is its
muzzle is switched on from there with a way off the line (and left alone in a one-tile alcove), two pumps side by side are switched a
click apart, a dented cyborg waiting in Robotics gives up the wait (run that one alone: Robotics' tiles are one list for the whole
level), and, on the real map, the third of MetaStation's emitters is switched on from behind it with the other two firing:
`MAP=metastation tools/bot_gym/ab_gym.sh "third is switched on from behind it" 1 <the goals files>` (station-wide: by name only, and
recompile before any `NOCOMPILE=1` run of the testbench scenarios afterwards).

## Known limits and open items

- **Silicons have no shift evidence.** The Bot Shift batches run none, so the AI and the cyborgs are covered by the gym and by
  reading only. A live round with `BOT_CREW_SILICONS` is the way to see them.
- **The supermatter's third emitter** (Meta, `bm5_ev1` run 10): the laser room is narrow (x 175-178, y 148-160) and its beams turn at
  reflectors, so an emitter's muzzle can become a pocket the other emitters' beams shut in. An engineer now plans where it will stand
  before it sets off (`emitter_approach_steps()`): the tile beside or behind the emitter, not the muzzle, off the lines of fire up now.
  At a muzzle with no side to go to it lights the emitter from there only with a free tile beside the muzzle to step to; with none (a
  one-tile alcove) it leaves the emitter, and waits longer after each try. Proved on the real Meta (`MAP=metastation`, scenario
  "emitter: in MetaStation's laser room with two emitters firing..."). An emitter isn't the next to be lit while somebody stands on the
  straight run out from its muzzle (`emitter_line_occupied()`). Nobody clears the room before the first emitter goes on, though: an
  engineer already in the middle of a route through the beam zone when the first beam goes up is still caught.
- **Per-bot memory.** Failures are remembered per engineer (`failed_engine_parts`, `machine_blocked`, ...), so three engineers each try
  a thing that can't be done. The wait grows for the supermatter's parts only.
- **Wreck lists are global and only grow.** `GLOB.bot_wreck_alarms` and the cable and hull lists key by REF or turf, which is cheap,
  but nothing prunes the REF keys of destroyed things.
- **A cable break's claim** (`GLOB.bot_cable_breaks[T]["claim"]`) holds the claiming brain, not a weakref; `bot_requests.dm` reads
  it as a brain, so it can't be changed from here.
- **Station-wide scenarios fight each other.** The three that swap `GLOB.main_supermatter_engine` for their own crystal (`hazards: somebody shut in
  by a crystal's radiation...` and the two `supermatter: ... a radiation suit goes on first`) fail when run in the same server and pass
  alone (`NOCOMPILE=1 tools/bot_gym/run_bot_gym.sh "<name>" 1`).
- **Fixed in the review, in other areas' files:** an engineer hauling a heavy thing no longer gives the errand up after a second of
  waiting for somebody in the way (`haul_waits_on()`, `bot_movement.dm`, guard in `try_clear_obstruction()`, `bot_items.dm`; the
  movement review fixed the same bug, and the merge kept its version), and one taking plasma for a blob emitter's generator is no longer left with all thirty sheets because the crate
  shut behind it (`take_what_fuel_is_needed()`, `goals/blob.dm`).
- **Seen in the batch:** engineers configured the same SMES two or three times over a few minutes (`configure_smes`, runs 7 and 11).
  That is real re-tuning, not a loop: a Science `fit_upgrades` goal (`rnd_bench.dm`) upgraded those very SMES units with the part
  exchanger a few seconds before each second configure (run 7: Parker Osei at 08:06.97 and 08:20.84, Riley Osei's `input to max` at
  08:07.83 and 08:21.97), and an upgraded SMES has a higher maximum, so it is set again. The part-replacer churn itself (an engineer
  picked it up 33 times in five minutes in run 8) is the science agent's.
