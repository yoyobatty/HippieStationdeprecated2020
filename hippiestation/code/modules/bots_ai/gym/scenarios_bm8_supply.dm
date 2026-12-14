// Bot gym scenarios from the 2026-12-05 bot round (bm8), area supply: mining, Lavaland, mechs, cargo and the MULEs.
//
// Each scenario here proves one behaviour fix of the round: it fails on the code before the fix and passes after
// (tools/bot_gym/ab_gym.sh). Anything only the fix adds is reached by name (text2path(), GLOB.vars[], call()) so the "before" build compiles.

// ---------------------------------------------------------------------------------------------
// A miner's first load comes before a ruin or a tendril (goals/mining.dm miner_ore_first())
// ---------------------------------------------------------------------------------------------

/// Bot Shift batches fin1205b and fin1205c: the lone Shaft Miner of every shift is the first bot made, so the test run's explorer, and went for
/// a ruin in its first minute with nothing dug. In fin1205c 7 of 12 had no ore at the machine by the end of the 20 minute check: Max Adeyemi died
/// at 2:51 to a goliath and watchers, Bailey Rourke at 8:37 and 8:43 at the same ruin, Sasha Brennan at 8:53, Robin Castellanos found every ruin
/// walled off and rode home with nothing dug. The exploring round is asked twice, as the duty's look comes round: with no ore handed in, and
/// again once a load has gone in at the machine. On the station map, at the mining dock, as the miner trips are (MAP=hippiestation
/// tools/bot_gym/run_bot_gym.sh "first load comes before a ruin" 1).
/datum/bot_scenario/miner_trips/ore_before_ruin
	name = "supply: miner trips: out exploring, the first load comes before a ruin"
	desc = "A Shaft Miner at the mining dock, kitted, whose pursuit is exploring and who has handed in no ore. The exploring round leaves it to the mining round (starts nothing). Once a load is in at the machine the same round sends it down."
	time_limit = 30 SECONDS
	var/phase = 0
	var/saved_done_until

/datum/bot_scenario/miner_trips/ore_before_ruin/post_spawn()
	. = ..()
	brain.pursuit = BOT_PURSUIT_EXPLORE
	brain.pursuit_until = world.time + 10 MINUTES
	saved_done_until = GLOB.bot_lavaland_done_until
	GLOB.bot_lavaland_done_until = 0 //another arena's "nothing left down there" doesn't answer for this one

/datum/bot_scenario/miner_trips/ore_before_ruin/release_run()
	GLOB.bot_lavaland_done_until = saved_done_until
	return ..()

/datum/bot_scenario/miner_trips/ore_before_ruin/check()
	if(not_applicable)
		log_line("not applicable: this map has no mining dock")
		return BOT_GYM_PASS
	if(setup_problem)
		fail_reason = setup_problem
		return BOT_GYM_FAIL
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time < start_time + 3 SECONDS || brain.state == BOT_STATE_GOAL || brain.current_goal)
		return BOT_GYM_PENDING
	if(phase)
		return BOT_GYM_PENDING
	phase = 1
	var/datum/bot_duty/explore/duty = bot_duty_of(/datum/bot_duty/explore)
	brain.ores_delivered = 0
	var/started = duty.try_start(brain)
	log_line("the exploring round with nothing handed in: [started ? "started [brain.current_goal?.type]" : "nothing"]")
	if(started || brain.current_goal)
		fail_reason = "started [brain.current_goal?.type] for a ruin with no ore handed in yet"
		return BOT_GYM_FAIL
	brain.ores_delivered = 50
	started = duty.try_start(brain)
	log_line("the exploring round with a load handed in: [started ? "started [brain.current_goal?.type]" : "nothing"]")
	if(!started || !brain.current_goal)
		fail_reason = "with a load handed in the exploring round still started nothing (the scenario's own setup)"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// The same for a tendril: a bold miner (nerve, a kit) next to one goes for it only once its first load is in.
/datum/bot_scenario/miner_tendril_after_first_load
	name = "supply: a miner takes on a tendril only after its first load is in"
	desc = "A bold Shaft Miner with a kinetic accelerator in a room with a goliath tendril and no ore handed in: the tendril duty starts nothing. With a load in, it goes for the tendril."
	job = "Shaft Miner"
	time_limit = 20 SECONDS
	max_goal_attempts = 1
	layout = list(
		"#############",
		"#B..........#",
		"#.........z.#",
		"#############")
	var/phase = 0
	var/obj/structure/spawner/lavaland/tendril

/datum/bot_scenario/miner_tendril_after_first_load/setup()
	tendril = place("z", new /obj/structure/spawner/lavaland/goliath(first_marker("z")))

/datum/bot_scenario/miner_tendril_after_first_load/post_spawn()
	bot.put_in_hands(new /obj/item/gun/energy/kinetic_accelerator(bot))
	brain.nerve = 0.8
	brain.set_pursuit(BOT_PURSUIT_JOB, 10 MINUTES, "the gym")

/datum/bot_scenario/miner_tendril_after_first_load/make_goal()
	return null

/datum/bot_scenario/miner_tendril_after_first_load/release_run()
	qdel(tendril)
	return ..()

/datum/bot_scenario/miner_tendril_after_first_load/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time < start_time + 3 SECONDS || brain.state != BOT_STATE_WANDER || brain.current_goal)
		return BOT_GYM_PENDING
	if(phase)
		return BOT_GYM_PENDING
	phase = 1
	var/datum/bot_duty/tendril_raid/duty = bot_duty_of(/datum/bot_duty/tendril_raid)
	brain.ores_delivered = 0
	var/started = duty.try_start(brain)
	log_line("the tendril round with nothing handed in: [started ? "started [brain.current_goal?.type]" : "nothing"]")
	if(started || brain.current_goal)
		fail_reason = "went for the tendril with no ore handed in yet"
		return BOT_GYM_FAIL
	brain.ores_delivered = 50
	started = duty.try_start(brain)
	log_line("the tendril round with a load handed in: [started ? "started [brain.current_goal?.type]" : "nothing"]")
	if(!started || !brain.current_goal)
		fail_reason = "with a load handed in it still didn't go for the tendril (the scenario's own setup)"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Corey Ishikawa's death (Bot Shift night7 run3): it drilled away from a tendril's two goliaths and raided the tendril the moment it was through.
/datum/bot_scenario/miner_tendril_after_first_load/not_after_running
	name = "supply: a miner that's just run from the fauna doesn't take on a tendril straight after"
	desc = "As the bold miner by a goliath tendril with a load handed in, but it ran from the fauna a few seconds ago: the tendril duty starts nothing. A couple of minutes on, it goes for the tendril."

/datum/bot_scenario/miner_tendril_after_first_load/not_after_running/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time < start_time + 3 SECONDS || brain.state != BOT_STATE_WANDER || brain.current_goal)
		return BOT_GYM_PENDING
	if(phase)
		return BOT_GYM_PENDING
	phase = 1
	var/datum/bot_duty/tendril_raid/duty = bot_duty_of(/datum/bot_duty/tendril_raid)
	brain.ores_delivered = 50
	brain.next_run_for_it = world.time + 2 SECONDS //what fight_fauna() sets as it runs
	var/started = duty.try_start(brain)
	log_line("the tendril round just after a run: [started ? "started [brain.current_goal?.type]" : "nothing"]")
	if(started || brain.current_goal)
		fail_reason = "went for the tendril just after running from the fauna"
		return BOT_GYM_FAIL
	brain.next_run_for_it = world.time - 2 MINUTES
	started = duty.try_start(brain)
	log_line("the tendril round a couple of minutes on: [started ? "started [brain.current_goal?.type]" : "nothing"]")
	if(!started || !brain.current_goal)
		fail_reason = "a couple of minutes on it still didn't go for the tendril"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// A mask taken off to eat goes back on (goals/eat_and_drink.dm cover_mouth_again()) and a miner with none gets one (goals/mining.dm)
// ---------------------------------------------------------------------------------------------

/// Bot Shift batch fin1205c run8, Robin Castellanos: the explorer gas mask came off at the vending machine in the mining base for the cheesie
/// honkers, both hands full (the GPS and the snack) and the bag full, so it fell to the floor; nothing put it back on, the miner went out on
/// the rock and home with none, and dress_for_lavaland found no mask to put on four times and gave up (a 28 minute loop, 9 tries for 1 done).
/// A gas mask on, a GPS in one hand, no bag to put anything in, a burger on the table: the mask is on again once the burger's eaten.
/datum/bot_scenario/duty/meal/masked/hands_full
	name = "supply: a bot that took its mask off to eat with both hands full puts it back on after"
	desc = "As the hungry bot in a gas mask, but a GPS in one hand and no bag: the mask has nowhere to go but the floor when it comes off. Once the burger's eaten the mask is on its face again, not lying where it fell."

/datum/bot_scenario/duty/meal/masked/hands_full/post_spawn()
	..()
	qdel(bot.back)
	bot.put_in_hands(new /obj/item/gps(bot))

/datum/bot_scenario/duty/meal/masked/hands_full/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("giving up on /datum/bot_goal/have_meal"))
		fail_reason = "gave up on the meal"
		return BOT_GYM_FAIL
	if(!brain.meals_eaten || brain.state != BOT_STATE_WANDER || brain.current_goal)
		return BOT_GYM_PENDING
	if(!istype(bot.wear_mask, /obj/item/clothing/mask/gas/explorer))
		fail_reason = "ate with the mask off and never put it back on (mask [bot.wear_mask || "none"]; one lying in its tile: [locate(/obj/item/clothing/mask/gas/explorer) in get_turf(bot) ? "yes" : "no"])"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Had enough before the burger's done: the rest goes in its bag, and the mask comes back out a beat later, not in the same instant.
/// cover_mouth_again() took the mask up in the instant the leftovers or the cup were put away: 381 of the 383 instant_swaps in have_meal and
/// have_drink in a 12-shift batch (bm8a), most of the rise from 848 to 951.
/datum/bot_scenario/duty/meal/masked/leftovers
	name = "supply: a bot that's had enough puts the rest of its burger away, and its mask back on a beat after"
	desc = "As the hungry bot in a gas mask, with a burger too big to finish: after a bite or two it's had enough, the rest goes in the bag, and the mask goes back on. Putting the burger away and taking the mask up are two moves, a beat apart."
	forbidden_tells = list("tool_not_in_hand", "item_teleport", "equip_without_holding", "remote_pickup", "not_facing_target", "instant_swap")
	var/full_volume
	var/filled_up = FALSE

/datum/bot_scenario/duty/meal/masked/leftovers/setup()
	..()
	dish.reagents.add_reagent(/datum/reagent/consumable/nutriment, 20)
	full_volume = dish.reagents.total_volume

/datum/bot_scenario/duty/meal/masked/leftovers/check()
	// What's eaten takes minutes to count (goals/eat_and_drink.dm), so after the first bite the test fills it up: over BOT_NUTRITION_ENOUGH
	if(!filled_up && !QDELETED(dish) && bot.is_holding(dish) && dish.reagents.total_volume < full_volume)
		filled_up = TRUE
		bot.set_nutrition(450)
	. = ..()
	if(. != BOT_GYM_PASS)
		return
	if(QDELETED(dish))
		fail_reason = "ate the whole burger: nothing left over to put away"
		return BOT_GYM_FAIL
	if(!istype(bot.wear_mask, /obj/item/clothing/mask/gas/explorer))
		fail_reason = "put the rest of the burger away and never put the mask back on (mask [bot.wear_mask || "none"])"
		return BOT_GYM_FAIL

/// A miner with no mask anywhere on it (lost, not just taken off) fetches one from the emergency closet rather than give up on dressing.
/datum/bot_scenario/miner_mask_fetched
	name = "supply: a miner with no mask anywhere on it fetches one to dress for Lavaland"
	desc = "A Shaft Miner with a tank on its belt and no mask, an emergency closet with a breath mask in it across the room. dress_for_lavaland goes and gets the mask and puts it on, rather than give up for lack of one."
	job = "Shaft Miner"
	time_limit = 40 SECONDS
	max_goal_attempts = 1
	layout = list(
		"###########",
		"#B.......K#",
		"###########")

/datum/bot_scenario/miner_mask_fetched/setup()
	var/obj/structure/closet/emcloset/closet = place("K", new /obj/structure/closet/emcloset(first_marker("K")))
	for(var/atom/movable/stuff in closet)
		qdel(stuff)
	new /obj/item/clothing/mask/breath(closet)

/datum/bot_scenario/miner_mask_fetched/post_spawn()
	qdel(bot.wear_mask)
	for(var/obj/item/clothing/mask/M in bot.GetAllContents())
		qdel(M)
	bot.equip_to_slot_or_del(new /obj/item/tank/internals/emergency_oxygen/engi(bot), ITEM_SLOT_BELT)

/datum/bot_scenario/miner_mask_fetched/make_goal()
	return new /datum/bot_goal/dress_for_lavaland()

/datum/bot_scenario/miner_mask_fetched/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(istype(bot.wear_mask, /obj/item/clothing/mask) && brain.ready_for_lavaland())
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/miner_mask_fetched/on_timeout()
	fail_reason = "never got a mask on (mask [bot.wear_mask || "none"], goal [brain.current_goal?.type || "none"])"
	return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// A Ripley held up by somebody who won't move (goals/mech_pilot.dm mech_held_up_by())
// ---------------------------------------------------------------------------------------------

/// Bot Shift fin1205c run8, Robin Castellanos: the Ripley, sent for an ore box, drove into a one-wide hall with a Cargo drill's stand-in
/// standing in it, and pressed the pedal against them for 90 seconds (the walk watchdog), five times over: the walk gave up after three
/// stuck steps, the drive set off again at once, and the log said "blocked: Glenn Asker" every five seconds. A person in the way of a
/// Ripley is spoken to, and after a moment the pilot gets out and goes on foot, where a walk swaps places with them. Letters: Y the Ripley
/// (its own box taken out), q the ore box, s the stand-in.
/datum/bot_scenario/blockers/mech_box_far/held_up_by_somebody
	name = "supply: a Ripley held up by somebody who won't move gets its pilot out to go on foot"
	desc = "A miner in a Ripley sent for an ore box down a one-wide hall, with somebody stood in it who never moves. The pilot says so, and within half a minute climbs out; it isn't left pressing the pedal against them."
	time_limit = 60 SECONDS
	layout = list(
		"############",
		"#BY...s...q#",
		"############")
	var/mob/living/carbon/human/in_the_way
	var/said_so = FALSE

/datum/bot_scenario/blockers/mech_box_far/held_up_by_somebody/setup()
	..()
	in_the_way = new(first_marker("s"))
	in_the_way.real_name = "Glenn Asker"
	in_the_way.name = in_the_way.real_name

/datum/bot_scenario/blockers/mech_box_far/held_up_by_somebody/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!said_so)
		for(var/line in transcript)
			if(findtext(line, "MECH:") && findtext(line, "climbing out to go on foot"))
				said_so = TRUE
				break
	// Out of it after having been held up by them: a pass. Out of it for any other reason first isn't what's looked for.
	if(said_so && !brain.in_mech())
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/blockers/mech_box_far/held_up_by_somebody/on_timeout()
	fail_reason = "[brain.in_mech() ? "still in the Ripley" : "out of the Ripley"] at [get_dist(R, in_the_way)] tiles from the person in the way, never climbed out because of them"
	return BOT_GYM_FAIL

/datum/bot_scenario/blockers/mech_box_far/held_up_by_somebody/release_run()
	if(!QDELETED(in_the_way))
		qdel(in_the_way)
	. = ..()

// ---------------------------------------------------------------------------------------------
// A space trip that never got to its ruin rests before the next (goals/space_ruins.dm)
// ---------------------------------------------------------------------------------------------

/// Bot Shift batch fin1205c run7, Skyler Voss (and Avery Solano, Casey Nakamura, Reese Tanaka, Ollie Strand, Emery Haldane in the same
/// batch): suited up, out across the station's edge to the level of ruins, "no way across space" (that level is rock a jetpack can't dig
/// through), "couldn't get to the ruin - heading back", and on the spot the next ruin, suited up again: five trips in two minutes of the
/// shift's clock, each one crossing a ruin off and none having got anywhere. A trip that missed now puts the next off, longer for each
/// miss in a row. The gym asks the goal's end directly, as the trip's ending does.
/datum/bot_scenario/ruin_missed_rests
	name = "exploring: a trip that never got to its ruin puts the next one off, longer each time"
	desc = "Two trips in a row that missed their ruin. After the first the explore duty is held off for minutes, after the second for longer."
	job = "Assistant"
	time_limit = 20 SECONDS
	max_goal_attempts = 1
	layout = list(
		"################",
		"#B............R#",
		"################")
	var/phase = 0
	var/obj/effect/landmark/ruin/ruin
	var/obj/effect/landmark/ruin/ruin_two

/datum/bot_scenario/ruin_missed_rests/setup()
	ruin = new(first_marker("R"), null)
	place("R", ruin)
	ruin_two = new(first_marker("R"), null)

/datum/bot_scenario/ruin_missed_rests/post_spawn()
	brain.set_pursuit(BOT_PURSUIT_JOB, 10 MINUTES, "the gym")

/datum/bot_scenario/ruin_missed_rests/make_goal()
	return null

/datum/bot_scenario/ruin_missed_rests/release_run()
	GLOB.bot_ruins_explored -= ruin
	GLOB.bot_ruins_explored -= ruin_two
	qdel(ruin_two)
	return ..()

/datum/bot_scenario/ruin_missed_rests/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time < start_time + 3 SECONDS || brain.state == BOT_STATE_GOAL || brain.current_goal)
		return BOT_GYM_PENDING
	if(phase != 0)
		return BOT_GYM_PENDING
	phase = 1
	brain.explore_blocked_until = 0
	var/datum/bot_goal/explore_ruin/space/trip = new(ruin)
	trip.missed = TRUE
	trip.on_success(brain)
	var/first_rest = brain.explore_blocked_until - world.time
	log_line("the first trip that missed: the explore duty rests [round(first_rest / 10)] s")
	if(first_rest < 2 MINUTES)
		fail_reason = "a trip that never got to its ruin set the next one off at once (rest [round(first_rest / 10)] s)"
		return BOT_GYM_FAIL
	brain.explore_blocked_until = 0
	var/datum/bot_goal/explore_ruin/space/trip_two = new(ruin_two)
	trip_two.missed = TRUE
	trip_two.on_success(brain)
	var/second_rest = brain.explore_blocked_until - world.time
	log_line("the second in a row: the explore duty rests [round(second_rest / 10)] s")
	if(second_rest <= first_rest)
		fail_reason = "the second miss in a row rested no longer than the first ([round(second_rest / 10)] s against [round(first_rest / 10)] s)"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Reese Tanaka (Bot Shift night7 run9): a space trip given up out there, and the next one set off five seconds after it got aboard.
/datum/bot_scenario/ruin_missed_rests/given_up
	name = "exploring: a space trip given up puts the next one off, as a missed one does"
	desc = "A trip that got out and was given up, the bot back aboard: the explore duty is held off for minutes."

/datum/bot_scenario/ruin_missed_rests/given_up/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time < start_time + 3 SECONDS || brain.state == BOT_STATE_GOAL || brain.current_goal)
		return BOT_GYM_PENDING
	brain.explore_blocked_until = 0
	var/datum/bot_goal/explore_ruin/space/trip = new(ruin)
	trip.home_z = bot.z
	trip.on_give_up(brain)
	var/rest = brain.explore_blocked_until - world.time
	log_line("a trip given up: the explore duty rests [round(rest / 10)] s")
	if(rest < 2 MINUTES)
		fail_reason = "a trip given up set the next one off at once (rest [round(rest / 10)] s)"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// The same doctor, adrift with no way to EVA, gave the way home up three times in one tick and called for help. Letters: s space along
/// the wall (crossable without a jetpack), h where it set out from, behind a Captain's door; the floor beyond the space is open to it.
/datum/bot_scenario/space_home_locked
	name = "exploring: adrift with no way to where it set out from, it gets aboard on the way first"
	desc = "Out on space tiles along a wall, the way home through a door it can't open, open floor between. It gets aboard on that floor rather than giving the way back up."
	job = "Medical Doctor"
	time_limit = 20 SECONDS
	max_goal_attempts = 1
	layout = list(
		"############",
		"#Bss...D..h#",
		"############")
	var/datum/bot_goal/space_return/back

/datum/bot_scenario/space_home_locked/setup()
	for(var/turf/T in markers["s"])
		T.ChangeTurf(/turf/open/space/basic)
	for(var/obj/machinery/door/airlock/A in placed["D"])
		A.req_access = list(ACCESS_CAPTAIN)

/datum/bot_scenario/space_home_locked/post_spawn()
	..()
	var/turf/T = get_turf(bot)
	T.ChangeTurf(/turf/open/space/basic)
	// Suited, with a jetpack going, as it was out there
	for(var/obj/item/I in list(bot.wear_suit, bot.head, bot.back, bot.wear_mask))
		qdel(I)
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	bot.equip_to_slot_or_del(new /obj/item/clothing/suit/space/eva(bot), ITEM_SLOT_OCLOTHING)
	bot.equip_to_slot_or_del(new /obj/item/clothing/head/helmet/space/eva(bot), ITEM_SLOT_HEAD)
	var/obj/item/tank/jetpack/oxygen/J = new(bot)
	bot.equip_to_slot_or_del(J, ITEM_SLOT_BACK)
	J.turn_on(bot)

/datum/bot_scenario/space_home_locked/make_goal()
	back = new
	back.home_z = bot.z
	back.set_out_from = first_marker("h")
	return back

/datum/bot_scenario/space_home_locked/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("stuck out in space"))
		fail_reason = "called for help, adrift"
		return BOT_GYM_FAIL
	var/turf/T = get_turf(bot)
	if(!isspaceturf(T) && bot_transcript_said("goal /datum/bot_goal/space_return succeeded"))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Bot Shift n1213e run3, Ash Kowalski: back on the station's level, it flew the 288 tiles to EVA through space in a straight line and ran the
/// jetpack dry short of it. Letters: s space, h where it set out from, at the far end of the floor.
/datum/bot_scenario/space_home_aboard_first
	name = "exploring: back on the station's level far from EVA, it gets aboard on the way and walks the rest"
	desc = "Out in space, where it set out from 24 tiles off along a lane of space with the station's floor beside it. It gets aboard a few tiles in and walks, not flying the whole lane on the jetpack."
	job = "Botanist"
	time_limit = 40 SECONDS
	max_goal_attempts = 1
	layout = list(
		"##########################",
		"#Bssssssssssssssssssssssss#",
		"#sss...#...#...#...#......#",
		"#sss.#...#...#...#...#....#",
		"#sss.#...#...#...#...#...h#",
		"##########################")
	var/list/space_flown = list()
	var/obj/item/tank/jetpack/oxygen/pack
	var/fuel_at_start

/datum/bot_scenario/space_home_aboard_first/setup()
	for(var/turf/T in markers["s"])
		T.ChangeTurf(/turf/open/space/basic)

/datum/bot_scenario/space_home_aboard_first/post_spawn()
	..()
	var/turf/T = get_turf(bot)
	T.ChangeTurf(/turf/open/space/basic)
	for(var/obj/item/I in list(bot.wear_suit, bot.head, bot.back, bot.wear_mask))
		qdel(I)
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	bot.equip_to_slot_or_del(new /obj/item/clothing/suit/space/eva(bot), ITEM_SLOT_OCLOTHING)
	bot.equip_to_slot_or_del(new /obj/item/clothing/head/helmet/space/eva(bot), ITEM_SLOT_HEAD)
	pack = new(bot)
	bot.equip_to_slot_or_del(pack, ITEM_SLOT_BACK)
	pack.turn_on(bot)
	fuel_at_start = pack.air_contents.total_moles()

/datum/bot_scenario/space_home_aboard_first/make_goal()
	var/datum/bot_goal/space_return/back = new
	back.home_z = bot.z
	back.set_out_from = first_marker("h")
	return back

/datum/bot_scenario/space_home_aboard_first/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/turf/T = get_turf(bot)
	if(isspaceturf(T))
		space_flown[T] = TRUE
	if(!isspaceturf(T) && bot_transcript_said("goal /datum/bot_goal/space_return succeeded"))
		var/used = round(fuel_at_start - pack.air_contents.total_moles(), 0.01)
		log_line("used [used] mol of the jetpack's gas, over [length(space_flown)] tiles of space")
		if(used > 0.15) //the lane all the way on the jetpack is 0.3, a few tiles out to the floor 0.1
			fail_reason = "used [used] mol of the jetpack's gas with floor beside it"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// A miner raids a tendril it has seen, not one it can't know is there (goals/necropolis.dm tendril_to_raid())
// ---------------------------------------------------------------------------------------------

/// Bot Shift batch fin1205c: miners crossing Lavaland set off for tendrils 16, 33 and 22 tiles away (run3 and run5 Bailey Rourke, run12 Casey
/// Nakamura): the duty knew every tendril on the level within 35 tiles. A wall between the two here, as the rock is. In its own room the tendril
/// is raided; once seen, it is still known from the other side of the wall.
/datum/bot_scenario/tendril_unseen
	name = "supply: a miner doesn't go for a tendril it has never seen, and does for one it has"
	desc = "A bold Shaft Miner with an accelerator and its first load handed in, a tendril in the next room behind a wall: the tendril duty starts nothing. Taken to where it can see the tendril and back, it goes for it."
	job = "Shaft Miner"
	time_limit = 20 SECONDS
	max_goal_attempts = 1
	layout = list(
		"###############",
		"#B....#.......#",
		"#.....#....z.s#",
		"###############")
	var/phase = 0
	var/obj/structure/spawner/lavaland/tendril

/datum/bot_scenario/tendril_unseen/setup()
	tendril = place("z", new /obj/structure/spawner/lavaland/goliath(first_marker("z")))
	// Nothing comes out of it. Its goliath was shot as the miner stood by the tendril to see it (mind_fauna()), and when the goliath got to
	// it inside that second the miner was hurt and fighting and, rightly, took no tendril on: 7 of 21 runs failed on the fight, not the memory
	var/datum/component/spawner/spawning = tendril.GetComponent(/datum/component/spawner)
	if(spawning)
		spawning.max_mobs = 0

/datum/bot_scenario/tendril_unseen/post_spawn()
	bot.put_in_hands(new /obj/item/gun/energy/kinetic_accelerator(bot))
	brain.nerve = 0.8
	brain.ores_delivered = 50
	brain.set_pursuit(BOT_PURSUIT_JOB, 10 MINUTES, "the gym")

/datum/bot_scenario/tendril_unseen/make_goal()
	return null

/datum/bot_scenario/tendril_unseen/release_run()
	qdel(tendril)
	return ..()

/datum/bot_scenario/tendril_unseen/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time < start_time + 3 SECONDS || brain.state != BOT_STATE_WANDER || brain.current_goal)
		return BOT_GYM_PENDING
	var/datum/bot_duty/tendril_raid/duty = bot_duty_of(/datum/bot_duty/tendril_raid)
	if(phase == 0)
		phase = 1
		if(bot.z != tendril.z || (tendril in view(9, bot)))
			fail_reason = "the scenario's own setup: the miner can see the tendril from where it stands"
			return BOT_GYM_FAIL
		var/started = duty.try_start(brain)
		log_line("the tendril round with the tendril behind a wall: [started ? "started [brain.current_goal?.type]" : "nothing"]")
		if(started || brain.current_goal)
			fail_reason = "set off for a tendril it had never seen, behind the wall"
			return BOT_GYM_FAIL
		bot.forceMove(first_marker("s"))
		return BOT_GYM_PENDING
	if(phase == 1)
		phase = 2
		if(hascall(brain, "note_tendrils"))
			call(brain, "note_tendrils")(TRUE) //it looks about, as the brain does every few seconds
		bot.forceMove(first_marker("B"))
		return BOT_GYM_PENDING
	if(phase == 2)
		phase = 3
		var/started = duty.try_start(brain)
		log_line("back behind the wall after seeing it: [started ? "started [brain.current_goal?.type]" : "nothing"]")
		if(!started || !brain.current_goal)
			fail_reason = "didn't go for a tendril it had seen (the scenario's own setup, or the memory)"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// A miner shut off from the shuttle isn't dressed for the ride again and again (goals/mining.dm)
// ---------------------------------------------------------------------------------------------

/// Bot Shift batch fin1205b run4, Reese Tanaka: new to Shaft Miner and with no way to the shuttle's console for a few minutes, she was dressed
/// for the mine 39 times: the oxygen tank out of the bag into a hand, "put the oxygen tank away" when she wandered, out again at the next look.
/// On the station map (MAP=hippiestation tools/bot_gym/run_bot_gym.sh "isn't dressed for a ride" 1): the mining dock and its shuttle.
/datum/bot_scenario/miner_cut_off_not_dressed
	name = "supply: a miner who has found no way to the mining shuttle isn't dressed for a ride it can't take"
	desc = "A Shaft Miner at the mining dock with its tank in its bag, and the way to the shuttle's console found shut a moment ago. The mining round's look leaves it be. Once the way is open, the next look dresses it."
	job = "Shaft Miner"
	time_limit = 20 SECONDS
	station_wide = TRUE
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/phase = 0
	var/not_applicable = FALSE
	var/setup_problem

/datum/bot_scenario/miner_cut_off_not_dressed/make_goal()
	return null

/datum/bot_scenario/miner_cut_off_not_dressed/post_spawn()
	var/area/dock_area = GLOB.areas_by_type[/area/quartermaster/miningdock]
	if(!dock_area || !SSshuttle.getDock("mining_home") || !bot_mining_shuttle())
		not_applicable = TRUE
		return
	var/turf/open/start
	for(var/turf/open/floor/T in dock_area)
		if(!is_blocked_turf(T, TRUE) && !(locate(/obj/docking_port) in T))
			start = T
			break
	if(!start)
		setup_problem = "setup: no floor in the mining dock"
		return
	bot.forceMove(start)
	brain.bot_traitor = TRUE //only so that it isn't taken for the mech miner (is_mech_miner())
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/gas/explorer(bot), ITEM_SLOT_MASK)
	var/obj/item/storage/backpack/explorer/pack = new(bot)
	bot.equip_to_slot_or_del(pack, ITEM_SLOT_BACK)
	if(bot.back)
		new /obj/item/tank/internals/emergency_oxygen(bot.back) //in the bag: not on it
	bot.put_in_hands(new /obj/item/pickaxe(bot))
	bot.put_in_hands(new /obj/item/gun/energy/kinetic_accelerator(bot))
	bot.equip_to_slot_or_del(new /obj/item/t_scanner/adv_mining_scanner(bot), ITEM_SLOT_LPOCKET)
	bot.equip_to_slot_or_del(new /obj/item/survivalcapsule(bot), ITEM_SLOT_RPOCKET)
	brain.ores_delivered = 50
	var/atom/console = bot_mining_shuttle_at("mining_home") ? bot_mining_shuttle_console() : bot_mining_dock_console(bot.z)
	var/key = console ? brain.no_way_key(console) : null
	if(!key)
		setup_problem = "setup: no console to have found no way to"
		return
	LAZYSET(brain.no_way_into, key, world.time + 10 MINUTES)

/datum/bot_scenario/miner_cut_off_not_dressed/proc/dressed_lines()
	. = 0
	for(var/line in transcript)
		if(findtext(line, "for /datum/bot_goal/dress_for_lavaland"))
			.++

/datum/bot_scenario/miner_cut_off_not_dressed/check()
	if(not_applicable)
		log_line("not applicable: this map has no mining dock")
		return BOT_GYM_PASS
	if(setup_problem)
		fail_reason = setup_problem
		return BOT_GYM_FAIL
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time < start_time + 3 SECONDS)
		return BOT_GYM_PENDING
	var/datum/bot_duty/mining/duty = bot_duty_of(/datum/bot_duty/mining)
	if(phase == 0)
		if(brain.state == BOT_STATE_GOAL || brain.current_goal)
			if(istype(brain.current_goal, /datum/bot_goal/dress_for_lavaland))
				fail_reason = "dressed for a ride it had just found no way to"
				return BOT_GYM_FAIL
			return BOT_GYM_PENDING
		if(brain.ready_for_lavaland())
			fail_reason = "setup: dressed for the mine already (nothing tested)"
			return BOT_GYM_FAIL
		phase = 1
		var/started = duty.try_start(brain)
		log_line("no way to the console: the mining round's look returned [started], goal [brain.current_goal?.type || "none"]")
		if(dressed_lines() || istype(brain.current_goal, /datum/bot_goal/dress_for_lavaland))
			fail_reason = "dressed for a ride it had just found no way to"
			return BOT_GYM_FAIL
		brain.no_way_into = null //the way is open again
		return BOT_GYM_PENDING
	if(phase == 1)
		if(brain.state == BOT_STATE_GOAL || brain.current_goal)
			if(istype(brain.current_goal, /datum/bot_goal/dress_for_lavaland))
				return BOT_GYM_PASS
			return BOT_GYM_PENDING
		var/started = duty.try_start(brain)
		log_line("the way open: the mining round's look returned [started], goal [brain.current_goal?.type || "none"]")
		if(dressed_lines() || istype(brain.current_goal, /datum/bot_goal/dress_for_lavaland))
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/miner_cut_off_not_dressed/on_timeout()
	fail_reason = phase < 1 ? "never got to the look" : "not dressed for the ride once the way was open (nothing tested)"
	return BOT_GYM_FAIL
