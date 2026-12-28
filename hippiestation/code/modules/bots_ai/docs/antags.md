# Antagonists played by bots

Written for the 2026-12-01 bot review (area "antags"). The code is `hippiestation/code/modules/bots_ai/goals/`; the gym scenarios are in
`gym/scenarios_bm5_antags.dm` and the older antagonist files named at the foot.

## What it does in play

Every antagonist is a crew bot with the game's own antagonist datum, played the way a player plays it, through the same buttons and menus:

- **Traitors** get on with their job for a few minutes, buy an emag (and a sword, a pistol or a nanosuit) off the uplink hidden in the PDA, then
  work through their objectives: steal the named thing (loose, in a locker, case, fridge, filing cabinet or suit unit; off the Captain's body for
  the disk), kill the named person once few enough are watching, download research onto a disk, hijack the shuttle. A "hit list" or "rampage"
  traitor goes loud from the start (goals/robust.dm, the Security area's file).
- **Saboteurs** are traitors with one to three acts of vandalism on top: a plasma flood, a grenade or a superboom in a crowd, a tank bomb left in
  Security, the engine switched off, slimes let out, a plague spiked into the bar's drinks, a recycler emagged so the disposal bins kill. Each act
  waits for the room to thin out and is called in by whoever sees it.
- **Nuclear operatives** shop at the base, suit up, fly in once the leader says, take the disk off whoever has it, arm the nuke and hold it.
  **Wizards** buy a loadout, teleport to the crowd and fight with spells. **Cultists** convert and sacrifice and finally draw Nar'Sie's rune.
  **Changelings** feed on people on their own. **Revolutionaries** flash recruits, then go for the heads (by what they've seen of them, or a
  search from the head's office: the uprising used to follow a head's position through walls). **The blob** is an overmind that builds and
  spreads once a second.
- **The crew's side** is here too: answers to a loose slime, a ticking bomb, a loose engine, a virus, a rune, a cult, operatives about, a
  massacre ("who's killing everyone?", sticking together), and the blob (fighting it, emitters, the rally, bombs).
- **Powergamers** (a playstyle, not an antagonist) climb a ladder: more access from the HoP, powers from Genetics, a virus, heals, nanites, a gun.

## The files

| File | What is in it |
|---|---|
| `traitor.dm` | the traitor duty, the uplink, steal goals (every holder), the kill goal with stalk and strike, the Captain's disk off a body |
| `traitor_objectives.dm` | download research (lathe, console), hijack (the loyal aboard, nearest first) |
| `traitor_borg.dm` | subverting a cyborg with an emag; the cyborg's radio call when its cover is tampered with |
| `sabotage.dm` | picking an act (weights, tries), witnesses calling it in, the plasma flood and the fire-alarm blinding |
| `sabotage_virus.dm` | the plague brew and the spiked drinks; the whole crew side of disease (sample, cure, feeling ill) |
| `sabotage_slimes.dm` | slimes let out; loose creatures called in and put down by Security |
| `sabotage_grenades.dm` | the explosive grenade and the superboom pill, thrown or swallowed in a crowd |
| `sabotage_bomb.dm` | the timed tank bomb left in Security or on the Bridge; the crew pulling or fleeing a ticking one |
| `sabotage_engine.dm` | the tesla or supermatter loop switched off; a loose engine called in |
| `sabotage_deathtrap.dm` | emagging the disposal recycler, and what it makes possible (binning somebody at its mercy) |
| `sabotage_accidents.dm` | the chaos director's slime, chem and virus accidents for ordinary crew |
| `nuke_ops.dm` | the operatives' team, shopping, suits, the launch, the disk, arming the nuke |
| `nuke_defence.dm` | the crew's answer: hole up with the disk in the Brig, guard it, recover it off a body |
| `cult.dm` / `cult_response.dm` | the cult's conversions, the sacrifice and the summoning / runes called in and broken, holy water |
| `changeling.dm` | feeding: blade, blows, kill grip, absorb; reviving stasis |
| `wizard.dm` | spellbook, robes, scroll, spells at range, blink or jaunt away |
| `revolution.dm` | flashing recruits, going for the heads of staff; promoting a new head revolutionary |
| `massacre.dm` | "three dead and a killer about": the answers to who and where, and sticking together |
| `blob.dm` / `blob_tactics.dm` | the overmind; the crew fighting it, emitters, generators, the rally; strain advice and bombs |
| `hijack_plasma.dm` | the shuttle hijack's plasma: the kit, the canister aboard, the fire; Security guarding the airlocks |
| `acquire_captains_id.dm` | the Captain's spare ID, and the fire axe / fuel / locker-breaking helpers many goals share |
| `powergame.dm` | the powergamer's ladder, and the requests that go with it (genes, heals, nanites) |

## How a bot comes to do this

- **Becoming one.** `bot_make_traitors()`, `bot_make_changelings()`, `bot_start_revolution()`, `bot_spawn_nukeops()`, `bot_spawn_cult()`,
  `bot_spawn_wizards()`, `bot_spawn_blob()` (Bot Shift params, round types in `bot_round_type.dm`, an admin's panel) or the antagonist datum's
  own `on_gain()` set `bot_traitor`, `op_team`, `bot_cultist`, `bot_wizard`, `is_changeling`. A traitor then picks a plan (`pick_traitor_plan()`:
  undercover, hit list, rampage) and a first quiet period (`traitor_business_after`).
- **Duties** (asked every few seconds to minutes, the brain starts the first that has work): `traitor` (30-90 s, 3 s once loud), `nuke_op`,
  `wizard` (2-4 s), `cult` (2-5 s), `changeling` (30-90 s), `revolution` (10-30 s), `hijack_prep`, `power_ladder`, and the crew's
  `hole_up_with_disk`, `guard_the_disk`, `recover_disk`, `break_runes`, `deconvert`, `loose_slimes`, `sample_the_sick`, `cure_the_sick`,
  `feeling_ill`, `group_up`.
- **Reflexes and look-rounds** (the brain asks every pass or every few seconds): `dodge_blob()`, `fight_the_blob()`, `mind_stasis()`,
  `mind_ticking_bombs()`, `notice_runes()`, `notice_loose_slimes()`, `bot_notice_loose_engine()`, `answer_massacre_question()`.
- **Requests** (bot_requests.dm): `/datum/bot_request_kind/genes`, `heal_chems`, `nanites`: a powergamer calls, the right job takes it.

## Main goals

- `traitor_steal`: picks the nearest holder of the thing that it knows of (`bot_steal_holder_workable()` skips what it has no way into), then
  a strategy by holder: loose (grab), a closet (open it, emag the lock, or break it with a fire axe), a display case (smash), a smart fridge or a
  filing cabinet (the machine's own button), a suit storage unit. The thing goes in the bag (`stash_stolen()`). A try that fails parks the
  objective two minutes, and two more for each try in a row that has failed, up to ten (`BOT_TRAITOR_PARK_STEPS`). With none of the
  thing known of, it's parked half a minute (`BOT_TRAITOR_NONE_KNOWN_PARK`).
- `traitor_kill`: arm (sword off the uplink) then `stalk` (follow until beside them with few enough watching, 150 s at most) then `strike`.
  Every failed wait lets it put up with one more witness, to three. The hit-list version is `traitor_kill/robust` (goals/robust.dm).
- Sabotage: `sabotage_plasma`, `sabotage_grenade`, `sabotage_superboom`, `sabotage_plant_bomb`, `sabotage_engine`, `sabotage_slimes`,
  `sabotage_virus` (+ `sabotage_grind_plasma`, `sabotage_spike_drinks`), `emag_recycler`. Each waits for `sabotage_unwatched()` (30 s) before
  the act, then `bot_witness_sabotage()` lets bystanders call it in. Three goes at one act that come to nothing put it off ten minutes.
- Operatives: `op_shop`, `op_suit_up`, `op_tank`, `op_board`, `op_launch`, `op_hatch`, then `op_disk` (kill and take), `op_grab_disk`,
  `op_eject`, `op_arm`. `op_business()` decides each time; a man it couldn't get to is rested 30 s.
- Cult: `cult_scribe` (Offer rune), `cult_take` (stun, shackles, drag), `cult_wait`, `cult_summon` and `cult_gather` (Nar'Sie's rune).
- Blob (crew): `approach_blob`, `rally_for_blob`, `fight_blob`, `blob_emitter` (+ `/generator`), `open_blast_door`, `toxins/blob_bomb`.

## Knobs

- Bot Shift / gym world params: `bot-traitor-plan` (undercover, hit list, rampage, saboteur), `bot-traitor-jobs` (traitors in these jobs first),
  `bot-sabotage=<act id>`, `bot-sabotage-after=<seconds>`, `bot-sabotage-suicide`, `bot-chaos=0|1|2` (how many saboteurs and accidents),
  `bot-nukeops=N`, `bot-wizards=N`, `bot-cult=N`, `bot-blob=1`.
- File defines worth knowing: `BOT_TRAITOR_PARK`, `BOT_STALK_TIME`, `BOT_TRAITOR_MAX_WITNESSES` (traitor.dm); `BOT_SABOTAGE_*`
  (sabotage.dm); `BOT_OPS_PLAN_MIN/MAX`, `BOT_OPS_LAUNCH_WAIT` (nuke_ops.dm); `BOT_CULT_OP_GAP`, `BOT_CULT_SCRIBE_RETRY` (cult.dm);
  `BOT_LING_*`; `BOT_REV_*`; `BOT_BLOB_*`; `BOT_POWER_*`. `BOT_ANTAG_TARGET_REST` (30 s) is shared (code/__DEFINES/~hippie_defines/bots_ai.dm).

## Gym scenarios

Added by this review (`gym/scenarios_bm5_antags.dm`):

```
NOCOMPILE=1 tools/bot_gym/run_bot_gym.sh "filing cabinet|traitor doctor|nearest man in view is behind glass|operative takes the disk|uprising doesn't walk straight|card that opens the door" 3
```

The older ones: `scenarios_traitor.dm` (steal from every kind of holder, kill, witnesses), `scenarios_sabotage.dm` (every act and the crew's
answers), `scenarios_robust.dm`, `scenarios_kill_plan.dm`, `scenarios_bm_antags.dm`, `scenarios_powergame.dm`, `scenarios_blob.dm`,
`scenarios_blob_tactics.dm`, `scenarios_standins.dm` (nukies, wizard), `scenarios_silicon_work.dm` (subverting a cyborg).

## Known limits and open items

- **A traitor refused at a door its card "opens"** (bm5_ev1 run9, Wren Gallagher: fourteen minutes in the Head of Security's office, 14 log
  lines a second). Cause, found with a gym scenario: it held the Captain's card, taken off a body, in its *other* hand. The route planner
  counts a card in either hand (`route_card()`, bot_hopping.dm); a door reads only the active hand and the worn card (`allowed()`,
  access.dm). So the walk planned through the door and was refused at it, and the chase set off again at once, and again. Fixed in
  `clear_one_blocker()` (`swap_card_into_hand_for()`, bot_doors.dm; the movement review fixed the same thing and the merge kept its version): a person puts the card in the hand that counts. The doctor-courtesy half
  of it (91 tool fetches in 3 s, `medical_kept_out_of()`) is fixed too: a traitor out on its crime isn't kept out by manners.
- **The chase's re-walk loop in general** (goals/robust.dm `close_in`, the Security area's file): when a walk ends at once at something it can't
  get past (Robin Castellanos, run12: a MULEbot in a corridor, "giving up - can't get past", 3 minutes) the step sets off for the same spot
  again. No gym scenario made it happen (the planner declined every dynamic blocker tried); a guard (the same walk ended within a second five
  times running: give the mark up) is for whoever owns that file.
- `acquire_captains_id` is retried every one to two minutes after each give-up for the rest of the shift (bot_brain.dm, `goal_giveup_time`).
- Cuffed traitors in the brig "wander" in their cell after the arrest; they struggle at the cuffs (bot_reflexes.dm) and nothing here runs.
- No gym scenario shows the accelerator's one-press-a-click (needs a built accelerator), the cult scribe throttle, the operatives' and
  changelings' rests, or the creature `finish()` fix; they are covered by compile, lint and the area's existing scenarios.
- The "steal the plutonium core" objective (the core sits inside the self-destruct nuke) and any other thing locked in a machine the steal
  goal has no strategy for are skipped (`bot_steal_holder_workable()`): a traitor with only those left does nothing about them, as a player
  without the know-how wouldn't. Before this review it would have been given the closet strategy (fetch an axe, break a lock) for it, which can't work.
