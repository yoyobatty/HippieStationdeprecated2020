# Core: the brain, the goal framework and life between jobs

Area "core" of the 2026-12-01 bot review. It is the part every other part of the bot AI hangs off: the per-bot brain
(`bot_brain.dm`), the goal machinery (`bot_goals.dm`), the duties that hand out errands (`bot_duties.dm`), and everything a crew
member does when it has no job in hand: strolls, seats, a bite, a smoke, a break, a look round the department. Gym scenarios for the
fixes are in `gym/scenarios_bm5_core.dm`.

## What it does in play

A bot is in one of four states (`BOT_STATE_*`): wandering (between jobs), on a goal (an errand), in a fight, or (Security) arresting.
Wandering is most of a shift: about half of a typical crew member's time and 88% of an Assistant's is "state wander, no goal", and that
time is not blank. It is a stroll to somewhere in the department or a public room, a stop there, a seat at a desk for a few minutes, a
snack from a machine, a smoke, a drink at the bar, a look round the department's machines every five to fifteen minutes, a break with a
friend. Nothing in it is a freeze to a watcher in the sense the user means (the 5-10 s standing mid-action): the user's own player
log stands still for 8 s or more for 28.7% of the time, the bots of batch bm5_ev1 for 16.6%.

## Files

| File | What it is |
|---|---|
| `bot_brain.dm` | The brain: `process()`, the reflexes, `handle_wander()` (the ladder), combat, how a stroll is picked and ended |
| `bot_goals.dm` | The goal / strategy / step framework, `assign_goal()`, give-up memory, `handle_goal()`, the shared steps |
| `bot_duties.dm` | Duties by tier (URGENT, WORK, LEISURE), when the station is "in trouble", `check_duty_interrupts()` |
| `bot_lifecycle.dm` | Whether a round logs bots; the admin verbs; `spawn_bot_crew_member()` |
| `bot_registry.dm` | Live instance lists by type, so searches don't scan the world |
| `bot_personality.dm` | Traits, habits and playstyle rolled at join |
| `bot_playstyles.dm` | What the playstyles do in a round: eyes open, holding a suspect, stocking up, hunting |
| `bot_population.dm` | The crew target, mustering at posts, latecomers, the round's traitors, Central Command's shuttle |
| `bot_round_type.dm` | Antagonist roles of the round type taken by bots |
| `bot_departments.dm` | Whose room is whose, blast doors and lockdowns, raids, open departments, `visit_department` |
| `bot_claims.dm` | "Spoken for": one bot takes a call and says so; the AI runs a sleeper |
| `bot_comings.dm` | Dead bots ghost and talk; some log off and come back; replacements |
| `bot_hangouts.dm` | Breaks: where, with whom, `take_a_break` |
| `bot_hopping.dm` | Role-hoppers: picking up a job nobody's doing, the HoP's transfer, `work_role()` |
| `bot_cold.dm` | The kitchen's cold room is cold, not no air: a trip in for the meat |
| `bot_shuttle.dm` | The arrivals shuttle and the emergency shuttle count bots as people |
| `bot_telemetry.dm` | What a bot's body does, written for the scanners in `tools/bot_gym` |
| `bot_watch.dm` | The Bot Watch: live flags for bots who probably should be doing something (hurt with no care, bad air with no tank, a walk going nowhere, a worker idle for minutes, shut in, cuffed and left, somebody in crit nobody's treating, a call nobody's taken). game.log `BOT WATCH:` lines, the Debug verb Bot Watch, `tools/bot_gym/watch_report.py` over a batch; world param `bot-watch=off` |
| `player_log.dm` | The same telemetry for one real player (`PLAYER_LOG_CKEY`), for the Turing judge |
| `goals/leisure.dm` | A smoke, pets, the arcade, working out |
| `goals/civilians.dm` | Clown and Mime shows, a desk to sit at, the Captain's disk and announcement, the morgue |
| `goals/assistant.dm` | Going through maintenance lockers for gloves and tools |
| `goals/assistant_lathe.dm` | Printing a tool at an autolathe, delivering a printed thing |
| `goals/quiet_jobs.dm` | Lawyer sees clients, Curator reads, Virologist spots the sick |
| `goals/low_pop.dm` | Quiet-shift weights (fewer than eleven aboard) |
| `goals/job_rounds.dm` | A walk past two or three of the department's machines every 5-15 min |
| `goals/own_upkeep.dm` | Shoes; a clone's things |
| `goals/eat_and_drink.dm` | Hunger, a meal from a pocket, the counter or a machine, a drink |
| `goals/chapel.dm` | The Chaplain's service and who goes |
| `goals/evacuate.dm` | What the crew does when the emergency shuttle is called |
| `goals/call_shuttle.dm` | How a shift ends: a head calls it |
| `goals/ghost_roles.dm` | Midround events with no ghost to play them |
| `goals/orders.dm` | Asking the bar or Cargo for something and getting it |
| `goals/station_requests.dm` | Requests consoles answered like a radio call |

## How a bot comes to do something

1. `process()` runs every two seconds. It does the reflexes first (fire, a beam, a blob, a tesla, air, being held), whatever the state,
   and then the state's handler. One bot's exception is caught and logged; the rest carry on.
2. In `handle_wander()` the bot climbs a ladder, the first rung that takes it on wins:
   what can't wait (URGENT duties: the shuttle, a fire, being hungry, a transfer for the HoP) -> the pastimes if out for a social ->
   a blob in sight -> a waiting duty -> Security's round -> the department rounds (engineer gear, cable repair, medical, EVA, air
   supply, self-heal, fire, contamination, the engine, atmos, botany; each on its own 5-15 s clock) -> the day job (WORK duties)
   -> putting what's in its hands away -> a seat it's sat in -> a stroll under way -> friends, favours, leaving -> free time (LEISURE
   duties) -> a snack -> a personal objective -> an item or locker in view -> a stroll.
3. A **duty** (`/datum/bot_duty`) says whose it is (`jobs`, `applies_to()`), how often to look, and in `try_start()` hands the bot a goal.
   A duty with `interrupts` is asked even while on an errand and can drop it.
4. A **goal** (`/datum/bot_goal`) resolves its target, offers strategies, each a list of steps. `assign_goal()` turns it down for the
   reasons a person would: no air, a place Security has closed, resting after failing, claimed by someone, a sleeper still needed.
   A step answers success, fail or pending (a walk or wait that reports back). A failed goal is remembered (`note_give_up()`).
5. **Requests** (`bot_requests.dm`, `bot_claims.dm`, `goals/orders.dm`, `goals/station_requests.dm`) are calls on the radio or a console;
   the nearest fit bot takes one and says so.

## Between jobs: what the bot does and why

- **A stroll** (`begin_wander_pick()`): 65% to somewhere the job's keywords name (`GLOB.bot_department_keywords`, 75% of those; else
  anywhere; of three such rooms, the nearest half the time, `area_hop()`), 35% within six tiles. It never goes into maintenance without a maintenance ID or into another department's staff-only room
  (`wander_area_ok()`), nor to a cell, a shuttle, the AI's turret zone, bare plating on space, a beam or a tesla's reach
  (`is_wanderable_turf()`). It stops on arrival for 1-25 s depending on who's about (`wander_dwell_time()`, `bot_human.dm`), and sits if
  it ended on a chair (40%). A spot it can't reach in another room writes that room off for 3-6 minutes (`failed_areas`); one in the room
  it stands in only means another spot is tried (it used to write the room off too, 15,484 of 39,345 strolls in bm5_ev1). The rooms
  are the station's, so off it (Lavaland, a ruin, an arena) every stroll is a local one: 569 of 1,566 picked at Lavaland were for a
  station room, a failed search each (fixes_after_1202).
- **Signs of life while seated** (`sit_fidget()`, `bot_brain.dm`): a yawn, a sigh, a look, one every 25-70 s of a sit (it was nothing for 2-5 min).
- **A desk** (`sit_at_desk`, `civilians.dm`): jobs with an office or a post sit there 1-3 minutes (`BOT_DESK_SIT_TIME`, 2-5 until the stillness ruling of 2026-12-01), 60% of the
  time its duty looks (every 1.5-4 min, `BOT_DESK_PERCENT`). It gets up for work.
- **A break** (`take_a_break`): 2-6 minutes (`BOT_BREAK_*`) at the bar, kitchen or dorms, with a friend if one's about, a drink ordered out loud.
- **Pastimes** by habit (`bot_personality.dm`): smoke, pets, arcade, work-out, a drink; paused while the station is in trouble
  (`bot_station_in_trouble()`). Hunger is not paused.
- **Meals and drinks** (`eat_and_drink.dm`): peckish below 240-320 nutrition, hungry below 200, which stops work chaining. Raw
  ingredients are never a meal (`GLOB.bot_inedible_food`).
- **Kit** (`stock_up`, `bot_playstyles.dm`): the playstyles' gear (a flashlight, a gas mask, a utility belt, a crowbar...) fetched once in
  five minutes; not a mask, a belt or gloves for a slot already filled (`kit_slot_taken()`), and a desk lamp or a flare isn't a flashlight
  (`GLOB.bot_kinds_in_name_only`, `bot_knowledge.dm`). Shoes (`own_upkeep.dm`): only for a body that can wear them (`can_wear_shoes()`).
- **Rounds** (`job_round`): every 5-15 min (diligence) a walk past two or three of what matters in the department.
- **Hopping** (`bot_hopping.dm`): a role-hopper covers a job nobody's on, after asking the HoP by leaving its ID at the door. With no HoP
  to ask, only a job its own card gets it to the workplace for (`card_opens_post()`, `GLOB.bot_cover_post_access`): the kitchen, the bar,
  Hydroponics, Chemistry, Cargo.

## Main goals, strategy and steps

| Goal | Strategy: steps |
|---|---|
| `have_meal` / `have_drink` | refreshment: (walk, take or vend,) eat or drink a bite at a time, waits between |
| `sit_at_desk` | walk to the chair, sit (`hangout_until`) |
| `take_a_break` | walk to a seat's own tile, sit, order at the bar |
| `job_round` | one paced step: to each stop, face it, a moment, on; 20% say "rounds done" |
| `visit_department` | walk to an open department's door, look around |
| `work_panel` | walk to the button, press it (shut or open), say so for a lockdown. Shutters over a window onto space are kept shut by a keen bot as routine; anything with a doorway among its doors (the Bridge's) only for a threat, like a lockdown |
| `rummage` | walk to a maintenance locker, open it, keep the best thing or two |
| `call_shuttle` / `evacuate` | to the console and the box; to departures and a seat |
| `job_transfer` / `process_transfer` | leave a card at the HoP's door; the HoP reassigns it and brings it back |

## Knobs

- World params: `bot-gym`, `bot-shift`, `bot-mode` (test round, live logging), `bot-quiet` (no logs), `bot-telemetry-off`,
  `bot-gym-samples=1` (samples in a gym), `bot-logoffs=1` (log-offs in a shift), `bot-round` (shift length in minutes).
- Config: `BOT_CREW_TARGET`, `_LATE_MIN/_MAX`, `_TRAITORS`, `_CHANGELINGS`, `_REVOLUTIONARIES`, `_SILICONS`, `BOT_TELEMETRY`, `PLAYER_LOG_CKEY`.
- Defines in `bot_brain.dm`: `BOT_ROUND_LOOK_GAP`, `BOT_STROLL_SPACING`, `_AREA_AVOID`, `_SIT_TIME`, `_POI_PERCENT`, `_ITEM_PERCENT`,
  `_SNACK_PERCENT`, `BOT_SNACK_GAP`, `BOT_WANDER_AREA_TRIES`. Personality: `diligence`, `sociability`, `nerve`, `temper`.
- Rests that grow: `grown_rest(key, base)` (`bot_goals.dm`): a goal that fails four times running on one target rests 5, 10, 20 and then 30
  minutes (`BOT_GIVE_UP_REST_CAP`); the captain's-ID retry (`goal_giveup_time`) 1-2 min then doubles. A success forgets both. Other
  rests that could ask it instead of keeping their own: `failed_tool_targets`, `failed_engine_parts`, `failed_atmos_parts`, `desk_blocked`,
  `morgue_blocked`, `vendor_blocked`, `kit_rests`, `contraband_rests`, `raid_unreachable`, `next_door_work`, `next_mutadone_fetch`.
- Elsewhere: `BOT_NUTRITION_HUNGRY/ENOUGH`, `BOT_PANEL_REST`, `BOT_ARMORY_ROUTINE_REST`, `BOT_HOP_*`, `BOT_LOGOFF_CHANCE`,
  `BOT_CREW_*`, `BOT_SERVICE_*`, `BOT_CRAWL_*`.

## Gym scenarios

`NOCOMPILE=1 tools/bot_gym/run_bot_gym.sh "stroll:|idle record|virologist: somebody ill|meal: nobody sets off|armory's shutters once|mutation: a bad mutation and no pill|brig: an officer on a stroll|dept: a keen bot|take in hand: a locker|seated: a bot sat out|give-ups:|barefoot:|stocking up:|route: a|dept: doors shut for a threat stay shut|stroll: the rooms it picks|dept: shut in a room too big|dept: asked to let somebody out" 1`

Strolls (`stroll:` x4: no maintenance without an ID, no other department's rooms, yes for an engineer and with a maintenance ID), the idle
record counts a sat stretch as sat and names the goal, state and pursuit the bot was in through it (`idle record:` x3; a stretch is written
when it closes, and the goal that closed it is not what the bot was doing), the Virologist tells somebody ill once, a meal isn't raw pastry or butter, the Warden shuts the
armory shutters once as routine, a mutation sends a bot to Medbay once in five minutes, no stroll into an empty cell, a keen bot doesn't
shut a blast door in a doorway as good practice (`dept: a keen bot`), `take_in_hand()` turns down a locker (`take in hand: a locker`), a seated bot
yawns now and then (`seated:`), rests grow (`give-ups:`), no shoes for legs that can't wear them (`barefoot:`), no kit for a taken slot or from a
desk lamp (`stocking up:`), a lawful route doesn't go through a windoor stood open or on a stale shut-in look (`route:` x4), blast doors
shut for a threat stay shut for four minutes without a sighting (`dept: doors shut for a threat stay shut`), strolls lean to the nearer
rooms (`stroll: the rooms it picks`), a bot let out of a big room walks out through the door opened for it (`dept: shut in a room too big`), a failed stroll spot in the bot's own room doesn't write the room off (`stroll: a spot it can't get to`). Older groups
that cover this area: `dept:`, `brig:`, `bar:`, `cold room`, `mutation`, `virus`, `warden:`, and the eat and drink ones.

## Known limits and open items

- Seats are still. A bot sat at a desk for three minutes does nothing a watcher would see (the player does the same, but turns and
  speaks); idle chat is `bot_chatter.dm`'s.
- Strolls to rooms are still long: the nearest of three picked rooms is gone to half the time (`BOT_STROLL_NEAR_PERCENT`), which took the
  mean of a room stroll from 45 to 38 tiles on the real map. Going further (more candidates, a higher share) would pull the Bartender, the Cook
  and the Chemist, who already stay home, closer still; the Turing judge's walking tell also has the goals' walks in it (`tools/bot_gym/goal_hops.py`:
  have_meal 22 tiles on the median, job_round 16, sit_at_desk 17).
- About 40 "can somebody let me out" calls a shift (bm5_ev1: 472 in 12 shifts) remain; the stroll part is fixed here, the rest is lockdowns
  and raids (`bot_departments.dm`, `goals/greytide.dm`) and doors (`bot_doors.dm`).
- The Bridge's shutters shut as "good practice" with the staff inside were the larger part of the "let me out" calls, and are fixed
  (`bot_panel.walkway`). The Council Chamber's blast doors going up and down between two heads (bm5_ev1 runs 2, 6, 8, 10 and 12) were a
  wanted person seen, lost for two minutes (`BOT_THREAT_MEMORY`) and seen again: doors shut for a threat now open only after four minutes
  without a sighting (`BOT_PANEL_CALM`), or when it's arrested, dead or gone.
- Bots stood about in another department's rooms for minutes (oddities.py "dept", bm5_after_1: 71) are almost all shut in: raiders and
  traitors who broke in and can't break out, errands that ended in a room that shut behind them, and prisoners in the Brig. A strolling bot
  past `wander_area_ok()` was none of the five worst. The walk out after a let out gave up at once for 27% of them; `let_out/attend()` now sends
  it as an errand with the door as its way (`dept: shut in a room too big`), and a let out no longer opens a windoor with a one-tile alcove
  behind it (Cargo's "Firefighting equipment") for the room's door (`bot_room_beyond()`, `dept: asked to let somebody out`). Still open:
  raiders without a screwdriver and multitool stay in (`goals/greytide.dm`).
- A bolted airlock cycled from an access button (Hippie Station's Virology) is a door to ask about when shut in, and a helper whose ID works
  the button presses it (`bot_button_worked()`, `doors_shutting_me_in()`, `let_out/attend()`): before, helpers opened doors inside the lab
  (`watch found: somebody shut in Virology`, MAP=hippiestation). Shut in, a stroll stays in the tiles the bot can get to
  (`try_next_wander_candidate()`, `watch found: shut in a room`).
- A firelock down as well as the airlocks: the bot pries it with a crowbar of its own, and with none, the firelock goes in its call for
  somebody with a crowbar to pry (`maybe_ask_to_be_let_out()`, `let_out/door_for()`, `let_out/attend()`). A Warden sat 25 minutes in
  MetaStation's Virology airlock, the firelock down on the outer door, while helpers came and opened the inner one (Bot Shift watch6 run4;
  `watch found: shut in the Virology airlock by a firelock`, MAP=metastation).
- Let out of one room into another it's shut in too, a bot keeps out of the first for three minutes: no stroll, rummage or call back
  into it (`let_out_of`, `kept_out_of()`, bot_brain.dm). A prisoner let out of Secure Gear Storage into MetaStation's Brig Control strolled
  straight back in while the door stood open, twelve times in 24 minutes (Bot Shift watch6 run12; `watch found: let out of a storeroom into
  Brig Control`, MAP=metastation). The same after prying its own way out past a firelock (`/datum/bot_goal/pry_out`): it strolled
  straight back in three seconds after (`watch found: pried its own way out of a room`).
- An airlock with a firelock down under it: whoever lets somebody out opens both, and doesn't take the call if it can't
  (`let_out/helper_opens()`, `open_for()`). The Captain opened MetaStation's Shared Engineering Storage for an assistant with the firelock
  still down, and the walk out had no way through (Bot Shift watch6 run12; `watch found: an airlock with its firelock down under it`).
- Shut in behind a firelock with a crowbar in its pocket, a bot walks over and pries it (`try_pry_my_way_out()`, `/datum/bot_goal/pry_out`,
  goals/acquire_tool.dm), not on to air it can't breathe (`firelock_safe_to_pry()`). Strolls don't plan through a shut firelock, and the
  pry out was only for bots without a crowbar: the same Captain walked the room till the shift ended (`watch found: shut in behind a
  firelock with a crowbar in its pocket`). No radio call while it's on its way out by itself. With none, it fetches one and goes straight
  over to pry (`for_prying_out`, acquire_tool's `on_success()`): it stood with the crowbar till its next look round for a way out, 40-70 s.
- Shut in, a stroll pick it can't use (its own tile, a vending machine's) is picked again in the room, not swapped for a stroll anywhere
  on the station: those were out of reach, 1,014 "no path" route searches after 3,317 strolls in a room (Bot Shift watch6).
- A walk started while a route search is still under way is routed when that search ends (`repath_superseded`, `pursue()`,
  bot_movement.dm), not by a repath a tick on that the search turns away: a search that ended on arrival at a locker opens it with a click
  that takes a moment, and a walk out started in that moment had no route and nothing walking it, 24 s till the stall check (`watch found:
  a walk set off while it's opening a locker`).
- The gym starts its scenarios once a timer set for the next tick fires in it (`bot_gym_wait_for_timers()`, gym/bot_gym.dm): just after
  the round starts, every timer set in a scenario's first 1.6 s fired late, all together, so doors, clicks and searches put off a tick
  were held up there, and a scenario could pass on that.
- A line for a department's channel the bot's headset hasn't got goes out on the common channel, as a player's would (`bot_channel_line()`,
  `bot_chat.dm`): an officer's ":m Can a doctor come?" went nowhere, and 36 of 38 prisoners kept in the Brig for a doctor got "No answer
  from Medical" (`security: an officer's call for a doctor gets out`, MAP=hippiestation: the gym counts any call made in an arena as heard).
- Air: the valve opens at the lungs' limit and shuts, and seek_air makes for, only air well inside it (`air_trouble()`, margins
  `BOT_AIR_MARGIN_O2`/`_TEMP`, `goals/refill_internals.dm`). Air hovering at a limit had bots flick the valve 14 times a minute. The
  "can't breathe" lines now say what's wrong with the air ("oxygen 15.2 kPa", "cold, 250 K").
- On its tank, with plenty in it, in air that's bad only to breathe (`air_kit_for()` "mask": pressure and heat fine, no fire), a bot goes on
  with what it's doing: it doesn't run off to find air or turn jobs there down (`on_own_air_in()`), and the mask going on doesn't send it
  off before the valve's open. The valve shuts once the air's been good for 15 s (`BOT_INTERNALS_CLEAN_FOR`), not on the first good tile.
  A traitor's plasma canister left a 0.05-0.3 kPa haze over half the station (Bot Shift watch4 run1): bots on their tanks dropped their
  work, flicked the valve at every patch and emptied their emergency tanks in three minutes (`watch found: a thin plasma haze`).
- Bots stand still more than the player: 39.9% of bot time in stills of 8 s or more against the player's 28.7% (bm5_after_1; 36.8% in bm5_ev1).
  Seated stills went from 8.3% to 14.8% of bot time and standing ones from 28.5% to 25.1%, the rest of the seated rise a relabel (the idle
  record counts the whole stretch). From the logs the desk sits are as many as before (955, 958) and 17% longer, the stroll sits 15% more
  (986, 1133: fewer failed strolls, 40% to 34%), together 8.8% to 10.7% of bot time seated.
- `bounty: three soaps` (supply) fails on the base build too: "claimed, and the budget's 6980 from 5000".
- A lawful route (`can_walk_lawfully_to()`, `bot_doors.dm`) used to go through a windoor stood open (the bar's counter gate) and over a
  shut-in look kept after the bot was let out; both fixed. Refusals that remain are doors that shut while the bot walked to them, for example
  a department bolted open that somebody put right (`visit_department`: 10 in bm5_ev1).
