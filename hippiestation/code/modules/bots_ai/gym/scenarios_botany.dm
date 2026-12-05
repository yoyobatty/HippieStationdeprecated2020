// Bot Gym scenarios for the Botanist (goals/tend_hydroponics.dm). No scripted goal: the bot has
// to notice what the bay needs through its own botany round, like it would on the station.
//
// Extra legend for these layouts:
//  H hydroponics tray   K water tank   u bucket   N NutriMax   M MegaSeed Servitor
//  Z seed extractor     R smartfridge   Q plant DNA manipulator

/datum/bot_scenario/botany
	job = "Botanist"
	time_limit = 90 SECONDS

/datum/bot_scenario/botany/build_tile(turf/T, char)
	switch(char)
		if("H")
			place(char, new /obj/machinery/hydroponics(T))
		if("K")
			place(char, new /obj/structure/reagent_dispensers/watertank/high(T)) //what Hydroponics has on the station
		if("u")
			place(char, new /obj/item/reagent_containers/glass/bucket(T))
		if("N")
			place(char, new /obj/machinery/vending/hydronutrients(T))
		if("M")
			place(char, new /obj/machinery/vending/hydroseeds(T))
		if("Z")
			place(char, new /obj/machinery/seed_extractor(T))
		if("R")
			place(char, new /obj/machinery/smartfridge(T))
		if("Q")
			place(char, new /obj/machinery/plantgenes(T))
		else
			return ..()

/// A botanist's ID with a Botanist bank account - the NutriMax and MegaSeed only vend to a card,
/// and are free for the service department.
/datum/bot_scenario/botany/post_spawn()
	var/obj/item/card/id/C = new(bot)
	C.registered_name = bot.real_name
	C.assignment = "Botanist"
	C.access = list(ACCESS_HYDROPONICS)
	C.registered_account = new /datum/bank_account(bot.real_name, SSjob.GetJob("Botanist"))
	C.registered_account.adjust_money(500) //a few paychecks in, like a real botanist
	bot.equip_to_slot_or_del(C, ITEM_SLOT_ID)
	bot.equip_to_slot_or_del(new /obj/item/clothing/gloves/botanic_leather(bot), ITEM_SLOT_GLOVES)

/datum/bot_scenario/botany/issue_goal()
	if(world.time < brain.next_botany_check_time || brain.goal_chain_pending)
		return //waiting out a give-up, or the round is already moving on to its next goal - as handle_wander() would
	goal_attempts++
	if(brain.try_botany_round())
		log_line("botany round picked up work (attempt [goal_attempts]/[max_goal_attempts])")

/// Puts a growing plant of seed_type in H with the given levels.
/datum/bot_scenario/botany/proc/plant(obj/machinery/hydroponics/H, seed_type, water = 100, nutri = 10)
	H.myseed = new seed_type(H)
	H.age = 1
	H.dead = FALSE
	H.plant_health = H.myseed.endurance
	H.lastcycle = world.time
	H.waterlevel = water
	H.nutrilevel = nutri
	H.update_icon()

/datum/bot_scenario/botany/check()
	if(!bot || QDELETED(bot) || bot.stat == DEAD)
		fail_reason = "bot died"
		return BOT_GYM_FAIL
	if(istype(bot.head, /obj/item/reagent_containers/glass/bucket))
		fail_reason = "put the bucket on its head"
		return BOT_GYM_FAIL
	return botany_check()

/datum/bot_scenario/botany/proc/botany_check()
	return BOT_GYM_PENDING

/datum/bot_scenario/botany/water_tray
	name = "botanist waters a thirsty tray"
	desc = "A wheat plant almost out of water. Pick up the bucket, fill it at the water tank a scoop at a time, pour it on the tray - and don't wear the bucket."
	layout = list(
		"##########",
		"#B.u.H.K.#",
		"#........#",
		"##########")

/datum/bot_scenario/botany/water_tray/setup()
	plant(first_placed("H"), /obj/item/seeds/wheat, water = 5)

/datum/bot_scenario/botany/water_tray/botany_check()
	var/obj/machinery/hydroponics/H = first_placed("H")
	return H.waterlevel >= 60 ? BOT_GYM_PASS : BOT_GYM_PENDING

/// Shut in away from the bay (goals/tend_hydroponics.dm try_botany_round()): no tray gone for and given up on.
/datum/bot_scenario/botany/water_tray/shut_in
	name = "botanist shut in away from the bay doesn't set off for the trays"
	desc = "Bot Shift fin1205b run2: a botanist in the Brig went for the trays and a cultivator, gave up and went again two minutes later, for twenty minutes (Jesse Okafor). The thirsty tray again, behind a Brig door the botanist can't open: it leaves the trays be."
	time_limit = 30 SECONDS
	layout = list(
		"############",
		"#B..#.u.H.K#",
		"#...D......#",
		"############")

/datum/bot_scenario/botany/water_tray/shut_in/setup()
	..()
	for(var/obj/machinery/door/airlock/A in placed["D"])
		A.req_access = list(ACCESS_BRIG)

/datum/bot_scenario/botany/water_tray/shut_in/botany_check()
	if(bot_transcript_said("/datum/bot_strategy/tend_tray") || bot_transcript_said("giving up on /datum/bot_goal/botany_supply"))
		fail_reason = "set off for the bay it can't get to"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/botany/water_tray/shut_in/on_timeout()
	if(!brain.is_shut_in())
		fail_reason = "SETUP: it isn't shut in"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/botany/plant_empty_bay
	name = "botanist plants an empty bay"
	desc = "Three empty trays and a MegaSeed Servitor. Buy a few different packets in one trip and plant all three, not the same crop everywhere."
	layout = list(
		"###########",
		"#B.......M#",
		"#.H.H.H...#",
		"###########")

/datum/bot_scenario/botany/plant_empty_bay/botany_check()
	var/list/crops = list()
	for(var/obj/machinery/hydroponics/H in placed["H"])
		if(!H.myseed)
			return BOT_GYM_PENDING
		crops[H.myseed.plantname] = TRUE
	if(length(crops) < 2)
		fail_reason = "planted the same crop in every tray"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/botany/weeds_and_pests
	name = "botanist weeds and sprays a tray"
	desc = "Weeds and pests at 6 each. Get a cultivator and pest spray from the NutriMax, uproot the weeds and spray until the pests are gone."
	layout = list(
		"##########",
		"#B...H..N#",
		"#........#",
		"##########")

/datum/bot_scenario/botany/weeds_and_pests/setup()
	var/obj/machinery/hydroponics/H = first_placed("H")
	plant(H, /obj/item/seeds/wheat)
	H.weedlevel = 6
	H.pestlevel = 6

/datum/bot_scenario/botany/weeds_and_pests/botany_check()
	var/obj/machinery/hydroponics/H = first_placed("H")
	return (H.weedlevel == 0 && H.pestlevel < 2) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/botany/feed_tray
	name = "botanist feeds a starving tray"
	desc = "A plant with no nutrients left. Buy Robust Harvest (not E-Z-Nutrient or Left 4 Zed) from the NutriMax and pour it in."
	layout = list(
		"##########",
		"#B...H..N#",
		"#........#",
		"##########")

/datum/bot_scenario/botany/feed_tray/setup()
	plant(first_placed("H"), /obj/item/seeds/wheat, nutri = 0)

/datum/bot_scenario/botany/feed_tray/botany_check()
	var/obj/machinery/hydroponics/H = first_placed("H")
	if(H.nutrilevel < 5)
		return BOT_GYM_PENDING
	if(H.yieldmod != 1.3)
		fail_reason = "fed it [H.mutmod == 2 ? "Left 4 Zed" : "E-Z-Nutrient"] instead of Robust Harvest"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Bot Shift ev1204 run7: a botanist whose ID was at the HoP's desk for a job transfer went to the NutriMax four times in two minutes, to be told
/// "No card found." each time (Jean Kovac). The same starving tray, and no ID: it doesn't go to the machine.
/datum/bot_scenario/botany/feed_tray/no_card
	name = "botanist with no ID doesn't go to the NutriMax to be turned down"
	desc = "The starving tray again, but the botanist's ID is somewhere else. The NutriMax sells only to a card, so it doesn't walk over to be turned away, over and over."
	time_limit = 30 SECONDS

/datum/bot_scenario/botany/feed_tray/no_card/post_spawn()
	..()
	var/obj/item/card/id/C = bot.get_idcard(TRUE)
	qdel(C)

/datum/bot_scenario/botany/feed_tray/no_card/botany_check()
	if(bot_transcript_said("wouldn't sell"))
		fail_reason = "went to the NutriMax with no card and was turned down"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/botany/feed_tray/no_card/on_timeout()
	if(bot.get_idcard(TRUE))
		fail_reason = "SETUP: it has a card"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/botany/harvest_replant_stock
	name = "botanist harvests, replants and stocks the fridge"
	desc = "Ripe wheat. Get a plant bag, harvest into it, put a piece through the seed extractor, replant the tray with the seeds, and put the rest in the smartfridge. The bag goes into the fridge whole (bm5 review, 2026-12-01), spare seed packets with it, and the botanist takes one back out to replant with."
	layout = list(
		"###########",
		"#B...N..Z.#",
		"#..H....R.#",
		"###########")
	time_limit = 120 SECONDS

/datum/bot_scenario/botany/harvest_replant_stock/setup()
	var/obj/machinery/hydroponics/H = first_placed("H")
	plant(H, /obj/item/seeds/wheat)
	H.age = 10
	H.harvest = TRUE
	H.update_icon()

/datum/bot_scenario/botany/harvest_replant_stock/botany_check()
	var/obj/machinery/hydroponics/H = first_placed("H")
	var/obj/machinery/smartfridge/F = first_placed("R")
	// Seed packets in the bag go into the fridge with the crops (the bag is emptied whole, as a player does); it takes one back out. What
	// mustn't happen is the fridge having the seeds and the botanist none to replant with, so a bay with a free tray stays empty.
	if(!H.myseed || H.harvest || !(locate(/obj/item/reagent_containers/food/snacks/grown) in F))
		return BOT_GYM_PENDING
	if((locate(/obj/item/seeds) in F) && !length(brain.carried_seeds()))
		return world.time - start_time > 100 SECONDS ? BOT_GYM_FAIL : BOT_GYM_PENDING
	return BOT_GYM_PASS

/// A mid-shift botanist's backpack, full of the empty nutrient bottles it fetched a new one for each time the last ran dry (batch bm3_openB,
/// 2026-11-28: bags 21/21, seven bottles of Robust Harvest in one).
/datum/bot_scenario/botany/full_bag
	name = "botanist with its backpack full of empty nutrient bottles bins them between trays, and tends the tray with room for its tools"
	desc = "A weedy, thirsty tray, a bucket and a water tank, and the botanist's backpack full of empty bottles of Robust Harvest. Its bag nearly full, it clears it out first: the empties in the bin. Then it waters and weeds with room in the bag for whichever tool it isn't using. With the bag full, every tool drawn for a tray set the last one down on the floor (the bucket 204 times in a batch, nutrient bottles 220)."
	layout = list(
		"###########",
		"#B.u.H.K..#",
		"#.n.......#",
		"###########")
	time_limit = 120 SECONDS

/datum/bot_scenario/botany/full_bag/setup()
	place("n", new /obj/machinery/disposal/bin(first_marker("n")))
	var/obj/machinery/hydroponics/H = first_placed("H")
	plant(H, /obj/item/seeds/wheat, water = 5)
	H.weedlevel = 10

/datum/bot_scenario/botany/full_bag/post_spawn()
	..()
	for(var/obj/item/cultivator/C in bot.GetAllContents())
		qdel(C)
	new /obj/item/cultivator(first_marker("u")) //by the bucket: picked up with the bucket in a hand and no room in the bag
	bot.put_in_active_hand(new /obj/item/reagent_containers/glass/bottle/nutrient/rh(bot)) //a full one in hand from the last tray: both hands full with the bucket
	for(var/i in 1 to 21) //no room left in it: all 21 of its slots
		var/obj/item/reagent_containers/glass/bottle/nutrient/rh/R = new(bot.back)
		R.reagents.clear_reagents()

/datum/bot_scenario/botany/full_bag/botany_check()
	if(bot_transcript_said("setting the bucket down for a moment"))
		fail_reason = "set the bucket down for want of room"
		return BOT_GYM_FAIL
	var/obj/machinery/hydroponics/H = first_placed("H")
	var/binned = 0
	for(var/obj/item/reagent_containers/glass/bottle/nutrient/N in first_placed("n"))
		binned++
	return (H.waterlevel >= 60 && H.weedlevel <= 0 && binned >= 15) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/botany/full_bag/on_timeout()
	var/binned = 0
	for(var/obj/item/reagent_containers/glass/bottle/nutrient/N in first_placed("n"))
		binned++
	fail_reason = "[binned] of the 21 empty bottles in the bin"
	return BOT_GYM_FAIL

/datum/bot_scenario/botany/flush_toxic_tray
	name = "botanist flushes a toxic tray"
	desc = "Toxicity at 50 in a tray already full of water. Overwater it - several buckets, refilling at the tank in between - until the toxin is down."
	layout = list(
		"##########",
		"#B.u.H.K.#",
		"#........#",
		"##########")

/datum/bot_scenario/botany/flush_toxic_tray/setup()
	var/obj/machinery/hydroponics/H = first_placed("H")
	plant(H, /obj/item/seeds/wheat)
	H.toxic = 50

/datum/bot_scenario/botany/flush_toxic_tray/botany_check()
	var/obj/machinery/hydroponics/H = first_placed("H")
	return H.toxic < 20 ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/botany/hands_full_harvest
	name = "botanist with its hands full and no plant bag harvests by hand without juggling the crop"
	desc = "A bucket and a cultivator in its hands, a full bag, no plant bag to be had, and eight pumpkins ripe. It used to pick each one up and set the last one down: thirteen pumpkins in a real shift, one after another, ending where they started. As many as there's room for, and the rest stay by the tray."
	layout = list(
		"#########",
		"#B..H...#",
		"#########")
	time_limit = 40 SECONDS
	kit_hands = list(/obj/item/reagent_containers/glass/bucket, /obj/item/cultivator)
	kit_backpack = list(/obj/item/extinguisher, /obj/item/extinguisher, /obj/item/extinguisher, /obj/item/extinguisher, /obj/item/extinguisher, /obj/item/extinguisher, /obj/item/extinguisher)

/datum/bot_scenario/botany/hands_full_harvest
	var/harvested_at = 0

/datum/bot_scenario/botany/hands_full_harvest/setup()
	var/obj/machinery/hydroponics/H = first_placed("H")
	plant(H, /obj/item/seeds/pumpkin)
	H.myseed.yield = 8
	H.age = 10
	H.harvest = TRUE
	H.update_icon()

/datum/bot_scenario/botany/hands_full_harvest/botany_check()
	var/obj/machinery/hydroponics/H = first_placed("H")
	var/set_downs = 0
	for(var/line in transcript)
		if(findtext(line, "setting the pumpkin down"))
			set_downs++
	if(set_downs > 1)
		fail_reason = "juggled the crop: set a pumpkin down [set_downs] times"
		return BOT_GYM_FAIL
	if(H.harvest)
		return BOT_GYM_PENDING
	if(!harvested_at)
		harvested_at = world.time
	return world.time >= harvested_at + 8 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING //the gathering up comes after

/// The cook asked Botany for a crop over the radio (goals/recipe_engine.dm engine_ask_botany()): a botanist with a headset on plants it.
/datum/bot_scenario/botany/kitchen_asked
	name = "botanist plants the crop the cook asked Botany for over the radio"
	desc = "Three empty trays and a MegaSeed Servitor, and the kitchen asked for eggplant a moment ago. Before 2026-11-28 the ask was kept (GLOB.bot_kitchen_wants) and nothing read it: the botanist bought three crops at random, eggplant among them one time in six."
	layout = list(
		"###########",
		"#B.......M#",
		"#.H.H.H...#",
		"###########")

/datum/bot_scenario/botany/kitchen_asked/setup()
	GLOB.bot_kitchen_wants[/obj/item/reagent_containers/food/snacks/grown/eggplant] = world.time

/datum/bot_scenario/botany/kitchen_asked/post_spawn()
	..()
	bot.equip_to_slot_or_del(new /obj/item/radio/headset/headset_srv(bot), ITEM_SLOT_EARS)

/datum/bot_scenario/botany/kitchen_asked/botany_check()
	var/planted = 0
	for(var/obj/machinery/hydroponics/H in placed["H"])
		if(!H.myseed)
			continue
		if(istype(H.myseed, /obj/item/seeds/eggplant))
			return BOT_GYM_PASS
		planted++
	if(planted >= 3)
		fail_reason = "planted all three trays, none of them eggplant"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/botany/kitchen_asked/release_run() //the ask is this run's, not the next scenario's
	GLOB.bot_kitchen_wants -= /obj/item/reagent_containers/food/snacks/grown/eggplant
	return ..()

/// A botanist's backpack full (a mid-shift botanist's) and a plant bag on its belt: the seed packets it puts away (put_away_botany(),
/// goals/tend_hydroponics.dm) go in the plant bag. Six shifts' botanists took up 818 packets (batch bm3_pairD), and in a full backpack every
/// packet stayed in hand and the bucket, the nutrient and the cultivator went down "for a moment" for each other some 700 times.
/datum/bot_scenario/botany/seeds_in_plant_bag
	name = "botanist with a full backpack puts its seed packets in the plant bag on its belt, not in its hands"
	desc = "Five seed packets in hand one after another, the backpack full, a plant bag on the belt. Each goes in the plant bag."
	time_limit = 10 SECONDS
	layout = list(
		"######",
		"#B...#",
		"######")

/datum/bot_scenario/botany/seeds_in_plant_bag/issue_goal()
	return

/datum/bot_scenario/botany/seeds_in_plant_bag/post_spawn()
	..()
	for(var/i in 1 to 21)
		new /obj/item/grenade/chem_grenade(bot.back)
	var/obj/item/old_belt = bot.belt
	if(old_belt)
		bot.dropItemToGround(old_belt)
		qdel(old_belt)
	bot.equip_to_slot_or_del(new /obj/item/storage/bag/plants(bot), ITEM_SLOT_BELT)

/datum/bot_scenario/botany/seeds_in_plant_bag/botany_check()
	var/obj/item/storage/bag/plants/plant_bag = bot.belt
	if(!istype(plant_bag))
		fail_reason = "no plant bag on the belt to test with"
		return BOT_GYM_FAIL
	for(var/i in 1 to 5)
		var/obj/item/seeds/tomato/S = new(get_turf(bot))
		bot.put_in_hands(S)
		brain.put_away_botany(S)
	var/in_bag = 0
	for(var/obj/item/seeds/S in plant_bag)
		in_bag++
	var/in_hands = 0
	for(var/obj/item/seeds/S in bot.held_items)
		in_hands++
	log_line("[in_bag] packets in the plant bag, [in_hands] in its hands")
	if(in_bag < 5)
		fail_reason = "[in_bag] of 5 packets in the plant bag, [in_hands] in its hands"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS
