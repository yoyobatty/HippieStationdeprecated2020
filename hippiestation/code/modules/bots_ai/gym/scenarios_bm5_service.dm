// Bot gym scenarios from the 2026-12-01 bot review, area "service": Service: botany, the kitchen, the bar, the janitor, crafting and the quiet jobs.
//
// Each scenario here proves one behaviour fix of the review: it fails on the code before the fix and passes after
// (tools/bot_gym/ab_gym.sh). Anything only the fix adds is reached by name (text2path(), GLOB.vars[]) so the "before" build compiles.

// ---------------------------------------------------------------------------------------------
// Botany: hands and the fridge (goals/tend_hydroponics.dm). Legend as in scenarios_botany.dm.
// ---------------------------------------------------------------------------------------------

/// A botanist holding a crop it picked up in passing, with a full backpack: the bucket and the nutrient bottle stay in its hands for the tray,
/// the crop goes, and nothing is set down "for a moment" to be walked back to. The batch bm5_ev1 botanists did 470 of those in a shift.
/datum/bot_scenario/botany/tools_kept_in_hands
	name = "bm5 botany: keeps the bucket and the nutrient in its hands for the tray, with a crop in hand and a full backpack"
	desc = "A thirsty, hungry tray, a bucket, a water tank and a NutriMax; a sheaf of wheat in one hand and the backpack full of boxes. It drops the wheat for good (not picked up again) and keeps the bucket in one hand and the Robust Harvest in the other: nothing set down on the floor for a moment."
	layout = list(
		"###########",
		"#B.u.H.K.N#",
		"#.........#",
		"###########")
	time_limit = 90 SECONDS
	forbidden_tells = list("tool_not_in_hand", "item_teleport", "equip_without_holding", "remote_pickup", "not_facing_target", "instant_swap") //the next thing taken a beat after the last let go
	kit_hands = list(/obj/item/reagent_containers/food/snacks/grown/wheat)
	kit_backpack = list(/obj/item/storage/box, /obj/item/storage/box, /obj/item/storage/box, /obj/item/storage/box, /obj/item/storage/box, /obj/item/storage/box, /obj/item/storage/box)

/datum/bot_scenario/botany/tools_kept_in_hands/setup()
	plant(first_placed("H"), /obj/item/seeds/wheat, water = 5, nutri = 0)

/datum/bot_scenario/botany/tools_kept_in_hands/post_spawn()
	..()
	// Both pockets taken too, so nothing small has anywhere to go but a hand or the floor
	bot.equip_to_slot_or_del(new /obj/item/pen(bot), ITEM_SLOT_LPOCKET)
	bot.equip_to_slot_or_del(new /obj/item/lighter(bot), ITEM_SLOT_RPOCKET)

/datum/bot_scenario/botany/tools_kept_in_hands/botany_check()
	for(var/line in transcript)
		if(findtext(line, "down for a moment"))
			fail_reason = "set something down on the floor for a moment: [line]"
			return BOT_GYM_FAIL
	var/obj/machinery/hydroponics/H = first_placed("H")
	if(H.waterlevel < 60 || H.nutrilevel < 5)
		return BOT_GYM_PENDING
	for(var/obj/item/reagent_containers/food/snacks/grown/G in bot.held_items)
		fail_reason = "still holding [G] after the tray was seen to"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// A full plant bag at the fridge with a seed packet or two among the crops: the bag is emptied into the fridge in one go, as a player
/// does, and a packet is taken back out to replant with. The batch's botanists took the crops out of the bag and into the fridge one at a
/// time for four minutes (44 to 66 pickups of one crop).
/datum/bot_scenario/botany/bag_into_the_fridge
	name = "bm5 botany: empties a plant bag with seed packets in it into the fridge in one go, and takes a packet back"
	desc = "Twenty-two wheat and two seed packets in the plant bag, a smartfridge three tiles off. The bag goes in whole inside a few seconds (one at a time it was twenty-two clicks), and a packet of seeds is back in its hands or bag for the next tray."
	layout = list(
		"##########",
		"#B...R...#",
		"##########")
	time_limit = 45 SECONDS
	var/first_in_at = 0

/datum/bot_scenario/botany/bag_into_the_fridge/post_spawn()
	..()
	var/obj/item/old_belt = bot.belt
	if(old_belt)
		bot.dropItemToGround(old_belt)
		qdel(old_belt)
	var/obj/item/storage/bag/plants/plant_bag = new(bot)
	bot.equip_to_slot_or_del(plant_bag, ITEM_SLOT_BELT)
	for(var/i in 1 to 22)
		new /obj/item/reagent_containers/food/snacks/grown/wheat(plant_bag)
	new /obj/item/seeds/wheat(plant_bag)
	new /obj/item/seeds/tomato(plant_bag)

/datum/bot_scenario/botany/bag_into_the_fridge/botany_check()
	var/obj/machinery/smartfridge/F = first_placed("R")
	var/in_fridge = 0
	for(var/obj/item/reagent_containers/food/snacks/grown/G in F)
		in_fridge++
	if(in_fridge && !first_in_at)
		first_in_at = world.time
	if(in_fridge < 22)
		return BOT_GYM_PENDING
	if(world.time - first_in_at > 8 SECONDS)
		fail_reason = "the 22 crops went into the fridge over [(world.time - first_in_at) / 10] seconds: one at a time"
		return BOT_GYM_FAIL
	// The seed packets it's emptied in, one taken back: given a moment for the click
	if(length(brain.carried_seeds()) < 1)
		return world.time - first_in_at > 6 SECONDS ? BOT_GYM_FAIL : BOT_GYM_PENDING
	return BOT_GYM_PASS

/datum/bot_scenario/botany/bag_into_the_fridge/on_timeout()
	fail_reason = "the fridge had [length(first_placed("R").contents)] things in it, and the bot [length(brain.carried_seeds())] seed packets"
	return BOT_GYM_FAIL

/// A breather between rounds of the bay: after enough tray visits only a dying plant brings the botanist back.
/datum/bot_scenario/botany/breather
	name = "bm5 botany: takes a breather after a round of the bay, and goes back for a plant with no water"
	desc = "Enough tray visits in a round and the routine of the bay waits a minute or two: a tray wanting feeding isn't gone to, one with no water is. A botanist worked the bay for the whole shift with no break (100 visits in ten minutes)."
	layout = list(
		"##########",
		"#B.H.H...#",
		"##########")
	time_limit = 10 SECONDS

/datum/bot_scenario/botany/breather/setup()
	plant(first_placed("H"), /obj/item/seeds/wheat, water = 100, nutri = 0) //wants feeding: score 2

/datum/bot_scenario/botany/breather/issue_goal()
	return

/datum/bot_scenario/botany/breather/botany_check()
	if(!hascall(brain, "note_tray_visit"))
		fail_reason = "no breather between rounds of the bay (note_tray_visit())"
		return BOT_GYM_FAIL
	brain.vars["gym_botany_rests"] = TRUE
	for(var/i in 1 to 14)
		call(brain, "note_tray_visit")()
	if(brain.vars["botany_rest_until"] <= world.time)
		fail_reason = "14 tray visits and still no breather"
		return BOT_GYM_FAIL
	if(brain.try_botany_round() || brain.current_goal)
		fail_reason = "went to feed a tray in its breather"
		return BOT_GYM_FAIL
	var/obj/machinery/hydroponics/H = first_placed("H")
	H.waterlevel = 3 //its plant is dying
	if(!brain.try_botany_round() || !istype(brain.current_goal, /datum/bot_goal/tend_tray))
		fail_reason = "left a tray with no water in its breather"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// A ripe tray that's another botanist's (its line's or project's: tended by anybody, harvested only by its own), with a crop at the
/// botanist's feet. The plant bag's click that gathers what's at its feet is attack_hand() on the tray first (hydroponics.dm attackby()), which
/// harvests a ripe plant: it picked the other botanist's plants for them.
/datum/bot_scenario/botany/gather_leaves_a_reserved_tray_alone
	name = "bm5 botany: gathering what lies at its feet doesn't harvest a ripe tray that's another botanist's"
	desc = "A ripe wheat tray reserved by another botanist's line, a sheaf of wheat at the botanist's feet and its plant bag with room. It sees to the tray (nothing to do to it) and leaves the plants for their owner."
	layout = list(
		"#######",
		"#BH..C#",
		"#######")
	time_limit = 20 SECONDS
	var/mob/living/carbon/human/other

/datum/bot_scenario/botany/gather_leaves_a_reserved_tray_alone/setup()
	var/obj/machinery/hydroponics/H = first_placed("H")
	plant(H, /obj/item/seeds/wheat)
	H.age = 10
	H.harvest = TRUE
	H.update_icon()

/datum/bot_scenario/botany/gather_leaves_a_reserved_tray_alone/post_spawn()
	..()
	var/obj/item/old_belt = bot.belt
	if(old_belt)
		bot.dropItemToGround(old_belt)
		qdel(old_belt)
	bot.equip_to_slot_or_del(new /obj/item/storage/bag/plants(bot), ITEM_SLOT_BELT)
	new /obj/item/reagent_containers/food/snacks/grown/wheat(first_marker("B"))
	other = second_bot(first_marker("C"), "Pat Botanist")
	var/datum/bot_brain/theirs = other.bot_brain
	theirs.botany_line = new /datum/botany_line(/obj/item/seeds/wheat, "potency", 2, 3)
	GLOB.bot_botany_reserved[REF(first_placed("H"))] = WEAKREF(theirs)

/datum/bot_scenario/botany/gather_leaves_a_reserved_tray_alone/issue_goal()
	if(!brain.current_goal && !goal_attempts)
		goal_attempts++
		brain.assign_goal(new /datum/bot_goal/tend_tray(first_placed("H")))

/datum/bot_scenario/botany/gather_leaves_a_reserved_tray_alone/botany_check()
	var/obj/machinery/hydroponics/H = first_placed("H")
	if(!H.harvest)
		fail_reason = "harvested the other botanist's tray"
		return BOT_GYM_FAIL
	if(brain.current_goal || !goal_attempts)
		return BOT_GYM_PENDING
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// The bar (goals/bartender.dm). Legend as in scenarios_bar.dm: O Booze-O-Mat, b booze dispenser, s soda dispenser, t bar top.
// ---------------------------------------------------------------------------------------------

/// A bartender with no ID (a job-hopper that left its card behind) and the dispensers behind a door it hasn't the access for. It started a
/// drink, took a glass, walked to the counter and gave the drink up: 23 times in 16 minutes in batch bm5_ev1 (run1, Ash Kowalski).
/datum/bot_scenario/duty/bar/no_way_to_the_dispensers
	name = "bm5 bar: a bartender with no ID doesn't keep starting drinks it has no way to pour"
	desc = "The booze and soda dispensers are behind a bar door and the bartender has no card. It doesn't start a drink it can't make (a glass fetched, a walk to the machine, the drink given up) again and again."
	layout = list(
		"#############",
		"#.....#b.s..#",
		"#B.O.tD.....#",
		"#.....#.....#",
		"#############")
	time_limit = 30 SECONDS
	max_goal_attempts = 40
	kit_hands = list(/obj/item/reagent_containers/food/drinks/drinkingglass) //an empty glass already, as the hopper had, so it's the dispensers it's short of

/datum/bot_scenario/duty/bar/no_way_to_the_dispensers/setup()
	..()
	for(var/obj/machinery/door/airlock/A in placed["D"])
		A.req_access = list(ACCESS_BAR)

/datum/bot_scenario/duty/bar/no_way_to_the_dispensers/post_spawn()
	return //no card

/datum/bot_scenario/duty/bar/no_way_to_the_dispensers/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/gave_up = 0
	for(var/line in transcript)
		if(findtext(line, "giving up on /datum/bot_goal/mix_drink"))
			gave_up++
	if(gave_up >= 3)
		fail_reason = "gave a drink up [gave_up] times in [(world.time - start_time) / 10] seconds: no way to the dispensers"
		return BOT_GYM_FAIL
	return world.time > start_time + 20 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// The kitchen (goals/cook.dm, goals/recipe_engine.dm). Legend as in scenarios_cook.dm: u microwave, e egg box, t counter; q the bar's side.
// ---------------------------------------------------------------------------------------------

/// The area of a gym arena that stands for the bar next to a kitchen counter.
/area/bot_gym/bar_side
	name = "Bot Gym Bar Side"

/// A counter between the kitchen and the bar, as Meta's and Hippie's kitchens have: the cook works it from the kitchen's side. It went to the
/// closest tile beside what it was after, and from a visit to the bar that was the bar's, across the counter, with the way back to the
/// kitchen forty tiles round through the halls (batch bm5_ev1, run2 Alex Reyes: "no path to the floor (Kitchen)" 24 times in two seconds).
/datum/bot_scenario/duty/cook/kitchen_side_of_the_counter
	name = "bm5 kitchen: the cook works the counter from the kitchen's side, and never from across it at the bar"
	desc = "Three counter tables between the kitchen and the bar, a microwave and an egg box. The cook's stand beside a counter table is on the kitchen's side (kitchen_side_spot()), and in making and putting out the eggs it never stands on the bar's side."
	layout = list(
		"###########",
		"#B....e.u.#",
		"#.ttt.....#",
		"#qqqqqqqqq#",
		"###########")
	dish_type = /obj/item/reagent_containers/food/snacks/boiledegg
	time_limit = 60 SECONDS

/datum/bot_scenario/duty/cook/kitchen_side_of_the_counter/setup()
	..()
	var/area/bot_gym/bar_side/side = new
	for(var/turf/T as anything in markers["q"])
		var/area/old_area = T.loc
		old_area.contents -= T
		side.contents += T
		T.change_area(old_area, side)

/datum/bot_scenario/duty/cook/kitchen_side_of_the_counter/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!hascall(brain, "kitchen_side_spot"))
		fail_reason = "no stand on the kitchen's side of a counter (kitchen_side_spot())"
		return BOT_GYM_FAIL
	var/turf/spot = call(brain, "kitchen_side_spot")(first_placed("t"))
	if(!spot || istype(get_area(spot), /area/bot_gym/bar_side))
		fail_reason = "the stand beside the counter is [spot ? "on the bar's side" : "nowhere"]"
		return BOT_GYM_FAIL
	if(istype(get_area(bot), /area/bot_gym/bar_side))
		fail_reason = "stood on the bar's side of the counter"
		return BOT_GYM_FAIL
	return ..()

/// An order the cook has just given up isn't tried again at once: the same dish was gone at three times in a row inside four seconds of wall
/// clock, each with the same errands to the same grinder, before the order was dropped and the customer told (batch bm5_ev1, run8 Charlie
/// Vasquez, "Butter Biscuit: make stick of butter").
/datum/bot_scenario/kitchen/order_not_retried_at_once
	name = "bm5 kitchen: an order the cook has just given up waits a minute before the next try"
	desc = "A fried egg ordered by a guest and everything for it in the pantry: the cook sets about it. Told it has only just given one up, it makes no goal for an order and the order stays asked for."
	time_limit = 20 SECONDS
	fridge_stock = list()

/datum/bot_scenario/kitchen/order_not_retried_at_once/make_goal()
	return null

/datum/bot_scenario/kitchen/order_not_retried_at_once/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!hascall(brain, "engine_dish_goal") || !("engine_order_retry_at" in brain.vars))
		fail_reason = "no wait after a given-up order (engine_order_retry_at)"
		return BOT_GYM_FAIL
	var/datum/bot_request_kind/kind = locate(/datum/bot_request_kind/food_order) in GLOB.bot_request_kinds
	var/mob/living/carbon/human/guest = stand_in(get_step(bot, SOUTH), "Hungry Guest")
	var/datum/bot_request/R = bot_new_request(kind, guest, null, guest)
	R.detail = the_dish("Fried egg")
	LAZYADD(brain.food_orders, R)
	// Nothing given up yet: it makes a goal for the order
	var/datum/bot_goal/first = call(brain, "engine_dish_goal")(R)
	if(!first)
		fail_reason = "made no goal for an order of a fried egg with the pantry stocked"
		return BOT_GYM_FAIL
	// Just given one up: no goal, and the order stays on its list for later
	brain.vars["engine_order_retry_at"] = world.time + 600
	if(call(brain, "engine_dish_goal")(R))
		fail_reason = "went at an order again straight after giving one up"
		return BOT_GYM_FAIL
	if(!(R in brain.food_orders))
		fail_reason = "dropped the order instead of leaving it for a minute"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Crops lying at its feet at a tray, from a harvest the bag had no room for: the plant bag clicked on the tray gathers them, as a player does
/// before moving on. They are not picked up on a stroll (is_botany_stock()), so before this they stayed where they fell.
/datum/bot_scenario/botany/gathers_what_lies_at_its_feet
	name = "bm5 botany: gathers the crops lying at its feet at a tray into the plant bag"
	desc = "Crops on every tile beside a thirsty tray and a plant bag on the belt. When the tray's seen to, what's on the tile it stood on is in the bag."
	layout = list(
		"###########",
		"#B.u.H.K..#",
		"#.........#",
		"###########")
	time_limit = 90 SECONDS
	var/seen_to_at = 0

/datum/bot_scenario/botany/gathers_what_lies_at_its_feet/setup()
	var/obj/machinery/hydroponics/H = first_placed("H")
	plant(H, /obj/item/seeds/wheat, water = 5)
	for(var/turf/T in orange(1, H))
		if(isopenturf(T) && !is_blocked_turf(T, TRUE))
			new /obj/item/reagent_containers/food/snacks/grown/wheat(T)
			new /obj/item/reagent_containers/food/snacks/grown/wheat(T)

/datum/bot_scenario/botany/gathers_what_lies_at_its_feet/post_spawn()
	..()
	var/obj/item/old_belt = bot.belt
	if(old_belt)
		bot.dropItemToGround(old_belt)
		qdel(old_belt)
	bot.equip_to_slot_or_del(new /obj/item/storage/bag/plants(bot), ITEM_SLOT_BELT)

/datum/bot_scenario/botany/gathers_what_lies_at_its_feet/botany_check()
	var/obj/machinery/hydroponics/H = first_placed("H")
	if(H.waterlevel < 60)
		return BOT_GYM_PENDING
	if(!seen_to_at)
		seen_to_at = world.time
	if(world.time < seen_to_at + 4 SECONDS)
		return BOT_GYM_PENDING //the click after the last pour
	for(var/obj/item/reagent_containers/food/snacks/grown/G in get_turf(bot))
		fail_reason = "left [G] where it stood"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// A plain crop of a species the bay could have bred (an apple, which a pineapple can mutate into) is still kitchen produce: with a project's
/// recipe for that species in the book, every apple was taken for the project's creation (bot_botany_recipe_of()) and none went to the
/// fridge. (Found by a gym run: a botanist's apple was never set down, since it was "a creation".)
/datum/bot_scenario/botany/plain_crop_is_kitchen_produce
	name = "bm5 botany: a plain apple is kitchen produce even with a recipe for apples in the book"
	desc = "A recipe to get apples by mutation is on the books, as a mad scientist's project to get the species would make one. A plain apple is still a crop for the kitchen's fridge (is_stockable()), not that project's creation."
	time_limit = 10 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")

/datum/bot_scenario/botany/plain_crop_is_kitchen_produce/issue_goal()
	return

/datum/bot_scenario/botany/plain_crop_is_kitchen_produce/botany_check()
	if(!hascall(brain, "species_recipe"))
		fail_reason = "no species recipes in this build"
		return BOT_GYM_FAIL
	var/datum/botany_recipe/R = call(brain, "species_recipe")(/obj/item/seeds/apple)
	if(!R)
		fail_reason = "no recipe was made for apples"
		return BOT_GYM_FAIL
	var/obj/item/reagent_containers/food/snacks/grown/apple/A = new(get_turf(bot))
	var/stockable = brain.is_stockable(A)
	qdel(A)
	GLOB.bot_botany_generated -= R
	if(!stockable)
		fail_reason = "a plain apple was taken for the recipe's creation and kept out of the fridge"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Produce through the seed extractor and the packets it puts out picked up, one at a time, with a beat between a thing put away and the
/// next taken. The botanists' extractor steps were 96 of the 692 instant swaps of four shifts of batch bm5_ev1 (stock_produce 57, get_seeds
/// 30, a project's extract_species 9).
/datum/bot_scenario/botany/extractor_without_instant_swaps
	name = "bm5 botany: puts produce through the seed extractor and takes the packets out a beat apart"
	desc = "Four sheaves of wheat in the plant bag, an extractor: the botanist puts one through and takes each packet that comes out, putting it away before taking the next, a beat between."
	layout = list(
		"###########",
		"#B...Z....#",
		"###########")
	time_limit = 60 SECONDS
	forbidden_tells = list("tool_not_in_hand", "item_teleport", "equip_without_holding", "remote_pickup", "not_facing_target", "instant_swap", "pickup_burst")

/datum/bot_scenario/botany/extractor_without_instant_swaps/post_spawn()
	..()
	var/obj/item/old_belt = bot.belt
	if(old_belt)
		bot.dropItemToGround(old_belt)
		qdel(old_belt)
	var/obj/item/storage/bag/plants/plant_bag = new(bot)
	bot.equip_to_slot_or_del(plant_bag, ITEM_SLOT_BELT)
	for(var/i in 1 to 4)
		new /obj/item/reagent_containers/food/snacks/grown/wheat(plant_bag)

/datum/bot_scenario/botany/extractor_without_instant_swaps/issue_goal()
	if(!brain.current_goal && !goal_attempts)
		goal_attempts++
		brain.assign_goal(new /datum/bot_goal/get_seeds())

/datum/bot_scenario/botany/extractor_without_instant_swaps/botany_check()
	if(!brain.current_goal && goal_attempts && length(brain.carried_seeds()) >= 1)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// A dish of four parts and a cook with two hands, a full backpack and its pockets taken: the parts it can't carry go down on the prep table a trip's
/// worth at a time. Not swapped round at the shelf (a bowl, a carrot, an ear of corn, set down for each other) till the dish was given up for errands.
/datum/bot_scenario/kitchen/stocked/vegetable_soup/full_hands
	name = "bm5 kitchen: a soup of four parts with no room on the cook for more than two: the parts go down on the prep table, not round and round"
	desc = "Vegetable soup: a bowl, water, four crops. The cook's backpack is full of boxes it has no use for and its pockets are taken. It lays what it has down on the prep table and fetches the rest, instead of setting one thing down to take another, over and over."
	time_limit = 240 SECONDS
	kit_backpack = list(/obj/item/storage/box, /obj/item/storage/box, /obj/item/storage/box, /obj/item/storage/box, /obj/item/storage/box, /obj/item/storage/box, /obj/item/storage/box)

/datum/bot_scenario/kitchen/stocked/vegetable_soup/full_hands/post_spawn()
	..()
	bot.equip_to_slot_or_del(new /obj/item/pen(bot), ITEM_SLOT_LPOCKET)
	bot.equip_to_slot_or_del(new /obj/item/lighter(bot), ITEM_SLOT_RPOCKET)

/datum/bot_scenario/kitchen/stocked/vegetable_soup/full_hands/check()
	var/set_downs = 0
	for(var/line in transcript)
		if(findtext(line, "down for a moment"))
			set_downs++
	if(set_downs > 6)
		fail_reason = "set things down for a moment [set_downs] times: swapping the dish's parts round at the shelf"
		return BOT_GYM_FAIL
	return ..()

/// The only bowl in the kitchen is on the prep table (the dinnerware vendor has none left): the soup is planned with it, so it's taken up and
/// filled at the sink, not given up for a bowl it isn't carrying (kt_fill wants the vessel in hand).
/datum/bot_scenario/kitchen/stocked/vegetable_soup/bowl_on_the_table
	name = "bm5 kitchen: the only bowl is on the prep table, and the soup is made with it"
	desc = "The dinnerware vendor is out of bowls and there's a clean one on the prep table. The cook takes it up, fills it at the sink, and lays the four crops out for the soup."
	time_limit = 240 SECONDS

/datum/bot_scenario/kitchen/stocked/vegetable_soup/bowl_on_the_table/setup()
	..()
	for(var/obj/machinery/vending/V in placed["N"])
		for(var/datum/data/vending_product/R in V.product_records)
			if(ispath(R.product_path, /obj/item/reagent_containers/glass/bowl))
				R.amount = 0
	new /obj/item/reagent_containers/glass/bowl(first_marker("b"))

// ---------------------------------------------------------------------------------------------
// Things set down for a moment (bot_items.dm go_back_for_set_down(): a core file, the review's one hook in it)
// ---------------------------------------------------------------------------------------------

/// What it set down for a moment can't be walked to (a window between them, in sight): the walk was started again on every look, a repath
/// each: 24 of them in two seconds, for a cook at the bar with a bowl down in the kitchen (batch bm5_ev1, run2 Alex Reyes).
/datum/bot_scenario/set_down_out_of_reach_looks
	name = "bm5 hands: a thing it set down that it has no way to walk to isn't gone for again and again"
	desc = "A crowbar on the far side of a window, in sight, on the list of what the bot set down for a moment. go_back_for_set_down() looked at once a second for eight seconds starts the walk to it at most twice."
	layout = list(
		"###########",
		"#B..w.c...#",
		"###########")
	time_limit = 30 SECONDS
	/// How many looks it has made at the list.
	var/looks = 0

/datum/bot_scenario/set_down_out_of_reach_looks/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/item/crowbar/C = first_placed("c")
	if(QDELETED(C))
		fail_reason = "no crowbar"
		return BOT_GYM_FAIL
	if(!looks)
		LAZYADD(brain.set_down_items, C)
	if(looks < 8)
		looks++
		brain.go_back_for_set_down()
		return BOT_GYM_PENDING
	var/walks = 0
	for(var/line in transcript)
		if(findtext(line, "kind=follow"))
			walks++
	if(walks > 2)
		fail_reason = "started the walk to a crowbar it can't get to [walks] times in eight looks"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// What's on the prep table is had, not a source (after the review: batch bm5_after_2)
// ---------------------------------------------------------------------------------------------

/// Bot Shift batch bm5_after_2 run5, Jo Sandoval: "Beans" (two soybeans and ketchup). Hands full, the cook laid its soybeans on the prep
/// table, the plan still wanted the second, and the nearest soybeans to fetch were the ones it had just laid: lay, fetch, lay, ten times a
/// second until forty errands gave the dish up. The cooks' 7 give-up loops of that batch were this. What lies on the prep table counts as
/// had (engine_working_set()), so it's no source for one more, nor stock (engine_source_for_item(), engine_stock_count()).
/datum/bot_scenario/kitchen/prep_table_not_a_source
	name = "kitchen engine: one more soybean is fetched from elsewhere, not taken back off the prep table it was laid on"
	desc = "A soybean lies on the prep table and another on the far table. Asked where it'd get one MORE soybean from (the plan counting what's carried and on the prep table), the cook goes for the far one: the one on the prep table is already counted for the dish."
	time_limit = 20 SECONDS
	dish_name = null

/datum/bot_scenario/kitchen/prep_table_not_a_source/make_goal()
	return null

/datum/bot_scenario/kitchen/prep_table_not_a_source/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time < start_time + 2 SECONDS)
		return BOT_GYM_PENDING
	var/obj/structure/table/prep = brain.find_prep_table()
	if(!prep)
		fail_reason = "no prep table found in the arena"
		return BOT_GYM_FAIL
	var/obj/item/laid = new /obj/item/reagent_containers/food/snacks/grown/soybeans(prep.loc)
	var/obj/item/far
	for(var/turf/T in markers["q"])
		far = new /obj/item/reagent_containers/food/snacks/grown/soybeans(T)
		break
	if(!far)
		fail_reason = "no far table"
		return BOT_GYM_FAIL
	var/turf/beside = get_step(prep, WEST)
	if(beside && !beside.density)
		bot.forceMove(beside)
	brain.kitchen_census_time = 0 //the census is cached: look again with the two soybeans down
	// What the plan counts as had (carried, or on the prep table), passed as the fix's `counted`: call() so the build before it compiles
	var/datum/bot_cook_source/S = call(brain, "engine_source_for_item")(/obj/item/reagent_containers/food/snacks/grown/soybeans, list(), prep, brain.engine_working_set(prep))
	var/atom/where = S?.where
	qdel(laid)
	qdel(far)
	if(where == laid)
		fail_reason = "would fetch the soybean off the prep table it's already counted on"
		return BOT_GYM_FAIL
	if(where != far)
		fail_reason = "found [where || "no source"] for one more soybean, not the one on the far table"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Batch assess2 run1, Nico Faulkner: the same with a carton of milk for a cheese wheel. Hands full, the cook laid the milk on the prep table,
/// the plan still wanted more milk, and the nearest carton to fetch was the one it had just laid: 37 times in five minutes.
/datum/bot_scenario/kitchen/prep_table_not_a_source/milk
	name = "kitchen engine: more milk is fetched from elsewhere, not taken back off the prep table the carton was laid on"
	desc = "A carton of milk stands on the prep table and another on the far table. Asked where it'd get more milk from, the cook goes for the far one: the one on the prep table is already counted for the dish."

/datum/bot_scenario/kitchen/prep_table_not_a_source/milk/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time < start_time + 2 SECONDS)
		return BOT_GYM_PENDING
	var/obj/structure/table/prep = brain.find_prep_table()
	if(!prep)
		fail_reason = "no prep table found in the arena"
		return BOT_GYM_FAIL
	var/obj/item/laid = new /obj/item/reagent_containers/food/condiment/milk(prep.loc)
	var/obj/item/far
	for(var/turf/T in markers["q"])
		far = new /obj/item/reagent_containers/food/condiment/milk(T)
		break
	if(!far)
		fail_reason = "no far table"
		return BOT_GYM_FAIL
	var/turf/beside = get_step(prep, WEST)
	if(beside && !beside.density)
		bot.forceMove(beside)
	brain.kitchen_census_time = 0 //the census is cached: look again with the two cartons down
	var/datum/bot_cook_source/S = brain.engine_source_for_fluid(/datum/reagent/consumable/milk, prep)
	var/atom/where = S?.where
	qdel(laid)
	qdel(far)
	if(where == laid)
		fail_reason = "would fetch the milk off the prep table it's already counted on"
		return BOT_GYM_FAIL
	if(where != far)
		fail_reason = "found [where || "no source"] for more milk, not the carton on the far table"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS
