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
	desc = "A thirsty, hungry tray, a bucket, a water tank and a NutriMax; an apple in one hand and the backpack full of boxes. It drops the apple for good (not picked up again) and keeps the bucket in one hand and the Robust Harvest in the other: nothing set down on the floor for a moment."
	layout = list(
		"###########",
		"#B.u.H.K.N#",
		"#.........#",
		"###########")
	time_limit = 90 SECONDS
	kit_hands = list(/obj/item/reagent_containers/food/snacks/grown/apple)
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
