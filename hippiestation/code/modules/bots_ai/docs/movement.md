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
  alone for two minutes.
- **Hands.** Every click comes a beat after the last (`human_pause()`, `hand_beat()`), a tool is drawn into the active hand before it is
  used (`ready_in_hand()`), and between jobs what is in the hands goes back in the bag or on the belt (`tidy_hands()`). Something set
  down "for a moment" is gone back for, unless it can't be reached.
- **Hazards and reflexes.** Out of flames, a beam, a tesla's reach, the crystal's radiation; back out of a pool; a push-off in zero-g or a
  throw to drift back to the hull; Resist against a grip, cuffs or a locker; a word, a shove or a fight, by temper, for what somebody
  does to it; the thing knocked out of its hand picked back up.
- **Self-care and equipment.** Bandages and patches for itself, then Medbay's sleeper; a refill of its oxygen tank from a canister, a
  tank dispenser or the suit's storage; hardsuit, mask, boots and jetpack for engineers and atmos techs who work outside; fire,
  contamination and radiation-storm responses for the jobs they belong to.
- **Knowing.** A bot only knows where things are as the map put them, or where it has seen them (`bot_knowledge.dm`); what it has heard,
  seen and been told is its own memory (`bot_memory.dm`), which other areas answer questions from.

## Files

| File | What it holds |
| --- | --- |
| `bot_movement.dm` | `pursue()`, `repath()`, `step_next_node()`, stuck handling, `finish_pursuit()`, the freeze backstop, hauling past people |
| `bot_path_engine.dm` | The native A* (hippie_path.dll) and its checks against DM's: the same answers, much faster |
| `bot_pathing_permissive.dm` | What a route may go through: strict and permissive tile rules, penalties, the floods kept for one decision |
| `bot_doors.dm` | Doors the ID doesn't open: exit and access buttons, shut-in checks, vacuum doors, the card in the other hand, no tailgating |
| `bot_breach.dm` | Getting through something physical when in danger: urgency, weapon choice, damage forecast, unwelding |
| `bot_items.dm` | Clicks, carrying, stowing, tools, `clear_one_blocker()` (doors, crates, tables), `handle_blocker_failure()`, tool fetching |
| `bot_human.dm` | The human pace: pauses, hand beats, `ready_in_hand()`, `tidy_hands()`, walk pauses and corner overshoot |
| `bot_hazards.dm` | Beams, tesla, radiation, glass, goliaths; slippery floors; drifting in space; floating in zero-g |
| `bot_reflexes.dm` | Resisting, grudges and what handling does to a bot, knocked-out items |
| `bot_pursuits.dm` | What a bot is after for a while (job, power, upkeep, explore, social, careful); tidying litter |
| `bot_memory.dm` / `bot_knowledge.dm` | Facts it saw or was told / where it knows things are |
| `foundation/` | `clear_way` (shove, pull or climb past a movable), `slips`, `skill` (apex or not), `human_limits` (reaction times), `movables`, `meta_book` |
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
4. **From requests.** Fire and atmosphere alarms push to the brain (`triggerAlarm()`); a radio call or a sighting teaches it of a fire
   (`learn_of_fire()`).

## The main goals

- `acquire_tool`: choose a source that holds the type (closet, then toolbox, then a loose one, then somewhere known to work), by the
  walk's real cost; take the tool; on a give-up the source rests for a minute or two.
- `self_heal`: `self_treat` (patch, bandage, pill) with what it carries; restock from the nearest reachable source; then `seek_medbay_healing`
  (climb into a sleeper, dose itself until 80 health).
  "Hurt and nothing reachable to restock medical supplies with" is that step handing over to Medbay, not a loop.
- `refill_internals`: canister, tank dispenser, or the stranded tank it left; fills to the target pressure; with none to be had it goes
  to air.
- `gear_up_for_eva`: the job's hardsuit, mask, boots, tank, jetpack in the order a person puts them on.
- `fight_fire` / `clean_contamination` / `shelter_from_storm`: extinguisher or foam in hand and spray from outside the flames; the alarm's
  contaminated mode switched on, and off when the room reads clear (an alarm it can't reach is put by for five minutes); the nearest
  protected room in a radiation storm.

## Knobs

| Knob | Where | Meaning |
| --- | --- | --- |
| `BOT_STEP_WAIT`, `BOT_STEP_FLOAT_WAIT`, `BOT_STEP_RETRY`, `BOT_STUCK_CHECK` | `bot_movement.dm` | Walk waits, in deciseconds |
| `BOT_STRONG_FORCE`, `BOT_FIREAXE_FORCE`, `BOT_STRIP_FUEL` | `bot_items.dm` | What counts as a weapon that smashes; welder fuel for shielded doors |
| `BOT_GRUDGE_*`, `BOT_GRIP_PATIENCE`, `BOT_CUFFED_PATIENCE` | `bot_reflexes.dm` | Anger limits and patience |
| `BOT_HAZARD_*` | `bot_hazards.dm` | Ranges and refresh of the hazard map |
| `BOT_ALARM_RETRY` | `goals/respond_to_contamination.dm` | How long an unreachable air alarm is left |
| `path-engine=dm\|shadow`, `path-flood=dm\|shadow`, `path-picture=off\|check` | world params | The native search: off, or checked against DM's |
| `bot-reflexes=off`, `bot-knowledge=off` | world params | Controls for the gym: no reflexes; every item known |
| `bot-skill=0..1`, `bot-antags-apex` | world params; `BOT_SKILL_MEAN`, `BOT_APEX_SHARE` config | Skill of the crew |

## Gym scenarios

Run any with `NOCOMPILE=1 tools/bot_gym/run_bot_gym.sh "<filter>" <runs>` after a compile, and prove a fix with
`tools/bot_gym/ab_gym.sh "<filter>" N <fix files>`. Where they are:

- `gym/scenarios_bm5_movement.dm`: the card in the other hand, a door it gave up on, what it set down or had knocked away and can't reach, an air
  alarm it can't reach, a weapon it can see beyond the window it is breaking.
- `scenarios_doors.dm`, `scenarios_breach.dm`, `scenarios_clear_way.dm`: doors, forcing things, shoving and climbing.
- `scenarios_internals.dm`, `scenarios_jetpack.dm`, `scenarios_cold.dm`: tank, jetpack, heat and cold.
- `scenarios_knowledge.dm`, `scenarios_human.dm`: what it knows, and the human pace (hands, walking, pauses).
- `scenarios_griefing.dm`: the reflexes. Medical-side ones (`self patch`, `asking to be let in`) are in `scenarios_medical.dm`.

Filters worth running together after a change here: `"door|doctor: a patient behind|locked|bolted|welded"`, `"walking|float|adrift|beam|hands:"`,
`"contaminat|plasma|alarm|atmos:"`, `"hands:|set down|goes back for|tidy"`.

## Known limits and open items

- Two bots after the same tile or the same tray still bump and one steps aside (`walked_into_by()`, `bot_chatter.dm`); about 1,600 in a 40-minute
  shift (bm5_ev1 run8), most of them two botanists at the same plot or a queue in a corridor. They swap places on help intent as people do; the apology lines belong to Social.
- A Station Engineer's ID doesn't open Atmospherics' locked air alarms, and `set_air_alarm_mode` sets the mode without asking for the lock.
- A bot shut in a room whose one door won't open for it (Security's, with no card that fits, no tools) stops planning through that door for
  3-6 minutes after it fails at it (`failed_blockers`), so its goals now fail at once with "no path" instead of at the door each time.
  Nothing yet makes it wait quietly, ask for the door or work its way out as a player would.
- A parked MULEbot in a one-wide corridor (bm5_ev1 run12: three bots stood 70-150 s at it). The 2026-11-12 ruling, "crew push past it", can't be
  built as written: `mulebot.dm` has it on harm intent with `move_resist` strong, so a player can't swap with, push or pull it. A bot treats a
  MULE that is off or idle as a wall (`bot_parked_mule()`); one that is on but blocked by the crowd (`BOT_BLOCKED`) is waited for. Open.
- Two things are looked for and not done: a bot that gives up four or five goals in a second at one place has no general brake (the fixes
  above are for the doors and the unreachable items that caused it), and `walked_into_by()` makes a standing bot step aside for a walking one
  where two people walking would simply pass.
- "Engineer hauling an emitter waits for somebody stood in the doorway" and "wizard: a spell nearly ready" fail on the base build too.
