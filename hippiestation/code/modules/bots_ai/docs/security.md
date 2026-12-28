# Security, custody and fighting

What the bots do as Security, in the brig, in a fight, and the work around it (the HoP, monsters, a xeno nest). Written for the
next maintainer; the ones who did the work are in the commit messages. Everything is under `hippiestation/code/modules/bots_ai/`.

## What it does in play

- **Officers, the Warden and the HoS patrol, notice crime and arrest.** Every blow in the game goes through `log_combat()`, which calls
  `bot_security_witness_combat()` (`goals/security_patrol.dm`). A bot only reacts to what is in its own view. Violence is judged a tick
  later: an officer's force, self-defence, a confirmed antagonist and an already-wanted man are no crime; the rest is charged under
  Space Law (`bot_law.dm`) and put on the real security records, so the sec HUDs show it.
- **An arrest follows the Guide to Security.** A small charge: hail, cuff, and stun only if they run. A big one: stun first. Somebody
  dangerous (a nanosuit, an armed man) is not walked up to: the officer calls it in, waits for others, shoots from range and falls back
  when hurt (`goals/security_tactics.dm`, `goals/security_armed.dm`, `foundation/gunfight.dm`). Anybody losing a fight runs, and keeps
  running when hit on the way (`try_run_for_it()`, `keeps_running_from()` in `bot_brain.dm`): it turns to fight only when it's on its feet
  and hasn't left its tile for 2 s (knocked down isn't cornered), and at the end of a run it goes on while the attacker is within 7 tiles. Somebody wanted for something small
  behind a door the officer's ID doesn't open isn't broken in on: the officer asks the AI on the radio and stands at the door, trying it
  every few seconds (`minor_arrest_at_door()`, `minor_door_wait_until`), till they come out or the lost-sight timeout gives them up.
  With the armory open to Security, an officer waits at an armory door its ID doesn't open only while someone who can open it is
  near (`bot_armory_door_keeper_near()`); otherwise it's a shut door like any other, and routes keep clear of it. From inside too: an
  officer in for the guns whose door swung to behind it counts as shut in and asks over the radio to be let out.
- **The brig.** A cuffed prisoner is walked to a free cell; the officer swaps places so they are at the back, searches them, puts
  everything but their clothes in the cell's locker, dresses them in orange, uncuffs them (not if they went for an officer last time
  or are wanted for something serious), goes out and starts the timer the way `door_timer`'s own `ui_act()` does. Sentences are
  Space Law's 5 / 10 / 15 minutes or capital. A capital prisoner is held for the Captain's (or acting captain's) word: the Prison Wing
  or a lethal injection. A full brig puts a prisoner in a line; a small charge waits, then is let off with a warning. Somebody
  down or bleeding goes to Medbay, or is kept at the Brig's front door for a doctor if dangerous.
- **In a cell, a prisoner sits it out** (`goals/prisoner.dm`): a word now and then, a pace round the cell. Hotheads and traitors try to
  get out when no officer is looking (`try_cell_escape()`): an emag at the door if they still have one, else the window. In a cell
  whose timer nobody started (the officer was killed first) they try that too (`leave_idle_cell()`), and anybody in one paces it. A rowdy prisoner is flashed from the cell's timer, batoned, recuffed and buckled to the bed
  (`goals/brig_order.dm`). Let out, they collect their things from the locker (`goals/released_prisoner.dm`). A raider caught and
  processed into a cell is a raider no more (`bot_note_uncuffed_in_cell()` clears `broke_in_until`): shut in somewhere after, it asks
  to be let out like anybody, not off to hack the door it never came through (Bot Shift watch6 run12; `watch found: arrested on a raid`).
- **The Warden** counts the armory now and then and calls in a short count, charges flat guns, shuts the armory's shutters as routine
  and opens the armory at red alert or when ordered (`goals/warden_armory.dm`, `goals/security_tactics.dm`).
- **Red alert** is a plan between two heads at two keycard devices (`goals/red_alert.dm`).
- **Quiet-shift work:** ID checks at a post, contraband sweeps of maintenance lockers, the detective's scans of bodies, target practice,
  the HoP's paperwork, Ian, the Captain's inspections and medals (`hop_extras.dm`, `hop_paperwork.dm`).
- **Fighting** (`bot_fighting.dm`, `foundation/`, `apex/`): the heaviest thing in reach, disarms, kiting with a gun against a melee
  fighter, guns at a player's pace, using the room (fuel tanks, doorways), hunting somebody lost, withdrawing from a fight it would lose.
  `goals/robust.dm` is the robust player's traitor play (nanosuit, hit list or rampage, truces); `apex/` is the top skill's: the kill
  planner's opening strike, the director's hints, and what Security and the crew do about it.
- **Officers work as a pair** (`foundation/lanes.dm`). A shot waits for a clear lane, or the officer walks to where there is one. One cuffs
  and the others stand where the suspect would run. Short of handcuffs it's cable, or a locker shut on them (`foundation/makeshift_cell.dm`).
- **Calls that name a place** send officers there, not to the caller. An apex traitor with an officer stood by its mark can call in a fight
  at the far end of the station (`foundation/false_lead.dm`). Two calls from one voice with nothing there and Security stops listening to it
  for 15 minutes. An officer who's losing shouts on Security's channel and up to three come (`foundation/officer_down.dm`); so can a player.
- **A weapon on the floor** is gone for when it's nearer to the bot than to the other one, and picked up after an arrest
  (`foundation/loose_weapons.dm`). Crew who won't fight may drag a casualty clear (`foundation/drag_clear.dm`).

## Files

| File | What it holds |
|---|---|
| `bot_law.dm` | Space Law: charges, codes, sentences, who is in charge, capital cases (`bot_case`), searching and stripping a prisoner |
| `bot_fighting.dm` | `handle_combat()`'s toolkit: weapon choice, disarms, shooting, throwing, reloading, bomb carriers |
| `foundation/tactics.dm` | What a room offers against somebody: the fuel-tank shot, doorways, barricades |
| `foundation/hunt.dm` | Looking for somebody lost; where a killer goes without having seen its mark; cutting a runner off |
| `foundation/lanes.dm` | The tiles a bolt crosses, a clear lane for it, covering a colleague's arrest |
| `foundation/makeshift_cell.dm` | Holding somebody with no handcuffs: cable, a locked or welded locker |
| `foundation/false_lead.dm` | Calls that name a place, false alarms, and a traitor's lie on the radio |
| `foundation/officer_down.dm` | An officer who's losing shouts for the others |
| `foundation/loose_weapons.dm` | A weapon lying loose in a fight and after an arrest |
| `foundation/drag_clear.dm` | Dragging a casualty out from beside a fight |
| `foundation/gunfight.dm` | Shots at a player's pace, firing from the dark |
| `foundation/threat_read.dm` | Seeing a threat coming: a tank by a gunfight, a plasma canister, a gun with nothing to answer it |
| `foundation/tactical_map.dm` | The station as rooms and the links between them, dead ends and chokepoints |
| `foundation/escape.dm` | An apex bot shut in breaks out; cutting through a wall |
| `apex/survivors.dm` | The crew against a killer: hiding in a locker, a brave one arming up |
| `apex/combat.dm` | Kiting, choosing which fights to stay in |
| `apex/defenders.dm` | Security reading a strike coming (tank bomb, plasma drag); the armory for any killer |
| `apex/kill_planner.dm` | An apex rampaging traitor's opening strike |
| `apex/director.dm` | The director's hints of where a hunted person roughly is |
| `goals/security_patrol.dm` | Wanted list, witnessing, arrest, calls for help, the brig walk, the cell timer |
| `goals/security_tactics.dm` | Gather-first against a nanosuit, backup calls, the armory at red alert, arming up |
| `goals/security_custody.dm` | Prisoners left lying, a full brig, no ID, taking over a prisoner, new ID from the HoP |
| `goals/security_medevac.dm` | A prisoner who needs a doctor: to Medbay, or kept in the Brig for one |
| `goals/security_armed.dm` | Against somebody armed: ammo, recharging, flash and baton when the gun is empty |
| `goals/security_id_check.dm` | ID checks at a checkpoint |
| `goals/security_brig_first_aid.dm` | A bleeding prisoner is patched from the Brig's kit before being left |
| `goals/brig_order.dm` | A rowdy prisoner settled; wall flashers in a fight |
| `goals/prisoner.dm` | What a prisoner does in a cell, and trying the window |
| `goals/released_prisoner.dm` | Things back from the cell locker; a prisoner kept cuffed for going for an officer |
| `goals/warden_armory.dm` | The Warden's armory round; the armory as a place to stroll to |
| `goals/contraband_sweep.dm` | Officers' sweeps of maintenance lockers |
| `goals/detective.dm` | Scanning a body, calling it in |
| `goals/red_alert.dm` | The two-head plan to take the station to red |
| `goals/check_alert_console.dm` | An engineer notices an alerting console and reads it |
| `goals/robust.dm` | The robust playstyle, traitor plans, the nanosuit, threats and pacts; what the crew does about it |
| `goals/fight_the_suit.dm` | The crew going for a nanosuit with what is to hand |
| `goals/carry_casualty.dm` | Bringing out somebody a doctor can't reach |
| `goals/hop_extras.dm` | Ian, the detective's camera, target practice, the Captain's inspections and medals |
| `goals/hop_paperwork.dm` | The HoP files what was done at the ID console |
| `goals/monster_response.dm` | Calling in a monster; Security goes, the rest keep clear |
| `goals/xeno_nest.dm` | Calling in and clearing a xeno nest |

## How a bot comes to do this

- **Duties** (`bot_duties.dm`, asked while the bot idles in wander; the number is the priority within its tier). Urgent: `loose_prisoner`
  62, `prisoner_down` 60, `cell_order` 55, `collect_confiscated` 45, `take_over_prisoner` 36, `book_the_killer` 33, `order_armory` 32,
  `open_armory` 31, `arm_up` 30, `red_alert` 30, `new_id_from_hop` 18, `clear_xeno_nest` 30. Work: `recharge_gun` 25, `armory_round` 15
  (every 4-8 min), `hop_paperwork` 12, `contraband_sweep` 10 (5-10 min), `id_check` 8 (5-10 min). Also `detective`, `firing_range`.
  `blast_doors` (`bot_departments.dm`) is the Warden's routine at the armory shutters.
- **Reflexes and hooks:** the witness hook above; `on_attacked()` (`bot_brain.dm`) makes a victim radio it in (`bot_call_security()`) and an
  officer arrest the one who hit it; `on_heard_security_call()` (`Hear()`) sends the nearest few officers to a cry for help;
  `try_security_round()` is the patrol's look for somebody wanted on the HUD or something to restock; `notice_monsters()` every 2 s.
- **Requests and calls:** a request to Security at a console sends the nearest free officer; `hand_over_prisoner()` posts a prisoner
  an officer without a card can't book, and `take_over_prisoner` answers it.

## The main goals

- **`brig_prisoner`** (`security_patrol.dm`): steps: walk to the prisoner, grab them (`grab_patient`), fetch the Brig's kit if they bleed,
  walk to the cell's deep tile, `process_prisoner` (phases: swap places; search; confiscate, orange, close the locker; patch up and
  uncuff, one action a second), walk to the timer, `start_sentence`. Other strategies: `take_to_prison` (a permabrig ruling),
  `let_off` (no cell, small charge), `medevac` and `brig_care` (`security_medevac.dm`). Left at Medbay (`leave_at_medbay`), the
  prisoner's claim is let go, so a doctor's blood or treatment isn't turned down as "already being seen to" with the officer still by
  them (`brig: a pale prisoner the officer's left at Medbay is given blood`). `brig_care`'s call for a doctor goes out on the common
  channel: an officer's headset has no Medical (`bot_channel_line()`, `bot_chat.dm`). A pale prisoner kept for a doctor
  (`kept_for_a_doctor()`) is given blood where they're kept: the doctor wheels over the nearest drip it can get to, in Medbay or not
  (`free_iv_drip_near()`), a medic at a job for them counts as coming (`bot_medical_coming_for()`), and the officer keeps them there
  while the drip runs instead of walking them off with the needle in. Before, 11 of the 12 called for in Bot Shift watch4 went
  unanswered: the doctor came, found nothing it could do there and left (`watch found: a pale prisoner Security's keeping...`,
  `MAP=hippiestation`, by name). In the cell an officer spends 20-30 s with a
  prisoner: that is the number of things taken off a person at a person's pace, and the user's ruling (everything but their clothes).
  With no cell free and a holding cell on the map the strategy is the same walk to a tile in it, then `park_in_holding` (let go, say so).
- **`respond_to_call`**: walk to the caller; answered from outside a cell with a sentence running.
- **`search_for`** (`foundation/hunt.dm`): a hiding spot, the search's centre or a room with no way to it is let go on the first route
  that fails, not planned again every half second, twelve times a locker (Bot Shift watch5 run9: a traitor outside the Brig, 25 plans
  in a second of the server's time; `hunt: the nearest locker has no way to it`).
- **`cell_order`**: flash from the timer first, in, baton, recuff, drag onto the bed and buckle. One officer to a prisoner.
- **`armory_round`**: count the guns, call a short count, charge a flat gun at a recharger and rack it again.
- **`traitor_kill/robust`** (`robust.dm`): `close_in` (jump, shoot, or run at them by what it has seen), `strike/robust`, then the mark's card
  and gun. Gives up after 90 s of chase, or after eight goes at a route with no step taken (`BOT_ROBUST_STUCK_TRIES`).

## Knobs

Defines at the top of each file; the ones that change what a watcher sees: `BOT_SEC_VIEW_RANGE`, `BOT_CALL_RESPONDERS(_DANGER)`,
`BOT_ARREST_LOST_TIMEOUT` (30 s), `BOT_ARREST_MAX_DURATION` (5 min), `BOT_ARREST_RETRY_REST` (3 min) (`security_patrol.dm`);
`BOT_CELL_WAIT_*` (3 / 6 / 8 min before a small charge is let off), `BOT_PICKUP_REST/TRIES` (`security_custody.dm`);
`BOT_ROBUST_CHASE/REST/BLOCKED_REST/STUCK_TRIES`, `BOT_RAMPAGE_TEMPER`, `BOT_UNDERCOVER_WAIT_*` (`robust.dm`); `BOT_UNCUFF_FIGHT_WINDOW`,
`BOT_KEEP_CUFFED_FOR` (`released_prisoner.dm`); `BOT_ARMORY_OPEN_TIME` (`security_tactics.dm`); `BOT_PANEL_REST` (`bot_departments.dm`).
World params for Bot Shifts: `bot-traitor-plan=rampage|"hit list"|undercover|saboteur`, `bot-map=testbench`, `bot-chaos=N`,
`bot-explorers=N`, `bot-silicons=N` (the AI bolts doors round a suit and opens the armory). Config: `BOT_CREW`.

## Gym scenarios

`NOCOMPILE=1 tools/bot_gym/run_bot_gym.sh "<filter>" <runs>`, wrapped for a shared machine. Filters that cover this area:
`"^(security|brig|warden|law|arrest|robust|detective|hop|red alert|prison|custody|apex|fight)"`. This review's scenarios are in
`gym/scenarios_bm5_security.dm`: a prisoner doesn't report the officer who subdued them; no stroll into an empty cell, the holding cell or
a shut armory; the Warden shuts the armory from the button outside; a full brig puts a prisoner in the holding cell; a walk that keeps
failing is put down first and then handed over; a plasma drag already called in doesn't cut the look round short; the director's clue is
never the hunted's own tile; a go at the paperwork that falls through waits before the next; a gun left in a recharger is fetched back. Run the station-wide ones (`armory`, red alert, `warden: no stroll`)
by name and alone: they share `GLOB.bot_armory_open_until` and the alert level. The duels and "keeps a swordsman at arm's length" are stats:
they fail now and then under load and pass alone.

## Known limits and open items

- With every cell taken, a prisoner goes to the holding cell where the map has one (Meta's; up to `BOT_HOLDING_CAPACITY` 4), cuffed, and an
  officer comes back when a cell frees (`waiting_in_holding()`, `left_lying()`). Hippie has no holding cell: there they wait where they were
  cuffed, in a line (`bot_cell_waiting`), or are let off with a warning for a small charge.
- A robust traitor's chase that got nowhere (bm5_ev1 run9, 14 minutes; run12, 3.3 minutes): the first was a Captain's ID in the other hand,
  which `allowed()` doesn't read (fixed in `bot_movement.dm`/`bot_doors.dm` by the movement review: it swaps hands, and a door it gave up on
  isn't planned through). `close_in` still has two backstops of its own: eight goes at a route from the same tile with no step taken
  (`BOT_ROBUST_STUCK_TRIES`), and five walks in a row that end inside a second (`BOT_ROBUST_QUICK_ENDS`); each rests the mark four minutes.
  Neither could be reproduced in the gym (a walk the planner refuses never starts there).
- A walk with a prisoner that comes to nothing is written down (`note_escort_failed()`, `goals/security_custody.dm`): the next go waits 15 s,
  30, 60, then 2 minutes; after two failures it starts by putting the prisoner down (`subdue_to_drag`); the fourth asks another officer
  (`hand_over_prisoner()`). A cuffed prisoner behind doors the officer's ID doesn't open (Hydroponics, bm5_ev1 run11) isn't walked to at
  all: `no_way_to_prisoner()` asks on the radio for the doors round them to be opened (the `let_out` request), and counts the same.
- `GLOB.bot_monsters` holds the monsters themselves for up to 5 seconds between looks.
- Prisoners' processing is 20-30 s in the cell. Cutting it needs a ruling on what a person takes off a prisoner.
- No gym scenario covers the Hippie-only chute and trapdoors beyond `brigged/trapdoor_open`.
- Read in full, with nothing wrong found, and given their numbers a name: `foundation/` (`tactics`, `hunt`, `gunfight`, `threat_read`,
  `tactical_map`), `apex/`, `security_tactics`, `security_armed`, `security_id_check`, `contraband_sweep`, `red_alert`,
  `check_alert_console`, `fight_the_suit`, `carry_casualty`, `xeno_nest`, `hop_extras`, `bot_law.dm` and `security_patrol.dm`. What was wrong:
  a plasma drag it had called in still counted as something it did, and cut the rest of the bot's look round short
  (`look_out_for_canister_drags()`); the director's clue could be the hunted's own tile (`bot_director_rough_turf()`); a go at the HoP's
  paperwork that fell through was tried again every 30-60 s, each go taking a sheet and leaving a written one on the floor
  (`hop_paperwork.dm`); and a gun left in a recharger when `drop_goals()` ended the charging (it doesn't run `on_give_up`) stayed there for
  good, the officer unarmed (`gun_in_recharger`, `goals/security_armed.dm`: the duty fetches it back).
