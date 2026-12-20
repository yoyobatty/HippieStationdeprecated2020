# Bot AI: the service jobs

Botany, the kitchen, the bar, the janitor, crafting and the quiet jobs (Cargo and the Quartermaster, the Detective, the Lawyer,
doctors between patients, the Clown and the Mime). Written for the bot review of 2026-12-01 (branch `bm5/service`); the code is
`hippiestation/code/modules/bots_ai/goals/`, the scenarios `gym/`.

## What it does in play

- **Botanist.** Runs the hydroponics bay the way the Guide to Hydroponics has a player do it: seeds from the MegaSeed Servitor
  (or out of the seed extractor), water from the tank or a sink in a bucket, Robust Harvest from the NutriMax, a cultivator for weeds,
  pest spray, a plant bag for the harvest, the kitchen's smartfridge for what it grew. Works in rounds of 8 to 14 tray visits and takes
  a breather after each (a plant with no water brings it back). A third of botanists are mad scientists: they take on projects
  (acid melons, lube bananas, a mutation chain, spliced genes) and breed lines for stats. Hands out what it grew to people nearby.
- **Cook.** Keeps dishes out on the kitchen counter. Orders called out first, then whatever the recipe engine can make from the pantry
  (every food recipe the game has: crafting menu, microwave, processor, knife, rolling pin, a pour); the old one-ingredient batches
  when it has nothing. Works the kitchen's side of the counter. Asks Botany for a crop it's short of, Cargo for a food crate.
- **Bartender.** Mixes drinks (the booze and soda dispensers, a glass from the Booze-O-Mat), sets them on the bar, takes orders over the
  radio and carries a drink to whoever asked from elsewhere, gathers empties, carries dishes through from the kitchen, puts the bar
  sign on once a shift, warns a brawler and then fetches the bar's shotgun.
- **Janitor.** Gets galoshes and a light replacer from the JaniDrobe, mops the worst mess it knows of (blood before dirt), swaps dead
  light tubes, goes round the halls looking for more.
- **Crafting.** A bola, a stunprod, a spear or a spiked bat made at its feet through the crafting menu when a suit is about
  (`fight_the_suit.dm`), and parts made from stacks for engineering projects.
- **Quiet jobs.** Cargo reads the bounty board and fetches, loads and claims; the Detective questions witnesses and writes up a case;
  the Lawyer pleads for a client and Security answers; doctors walk a round of the station for anybody hurt; the Clown and the Mime
  go where the crowd is; Security officers and the Detective patrol the public halls in a quiet shift.

## Files

| File | What's in it |
|---|---|
| `goals/tend_hydroponics.dm` | The tray round: what a tray needs, priority, supplies (bucket, bottle, cultivator, spray, bag), vending, tending a tray, the plant bag into the fridge, kitchen asks, breathers |
| `goals/botany_projects.dm` | The mad scientist's projects: recipes, mutation trays, DNA manipulator, showing off the result |
| `goals/plant_breeding.dm` | The mutation graph, selective breeding lines, gene splicing, yield fixes, handing out produce |
| `goals/bartender.dm` | Mixing a drink, finding glasses and dispensers, the bar sign, minding the bar |
| `goals/bartender_extras.dm` | Empties, drinks to go, the kitchen pass, keeping order in a fight |
| `goals/cook.dm` | The kitchen's furniture and stock, the old one-ingredient batches, the machines (microwave, processor, fryer) |
| `goals/recipe_engine.dm` | The cookbook, planning a dish from the pantry, the errands, food orders, asking Botany and Cargo |
| `goals/janitor.dm` | Mess, mop, bucket, galoshes, dead lights, the round of the halls |
| `goals/hallway_stall.dm` | An Assistant who hears people ask the radio for things finds some, puts a rack up in the main hallway and sells them. Bots pay with a holochip off their card; a player can drop the money on the rack, or just take the thing and get shouted at |
| `goals/crafting.dm` | The crafting menu's Make from the bag, parts from stacks, breaking a barricade |
| `goals/job_extras.dm` | Cargo's bounties, ward rounds, the Detective's questions and report, the Lawyer, Clown and Mime, patrols |

## How a bot comes to do this work

The brain (`bot_brain.dm`, `handle_wander()`) goes down a list each time it's free: urgent duties, the departmental rounds on their own
timers, the day job (`run_duties(BOT_DUTY_WORK)`, not on a break), tidying its hands, then leisure duties and a stroll.

- **Botanist**: its own timer, `next_botany_check_time` (every 5 to 15 seconds), asks `try_botany_round()`. It takes the neediest tray
  (`pick_tray_to_tend()`), then a project or a line, then the routine, then delivers the harvest. Each goal that ends chains the next
  (`continue_botany_round()`). After 8 to 14 visits `note_tray_visit()` starts a breather (45 to 110 s) in which only a tray with no
  water counts.
- **Duties** (`bot_duties.dm`, work tier unless stated): `bartender`, `bar_empties`, `kitchen_pass`, `cook`, `cook_food_crate`,
  `janitor`, `bounty_work` (Cargo), `bounty_help` (Cook, Botanist, Science, Miner), `ward_round` (doctors), `entertain` (Clown, Mime),
  `patrol` (Security, Detective), `hand_out_produce` (leisure, Botanist).
- **Requests** (radio or said aloud, `bot_requests.dm`): a food order (`/datum/bot_request_kind/food_order`, `recipe_engine.dm`) goes on
  the cook's `food_orders`; a bar order (`bar_order`, `goals/orders.dm`) on the bartender's `bar_orders`; a call for the janitor
  sets `janitor_called_to`, which puts that place ahead of the rest in `pick_mess()`.
- **Reflexes**: `bar_keep_order()` from `on_saw_violence()` (`bot_witness.dm`).

## The main goals

| Goal | Strategy and steps |
|---|---|
| `tend_tray` | `prepare_for_tray` (fetch what the tray needs, one supply at a time as a suspended sub-goal), `move_to`, `care_for_tray` (one click at a time: pull a dead plant, harvest, uproot, plant, spray, water, flush, feed) |
| `botany_supply`, `fill_bucket`, `get_seeds` | Pick the thing up or vend it (`vend_products`), fill the bucket at the tank a scoop a click, buy a few different packets or put produce through the extractor (`extract_seeds`) |
| `stock_produce` | The extractor first when it has few seeds, then the fridge: the bag goes in whole unless something in it is an experiment's (`load_fridge`), then up to three packets come back out |
| `botany_project_errand/*`, `plant_project_seed/line`, `breed_select` | One step of a project or line, chosen from what the bot and the bay have now (`botany_project_next_goal()`, `breeding_next_goal()`) |
| `mix_drink` | `get_glass` (carried, else `fetch_glass`), a `move_to` and `pour_at_dispenser` for each machine, `move_to` the counter, `serve_drink` |
| `cook_dish/cook_recipe` | `cook_drive` works out the next errand (`engine_next_action()`) and runs it as a `fetch_ingredient/kitchen_task` (fetch, vend, water, make at a machine or table, or lay the parts it's holding down on the prep table when its hands are full and there's more to fetch, a mix's flour and water too, since a way made at the prep table counts what's on it even under a dish a machine finishes (`held_way_parts()`, `bot_cook_action.for_way`); a bowl or glass to fill at the sink is the one it carries, so one left on the prep table is taken up first), until the dish is in hand; then the counter and `serve_dishes` |
| `cook_dish` (batch) | `gather_ingredients`, the machine (`run_kitchen_machine`), the counter, `serve_dishes` |
| `mop_mess`, `replace_light`, `janitor_patrol`, `janitor_wardrobe` | `prepare_to_mop` (mop, bucket, water, wet mop), `move_to`, `mop_floor` a tile a stroke; the round's stops with a look at each |
| `craft` | `get_craft_parts`, the crafting menu's Make with the parts at its feet, a cell for a stunprod |
| the job extras | one file section each: bounty board, ward round, questions, report, entertain, patrol |

## Knobs

Defines at the top of each file, named for what they set (all `#undef`'d at the bottom). The ones that change how it looks:

- Botany (`tend_hydroponics.dm`): `BOT_TRAY_WATER_LOW`, `BOT_TRAY_NUTRI_LOW`, `BOT_TRAY_DRY`, `BOT_TRAY_HURTING`, `BOT_BOTANY_PASS_MIN`/`MAX`
  (visits in a round), `BOT_BOTANY_REST_MIN`/`MAX` (the breather), `BOT_BOTANY_URGENT` (what brings it back), `BOT_BOTANY_BAG_FULL`,
  `BOT_BOTANY_SEEDS_KEPT`. `gym_botany_rests` on the brain turns the breather on in a gym arena.
- Bar: `BOT_BAR_COUNTER_TARGET` (drinks out before it stands behind the bar), `BOT_BAR_REACH`, `BOT_DRINK_TO_GO_DIST`.
- Kitchen: `BOT_COOK_COUNTER_TARGET` (dishes out), `BOT_COOK_BATCH`, `BOT_ENGINE_MAX_ERRANDS`, `BOT_ENGINE_ORDER_RETRY` (wait after an order was given up).
- Janitor: `BOT_JANITOR_REACH`, `BOT_JANITOR_PATROL_STOPS`, `BOT_MOP_TILES_PER_STOP`.
- Cargo: `BOT_BOUNTY_*` (how many left a bounty can have, its life, the shuttle hold).
- Nothing here reads a config file or a world parameter.

## Gym scenarios

`gym/scenarios_bm5_service.dm` (the review's), and the earlier ones: `scenarios_botany.dm`, `scenarios_botany_projects.dm`,
`scenarios_bm2_botany.dm`, `scenarios_bar.dm`, `scenarios_cook.dm`, `scenarios_bm2_kitchen.dm`, `scenarios_janitor.dm`,
`scenarios_crafting.dm`, `scenarios_bm2_jobs.dm`.

```
NOCOMPILE=1 tools/bot_gym/run_bot_gym.sh "botanist|bm5 botany|bm5 bar|bm5 kitchen|cook|bartender|customer" 1
tools/bot_gym/ab_gym.sh "bm5 botany" 2 hippiestation/code/modules/bots_ai/goals/tend_hydroponics.dm   # before and after
```

The review's scenarios: `bm5 botany: keeps the bucket and the nutrient in its hands`, `...empties a plant bag...into the fridge in one go`,
`...takes a breather after a round of the bay`, `...gathers the crops lying at its feet at a tray into the plant bag`, `...gathering what lies at its feet doesn't harvest a ripe tray that's another botanist's`; `bm5 bar: a bartender with no ID doesn't keep starting drinks it has no way to pour`;
`bm5 kitchen: the cook works the counter from the kitchen's side`, `...an order the cook has just given up waits a minute`; `bm5 hands: a thing it set down that it has no way to walk to isn't gone for again and again`; `bm5 kitchen: the only bowl is on the prep table, and the soup is made with it`; `kitchen engine: a burger with no bag and full pockets`.

## Known limits and open items

- A botanist doesn't pick crops up on a stroll (they filled its backpack, where nothing delivers them); it gathers what lies on the
  tile it stands on with one click of the plant bag at each tray it sees to (`care_for_tray`), when the bag has room. Crops further
  off, or in a full bag's overflow, lie where they fell: nobody sweeps them up (they aren't litter to `tidy_up`).
- The breather is flat: it doesn't walk off to the bar or sit down on purpose; it's whatever the bot does with no goal (a stroll, a
  chat, a meal).
- The kitchen's side of a counter is only worked out for what stands on the kitchen's edge; a cook that's walked into the bar for a drink
  still comes back by the nearest route.
- A cook waits for the deep fryer with nothing to do for up to a minute (`idle_scan.py`: 75 stretches of 8 s or more in a batch).
- `go_back_for_set_down()` (`bot_items.dm`, the movement area's; the review's one hook there) used to start the walk afresh on every look
  when the thing it set down can't be walked to (a cook at the bar, a bowl in the kitchen: 24 repaths in two seconds). The value of the
  item on `set_down_items` is now when to try again (5 s). It still never gives the item up while it's within eight tiles and in sight.
- Seed packets out of the extractor go into the plant bag, then the backpack; with both full they stay in hand and the next one sets the
  last down. 96 of the 692 instant swaps in four shifts of batch bm5_ev1 were at `extract_seeds`: `take_botany_item()` now waits a beat
  between the two, but the case (a stuck tool in the other hand as well) hasn't been reproduced in the gym, so it isn't measured.
- A job-hopper that leaves its ID behind can't use the bar's doors (or any other); the bartender now stops trying, but it has nothing
  else to do there.
- Bar orders and food orders lapse after 6 and 8 minutes; an order given up is not answered until the third try, now a minute apart.
- `job_extras.dm` is one file for six jobs (Cargo, doctors, Detective, Lawyer, Clown and Mime, Security patrols): it would read better as
  one file for each, but a move between files isn't a cheap merge.
