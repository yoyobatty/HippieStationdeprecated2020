# Supply: mining, Lavaland, Cargo and exploring

For a casual reader and the next maintainer. Written for the 2026-12-01 bot review (area "supply"). The files are in
`hippiestation/code/modules/bots_ai/goals/`.

## What it does in play

- **Shaft Miners** kit out at the dock, ride the mining shuttle down to Lavaland, dig the ore the scanner shows with a pick,
  shoot what comes at them with the kinetic accelerator, and ride back with a full satchel for the ore redemption machine. They
  claim the points and spend them at the vendor (a better scanner, a first-aid kit). The bold ones take on a tendril, and the
  boldest an ash drake. One miner works the Ripley.
- **Cargo Technicians and the Quartermaster** order what departments ask for (or a staple), call the supply shuttle, haul the
  crates into the bay, stamp the manifests, send the empty crates back and the shuttle away.
- **Explorers** (a bot whose pursuit is "explore") go for a ruin: a miner or a quiet-shift explorer to Lavaland, anybody else to a
  space ruin in an EVA suit with a jetpack. They take what's worth having and hand it in where it's wanted.

## Files

| File | What it covers |
|---|---|
| `mining.dm` | The mining duty (both ends), the shuttle ride, dressing for Lavaland, digging, ash storms, delivering ore, `mind_fauna()` |
| `mining_mech.dm` | The Ripley miner: aboard the shuttle, out on the rock with the drill and clamp, unloading, the charger |
| `mech_pilot.dm` | Driving an exosuit (steps, climbing in and out), taking a Ripley to a ruin, the drill |
| `mining_points.dm` | The voucher, claiming points at the redemption machine, buying at the vendor |
| `mining_requests.dm` | "Mining, we need silver": a radio request kind that puts a material first on the scanner |
| `megafauna.dm` | Boss sighting, the GPS, the ash drake hunt (dodges, retreat, loot), fitting accelerator mods, trek_to, the Bot Shift check |
| `necropolis.dm` | Shooting a tendril down, dragging the chest clear, opening it |
| `goliath_plates.dm` | Cutting a dead goliath's hide off and strapping it on the Ripley or the explorer suit |
| `cargo.dm` | The cargo duty: console, unloading, manifests, empty crates back, air in the dock |
| `exploring.dm` | The explore duty, ruin loot, handing finds in, the HoP's access, the walk to a ruin |
| `space_ruins.dm` | Space ruins: EVA suit and jetpack, flying across the levels' edges, the flight home |

## How a bot comes to do this

- A duty (`bot_duty`, checked every few seconds when the bot has nothing on) starts a goal: `mining` for a Shaft Miner,
  `cargo` for Cargo, `explore` for an explorer. Every goal of the miner's and the technician's round ends by asking the duty
  again (`continue_mining_round()`, `continue_cargo_round()`), so a round chains from one thing to the next.
- Other duties: `shelter_from_storm` (urgent, on Lavaland), `megafauna_hunt` and `tendril_raid` (miners, between jobs).
- Ash storms: out in one, `shelter_from_storm` walks the bot under a roof (or pops a capsule). Under a roof it holds the bot there
  until the storm passes (`holding_duty`), and its `while_holding()` gets a bot that landed in it off the shuttle into the outpost
  and asks the `storm_aware` duties (`mining`, `explore`) for what can be done indoors meanwhile: dressing, the explorer suit from
  the outpost's suit storage, and the Ripley's pilot into the Ripley (`storm_proof_ride()`: the ash is nothing to a Ripley). Both
  duties keep everyone else in until it's over. Lavaland's first storm starts with the round, so the first miners down land in it.
- Air before going down: the mining and exploring duties both fill a tank that's under half (a fresh one in the bag, a canister, the
  tank dispenser) before the ride down, and an explorer with nowhere to fill it waits two minutes rather than go down on what's left.
- The Ripley aboard the shuttle (`bot_shuttle_parking()`, `mech_pilot.dm`): parked on the tile furthest from the doors where it walls
  nobody out (`bot_shuttle_parking_ok()`: from each door on its own, every floor and the console still reached). `mech_aboard` and
  `drive_mech_aboard` only call it parked on such a tile. The first tile aboard, just inside the Hippie shuttle's one door, shut the
  pilot out at Lavaland for twelve minutes (fixes_after_1202 run3).
- The Ripley's cockpit is open: on Lavaland its pilot is on mask and tank whatever the air reads as (`open_cockpit_internals()`,
  `mech_pilot.dm`). Lavaland's air can carry miasma, which the breathable check doesn't weigh and which breeds disease breath by
  breath: a pilot breathing it caught a flesh-eating virus and died of 229 brute with nobody near (fixes_after_1202 run1).
- Reflexes: `mind_fauna()` shoots wildlife and steps off goliath tentacles whatever the miner is doing (called from the brain's
  per-second reflexes). An accelerator put away is flat (it empties out of the hand and charges only in one), and the shot at an animal
  (`try_shoot_at()`, `goals/anomalies.dm`) draws it and fires a second and a half later. With no player about, fauna stand still (AI
  off): a goliath in the way on a long walk is shot, not walked into.
- Treks over the rock (`trek_to`, `goals/megafauna.dm`: home for air, out of a shelter, away from a beast) are to the spot: within a
  tile, or carried off by the shuttle. A ruin's walk counts six tiles off as there; a trek that ends "no way on" short gives up, so a
  stranded miner calls for help.
- Back from a space trip, the jetpack comes off and the backpack left in EVA goes back on (`take_back_bag()`): one walk to it, left
  to run, not started again at every look.
- Requests: `/datum/bot_request_kind/mining` (a radio line about materials) and the cargo request list (`bot_next_cargo_request()`).

### The mining round, in one place

`/datum/bot_duty/mining/try_start()` in `mining.dm` is the one place that decides what a miner does and which way the shuttle goes.

- **On Lavaland:** mask and tank on (else dress, or home) -> goliath plates -> the Ripley's work (the mech miner) -> a reason to go
  home (`head_back_reason()`) -> points and the boss (hunters) -> dig the next rock face.
- **At the station:** ore to deliver -> the Ripley's chores -> points and the vendor -> hurt means Medbay first -> gear -> dressed ->
  resting from a trip that came to nothing -> a tank under half is filled -> the ride down.

The two ends must agree on what is fit to go down, or the shuttle goes back and forth. `head_back_reason()` lists why a miner
turns for home: tank under half (after two minutes down, or at once under a quarter), the shift ending, a full satchel (44 ore), a
boss's chest, fifteen minutes down, or hurt (under half health) or short of breath (over 20 oxygen loss). A tank under half is
filled at the outpost's canister or the rack before it counts. Each ride home logs `heading back up: <reason> (<health, oxy, ore, tank,
seconds down>)`.

### The guards against ping-pong

A miner rode the shuttle back and forth up to 18 times in 4 minutes (Bot Shift batch bm5_ev1: 64 sends within 3 s of arriving; bm5_before_1: 14 z-level changes in
2 minutes). What stops it now:

1. The tank gauge is the same at both ends (a tank under half is filled before going down; Lavaland doesn't turn round for it in the first two minutes).
2. After a landing the round waits for the miner to be on its feet with its things (`still_getting_up()`, in `continue_mining_round()` and at the top of the Lavaland branch of `try_start()`, so the duty's own periodic look can't fall in the knock-down either): a landing knocks down whoever isn't buckled, and the
   next look came 16 ms later, found no tank in a hand, and sent it home ("can't get the oxygen tank into a hand to put it on").
3. A trip home inside two minutes for no reason it had up there makes it rest at the station (`note_trip_home()`): 2 minutes, doubling for each in a row up to 8. A
   full satchel, the shift ending and a boss's chest are reasons; being hurt is not one when the trip was short.
4. `megafauna_loot_home` is cleared as the miner lands at the station.
5. A tank under half is first swapped for a fuller one the miner carries (`swap_to_fresh_tank()`), then filled (canister, dispenser): `eva_tank()` only looks
   at what is on the body, so a full tank in the bag read as "no air".
6. An explorer after a landing gets up first too (`continue_exploring_round()`).
7. A miner who came home for a tank under half and finds nothing up here to fill it with (no spare, canister or dispenser) doesn't go back down on the same
   tank: it rests 2, 4, 8 minutes and looks again (`mining_came_for_air`, `mining_air_unfilled`).

Related loops fixed in this review: the mech miner kept going for a Ripley it had no path to (`mech_errand` gives up -> `mining_ripley()` passes that Ripley over
for 2, 4, 8, 16 minutes); a space explorer set out across space with its jetpack off nine times and crossed nine ruins off (`try_space_ruin()` now sends it back
through the suit-up, whose last step switches the jetpack on); a cargo technician retried a crate it couldn't reach every minute (now 1, 2, 4, 8 minutes); a miner
stood at a rock face for four game minutes watching a beast it couldn't shoot (`BOT_MINER_BEAST_LOOKS`), and another shot a goliath over a hundred times with its
health never moving (`watch_fauna_fight()`: a dozen shots without a scratch and it leaves the beast be for three minutes).

A miner stranded out on Lavaland (round 2 of the review, bm5_after_1 run7: a swarmer's teleport set it down in the tile of a window in the Port
Wing, and its walk back to the outpost gave up 24 times in 34 minutes): the route search reads a full window as shut from both sides, so from inside
a window's tile there is no route to anywhere. `step_out_of_window()` (exploring.dm, first thing in `head_for_ruin`) steps it off the pane, which
`CheckExit()` allows. A walk (`trek_to`) given up three times in a row from one spot makes the bot say once on the radio where it is and that it is
stuck (`on_give_up`, megafauna.dm), and then wait four minutes between tries (`next_overland_try`). "heading back up: <reason>" is logged once per
trip home (`mining_home_said`), not at every look of the mining round while the miner waits for the ride.

Legit loops that look like ping-pong in the scanners: the Ripley's pilot comes up with 150 ore, unloads, parks and goes down again
(one trip is about 3 game minutes).

## The main goals

| Goal | Strategy and steps |
|---|---|
| `ride_mining_shuttle` (`/exploring`) | walk to the console (the one aboard when the shuttle is in, else the dock's), press it: out of the Ripley first, wait while somebody uses the shuttle at the other end or is boarding, say a word to somebody at the doors, `moveShuttle` |
| `dress_for_lavaland` | suit if carried, mask, a tank onto belt/pocket/suit storage (or a big one carried, valve open), a tank from the dispenser/rack if none |
| `mine_ore` | walk to an untried rock face, scan, dig the seams nearest first, square on; beast near: `fight_fauna()`; storm: shelter |
| `deliver_ore` | walk to the machine's input tile, empty the satchel there |
| `claim_mining_points`, `buy_mining_gear`, `redeem_mining_voucher` | card in, button, card out, card back on; one thing per go; 5 minutes' rest if it fails |
| `mech_mine`, `mech_aboard`, `mech_unload`, `mech_to_charger` | the Ripley's errands: stages a look at a time (`mech_errand`) |
| `tendril_raid` | shoot the tendril from three tiles, drag the chest out of the collapse, open it |
| `megafauna_hunt` | stages: find, fight (dodge the read danger, medipen, jaunter), cool off, retreat, loot, gather |
| `goliath_plates` | cut the hide, pick it up, fit it, back into the Ripley |
| `work_cargo_console` (order/call/send), `unload_crate`, `file_manifest`, `unload_crate/return_crate` | the cargo round |
| `explore_ruin` (+ `/space`), `deliver_spoil`, `job_transfer/access` | the exploring round |

## Knobs

Defines at the top of each file (named `BOT_MINER_*`, `BOT_MECH_*`, `BOT_TENDRIL_*`, `BOT_MEGAFAUNA_*`, `BOT_CARGO_*`, `BOT_EXPLORE_*`, `BOT_SPACE_*`):

- mining.dm: `BOT_MINER_LOAD` (44 ore = a load), `BOT_MINER_TRIP_LIMIT` (15 min), `BOT_MINER_RANGE` (45 tiles from the dock), `BOT_MINER_HURT` (0.5),
  `BOT_MINER_MIN_STAY` (2 min), `BOT_MINER_SHORT_TRIP` (2 min), `BOT_MINER_REST_BASE`/`_LONGEST` (2 and 8 min), `BOT_MINER_GET_UP_LOOKS` (12),
  `BOT_MINER_BEAST_LOOKS` (12), `BOT_MINER_WAIT_LOOKS_*`.
- mining_mech.dm: `BOT_MECH_LOAD` (150), `BOT_MECH_TRIP_LIMIT`, cell shares, retreats per trip.
- megafauna.dm: `BOT_MEGAFAUNA_REST`, `_MEMORY`, `_RETREAT_AT`, `_PEN_AT`, `_FIGHT_LIMIT`.
- necropolis.dm: `BOT_TENDRIL_*`. cargo.dm: `BOT_CARGO_KEEP_FOR_ASKS` (3000 credits kept for asks), `BOT_CARGO_ORDER_GAP`, `BOT_CARGO_SAME_PACK_GAP`, `BOT_CARGO_CRATE_REST`.
- World params (a Bot Shift): `bot-explorers=N` (N explorers), `bot-megafauna=1` (a hunter with a kit and 3500 points), `bot-map=`.
- Lists a person can set: `GLOB.bot_wanted_minerals` (what lathes and the radio ask for), `GLOB.bot_cargo_staples`, `GLOB.bot_miner_shopping`, `GLOB.bot_hunter_shopping`.

## Gym scenarios

`gym/scenarios_bm5_supply.dm` (this review) plus about 80 older ones: names starting `mining:`, `miner:`, `mech miner:`, `mech:`, `cargo:`,
`exploring:`, `pursuits:` (suiting up for ruins), `capstone 1`.

- Station-wide ones need the real map and run one at a time: `MAP=hippiestation NOCOMPILE=1 tools/bot_gym/run_bot_gym.sh "supply: miner trips: a tank at 40" 1`
  (the `miner trips` family: the ordinary kit, a tank at 40%, a big tank carried in a hand, up from a trip of twenty seconds, a ride that hurts).
- `supply: a miner set down in a window steps out of it and walks on` (small map; fails before the round-2 fix in exploring.dm),
  `supply: a miner with no way out of a room calls for help once` (small map, megafauna.dm) and `supply: miner trips: a full satchel and no way to the
  shuttle says it is heading up once` (station-wide, mining.dm).
- `supply: a miner digs a seam with a goliath looking on from behind a window` runs on the small map (`tools/bot_gym/run_bot_gym.sh "goliath looking on" 3`).
- Before and after: `tools/bot_gym/ab_gym.sh "<filter>" N goals/mining.dm ...`. Wrap every run in `bm5_slot.sh supply` during the review.
- `capstone 1: a miner shoots down a tendril` fails about one run in four, before and after the review's changes (random fights).

## Known limits and open items

- Why a miner turned for home was not logged before this review: the next shift batch will show it (`heading back up:` lines). If a ping-pong
  is still seen, `tools/bot_gym/shuttle_pingpong.py` and those lines say which reason sent it.
- bm5_before_1 run12, Marlow Singh: 14 z-level changes in 2 minutes at the end of a shift in which the crew was dying (a medibot: "Everyone's dropping like flies";
  Marlow lost about 2 health a second wherever he was, shuttle, station or mine, and nothing in the attack log). He was patched up to 95%, sent down, sent home hurt, again. What was killing
  the crew was not found (not the shuttle's air: in the gym a bot landing on it breathes 101 kPa). The rest after a short trip bounds the loop; a hurt miner still comes home when it's hurt.
- A miner carrying two tanks (a nearly empty one in a pocket, a full one in a hand) breathes from whichever the valve code picked at the moment: the gauge
  (`tank_needs_refill()`, refill_internals.dm) reads that tank only.
- The miner's rest after a short trip is a fixed ladder; nothing says "the reason is gone, go now".
- `GLOB.bot_cargo_strays`, `bot_cargo_brought_in` and `bot_cargo_going_back` are lists of crates kept clean by the crate's `Destroy()`; `cargo_blocked` is keyed by atom
  and pruned by the cargo duty (bot_collabs.dm and job_extras.dm write to it too).
- `unpack_crate` (bot_collabs.dm) gives up repeatedly on a glass crate it can't reach (bm5_ev1: 3 bots, 12 give-ups): not this area's file.
