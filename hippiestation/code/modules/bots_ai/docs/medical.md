# Medbay: patients, surgery, cloning, blood, limbs and chemistry

Reviewed 2026-12-01 (bm5, branch `bm5/medical`). Plain English first, the code names after.

## What it looks like in play

- **Doctors** (Medical Doctor, CMO) go round Medbay: they let out whoever a sleeper or cryo tube has finished with, shock the freshly dead with
  the wall defibrillator (the body is dragged to the mount, the paddles never leave it), drag the badly hurt to a sleeper (epinephrine and
  dressings first), keep somebody in crit alive where they lie, bandage the walking wounded, put the pale on an IV drip, clone what the paddles
  couldn't save, and in the quiet set up the cryo tubes. A doctor with a hurt patient the sleepers can't take uses the operating table.
  A doctor goes to the people it knows of: seen, on a crew monitor in front of it, or called in. Anybody who comes across somebody down
  in crit calls them in for Medical, as they do the dead (`call_in_downed()`, `bot_playstyles.dm`).
- **Anybody badly hurt mid-job** (under half health, by `patient_needs_treatment()`) breaks the job off to see to itself (`mind_injuries()`,
  `goals/self_heal.dm`): the wander loop's own look only comes between jobs.
  With nothing to treat itself with and no sleeper or cryo tube it can get into, it walks to Medbay and waits up to two minutes for a
  doctor or a free sleeper (`try_wait_in_medbay()`), then not again for six minutes from when it got there. It radios for a
  doctor on arrival. The medics themselves don't.
- **The Chemist** makes the medicine for Medbay's smart fridge, what a doctor or a crew member asked for, a few things for itself (heals,
  and by playstyle knockouts, lethals and grenades), and whatever Botany or a saboteur's plan calls for. A doctor only does that when there is no chemist aboard.
- **A chemist works the way a player does:** an empty beaker (from its bag, a box on the table, the techfab, or a dirty one rinsed out at the
  ChemMaster), the ingredients poured with the dispenser's own buttons at the energy the screen shows, the heater, pressure chamber and centrifuge
  worked from their windows, the ChemMaster's transfer panel and create button, the pills gathered in a chemistry bag and put in the fridge.
  Where a machine is in use it waits its turn. When the dispenser is flat it goes and does something else for a while.
- **Virologists** breed one healing virus per shift (`capstone_virus.dm`). **Anybody who loses an arm** lies on an operating table and
  calls for a doctor or roboticist (`limb_replacement.dm`). **Anybody cloned** goes back for its things and into a cryo tube for the cloning
  damage (`cloning.dm`).

## Files (`hippiestation/code/modules/bots_ai/goals/`)

| File | What is in it |
|---|---|
| `treat_patient.dm` | The medical round (`try_medical_round()`), treating patients, defibrillator, escort to a sleeper or cryo cell, cryo setup, first aid in crit |
| `carry_casualty.dm` | Anybody bringing a casualty in: straight into a free sleeper if they can walk to one, otherwise through Medbay's door, with a call to the doctors. Somebody who's up again when help gets there is left be |
| `walk_in_clinic.dm` | A doctor who keeps hearing of people hurt far from any bed builds a sleeper in the hallway near them, looks in on it every few minutes, and says so on the radio if it's stolen |
| `medical_rounds.dm` | Letting out of sleepers and cryo cells whoever is dead or patched up; what the sleeper doses |
| `surgery.dm` | Tending wounds on an operating table; the tools and putting them back |
| `cloning.dm` | The scanner, console and pod; the clone's recovery in cryo and going back for its things |
| `give_blood.dm` | Blood pack, IV drip, putting a patient on it and taking them off |
| `limb_replacement.dm` | Lying on the table for a new arm; the prosthetic operation; Robotics printing a robot arm |
| `synthesize_medicine.dm` | The chemist's goal: what to make, the beakers (rinse, box, print), the hand-written three medicines, the ChemMaster, the fridge, the chemistry bag |
| `chem_lab.dm` | Brews in stages, the heater, pressure chamber and centrifuge, syringes, grenades, needles, what a chemist keeps for itself |
| `reaction_planner.dm` | Works out how to make any medicine from the game's own reactions; the dispenser's energy; requests; what Medbay is short of; a doctor taking pills from the fridge; the bar's drink planner |
| `capstone_virus.dm` | The Virologist's healing strain |

## How a bot comes to do this

- **Doctors and chemists:** `try_medical_round()` (treat_patient.dm) is asked from the wander loop every 5 to 15 seconds and chained from
  each goal's `on_success()` (`continue_medical_round()`). Its order is the triage order above. A Chemist goes straight to
  `synthesize_medicine`; a doctor falls through to it only with no chemist aboard (`bot_on_duty(list("Chemist"))`).
- **Crew requests:** "chemist, can I get some charcoal?" is the `chem_order` request kind (reaction_planner.dm). `attend()` notes the order in
  `GLOB.bot_chem_wants` and starts a batch; `retry_chem_request()` looks again every ten seconds for two minutes. An open order
  overrides the give-up wait (after the first two minutes) and a full fridge.
- **Demand:** a doctor who finds nothing in the fridge, or a cryo cell with no cryoxadone, calls `bot_note_chem_demand()`; the chemist makes that next.
- **Duties and requests elsewhere:** `new_limb` and `limb` request (limb_replacement.dm), `clone_recovery` and `reclaim_belongings` (cloning.dm), `healing_strain` (capstone_virus.dm), `await_doctor` (treat_patient.dm).

## The chemist's batch, step by step

`/datum/bot_goal/synthesize_medicine` (`resolve_target()` picks the recipe: a saboteur's or a cure's, an order, a request, what was
demanded, what is short in the fridge, what the chemist keeps for itself, then the three hand-written ones).

1. `ensure_chem_bag`: the ChemDrobe's chemistry bag, once a shift.
2. `ensure_beaker` (and `use_beaker` for a brew's numbered beakers), in a player's order: a clean one it carries; **a dirty one rinsed** at the
   ChemMaster (a gave-up batch's leftovers, or one set down in the lab: `rinse_beaker`); **a loose one, or a box of them**, taken
   (`acquire_item_type/beaker`); **a print at the techfab**, as many as the brew has beaker steps left (up to 3) and all taken in one trip.
3. `load_beaker_into_dispenser`: somebody else's beaker in the machine is taken out and set down on the side.
4. `dispense_ingredients` / `pour_units`: the screen is read first, for this stage and every pour after it (`brew_pours_after()`); a dispenser
   too flat for the brew is left to charge and said on the medical channel.
5. `run_chem_machine` for each heat, cool, press or spin: waits its turn if somebody's beaker is in the machine, or somebody has just claimed
   it (`claim_chem_machine()`, 90 s at most), steps back up to the machine if it is jostled off (also before it switches the machine off and
   presses eject, which otherwise drops the beaker on the floor: `recover_brew_beaker()` picks it up if that happens), and only counts the stage done
   if the beaker got where it was set.
6. `load_beaker_into_master` (waits for somebody else's batch to come out, takes a stale one out after 90 s) and `produce_medicine` (transfer
   to the buffer, the rest down the drain, whatever else is in the buffer from an earlier batch back into the beaker and down the drain too
   (`clear_leftovers()`), create pills or patches or a bottle, gather them in the bag). Each press is made from beside the machine: it steps
   back up first if it was jostled off (`settle_at()`).
7. `store_products`: the bag emptied into the fridge at one click, minus what the chemist keeps (`keeps_for_self()`).

Give-ups: each batch given up with none made since doubles the wait before the next (2, 4, 8, 10 minutes; `chemistry_giveups`). A dispenser
found flat again waits 2, 4, 8, 15 minutes (`dispenser_flat_finds`). Nobody asks for the goal while a wait is on (`chemistry_open_to_work()`).
The last 30% of the dispenser's energy (as the screen read the last time that chemist was at the machine, up to ten minutes ago) is kept for
orders, what a doctor went without and the chemist's own kit: no more stock for the fridge below it (`chemistry_reserve_only()`).

## Knobs

| Where | What |
|---|---|
| `BOT_MEDICINE_STOCK` 24 (synthesize_medicine.dm) | Pills and patches in the fridge at which Medbay has enough (five-minute wait) |
| `BOT_CHEM_RETRY_FIRST` 2 min, `BOT_CHEM_RETRY_LAST` 10 min | The wait after a give-up, and its ceiling |
| `BOT_CHEM_RESERVE` 0.3, `BOT_CHEM_SCREEN_MEMORY` 10 min | The share of the dispenser's energy kept for orders, and how long a look at the screen is trusted |
| `BOT_BEAKER_RINSES` 3, `BOT_BEAKER_PRINT_MAX` 3, `BOT_BEAKER_PRINT_WAITS` 15, `BOT_BEAKER_BOX_NEAR` 20, `BOT_BEAKER_LAB_REACH` 10 | Beaker supply (synthesize_medicine.dm) |
| `BOT_CHEM_QUEUE_WAIT` 90 s (`code/__DEFINES/~hippie_defines/bots_ai.dm`, "// bm5 medical") | How long a chemist waits its turn at a machine |
| `BOT_CHEM_MACHINE_LIMIT` 2 min, `BOT_CHEM_STEP_BACKS` 4 (chem_lab.dm) | The longest a machine gets, and steps back up to it |
| `BOT_FLAT_WAIT_FIRST` 2 min, `BOT_FLAT_WAIT_LAST` 15 min, `BOT_DISPENSER_RECHARGE_DS` 100 (reaction_planner.dm) | The flat dispenser's wait and the machine's real recharge interval |
| `BOT_PLAN_*` (reaction_planner.dm) | The planner's sizes and time slices |
| `BOT_TREAT_RANGE` 40, `BOT_DOWNED_RANGE` 60, `BOT_DEFIB_RANGE` 30, `BOT_TREAT_USELESS` 3, `BOT_TREAT_CHASES` 3 (treat_patient.dm) | How far a doctor goes; when it stops |
| `BOT_CRYO_BEAKER_LOOK` 2 min (treat_patient.dm) | How long it leaves the cryo tubes alone after finding no cryoxadone |
| `BOT_SURGERY_*`, `BOT_CLONE_*`, `BOT_RECLAIM_*`, `BOT_LIMB_*`, `BOT_BLOOD_WAIT`, `BOT_SLEEPER_DONE`, `BOT_STRAIN_*` | Their own files |
| config `revival_cloning` | Whether the console will clone at all |

## Gym scenarios

Files: `gym/scenarios_chem.dm`, `gym/scenarios_bm2_chem.dm` (the planner, requests, the station lab on the real maps), `gym/scenarios_medical.dm`,
`gym/scenarios_bm5_medical.dm` (this review's). The review's scenarios, by what they prove:

- Beakers: `only dirty beakers about`, `a box of beakers on the table`, `a grenade wants two beakers ... prints both`, and on the real
  Chemistry `with no loose beaker takes a box of them` (run it alone, with `MAP=hippiestation` or `MAP=metastation`).
- Waits: `the second batch given up in a row`, `a dispenser found flat for the third time`, `asked for a medicine while its wait after two give-ups is on`.
- Machines: `somebody else's beaker is in the heater`, `somebody else's batch is in the ChemMaster` (and the stale one), `knocked away from the heater` and `from the ChemMaster while it makes the pills` (0 of 3 runs before, 3 of 3 after),
  `a dispenser with energy for a brew's first pour and not its second`, `the beaker with the brew in it lying on the floor`, and `two chemists make
  sodium fluoride at one heater and one ChemMaster` (a crowd: before the review one of the two lost its batch, 0 of 3 runs; after, 3 of 3).
- Empty pills: `the ChemMaster leaves an empty pill with the batch` (a ChemMaster that makes one too many): 0 of 3 before, 3 of 3 after.
- The buffer: `somebody's charcoal left in the ChemMaster's buffer` (and with the machine left on destroy): before, every pill had 3.3 units of
  charcoal in it, 0 of 4 runs clean; after, 4 of 4.
- Doctors: `a doctor with nothing on leaves the medicine to the chemist` (and the one with no chemist), `only a beaker of water about for an empty cell`.

```
NOCOMPILE=1 tools/bot_gym/run_bot_gym.sh "chem:|chem planned|chem picks|collab:|cryo|doctor|clone|surgery|blood|limb" 1
tools/bot_gym/ab_gym.sh "<filter>" 2 hippiestation/code/modules/bots_ai/goals/synthesize_medicine.dm hippiestation/code/modules/bots_ai/goals/chem_lab.dm
```

(`chem: superboom ...` fails about one run in three, "bot died": a known flake. Scenarios that blow things up set fire to the arena beside them.)

## Known limits and open items

- **Medbay's dispenser makes about six units of energy a minute** at stock parts (every fifth 2 s tick gives 10 charge, ten charge a unit),
  against a thousand-unit cell: the shift-start burst of batches uses it up in the first ten minutes and then the chemists wait.
  Nothing swaps the cell, upgrades the parts or asks Science for them yet.
- A box of beakers is taken whole (it goes in the bag), not a few beakers out of it.
- `move_to` counts a corner of a machine as arrived when the route ends there, and the game's `Adjacent()` sometimes says no across a table.
  `run_chem_machine`, `produce_medicine` and the dispenser's eject step back up now (`step_back_up_to()`, `settle_at()` in `chem_lab.dm`); the
  other steps (`load_beaker_into_dispenser`) still log "can't reach" and fail. The corner counting is in `bot_goals.dm`/`bot_movement.dm`.
- Two `produced 0x ... pill` give-ups in bm5_ev1 were most likely a chemist jostled a tile off the ChemMaster between its first look and the
  create button (the machine's own `canUseTopic()` refuses from there). Fixed by the step back, but never seen in a run as such: the gym moves
  the chemist to prove it.
- The ChemMaster's buffer is the machine's, not the beaker's: what doesn't make a whole pill stays in it. A chemist now empties other
  reagents out of it before it makes its own pills (the same medicine left over stays and counts toward the batch). A saboteur's superboom
  doesn't bother.
- Medbay's techfab malfunctions on about one print in forty (`machinery/_machinery.dm`, Hippie's "scientist cremation": it sizzles, and a second
  and a half later sets fire to most of the tiles within four). The warning calls `bot_notice_sizzle()` (`bot_hazards.dm`), and a bot that can see
  the machine from within that reach and isn't in a fight drops what it's doing, walks out of sight of it (six tiles, for the hot air at the
  edge) and waits six seconds, then goes back to its errands (`try_step_from_sizzle()`, the same kind of reflex as the tesla's). Before, a chemist
  at the techfab stood in it, caught light and gave the batch up. It has about a second and a half, so a bot at the machine's far side still burns.
  The gym's other scenarios that print use `techfab/department/medical/steady` (`gym/scenarios_bm5_medical.dm`), which doesn't malfunction: two of
  them failed about one run in fifty on the fire before that. `chem: the techfab sizzles ...` forces it (a `.../sizzles` techfab malfunctions the once).
- `hollow_goals.py` flags a chemist's run of quick synthesize_medicine successes at one dispenser (bm5_after_1: Perry Nakata 9 in a row,
  Noel Abernathy 8). They are real: at a timewarp of 12.5 a batch with no heating takes about half a second of wall time, the dispenser and ChemMaster
  stand side by side so it hardly moves, and each ends in "produced Nx ... pill" with a different medicine (an empty fridge at shift start). A
  success with no "produced" line is an order's beaker (delivered to Botany by `drop_off`), a grenade or a syringe, not an early exit.
- The "empty last pill" was a log line, not a pill: `reagents/log_list()` printed "no reagents" whenever the transfer left its source
  empty, so the pill that emptied the ChemMaster's buffer was logged "transferred reagents (no reagents)" with its whole dose in it
  (read as 167 empty pills in 413 batches in bm5_after_1). Fixed in `code/modules/reagents/chemistry/holder.dm` (2026-12-02); the bots'
  own check found no empty pill in 324 batches of bm6_after_1. `produce_medicine` still counts the buffer, logs "made N of Xu" and throws
  away a pill with nothing in it, should a machine ever make one.
- A batch's idle time at the heater (a stood-still minute) is a player's wait for the temperature, but the batch scanner flags it.
- `hollow_goals.py` flags a batch every 13 game seconds at a timewarp of 12.5: that's a chemist at shift start filling the fridge, not a loop.
- The planner (`reaction_planner.dm`) is covered by the sweeps in `scenarios_bm2_chem.dm` (`tools/bot_gym/chem_sweep.sh`), not by this review.
