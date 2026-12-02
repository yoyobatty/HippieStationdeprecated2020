# Bot review, 2026-12-01

The ask: no bot behaviour a watching player would call odd, looping, unnatural or funny (the two examples: Security standing in the cell
with a prisoner they'd just brigged; miners riding the shuttle back and forth), and the code reviewed, documented and readable.

## How it was done

- Ten Sonnet agents, one area each (core, movement, social, security, antags, engineering, science, supply, medical, service), plus a
  second movement agent for the files the first didn't reach. Each worked in its own worktree and branch off `bm5/base`
  (origin/fast-atmos merged with the eight unpushed local commits), read every file of its area, and fixed what it found.
- Every behaviour fix has a Bot Gym scenario that fails on the old code and passes on the new (`tools/bot_gym/ab_gym.sh`): 172 new
  scenarios in `gym/scenarios_bm5_<area>.dm`. Every commit compiled with 0 errors and 0 warnings and added nothing to the lint.
- Evidence came from Bot Shifts: 12 shifts on the base before the work, then 12 on the merge after each round of fixes, read with the
  scanners in `tools/bot_gym/` and a new one, `oddities.py` (staff in cells, z-level ping-pong, room loops, repeats, item churn,
  idling in other departments).
- Branch `bm5/merge` (worktree `H:/HippieStationdeprecated2020-master/hb5_merge`): about 215 commits over `bm5/base`, 230 files,
  ~15,600 lines added. About 3,300 new `///` doc comments, a header on every file, and a guide per area in `docs/` (start at
  `docs/README.md`).

## The two examples

- **Security standing in the cell.** The fix of 2026-11-30 held for the officer's own duty. What remained: a Warden 316 s in a cell
  was a prisoner herself (a prisoner she flashed as his cuffs came off radioed "attacked me in brig", and the HoS arrested her);
  prisoners no longer report an officer's stun or flash. Nobody strolls into an empty cell, the holding cell or a shuttered armory.
  The Warden shuts the armory from the button outside, once as routine, not every 90 s from inside. Staff time in cells is now the
  25-50 s of booking a prisoner. A full brig puts the next prisoner in Meta's holding cell.
- **Miners riding back and forth.** Six causes, all fixed: the tank gauge read differently at each end (a 40% tank went down, then
  came straight back); a look made while still knocked down on landing failed the gear and sent the shuttle home; a hurt miner was
  patched and sent down, came back hurt, again and again; a full spare tank in the bag read as "no air"; a miner who came up for air
  and found none went straight back down; a miner set down in a window tile by a swarmer couldn't route anywhere. Quick sends of the
  shuttle (straight back on arrival): 33 before, 11 and 17 in the two after batches. What's left is real work: a 45-ore satchel
  filled in 2-3 minutes, up, unload, down. Every trip home now logs its reason once.

## Before and after (12 Bot Shifts each, 40 minutes, Hippie and Meta, 30 bots, 2 traitors)

| Measure | Before | After (round 2) |
|---|---|---|
| Give-up loops (one goal failing for minutes) | 80 loops, 675 game min | 40 loops, 301 game min |
| Security staff in cells (20 s or more) | 44 | 36 (booking prisoners) |
| Idling in another department | 53 | 36 |
| Same goal on one target, 5+ in 10 min | 1,048 | 952 |
| Same item picked up 4+ times in 5 min | 1,170 | 1,008 |
| Mining shuttle sent straight back | 33 | 17 |
| Apology lines ("Sorry.", "My bad.") | 16.6% of all lines, 708 repeats | 1.7%, 4 repeats |
| Lines per bot per game minute (the player: 1.54) | 0.62 | 0.49 |
| Humanness (Turing judge, 0.5 = can't tell) | 0.452 | 0.457 (no significant change) |
| Bot Gym, full | 1219 pass / 22 fail | 1364 pass / 17 fail, every failure passing alone or failing the same on the base |

Room-to-room loops went from 42 to 52: mostly bartenders and cooks between the kitchen and the bar, and chemists delivering.
Stillness (8 s or more in one place) is about 39% of bot time against the player's 29%; most of it is now correctly recorded as
sitting (the idle record used to name the goal that ended a stretch, not the one held through it).

## What changed, by area (each guide in docs/ has the full list)

- **Core:** strolls keep to rooms the bot has business in, lean to nearer rooms (median stroll 43 to 35 tiles) and no longer write off
  the bot's own room when one spot is unreachable; Bridge blast doors shut only for a threat, and doors shut for a threat open only
  after 4 minutes unseen (Council Chamber flipped 8-14 times a shift); a give-up rest that doubles (5, 10, 20, 30 min) and resets on
  success; a let-out walks through the door opened for it (27% of let-outs failed) and opens the room's door, not a cupboard's;
  desk sits 60-180 s; no raw dough or spider eggs as meals; shoes fetched are worn.
- **Movement:** a key card in the other hand is swapped to the hand that counts (a traitor refused at a door 14 times a second for 14
  minutes); a door given up on isn't planned through; a stuck MULE is walked round; two walkers swap places instead of one stepping
  aside; locked air alarms need the right ID, else Engineering is told once; magboots, canisters, extinguishers and suits at a person's
  pace; no knowing what's in a shut locker beyond what the map put there; a lost tow is gone back for; a bot's own ID goes back in its
  PDA (147 of 208 routes of one Cargo bot had no access); a bot in a window's tile steps off it.
- **Social:** apologies capped; greytiders keep the spree going and break out the way they came; door holds let go after 12 s; crates
  under a MULE left alone; a blast-door button pressed before calling for help.
- **Security:** a holding cell for a full brig; escorts that fail stun first, then hand over, or ask for the doors; a gun left charging
  is fetched back; ID checks don't freeze at the post; HUDs fetched only from lockers the officer can reach.
- **Antags:** documents out of the filing cabinet, not an axe at its lock; escalating rests for steals that keep failing; wizards and
  operatives leave a man behind glass; operatives report on their own channel; the uprising finds heads by sight, not through walls;
  a server-hang loop in accelerator sabotage fixed.
- **Engineering:** the supermatter's third emitter on Meta switched on from behind (everybody out of the beam first); the emitter
  doorway wait; a rebuild that swapped two cells for ever; four leaks and list bugs.
- **Science:** the Experimentor in one trip; slime extracts without juggling; RPED kept in hand; one set of Medbay limbs between
  roboticists; a Ripley chassis printed into a nook dragged out first; toxins rests a failing stage; waits that could last for ever
  capped at a minute.
- **Supply:** the shuttle causes above; a goliath it can't hurt left alone after 12 shots; a mech miner stops walking at an
  unreachable Ripley; an explorer switches its jetpack on before crossing space.
- **Medical:** the medicine loop (103 give-ups): energy read for the whole brew, the last 30% kept for orders, doubling rests; beakers
  the way a player gets them; turns at the heater and ChemMaster; a buffer cleaned before pills; cryo only cryoxadone; a bot steps away
  from a machine that sizzles.
- **Service:** botanists keep their tools, bag the crops in one click and take a breather; cooks lay parts on the table and stay on
  the kitchen's side; a bartender with no way to the dispenser doesn't start drinks.

## Changes to play the user should know of

- `code/modules/events/spacevine.dm`: vines were deleted the first time their tile's air was processed (the upstream code has the same
  bug), so the Spacevine event grew nothing. Vines now die only to heat: the event works.
- Bots stroll less far, sit shorter at desks, and some jobs leave things to others (doctors leave medicine to a chemist when there is
  one). Each agent's guide lists its rulings.

## Open

- Toxins stage 10 (a route from storage to the port with a canister in tow failing at once in one shift): probably a door's state;
  the retry is bounded.
- Empty last pill in about 40% of multi-pill batches (older than the review): mitigated (thrown away, logged); the next batch's
  "buffer holds" lines should show if a stale buffer total is the cause.
- Hippie Station has no holding cell, so a full brig there still waits.
- Kitchen recipe give-up loops (7 in the last batch) and bar/kitchen room loops are the largest left.
- Flaky scenarios that fail the same on the base: capstone 1 and 9, a nanosuit stunprod fight, the swordsman duel, the RPED round
  when several copies share a techfab.

## Follow-up, 2026-12-02: the open items

Branch `bm6/open`, measured with 12 more Bot Shifts (`bm6_after_1`) against the same before batch:

| Measure | Before | After the review | After the follow-up |
|---|---|---|---|
| Give-up loops | 80 (5.0% of bot time) | 40 (2.2%) | 28 (1.8%) |
| Room-to-room loops | 42 | 52 | 33 |
| Idling in another department | 53 | 36 | 25 |
| Cook give-up loops | (not in the top) | 7 | 2 |
| Stood still 8 s or more (s) | 229,135 | 196,502 | 173,909 |
| Humanness | 0.452 | 0.457 | 0.458 (no significant change) |
| Bot Gym, full | 1219 / 22 | 1364 / 17 | 1371 / 15, every failure passing alone |

- **Cooks:** what lies on the prep table is already counted, so it's no source for one more (a cook laid its soybeans down and fetched
  them back, ten times a second, until forty errands gave the dish up).
- **Strolls:** a room strolled to in the last four minutes isn't picked again while there are others (bar, kitchen, bar, kitchen).
- **Hippie Station's Brig:** with every cell taken, a prisoner waits in the processing room (there's no holding cell) and is fetched when one
  frees.
- **Stroll stops** a little shorter: 6-18 s by somebody, 5-15 s by a chair.
- **The "empty last pill"** was a log line: `log_list()` said "no reagents" whenever a transfer emptied its source (tg code, fixed); the
  bots' own check found no empty pill in 324 batches.
- **Gym:** the department RPED check keeps to its own arena (2 of 6 to 6 of 6); the statistical scenarios are listed in `docs/README.md`.
- **Toxins stage 10** didn't recur. One new, bounded loop on Meta: a scientist that lost its hold of a canister on arrival at a port retried
  eight times in about eight game seconds before the lab's rest stopped it.
- **Still open:** Meta's third supermatter emitter goes unlit in some shifts (most of the 74 give-ups were in two shifts, the tile behind it
  unreachable, likely bad air there); bots are still stiller than the player (about 35% of their time against 29%).
