// Bot Gym scenarios for the janitor (goals/janitor.dm). Nothing is handed to the bot: its own rounds
// have to find the mess, the mop and the water.
//
// Layout letters used here: o blood on the floor, M a mop, U a bucket, K a water tank, J a JaniDrobe,
// I a floor tile under a dead light.

/datum/bot_scenario/duty/janitor
	duty_type = /datum/bot_duty/janitor
	job = "Janitor"
	time_limit = 90 SECONDS
	max_goal_attempts = 20
	/// Units of water the bucket starts with.
	var/bucket_water = 50

/datum/bot_scenario/duty/janitor/setup()
	for(var/turf/T in markers["o"])
		place("o", new /obj/effect/decal/cleanable/blood(T))
	for(var/turf/T in markers["M"])
		place("M", new /obj/item/mop(T))
	for(var/turf/T in markers["U"])
		var/obj/item/reagent_containers/glass/bucket/B = new(T)
		if(bucket_water)
			B.reagents.add_reagent(/datum/reagent/water, bucket_water)
		place("U", B)
	for(var/turf/T in markers["K"])
		place("K", new /obj/structure/reagent_dispensers/watertank(T))
	for(var/turf/T in markers["J"])
		place("J", new /obj/machinery/vending/wardrobe/jani_wardrobe(T))

/datum/bot_scenario/duty/janitor/post_spawn()
	give_job_id(list(ACCESS_JANITOR))

/// Messes left in the arena, by the janitor's own idea of a mess.
/datum/bot_scenario/duty/janitor/proc/messes_left()
	. = 0
	for(var/turf/T in arena_area)
		if(brain.turf_has_mess(T))
			.++

/datum/bot_scenario/duty/janitor/proc/went_over()
	if(bot.IsKnockdown() || bot.IsParalyzed() || !(bot.mobility_flags & MOBILITY_STAND))
		fail_reason = "slipped on its own wet floor"
		return TRUE
	return FALSE

/datum/bot_scenario/duty/janitor/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(went_over())
		return BOT_GYM_FAIL
	return messes_left() ? BOT_GYM_PENDING : BOT_GYM_PASS

/datum/bot_scenario/duty/janitor/mops_blood
	name = "janitor mops up blood"
	desc = "Three pools of blood down a corridor, a mop and a bucket of water by the door. The janitor picks both up, wets the mop in the bucket and mops each pool - mop in hand, and walking over what it has mopped, since it has no galoshes."
	layout = list(
		"###########",
		"#BMU.o.oo.#",
		"###########")

/datum/bot_scenario/duty/janitor/fills_bucket
	name = "janitor fills an empty bucket first"
	desc = "The same, but the bucket is empty and there's a water tank in the room: fill the bucket at the tank, then wet the mop from it."
	layout = list(
		"###########",
		"#BMU.o.o..#",
		"#K........#",
		"###########")
	bucket_water = 0
	time_limit = 120 SECONDS

/datum/bot_scenario/duty/janitor/water_it_can_reach
	name = "janitor fills its bucket where it can get to"
	desc = "The bucket's empty. The nearer water tank is behind a door the janitor's ID doesn't open; the other is down the corridor. It goes to the one down the corridor, without first trying the door."
	layout = list(
		"###############",
		"#KD.BMU.o.o..K#",
		"###############")
	bucket_water = 0
	time_limit = 120 SECONDS

/datum/bot_scenario/duty/janitor/water_it_can_reach/setup()
	..()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_CAPTAIN)

/datum/bot_scenario/duty/janitor/water_it_can_reach/check()
	for(var/line in transcript)
		if(findtext(line, "giving up on /datum/bot_goal/fill_bucket"))
			fail_reason = "went for the water behind the locked door first"
			return BOT_GYM_FAIL
	return ..()

/datum/bot_scenario/duty/janitor/bucket_off_head
	name = "janitor wets the mop with its hands full and keeps the water in the bucket"
	desc = "Bucket of water in one hand, the light replacer in the other, the mop in its bag, and blood down the corridor. Getting the mop out to wet it, it put the bucket away on its head, water and all, and had none left to mop with."
	layout = list(
		"###########",
		"#B...o.o..#",
		"###########")
	kit_backpack = list(/obj/item/mop)

/datum/bot_scenario/duty/janitor/bucket_off_head/post_spawn()
	..()
	var/obj/item/reagent_containers/glass/bucket/B = new(bot)
	B.reagents.add_reagent(/datum/reagent/water, 50)
	bot.put_in_active_hand(B)
	bot.put_in_inactive_hand(new /obj/item/lightreplacer(bot))

/datum/bot_scenario/duty/janitor/bucket_off_head/check()
	if(istype(bot?.head, /obj/item/reagent_containers/glass/bucket))
		fail_reason = "put the bucket on its head"
		return BOT_GYM_FAIL
	return ..()

/datum/bot_scenario/duty/janitor/runs_there
	name = "janitor with no galoshes runs to the mess down the hall and walks over what it has mopped"
	desc = "No galoshes to be had, and blood at the far end of a long corridor, two pools a tile apart. It runs down the corridor and walks over the tile it has just mopped to the second, without going over. It walked the whole job, there included: a station has one pair of galoshes, and a second janitor walked every mop job of the shift (batch bm3_janB, 2026-11-28: 4 of 12 janitors never got any)."
	layout = list(
		"################################",
		"#BMU........................o.o#",
		"################################")
	/// Seen running on the way, in the middle of a mop job.
	var/ran = FALSE

/datum/bot_scenario/duty/janitor/runs_there/check()
	if(istype(brain.current_goal, /datum/bot_goal/mop_mess) && brain.pursuing_kind && bot.m_intent == MOVE_INTENT_RUN)
		ran = TRUE
	. = ..()
	if(. == BOT_GYM_PASS && !ran)
		fail_reason = "walked the whole way there"
		return BOT_GYM_FAIL

/datum/bot_scenario/duty/janitor/hands_free
	name ="janitor mops with the mop in hand and the bucket back in the bag"
	desc = "A welder in one hand from another job, the mop and a bucket of water in its bag, blood down the corridor. The welder goes away and the bucket back in the bag once the mop's wet: it mops with the mop and nothing else in its hands. The bucket went round in the other hand from the first dunk to the last stroke (batches bm3_pairO/Q, 2026-11-28: both hands full in two thirds of the janitor's mopping windows)."
	layout = list(
		"###########",
		"#B...o.o.o#",
		"###########")
	kit_backpack = list(/obj/item/mop)
	/// Checks that found it in the middle of mopping with both hands full.
	var/full_handed = 0
	/// What it had in them the last time.
	var/full_with

/datum/bot_scenario/duty/janitor/hands_free/post_spawn()
	..()
	var/obj/item/reagent_containers/glass/bucket/B = new(bot)
	B.reagents.add_reagent(/datum/reagent/water, 50)
	SEND_SIGNAL(bot.back, COMSIG_TRY_STORAGE_INSERT, B, bot, TRUE)
	bot.put_in_inactive_hand(new /obj/item/weldingtool(bot))

/datum/bot_scenario/duty/janitor/hands_free/check()
	var/datum/bot_strategy/S = brain.current_strategy
	if(S && brain.current_step_index <= length(S.steps) && istype(S.steps[brain.current_step_index], /datum/bot_step/paced/mop_floor) \
		&& bot.get_active_held_item() && bot.get_inactive_held_item())
		full_handed++
		full_with = "[bot.get_active_held_item()] and [bot.get_inactive_held_item()]"
	. = ..()
	if(. == BOT_GYM_PASS && full_handed)
		fail_reason = "mopped with both hands full ([full_with], [full_handed] checks)"
		return BOT_GYM_FAIL

/datum/bot_scenario/duty/janitor/no_water
	name = "janitor with no water to be had leaves the mess, and doesn't give it up again and again"
	desc = "A mop, an empty bucket and blood, and the only water tank behind a door its ID doesn't open. It took up each mess, gave it up for want of water, and took up the next: 29 times in one shift. It leaves them until there's water."
	layout = list(
		"#############",
		"#KD.BMU.o.o.#",
		"#############")
	bucket_water = 0
	time_limit = 30 SECONDS

/datum/bot_scenario/duty/janitor/no_water/setup()
	..()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_CAPTAIN)

/datum/bot_scenario/duty/janitor/no_water/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "no water for the mop bucket"))
			fail_reason = "took up a mess with no water to be had"
			return BOT_GYM_FAIL
	return world.time > start_time + 25 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/janitor/mop_out_of_reach
	name = "janitor with the only mop behind a door it can't open leaves the mess, and doesn't give it up again and again"
	desc = "The mop's behind a door its ID doesn't open, as when it's left in the Brig. It took up each mess, set off for the mop, found no way there and gave the mess up, then took up the next."
	layout = list(
		"#############",
		"#MD.BU.o.o..#",
		"#############")
	time_limit = 30 SECONDS

/datum/bot_scenario/duty/janitor/mop_out_of_reach/setup()
	..()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_CAPTAIN)

/datum/bot_scenario/duty/janitor/mop_out_of_reach/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "nowhere to get a mop"))
			fail_reason = "took up a mess with no mop it could get to"
			return BOT_GYM_FAIL
	return world.time > start_time + 25 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/janitor/bucket_out_of_reach
	name = "janitor with the only bucket behind a door it can't open leaves the mess, and doesn't give it up again and again"
	desc = "A dry mop to hand and blood about, and the bucket behind a door its ID doesn't open. It took up each mess, set off for the bucket, found no way there and gave the mess up."
	layout = list(
		"#############",
		"#UD.BM.o.o.K#",
		"#############")
	bucket_water = 0
	time_limit = 30 SECONDS

/datum/bot_scenario/duty/janitor/bucket_out_of_reach/setup()
	..()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_CAPTAIN)

/datum/bot_scenario/duty/janitor/bucket_out_of_reach/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "nowhere to get a bucket"))
			fail_reason = "took up a mess with no bucket it could get to"
			return BOT_GYM_FAIL
	return world.time > start_time + 25 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/janitor/galoshes
	name = "janitor puts on galoshes from the JaniDrobe"
	desc = "A JaniDrobe in the room. Before anything else the janitor buys galoshes and puts them on, bagging its own shoes - then mops at a run, and takes the light replacer while it's there."
	layout = list(
		"###########",
		"#BMU.o.o..#",
		"#J........#",
		"###########")
	time_limit = 120 SECONDS

/datum/bot_scenario/duty/janitor/galoshes/check()
	. = ..()
	if(. != BOT_GYM_PASS)
		return
	if(!istype(bot.shoes, /obj/item/clothing/shoes/galoshes))
		fail_reason = "never put the galoshes on"
		return BOT_GYM_FAIL
	if(!(locate(/obj/item/clothing/shoes/sneakers) in bot.GetAllContents()))
		fail_reason = "its own shoes aren't in the bag"
		return BOT_GYM_FAIL
	if(!(locate(/obj/item/lightreplacer) in bot.GetAllContents()))
		fail_reason = "left the light replacer in the machine"
		return BOT_GYM_FAIL

/datum/bot_scenario/duty/janitor/galoshes/far_off
	name = "janitor goes for galoshes at a JaniDrobe sixty-odd tiles off"
	desc = "Off the arrivals shuttle, the JaniDrobe is a long corridor away: further than the sixty tiles it looks for mess in. It still goes for the galoshes first. It looked for the JaniDrobe only within those sixty tiles, found none, and mopped at a walk with none for the next five minutes (batches bm3_pairO/Q, 2026-11-28: 10 of 12 janitors)."
	layout = list(
		"##################################################################",
		"#BMU.o.o........................................................J#",
		"##################################################################")
	time_limit = 150 SECONDS

/datum/bot_scenario/duty/janitor/dead_light
	name = "janitor replaces a dead light tube"
	desc = "A burnt-out tube on the wall and a light replacer in the bag. The janitor walks over and swaps it with the replacer in hand."
	layout = list(
		"#########",
		"#B....I.#",
		"#########")
	kit_backpack = list(/obj/item/lightreplacer)
	time_limit = 40 SECONDS
	var/obj/machinery/light/fixture

/datum/bot_scenario/duty/janitor/dead_light/setup()
	..()
	fixture = new(first_marker("I"))
	fixture.setDir(NORTH)
	fixture.status = LIGHT_BURNED
	fixture.update()

/datum/bot_scenario/duty/janitor/dead_light/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(QDELETED(fixture))
		fail_reason = "the light fixture is gone"
		return BOT_GYM_FAIL
	return fixture.status == LIGHT_OK ? BOT_GYM_PASS : BOT_GYM_PENDING

/// Bot Shift fin1205b run8, Remy Thackeray: stocking up on patches at the NanoMed, a mop in one hand and a crowbar in the other, a janitor set
/// the mop down for a burn patch and walked off with both hands full, never back for it: every mess for three minutes after was given up,
/// "nowhere to get a mop". An errand's own pick-up may set the mop down; a stock-up of patches may not (make_room_for_item(), bot_items.dm).
/datum/bot_scenario/janitor_stock_up_keeps_mop
	name = "janitor: stocking up on patches with a mop and a crowbar in its hands and a full bag, it keeps hold of the mop"
	desc = "A power gamer's stock-up at a NanoMed, mop in one hand, crowbar in the other, no room in the bag. It goes without the patches rather than set the mop down."
	job = "Janitor"
	time_limit = 20 SECONDS
	max_goal_attempts = 1
	kit_hands = list(/obj/item/crowbar, /obj/item/mop)
	kit_backpack = list(/obj/item/extinguisher, /obj/item/extinguisher, /obj/item/extinguisher, /obj/item/extinguisher, /obj/item/extinguisher, /obj/item/extinguisher, /obj/item/extinguisher)
	layout = list(
		"#######",
		"#B.n..#",
		"#######")

/datum/bot_scenario/janitor_stock_up_keeps_mop/setup()
	place("n", new /obj/machinery/vending/medical(first_marker("n")))

/datum/bot_scenario/janitor_stock_up_keeps_mop/post_spawn()
	give_job_id(list(ACCESS_JANITOR, ACCESS_MEDICAL))

/datum/bot_scenario/janitor_stock_up_keeps_mop/make_goal()
	return new /datum/bot_goal/patch_up/power(first_placed("n"))

/datum/bot_scenario/janitor_stock_up_keeps_mop/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("setting the mop down"))
		fail_reason = "set the mop down for a patch"
		return BOT_GYM_FAIL
	if(!bot_transcript_said("POWER: got") && !bot_transcript_said("giving up on /datum/bot_goal/patch_up/power"))
		return BOT_GYM_PENDING
	if(!(locate(/obj/item/mop) in bot.held_items))
		fail_reason = "the mop isn't in hand after"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Bot Shift night1 run3, Pat Holloway: two brute patches on it and the NanoMed's burn ones sold out, a chemist went back to it for none
/// 4 times in 14 minutes.
/datum/bot_scenario/stock_up_sold_out
	name = "powergaming: a NanoMed out of the patches it's short of isn't one to stock up at"
	desc = "Two brute patches on it, none for burns, and the NanoMed has brute patches but no burn ones. The stock-up starts nothing. With burn patches back in, it goes."
	job = "Chemist"
	time_limit = 6 SECONDS
	kit_backpack = list(/obj/item/reagent_containers/pill/patch/styptic, /obj/item/reagent_containers/pill/patch/styptic)
	layout = list(
		"#######",
		"#B.n..#",
		"#######")
	var/restocked = FALSE

/datum/bot_scenario/stock_up_sold_out/setup()
	var/obj/machinery/vending/medical/V = place("n", new /obj/machinery/vending/medical(first_marker("n")))
	V.onstation = FALSE //free
	for(var/datum/data/vending_product/R in V.product_records)
		if(R.product_path == /obj/item/reagent_containers/pill/patch/silver_sulf)
			R.amount = 0

/datum/bot_scenario/stock_up_sold_out/post_spawn()
	give_job_id(list(ACCESS_CHEMISTRY, ACCESS_MEDICAL))

/datum/bot_scenario/stock_up_sold_out/make_goal()
	return null

/datum/bot_scenario/stock_up_sold_out/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time < start_time + 1 SECONDS)
		return BOT_GYM_PENDING
	LAZYREMOVE(brain.power_rests, "heals")
	var/started = brain.try_power_heals() && istype(brain.current_goal, /datum/bot_goal/patch_up/power)
	if(!restocked)
		if(started)
			fail_reason = "set off for a NanoMed with no burn patches, two brute ones already on it"
			return BOT_GYM_FAIL
		restocked = TRUE
		var/obj/machinery/vending/medical/V = first_placed("n")
		for(var/datum/data/vending_product/R in V.product_records)
			if(R.product_path == /obj/item/reagent_containers/pill/patch/silver_sulf)
				R.amount = 5
		log_line("burn patches back in")
		return BOT_GYM_PENDING
	if(!started)
		fail_reason = "SETUP: with burn patches in, the stock-up still started nothing"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS


/// Bot Shift night1 run1, Alexis Byrne: its mop somewhere it had found no way into lately, a janitor took up each mess, was turned down for
/// the fetch before it set off, and took up the next. That happened 10 times in the shift.
/datum/bot_scenario/janitor_mop_no_way_lately
	name = "janitor: a mop it found no way to lately puts the mopping off a minute"
	desc = "A mop it can see and a stain, and the mop's spot is somewhere it found no way into a moment ago. The mess is given up, and the janitor doesn't take up the next one straight after."
	job = "Janitor"
	time_limit = 10 SECONDS
	strict_mess = TRUE
	layout = list(
		"##########",
		"#B....o.p#",
		"##########")
	var/obj/item/mop/mop

/datum/bot_scenario/janitor_mop_no_way_lately/setup()
	place("o", new /obj/effect/decal/cleanable/blood(first_marker("o")))
	mop = new(first_marker("p"))

/datum/bot_scenario/janitor_mop_no_way_lately/post_spawn()
	LAZYSET(brain.no_way_into, brain.no_way_key(mop), world.time + 5 MINUTES)

/datum/bot_scenario/janitor_mop_no_way_lately/make_goal()
	return new /datum/bot_goal/mop_mess(first_placed("o"))

/datum/bot_scenario/janitor_mop_no_way_lately/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!bot_transcript_said("giving up on /datum/bot_goal/mop_mess"))
		return BOT_GYM_PENDING
	if(brain.janitor_can_get_mop())
		fail_reason = "still counts on the mop it was just turned down for"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS
