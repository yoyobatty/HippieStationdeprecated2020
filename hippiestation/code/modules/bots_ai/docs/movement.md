# Bot AI: movement, doors, hands, hazards and self-care

How bots walk, get past things, carry things and look after themselves. Written for somebody who has not read the code. The rule for the
whole area is the user's: a bot does what a player does with the same tools, at a player's pace, knowing only what a player would know
(`feedback_bot_behavior_must_be_human_like`). When something here looks odd in play, ask "what would a person do?" first.

## What it does in play

- **Walking.** A bot picks somewhere to go, works out a route over doors its ID opens, and walks it a tile at a time at the speed a person
  walks. On a stroll it stops now and then to look at who is about and runs a step past a corner. It goes round a live containment field,
  fire, an emitter's beam, a tesla ball's reach, broken glass if it has no shoes, a slippery floor it has noticed (not every one: it
  sometimes slips, as people do), and the open water of the pool.
- **Doors.** A shut door is opened with the card, or its exit button is pressed, or (for a bolted one) its access button. Failing that,
  and only on a walk that is allowed to force things, the bot pries it with a crowbar or jaws, wire-hacks it (gloves on, screwdriver, then
  multitool), unwelds it, or smashes it with a fire axe. Medical never hacks into Security: a doctor asks the AI or an officer over the
  radio and waits. An everyday errand or a stroll that finds a door shut to it goes another way and, after a failure, leaves that room
  alone for two minutes. A traitor's emag goes through a door its ID doesn't open, never a bolted one (`swipe_door()`, the airlock
  `CanAStarPass()`): on a bolted airlock the card leaves it shut, bolted and dead for good, and an emagged airlock never opens again.
- **Another way.** When a job runs out of ways to do it because there's no way there, or the tool it needs isn't to be had, the bot looks
  for another way before it gives up (`foundation/another_way.dm`). For a way that's shut it asks to be let in, through up to three doors,
  or gets a card from the HoP when it's covering that job. For a missing tool it takes a stand-in (a kitchen knife for a scalpel), makes one
  from metal, prints one, borrows one off somebody close by, or asks to be let in to where one is. The quickest goes first. With nothing
  left it puts the job aside and goes back once its card opens the doors or it has the tool. Jobs opt in with `let_in_for`: unloading
  crates, mopping, clearing bad air and APC cells so far. Any job that sends for a tool gets the tool half. `tools/bot_gym/another_way.py`
  lists every case in a shift batch. A borrowed tool is a loan and goes back (`bot_loans.dm`), and a player stood close by is asked for one
  too. An APC with no cell and none to be had gets one out of a room that matters less, with nobody in it (`foundation/spare_cell.dm`,
  `bot_power_rank()`): Medbay off the library, never the Brig. The engineer says so on the radio, and the library is then next in line.
- **Shut in.** A bot that can't walk out (`is_shut_in()`, `maybe_ask_to_be_let_out()`) presses a shutter's button in reach, asks on the
  radio for a door somebody else's ID opens (`let_out`: whoever answers opens it and only then says it's open), goes for a crowbar
  behind a firelock, and behind a dead door (emagged, or bolted with no power) says so for Engineering, one voice a door every ten
  minutes (`say_door_is_dead()`). Nobody answers a call about a door that won't open (`door_for()`, the AI's `door_near()`).
- **MULEs.** A MULE on the move is walked behind when it's driving on ahead, and stepped out of the way of when it's coming (to the side, or
  back to the nearest gap in a one-wide hall); the walk goes on once it's gone by (`mule_traffic()`, `bot_mule_traffic.dm`). Walking behind
  one, the wait runs only while it stands still: one driving on slowly is followed to the end. A MULE on a corner its step cuts (a diagonal,
  off the route after stepping aside) is waited on too (`mule_in_step()`). A bot stood in
  a MULE's route with no walk on steps aside (`try_step_out_of_mule_route()`): a MULE shoves a person along in front of it. A traitor or
  other antagonist on its own business, a powergamer chasing or running, or anybody in real danger smashes a MULE in its way with something
  heavy (force 10 or more), a melee click apart (`smash_mule()`). A parked or stuck MULE is still walked round (`bot_parked_mule()`).
- **The AI's turrets.** A walk whose next two tiles go into a room with AI turrets on (they shoot anybody who isn't a silicon, through an
  open door too) holds short of the door for the AI to turn them off, asking once on the radio, and gives the walk up with no AI, or none
  that does it within 15 seconds (`turret_hold()`, `goals/silicon_ai_turrets.dm`). Given up, that door is no way through for its routes for
  3-6 minutes, as a door it couldn't get past is. In real danger where it stands (bad air, fire, choking) it goes on through and takes the
  stun.
- **Hands.** Every click comes a beat after the last (`human_pause()`, `hand_beat()`), a tool is drawn into the active hand before it is
  used (`ready_in_hand()`), and between jobs what is in the hands goes back in the bag or on the belt (`tidy_hands()`). What fits nowhere and
  isn't worth carrying is left behind (`leaves_behind()`, `bot_human.dm`): a backpack water tank, and the RPED once it's in its own
  department with no round on. Something set
  down "for a moment" is gone back for, unless it can't be reached. Something another person picks up during its reach, or takes out
  of its hand while it goes to put it on, is theirs: never taken out of their hands or put on from there (`on_another()`). Its own ID card, taken out of the PDA for a machine, is put back in the PDA
  (`card_back_in_pda()`), where a door reads it, not in the bag. A route search (`can_path_through_space()` and its like) only
  looks: whatever it finds is done afterwards, as an input of its own. What it was dragging and lost on the way (a bump in a crowd, a
  swap of places) is gone back for, up to three times a walk, when it lies within three tiles: `go_back_for_load()`.
- **Hazards and reflexes.** Out of flames, a beam, a tesla's reach, the crystal's radiation; back out of a pool; a push-off in zero-g or a
  throw to drift back to the hull; Resist against a grip, cuffs or a locker; a word, a shove or a fight, by temper, for what somebody
  does to it; the thing knocked out of its hand picked back up.
- **Self-care and equipment.** Bandages and patches for itself, then Medbay's sleeper; a refill of its oxygen tank from a canister, a
  tank dispenser or the suit's storage (the tank in, the pressure turned up, the valve opened: a beat each); hardsuit, mask, boots and
  jetpack for engineers and atmos techs who work outside (the Chief Engineer's magboots are switched on a beat before the first step
  off the floor: `sync_magpulse()`); fire, contamination and radiation-storm responses for the jobs they belong to. Gear that comes off
  again (the EVA suit and the magboots' pulse, a fire suit and helmet and mask worn for work in bad air) comes off a piece at a time, a
  beat apart (`take_eva_gear_off()`, `take_off_air_kit()`); an extinguisher is drawn, its safety taken off and sprayed a beat apart.
- **Knowing.** A bot only knows where things are as the map put them, or where it has seen them (`bot_knowledge.dm`): that includes what is
  in a shut locker, which is known only as the map filled it (a crowbar put in since is nobody's knowledge until somebody sees it go in
  or opens it); what it has heard, seen and been told is its own memory (`bot_memory.dm`), which other areas answer questions from.

## Files

| File | What it holds |
| --- | --- |
| `bot_movement.dm` | `pursue()`, `repath()`, `step_next_node()`, stuck handling, `finish_pursuit()`, the freeze backstop, hauling past people |
| `bot_path_engine.dm` | The native A* (hippie_path.dll) and its checks against DM's: the same answers, much faster |
| `bot_pathing_permissive.dm` | What a route may go through: strict and permissive tile rules, penalties, the floods kept for one decision |
| `bot_doors.dm` | Doors the ID doesn't open: exit and access buttons, shut-in checks, vacuum doors, the card in the other hand, no tailgating |
| `bot_breach.dm` | Getting through something physical when in danger: urgency, weapon choice, damage forecast, unwelding |
| `bot_items.dm` | Clicks, carrying, stowing, tools, `clear_one_blocker()` (doors, crates, tables), `handle_blocker_failure()`, tool fetching |
| `bot_mule_traffic.dm` | A MULE on the move: walked behind, stepped aside for (walking or stood still), or smashed by somebody in a hurry |
| `bot_human.dm` | The human pace: pauses, hand beats, `ready_in_hand()`, `tidy_hands()`, walk pauses and corner overshoot |
| `bot_hazards.dm` | Beams, tesla, radiation, glass, goliaths; slippery floors; drifting in space; floating in zero-g |
| `bot_reflexes.dm` | Resisting, grudges and what handling does to a bot, knocked-out items |
| `bot_pursuits.dm` | What a bot is after for a while (job, power, upkeep, explore, social, careful); tidying litter |
| `bot_memory.dm` / `bot_knowledge.dm` | Facts it saw or was told / where it knows things are |
| `foundation/` | `clear_way` (shove, pull or climb past a movable), `another_way` (another way to get it done), `slips`, `skill` (apex or not), `human_limits` (reaction times), `movables`, `meta_book` |
| `goals/gear_up_eva`, `refill_internals`, `tank_dispenser` | Space kit and the oxygen tank |
| `goals/self_heal` | Bandages, the sleeper, mutadone, blink-off-the-hull |
| `goals/respond_to_fire`, `respond_to_contamination`, `rad_storm` | The responses to a fire, a bad atmosphere and a radiation storm |
| `goals/acquire_tool`, `acquire_item_type`, `take_item`, `clear_bag`, `unweld_doors` | Fetching tools and items, clearing the bag, cutting open a door welded mid-round |

## How a bot comes to do this work

1. **Every tick (`process()`, `bot_brain.dm`)** the reflexes run ahead of any goal: `mind_being_held()`, `mind_hands()`,
   `try_escape_pool()`, `try_drift_back()`, `try_escape_flames()`, `try_escape_radiation()`, `try_step_out_of_beam()`, `try_escape_zap()`,
   `try_recover_knocked_item()`, `go_back_for_set_down()`, `watch_for_freeze()`. A gym bot with no goal runs a shorter list (the
   `gym_scripted` branch): add any new reflex there as well.
2. **Between jobs (`handle_wander()`)** the duty checks run on their own pace, 5-15 seconds each: EVA gear, oxygen refill, self-heal, fire
   response, contamination, console reads. Each calls `assign_goal()` with its goal; the goal's strategies pick how.
3. **From other goals.** A goal that finds a tool missing suspends itself, runs `acquire_tool` and resumes (`seek_tool_for_obstacle()`).
   A walk that hits a door runs `clear_one_blocker()` from `step_next_node()`.
4. **From requests.** Fire and atmosphere alarms push to the brain (`triggerAlarm()`, heard only awake and alive); a radio call or a
   sighting teaches it of a fire (`learn_of_fire()`).

## The main goals

- `acquire_tool`: choose a source that holds the type (closet, then toolbox, then a loose one, then somewhere known to work), by the
  walk's real cost; take the tool; on a give-up the source rests for a minute or two.
- `self_heal`: `self_treat` (patch, bandage, pill) with what it carries; restock from the nearest reachable source; then `seek_medbay_healing`
  (climb into a sleeper, dose itself until 80 health).
  "Hurt and nothing reachable to restock medical supplies with" is that step handing over to Medbay, not a loop.
- `refill_internals`: canister, tank dispenser, or the stranded tank it left; fills to the target pressure; with none to be had it goes
  to air. The once-a-second air check (`mind_air_supply()`) pauses the goal in hand for it once the tank's under half, but not a
  shuttle ride, a Ripley errand, a run from something (`run_from`), the walk in out of a storm or a dig away through the rock: those
  finish first unless the tank's running out (under a quarter).
- `gear_up_for_eva`: the job's hardsuit, mask, boots, tank, jetpack in the order a person puts them on.
- `fight_fire` / `clean_contamination` / `shelter_from_storm`: extinguisher or foam in hand and spray from outside the flames; the alarm's
  contaminated mode switched on, and off when the room reads clear (an alarm it can't reach is put by for five minutes); the nearest
  protected room in a radiation storm.

## Knobs

| Knob | Where | Meaning |
| --- | --- | --- |
| `BOT_STEP_WAIT`, `BOT_STEP_FLOAT_WAIT`, `BOT_STEP_RETRY`, `BOT_STUCK_CHECK` | `bot_movement.dm` | Walk waits, in deciseconds |
| `BOT_STRONG_FORCE`, `BOT_FIREAXE_FORCE`, `BOT_STRIP_FUEL` | `bot_items.dm` | What counts as a weapon that smashes; welder fuel for shielded doors |
| `BOT_BLOCKER_TRIES`, `BOT_BLOCKER_REST_*`, `BOT_*_BUTTON_WAIT`, `BOT_SUSPEND_LIMIT`, `BOT_*_RETRY` | `bot_items.dm` | Failures at one obstacle before it is given up and for how long it's left; a pressed button's wait; fetches per goal; the fuel and axe trips |
| `BOT_HAUL_REGRABS`, `BOT_HAUL_REGRAB_RANGE` | `bot_movement.dm` | How often a walk goes back for what it was dragging and lost, and how far back |
| `BOT_TANK_LOW`, `BOT_TANK_REFILL_TO`, `BOT_TANK_RUNNING_OUT` | `goals/refill_internals.dm` | When a tank counts as low, how far it's refilled, when nothing else matters but air |
| `BOT_PENALTY_AIRLOCK*`, `BOT_PENALTY_WELDED` | `__DEFINES/~hippie_defines/bots_ai.dm` | The price of a shut or welded airlock in a route search, with the window and grille prices |
| `BOT_GRUDGE_*`, `BOT_GRIP_PATIENCE`, `BOT_CUFFED_PATIENCE` | `bot_reflexes.dm` | Anger limits and patience |
| `BOT_HAZARD_*` | `bot_hazards.dm` | Ranges and refresh of the hazard map |
| `BOT_ALARM_RETRY` | `goals/respond_to_contamination.dm` | How long an unreachable air alarm is left |
| `BOT_PENALTY_WINDOW`, `_GRILLE`, `_WINDOOR`, `_TABLE` | `__DEFINES/~hippie_defines/bots_ai.dm` | What the route searches pay, in tiles of walking, for what they'd break or climb |
| `BOT_PURSUIT_RADIO_PERCENT` | `bot_pursuits.dm` | How often "what I'm after" goes out on the radio |
| `BOT_MISCHIEF_DUE_FOR` | `bot_human.dm` | How long a due spree keeps a tider's weapon in its hands |
| `path-engine=dm\|shadow`, `path-flood=dm\|shadow`, `path-picture=off\|check` | world params | The native search: off, or checked against DM's |
| `bot-reflexes=off`, `bot-knowledge=off` | world params | Controls for the gym: no reflexes; every item known |
| `bot-skill=0..1`, `bot-antags-apex` | world params; `BOT_SKILL_MEAN`, `BOT_APEX_SHARE` config | Skill of the crew |

## Gym scenarios

Run any with `NOCOMPILE=1 tools/bot_gym/run_bot_gym.sh "<filter>" <runs>` after a compile, and prove a fix with
`tools/bot_gym/ab_gym.sh "<filter>" N <fix files>`. Where they are:

- `gym/scenarios_bm5_movement.dm`: the card in the other hand, a door it gave up on, what it set down or had knocked away and can't reach, an air
  alarm it can't reach or can't unlock, a weapon it can see beyond the window it is breaking, a blocked MULE, two bots walking towards each other;
  a route query that leaves the magboots alone, a shut locker's tool nobody saw go in, the canister's panel clicked a beat at a time, the fire
  kit taken off a piece at a time, the extinguisher's safety and spray a beat apart, a monkey that comes loose on a haul and is gone back for,
  and (on the station's own map, `MAP=hippiestation`) a geneticist taking a monkey out of the pen.
- `scenarios_doors.dm`, `scenarios_breach.dm`, `scenarios_clear_way.dm`: doors, forcing things, shoving and climbing.
- `scenarios_crew_improvise.dm`: another way when there's no way there or no tool (filter `improvise:`, then `holdout:`).
- `scenarios_mule_traffic.dm` (`"mule: a MULE|mule: a traitor|mule: a bot stood"`): walked behind, stepped aside for in a hall with doorways
  and in a one-wide hall (back to the gap), smashed by a traitor in a hurry, a bot stood in its route.
- `scenarios_mule_traffic.dm` also: a MULE followed down a long hall for well over the wait's 8 s (`"followed to the end"`).
- `scenarios_ai_turrets.dm`: a satellite room with its AI turrets on and no AI (held short, walk given up), choking with no AI (goes in),
  and with an AI (station-wide, each by name alone: `"the AI turns"`, `"the AI lets an engineer"`), which turns them off for an engineer
  with MiniSat access, or with only the access the room's door opens for, and back on after.
- `scenarios_internals.dm`, `scenarios_jetpack.dm`, `scenarios_cold.dm`: tank, jetpack, heat and cold.
- `scenarios_knowledge.dm`, `scenarios_human.dm`: what it knows, and the human pace (hands, walking, pauses).
- `scenarios_griefing.dm`: the reflexes. Medical-side ones (`self patch`, `asking to be let in`) are in `scenarios_medical.dm`.

Filters worth running together after a change here: `"door|doctor: a patient behind|locked|bolted|welded"`, `"walking|float|adrift|beam|hands:"`,
`"contaminat|plasma|alarm|atmos:"`, `"hands:|set down|goes back for|tidy"`.

## Known limits and open items

- Two bots after the same tile or the same tray still bump (about 1,600 a 40-minute shift, bm5_ev1 run8, mostly two botanists at the same plot
  or a queue in a corridor). Somebody standing still is asked to step aside (`walked_into_by()`, `bot_chatter.dm`: the apology lines are
  Social's); somebody walking on (`is_walking_on()`) is walked into, and the two swap places on help intent.
- A Station Engineer's ID doesn't open Atmospherics' locked air alarms: it leaves the alarm, calls Engineering once ("needs scrubbing, it's
  locked") and the atmos techs and the CE, whose cards do, are the ones who set it. A Station Engineer's share of contamination responses falls.
- A bot shut in a room whose one door won't open for it (Security's, with no card that fits, no tools) stops planning through that door for
  3-6 minutes after it fails at it (`failed_blockers`), so its goals now fail at once with "no path" instead of at the door each time.
  Nothing yet makes it wait quietly, ask for the door or work its way out as a player would.
- A MULEbot that is off, idle, blocked or with no route is a wall for route planning (`bot_parked_mule()`; its tile is volatile in the shared
  station picture, and the native engine asks the same proc), so bots walk round a stuck cart. In a one-wide corridor with no way round the
  walk now fails at once with "no path" instead of at the MULE. A player can't swap with, push or pull a MULE (harm intent, strong `move_resist`).
  A MULE on the move is waited on or stepped aside for (above); a parked one in a one-wide corridor still ends the walk, even a traitor's in a
  hurry: the route planner doesn't plan through a MULE it would smash.
- With no AI aboard, a walk through a satellite room with its turrets on is given up each time it's tried; nobody with the panel's access
  goes to turn them off at the panel.
- No general brake on a bot that gives up four or five goals in a second at one place: the fixes above are for the causes found (a door it can't
  open, an item it can't walk to, a weapon behind the window, an alarm it can't reach).
- A bot hauling something dense with somebody in its way waits up to twenty seconds for them to move (`HAUL_WAIT`, `bot_step_towards()`); the
  looks at the blocker before each step (`try_clear_obstruction()`) used to count that wait as three failures to get past them and gave the
  walk up a second on ("giving up - can't get past", the gym's "engineer hauling an emitter waits for somebody stood in the doorway", failing on
  the base): `haul_waits_on()` leaves the wait to the walk. Only a bot or a small pet steps aside at "coming through", and a swap of places leaves
  what's dragged behind, so a crowd that won't move (a pen of monkeys, a queue) is waited out. A tow that does come loose is
  gone back for (`go_back_for_load()`). The geneticist's five give-ups in a minute at the monkey pen (bm5_ev1 run9) were not reproduced on the
  station's own map with no other crew about: that scenario passes without the fix too, and the one that proves it is a monkey knocked loose
  in the gym's corridor. What broke the tow in the batch (other crew bumping a bot that stood waiting in the doorway with the monkey) wants a
  shift to show.
- Slips (`foundation/slips.dm`) draw the peel and throw or drop it in the same instant. A beat between the two was tried and left out: the
  foe is on top of it by then and the trick fails or the bot dies, in the gym's own fight.
- "Engineer hauling an emitter waits for somebody stood in the doorway" and "wizard: a spell nearly ready" fail on the base build too.
