# Bot work, night of 2026-11-29

Branch `bm4/night` in `hb3_land`. **Pushed to origin/fast-atmos at 12:05 as 5965a738, at 13:45 as e9aa6964, and at 19:45 as f7d23800** (34 commits since 2cff2742, rebased onto the other sessions' work). The full gym passed 1181 of 1194; the 13 failures all pass alone (load).

## Measured (paired shift batches, 12 shifts each, before = 2cff2742)

**Batch 2 (w1b, 3+3 servers): time between jobs**

| Job | Before | After |
|---|---|---|
| Cook | 56% | 41% |
| Bartender | 66% | 51% |
| Cargo Technician | 79% | 62% |
| Head of Personnel | 67% | 60% |
| Captain | 54% | 55% |
| Security Officer | 61% | 64% |
| Warden | 66% | 65% |
| Clown | 68% | 72% |
| Assistant | 77% | 81% |

- **Humanness** (the Turing judge): 0.462 before, 0.468 after, an interval of -0.008 to +0.020. No drop.
- **Deaths** 35 to 29. Pacing problems 23 to 11. Bots turned back by bad air 448 to 44.
- **Not better yet:** Clown and Assistant didn't move. Their new duties fire, but rarely: in the first batch, 5 pies, 18 drawings, 4 locker ambushes and 0 autolathe prints in 12 shifts. The autolathe is behind Cargo's door on both maps; that's fixed now, and the fix wasn't in this batch.

## What changed

**Bugs found in the batches and fixed** (each has a gym test that fails before and passes after, unless marked):
1. Engineers crashed about 20 times a shift on the message monitor in the telecomms list.
2. Cargo bought the same 50 glass four times in eight minutes. A later fix stopped that from answering console requests and deliveries.
3. Bots with an empty card tried six vending items in a second.
4. The HoP's PDA swallowed another bot's ID card. A cargo tech spent a whole shift locked out of Cargo.
5. Only Security asked the HoP for a new ID. Every job does now.
6. A locked door buzzed three times in one tick (352 times in 12 shifts).
7. At red alert, Security went lethal on a vandal with a fire axe. The user's ruling is that greytiders are never killed.
8. Traitors tried Engineering's protolathe for Science's tech disk 15 times. They now use an allowed lathe, or the autolathe (breaking into Cargo).
9. Bartenders stood still for minutes behind the bar (4 of 24 shifts). They now move along.
10. A chemist escaped down a disposal bin into a sealed corner of Xenobiology and stood trapped for 3 minutes. Bins with no way out are skipped now.
11. A MULE in a corridor was walked into over and over. It's now treated as a blocker and the bot goes round.
12. Checked and not bugs: a suffocation death in normal air (critical condition), and one friendly-fire shot in a crossfire.

**New work:**
- **Assistant:** prints the tool it lacks at an autolathe, or radios Cargo to print it.
- **Cargo:** prints those orders and carries them over.
- **Clown:** cream pies at heads, crayon drawings, locker ambushes.
- **Bartender:** collects empties, walks radio orders over, carries kitchen dishes to bar tables, keeps order (a warning, then the shotgun).
- **Crew far from the bar or kitchen:** radio for a drink or a meal, which gets carried over, and they eat or drink it.
- **HoP:** pats Ian.
- **Captain:** inspects departments and calls the janitor or engineers for what it finds.
- **Detective:** photographs the scene and files the photos with the report.
- **Officers:** firing range practice (Meta only; the Hippie map has no range).
- **Security:** two to a cell when the brig is full, never for violent prisoners.
- **The AI:** bolts in a known killer it sees alone, as it did nanosuits. Checked only in batches, since the gym can't hold an AI.
- **Crew who see a monster:** call it in. Security comes, the brave and armed fight, the rest get clear.

**New tools:**
- `dk.py slots` (devkit): the PC's shared 16 server slots, with backfill.
- `tools/bot_gym/silicon_report.py`: what the AI and borgs did.
- `tools/bot_gym/repair_report.py`: how long hull breaches stay open (they're logged now).
- `tools/bot_gym/speech_compare.py`: bot talk against the user's in live rounds. Bots talk about two-thirds as much (0.97 against 1.54 lines a minute), in fewer bursts, otherwise alike. Speech isn't a weak spot.

## Since the 12:05 push (pushed at 13:45)

**Pushed again at 13:45 as e9aa6964** (19 commits on top of 5965a738). Full gym 1203 of 1216; the 12 failures all pass alone.

**Humanness** (the Turing judge's score from 0 to 1; how much the bots look like the logged player), paired batches of 12+12 shifts:

| Batch | Before | After | What "after" is |
|---|---|---|---|
| w1c | 0.470 | 0.455 | the 12:05 push (after5) |
| w1d | 0.470 | 0.453 | + medals, sleeper fix |
| w1e | 0.466 | 0.456 | + vending fix, armory, sweeps, ID checks |
| w1f | 0.460 (after3) | 0.461 (after5) | bisect: 11:39 build against the 12:04 one |

Nothing pushed tonight after 12:05 lowered it: after5, after6 and after7 all score about 0.455, and after3 to after5 is flat. The drop of about 0.01 against the start of the night (2cff2742) is in the Wave 1 duties already pushed at 12:05. The earlier batch w1b measured those at +0.006, so batches swing about 0.01 on their own, but four agree on a small drop. The cause looks like a mix effect: the new duties take time from very human-looking work (mixing drinks 0.71, brewing medicine 0.60) and give it to carrying jobs the judge marks down for the item in hand (a drink to go scores 0.33). That's the next thing to work on: how carrying looks.

What I've found and fixed on the way:
- **Fuller hands between jobs** (the judge's biggest tell). An old bug: a bot on a stroll bought a random item off *any* vending machine nearby (wardrobes, tool vendors) and carried it. Fixed; hands are back to the before level (active hand 14.3% before, 14.7% after). Humanness didn't move with it, so this wasn't the main cause.
- **Standing next to people** went up in w1e, but most of that was three radiation storms that crowded the crew into shelters in the "after" shifts. Event luck, not code.

**More bugs found and fixed:**
13. A badly hurt bot climbing into a sleeper got one random dose of brute or burn medicine and nothing more. An officer at 13 health with 85 brute got the burn one twice and died inside the Brig's sleeper. Now it doses for what's wrong and keeps going until it's above 80 health. Gym: before 0/2, after 12/12.
14. The vending bug above. Gym: before 0/3 (it bought a shirt and tie, a backpack, khaki pants off the wardrobe), after 3/3.
15. ID checks took everybody in a mask or helmet for somebody wearing a stolen ID (24 times in 12 shifts; a Captain in a hardsuit would have been arrested). A DM quirk: passing null to a proc gives it its default. Gym: before 0/2, after 2/2.
16. The Warden called in guns as missing that officers had drawn at red alert (8 times). Guns Security carries count as there now. Gym: before 0/2, after 2/2.
17. An emag could never be analysed for research: it's a card, and cards were on the "never analyse" list with the IDs.

**Checked and not bugs:** deaths rose (25 to 39 in w1c) but that was traitor luck. One traitor in a Nanosuit killed six officers in the Brig; nothing new was involved. A late-joining officer that "found no path" from the Cargo security post was simply locked out of Cargo (no access).

**New work (each with a gym test):**
- **Captain:** once a shift, pins a medal on whoever did the most good work, after opening the medal box with its ID. Never gives away its own medal.
- **Warden:** walks the armory every 4-8 minutes, counts the guns against the shift's first count, calls in anything missing, and recharges flat energy guns and racks them again.
- **Officers and the Detective:** sweep maintenance lockers for stashed traitor kit, and hand anything found in to the evidence locker.
- **Officers:** stand at a checkpoint and ask passers-by for ID. A head's card on the wrong person gets an arrest for theft; anyone else's gets a note on their record.
- **HoP:** writes up its console changes (transfers, access), stamps the sheet and files it in the cabinet, then puts the desk's pen and stamp back.
- **Heads' rounds:** the bridge crew monitor and camera console are stops now.
- **Crew who find a xeno nest:** call it in, and Security clears it: eggs first, then weed nodes, then resin. Two-handed weapons are now wielded before a swing at a thing (a fire axe was swung one-handed).
- **Capstone 7, first step:** when the slime pens are full, the colour with nothing new left to breed goes first, steering toward the rainbow slime.
- **Capstone 4 (hidden research):** a scientist asks Security for traitor kit sitting in the evidence locker; an officer brings it over; it goes through the analyzer and Illegal Technology appears on the tree. Gym 2/2.

**Tool upgrades:** `turing.py score --pulls` with two sets now says which tell changed between them. `held_report.py` with two sets lists what's held more in the second, by the goal that picked it up and by job. New `tools/bot_gym/feature_by_group.py`: one tell's average by job or goal in two batches.

**Already there, so nothing to add:** access changes at the HoP desk, gearing officers up at red alert, chemists keeping the Medbay fridge stocked, questioning witnesses.

## Capstones, evening (pushed at 19:45 as f7d23800)

Push checks: full gym 1210 passed, the 10 failures all pass alone. Paired batch w1g (after7 against this build, 12+12 shifts): humanness 0.468 before, 0.472 after, an interval of -0.015 to +0.023, so no drop.

Order you approved: 10, 9, 7, then 1.

- **Capstone 9, custom virus: done.** A Virologist builds a healing strain the way a player does: a drop of plasma in a little flu, a read on the PanDEMIC, a culture bottle printed of each good new symptom and the rest emptied, then four cultures poured together, named and bottled into the fridge. Gym 4/4 in about 50 s, for example "Second Wind": Flesh Mending, DNA Restoration, Eternal Youth, Mind Restoration.
- **Capstone 7, slime chart: the breeding now steers.** Dead-end colours are culled first, and mutators go on one slime line until its splits are certain to mutate, which is what makes rainbow slimes. Unit tests pass. Not yet measured in a shift: rainbow takes many generations.
- **Capstone 1, Necropolis: first step done.** A bold miner with a kinetic accelerator shoots down a tendril, drags the chest clear before the ground turns to chasm, opens it and takes the loot. In the gym 4 of 6 runs got a chest in about 37 s, and the other 2 backed off hurt and survived. The megafauna itself is the next step.
- **Capstone 10, hijack: close, not seen yet.** The hijacker's plan is the player's: a fire suit, hardhat, mask and tank from a fire closet; a plasma canister staged by the shuttle dock while it's on its way; dragged aboard at docking; lit once under way from beside the canister; then to the far end of the cabin while it burns, and after the survivors. The crew's side: Security stands by the shuttle doors, a canister dragged aboard is called in, and armed survivors fight back. Each Bot Shift with `bot-hijack` now records the outcome at CentCom. Over 11 batches (132 shifts) I fixed what stopped it at each stage. In the last two batches 10 of 12 hijackers got ready, 4-5 canisters got aboard, 2 cabins were lit per batch, and shuttles reached CentCom with 2, 5, 6 and 7 loyal crew alive. Earlier the hijackers died of burns in their own fire; in the last batch both survived it, then lost the fight to the armed survivors (one was shot and ran). So the crew stopping a hijack is now common. A hijack actually succeeding hasn't happened yet, and likely needs a stronger traitor (more uplink gear) rather than new behaviour.

**Bugs found on the way:**
- Miners fired the kinetic accelerator at goliaths 6-7 tiles away (it reaches 3). Fixed; the five goliath tests pass.
- The cargo bounty test failed when two soaps lay side by side (a soap is a slip hazard, so the walk stopped two tiles short). The tech now takes the staged soap at its feet.
- The evacuation duty kept restarting a hijacker's canister drag, and the drag counted as done before the canister was there.

## After the push (evening)

- **Your play folder** (`HippieStationdeprecated2020-master\`) was updated to f7d23800 and rebuilt at 19:43 (0 errors, 0 warnings), with a 2-scenario boot test passing. The other sessions' uncommitted files there were kept. Your open DreamDaemon needs the build reloaded.
- **Megafauna fights** are running in their own session ("Bots fight Lavaland megafauna"), on a branch of its own.
- **Lavaland generation** (HippieStation against Paradise, and new ideas) is running in its own session ("More interesting Lavaland generation").

## Still to do (in order)
- **Capstone 10:** a hijack that actually succeeds. The plan works up to the fire; the hijacker then loses to armed survivors. Next: a stronger hijacker (more uplink gear: a sword, armour, a stun), and re-measure.
- **Capstone 7:** measure in a long shift whether the steered breeding reaches a rainbow slime.
- **Capstones 3, 4 (the alien side), 5 and 6.** Done so far: 1 (tendril; the megafauna is in its own session), 2, 4 (Illegal Technology), 8, 9.
- **Wave 3 of the jobs scope:** floorbots and firebots, cyborgs from an MMI, atmos canisters to departments. Already there: first-aid kits, chemist stock, re-airing. Left out: butchering and wiping counters (kitchens start with meat, and counters don't get dirty in this codebase).
- **Wave 4:** the shift arc.
- **Antagonist responses still missing:** revenant (salt, the chaplain), swarmers (EMP). Xeno nests are done.
- **Humanness:** the Wave 1 carrying jobs (drinks and meals to go) score low with the judge for the item in hand. See whether carrying can look more like a player's.
- **Traitor steal objectives.**
