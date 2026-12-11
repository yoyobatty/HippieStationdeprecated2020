// Bot gym scenarios from the 2026-12-05 bot round (bm8), area core and movement: the brain, duties, idling, departments, movement, doors, items in hand, hazards, air and self-care.
//
// Each scenario here proves one behaviour fix of the round: it fails on the code before the fix and passes after
// (tools/bot_gym/ab_gym.sh). Anything only the fix adds is reached by name (text2path(), GLOB.vars[], call()) so the "before" build compiles.

// ---------------------------------------------------------------------------------------------
// Air it can see and has no way to
// ---------------------------------------------------------------------------------------------

/// Bot Shift fin1205c run12, Jamie Novak (Security Officer): shut in a cold, thin-aired pocket, it set off for the same floor tile behind a
/// window 88 times in 33 minutes, each trip given up at the first step ("no path"), the nearest by the tape measure every time. Here an
/// airless room, a single tile of air behind a window two steps off, and a room with air at the far end through an airlock.
/datum/bot_scenario/bm8core

/datum/bot_scenario/bm8core/air_behind_window
	name = "core: air it has no way to is let be, and it goes for the air it can reach"
	desc = "Stood in an airless room, with a tile of air just through a window and a room with air eight tiles off through a door. The first trip for the air through the window is given up at once; the second is for the room through the door, not the same tile again."
	time_limit = 60 SECONDS
	layout = list(
		"#################",
		"#####vvvvvvv#...#",
		"###.WBvvvvvvD...#",
		"#####vvvvvvv#...#",
		"#################")
	var/turf/behind_window

/datum/bot_scenario/bm8core/air_behind_window/setup()
	behind_window = locate(first_marker("B").x - 2, first_marker("B").y, first_marker("B").z)
	var/turf/open/start = first_marker("B")
	if(istype(start) && start.air)
		start.air.parse_gas_string("TEMP=2.7") //the start tile's air was a breath of the room's: none at all, like the rest of it

/datum/bot_scenario/bm8core/air_behind_window/make_goal()
	return new /datum/bot_goal/seek_air

/datum/bot_scenario/bm8core/air_behind_window/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/at_window = 0
	for(var/line in transcript)
		if(findtext(line, "giving up on /datum/bot_goal/seek_air (target: ") && findtext(line, "@ ([behind_window.x],[behind_window.y],"))
			at_window++
	if(at_window >= 2)
		fail_reason = "set off for the air behind the window again after giving it up, [at_window] times"
		return BOT_GYM_FAIL
	var/turf/open/here = get_turf(bot)
	if(istype(here) && here.x > first_marker("D").x && brain.turf_air_is_breathable(here))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// No ID on it, and no way in
// ---------------------------------------------------------------------------------------------

/// Bot Shift fin1205c run1, Devon Whitfield (Scientist): his ID lost at the HoP's desk, he set off for the Robotics, Core and Experimentor R&D
/// consoles in turn, 13 times in ten minutes, each given up at the first step; every room he had no way into was let be on its own. With
/// no card on it, an errand that found no way in is let be for the whole kind (note_cardless_no_way(), bot_movement.dm) until it holds a
/// card again. Here two rolling pins on two tiles behind a door its card wouldn't open, and an errand for each.
/datum/bot_scenario/bm8core/cardless_no_way_in
	name = "core: with no ID on it, an errand that found no way in isn't tried again for the next thing behind the door"
	desc = "A cook who had a card and has lost it, sent for a rolling pin behind a door that wants more than it's got: no way in. Sent for the other pin, two tiles on, it isn't set off for (no ID on it); once it holds a card again it is."
	job = "Cook"
	time_limit = 40 SECONDS
	max_goal_attempts = 2
	layout = list(
		"#########",
		"#B..D.ij#",
		"#########")
	var/list/pins = list()
	var/phase = 0
	var/phase_at = 0

/datum/bot_scenario/bm8core/cardless_no_way_in/setup()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_CAPTAIN)
	pins += place("i", new /obj/item/kitchen/rollingpin(first_marker("i")))
	pins += place("j", new /obj/item/kitchen/rollingpin(first_marker("j")))

/datum/bot_scenario/bm8core/cardless_no_way_in/post_spawn()
	// It has had a card, and lost it: the brain saw one on it (route_card()), and then there was none
	var/obj/item/card/id/card = new(bot)
	brain.being_issued_kit = TRUE
	bot.equip_to_slot_or_del(card, ITEM_SLOT_ID)
	brain.being_issued_kit = FALSE
	brain.route_card()
	qdel(card)

/datum/bot_scenario/bm8core/cardless_no_way_in/make_goal()
	return goal_attempts <= length(pins) ? new /datum/bot_goal/take_item/exact(pins[goal_attempts]) : null

/datum/bot_scenario/bm8core/cardless_no_way_in/proc/give_ups()
	. = 0
	for(var/line in transcript)
		if(findtext(line, "giving up on /datum/bot_goal/take_item"))
			.++

/datum/bot_scenario/bm8core/cardless_no_way_in/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	switch(phase)
		if(0)
			if(give_ups() >= 2)
				fail_reason = "set off for the second pin behind the same door with no ID on it"
				return BOT_GYM_FAIL
			if(give_ups() == 1 && goal_attempts >= 2)
				phase = 1
				phase_at = world.time
			return BOT_GYM_PENDING
		if(1)
			if(give_ups() >= 2)
				fail_reason = "set off for the second pin behind the same door with no ID on it"
				return BOT_GYM_FAIL
			if(world.time < phase_at + 4 SECONDS)
				return BOT_GYM_PENDING
			// A card on it again: the second pin's errand is its own to try now
			var/obj/item/card/id/card = new(bot)
			brain.being_issued_kit = TRUE
			bot.equip_to_slot_or_del(card, ITEM_SLOT_ID)
			brain.being_issued_kit = FALSE
			phase = 2
			INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, assign_goal), new /datum/bot_goal/take_item/exact(pins[2]))
			return BOT_GYM_PENDING
	if(give_ups() >= 2)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/bm8core/cardless_no_way_in/on_timeout()
	fail_reason = phase == 2 ? "with a card on it again it still wouldn't set off for the second pin" : "never gave up the first errand (nothing tested)"
	return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// A lifer dressed in orange
// ---------------------------------------------------------------------------------------------

/// Bot Shift fin1205b and fin1205c: 8 of the "looked robotic: equip_without_holding" flags in the two batches were on prisoners taken to the
/// Prison Wing. strip_prisoner's last click put the orange jumpsuit and shoes on them straight from the locker (equip_to_slot_or_del), which no
/// player can do; the brig's own process (dress_in_orange()) picks each piece up and puts it on them by the strip menu. A brain on the
/// prisoner is how the tell is seen, as it is on a station's.
/datum/bot_goal/brig_prisoner/bm8_lifer
	var/turf/gym_deep_turf
	var/obj/structure/closet/secure_closet/brig/gym_locker

/datum/bot_goal/brig_prisoner/bm8_lifer/resolve_target(datum/bot_brain/bot)
	for_life = TRUE
	deep_turf = gym_deep_turf
	prison_locker = gym_locker
	target = prisoner

/datum/bot_scenario/bm8core/lifer_dressed
	name = "core: a lifer is dressed in orange a piece at a time from the strip menu, not from the locker straight on"
	desc = "An officer with a cuffed lifer at the prison locker. It strips them, then picks up the orange jumpsuit and the shoes and puts each on them, as the brig's own process does; the prisoner never has clothes put on them out of the locker or off the floor."
	job = "Security Officer"
	time_limit = 90 SECONDS
	max_goal_attempts = 1
	layout = list(
		"############",
		"#B.C...K..G#",
		"############")
	var/mob/living/carbon/human/prisoner
	var/datum/bot_brain/prisoner_brain
	var/obj/structure/closet/secure_closet/brig/locker

/datum/bot_scenario/bm8core/lifer_dressed/setup()
	locker = place("K", new /obj/structure/closet/secure_closet/brig(first_marker("K")))
	locker.locked = FALSE
	locker.update_icon()

/datum/bot_scenario/bm8core/lifer_dressed/post_spawn()
	give_job_id(list(ACCESS_SECURITY, ACCESS_BRIG))
	prisoner = stand_in(first_marker("C"), "Pat Lifer")
	prisoner.handcuffed = new /obj/item/restraints/handcuffs(prisoner)
	prisoner.update_handcuffed()
	prisoner_brain = new(prisoner)
	prisoner_brain.gym_run = src
	prisoner_brain.gym_scripted = TRUE

/datum/bot_scenario/bm8core/lifer_dressed/make_goal()
	var/datum/bot_goal/brig_prisoner/bm8_lifer/G = new
	G.prisoner = prisoner
	G.gym_deep_turf = first_marker("G")
	G.gym_locker = locker
	return G

/datum/bot_scenario/bm8core/lifer_dressed/check()
	if(bot_lost() || QDELETED(prisoner))
		return BOT_GYM_FAIL
	if(LAZYACCESS(prisoner_brain.telemetry_flags, "equip_without_holding"))
		fail_reason = "the prisoner had clothes put on them from the locker or the floor, not from the officer's hands"
		return BOT_GYM_FAIL
	if(istype(prisoner.w_uniform, /obj/item/clothing/under/rank/prisoner) && istype(prisoner.shoes, /obj/item/clothing/shoes/sneakers/orange))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/bm8core/lifer_dressed/on_timeout()
	fail_reason = "the lifer was never put in orange (in [prisoner?.w_uniform || "no jumpsuit"], [prisoner?.shoes || "no shoes"])"
	return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// No hand that works
// ---------------------------------------------------------------------------------------------

/// Bot Shift fin1205c run7, Cam Oyelaran (Scientist): one arm lost to the experimentor's fireball and the other hurt past use, he went for a
/// boiled egg, a scanning module, the R&D consoles and a vending machine in turn, and gave up on every one at "no hand that works": 14 give-ups
/// in ten minutes. Here both arms gone and a rolling pin on the floor two steps off.
/datum/bot_scenario/bm8core/no_hands
	name = "core: with no hand that works it isn't set off for something it would have to pick up"
	desc = "Both arms gone, and an errand for a rolling pin lying two steps away. The errand is turned down at once (no hand that works), not walked to and given up at the pick-up."
	time_limit = 12 SECONDS
	max_goal_attempts = 2
	layout = list(
		"#######",
		"#B..i.#",
		"#######")
	var/obj/item/kitchen/rollingpin/pin

/datum/bot_scenario/bm8core/no_hands/setup()
	pin = place("i", new /obj/item/kitchen/rollingpin(first_marker("i")))

/datum/bot_scenario/bm8core/no_hands/post_spawn()
	for(var/zone in list(BODY_ZONE_L_ARM, BODY_ZONE_R_ARM))
		var/obj/item/bodypart/arm = bot.get_bodypart(zone)
		arm?.dismember()

/datum/bot_scenario/bm8core/no_hands/make_goal()
	return new /datum/bot_goal/take_item/exact(pin)

/datum/bot_scenario/bm8core/no_hands/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("giving up on /datum/bot_goal/take_item"))
		fail_reason = "set off for the rolling pin with no hand to take it in, and gave it up"
		return BOT_GYM_FAIL
	if(bot.has_active_hand() || brain.other_hand_works())
		fail_reason = "setup: it still has a hand (nothing tested)"
		return BOT_GYM_FAIL
	return world.time > start_time + 6 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// A canister it can't get to, tried again and again
// ---------------------------------------------------------------------------------------------

/// Bot Shift fin1205c run4, Wren Gallagher (Shaft Miner), shut in the Lavaland Labor Camp: the nearest canister was on the far side of the rock,
/// "no path" every time, and tried again every two or three minutes until the tank ran dry (three of the six refill_internals give-ups were that
/// one canister). Here an airless room, a canister behind a window in a room with air, and its rest run out between two trips: the second
/// failure is let be for longer than the first.
/// The room is over BOT_SHUT_IN_TILES. In a smaller one it knows it's shut in away from the canister and never makes the trip at all
/// (cut_off_from() in find_oxygen_canister()).
/datum/bot_scenario/bm8core/canister_across_the_window
	name = "core: a canister it has no way to is let be longer each time it fails"
	desc = "Stood in a room with no air, with the only canister behind a window. The trip for it fails and the canister is let be for a couple of minutes; the rest runs out and the trip fails again, and this time it's let be for longer."
	job = "Shaft Miner"
	time_limit = 30 SECONDS
	max_goal_attempts = 1
	layout = list(
		"##################",
		"#Bvvvvvvvvvvvv#..#",
		"#vvvvvvvvvvvvvW.O#",
		"#vvvvvvvvvvvvv#..#",
		"#vvvvvvvvvvvvv#..#",
		"#vvvvvvvvvvvvv#..#",
		"##################")
	var/obj/machinery/portable_atmospherics/canister/oxygen/canister
	var/phase = 0
	var/first_rest = 0

/datum/bot_scenario/bm8core/canister_across_the_window/setup()
	canister = new(first_marker("O"))
	canister.air_contents.moles[/datum/gas/oxygen] = 4000 * canister.air_contents.volume / (R_IDEAL_GAS_EQUATION * canister.air_contents.temperature)
	placed["O"] = list(canister)
	var/turf/open/start = first_marker("B")
	if(istype(start) && start.air)
		start.air.parse_gas_string("TEMP=2.7") //no air at all, like the rest of the room

/datum/bot_scenario/bm8core/canister_across_the_window/make_goal()
	return new /datum/bot_goal/refill_internals

/datum/bot_scenario/bm8core/canister_across_the_window/proc/give_ups()
	. = 0
	for(var/line in transcript)
		if(findtext(line, "giving up on /datum/bot_goal/refill_internals"))
			.++

/datum/bot_scenario/bm8core/canister_across_the_window/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	switch(phase)
		if(0)
			if(give_ups() < 1)
				return BOT_GYM_PENDING
			first_rest = LAZYACCESS(brain.failed_refill_canisters, canister) - world.time
			if(first_rest <= 0)
				fail_reason = "the canister it couldn't get to wasn't let be at all (nothing tested)"
				return BOT_GYM_FAIL
			brain.failed_refill_canisters[canister] = world.time //its couple of minutes run out
			brain.region_floods = null //and so has the search that found no way
			brain.no_refill_canister_until = 0
			brain.next_air_trip_time = world.time + 1 MINUTES //not off to air in the meantime
			phase = 1
			INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, assign_goal), new /datum/bot_goal/refill_internals)
			return BOT_GYM_PENDING
	if(give_ups() < 2)
		return BOT_GYM_PENDING
	var/rest = LAZYACCESS(brain.failed_refill_canisters, canister) - world.time
	if(rest <= 3 MINUTES)
		fail_reason = "let be for [round(rest / 10)] s after the second failure, no longer than the first ([round(first_rest / 10)] s)"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// Two tanks running down side by side
// ---------------------------------------------------------------------------------------------

/// Bot Shift fin1205c run4, Wren Gallagher: with two emergency tanks, one worn and one in its bag, nearly the same pressure, it put one on in place
/// of the other every few seconds as the one it breathed from ran below the other: "put the emergency oxygen tank on in place of the emergency
/// oxygen tank", twelve times in two minutes of the log. A tank is put on in place of another only for a good deal more in it.
/datum/bot_scenario/bm8core/tanks_not_swapped_for_nothing
	name = "core: it doesn't put on a tank in place of the one it wears for a few kPa more in it"
	desc = "The tank on its belt at 600 kPa and another in its bag at 640. It keeps the one it's wearing."
	job = "Shaft Miner"
	time_limit = 8 SECONDS
	max_goal_attempts = 1
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/obj/item/tank/internals/worn
	var/obj/item/tank/internals/spare

/datum/bot_scenario/bm8core/tanks_not_swapped_for_nothing/post_spawn()
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	worn = new /obj/item/tank/internals/emergency_oxygen(bot)
	bot.equip_to_slot_or_del(worn, ITEM_SLOT_BELT)
	var/full = worn.air_contents.return_pressure()
	spare = new /obj/item/tank/internals/emergency_oxygen(bot)
	var/obj/item/storage/backpack/pack = bot.back
	if(!istype(pack) || !SEND_SIGNAL(pack, COMSIG_TRY_STORAGE_INSERT, spare, bot, TRUE))
		spare.forceMove(bot) //in the bag if there's room, else about it
	worn.air_contents.moles[/datum/gas/oxygen] *= 600 / full
	spare.air_contents.moles[/datum/gas/oxygen] *= 640 / full

/datum/bot_scenario/bm8core/tanks_not_swapped_for_nothing/make_goal()
	return null

/datum/bot_scenario/bm8core/tanks_not_swapped_for_nothing/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	brain.swap_to_fresh_tank()
	if(bot.belt != worn)
		fail_reason = "put [bot.belt || "nothing"] on in place of the tank it was wearing, for 40 kPa more"
		return BOT_GYM_FAIL
	return world.time > start_time + 3 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/// Bot Shift night3 run12: three crew fetched a fresh emergency tank with their belt and pockets full. To make room, each took what was in
/// its suit storage out for a tank the suit won't hold (a botanist's apron, a chef's), and put it straight back on from the floor: nine
/// "equip_without_holding" tells in the shift (Perry Nakata's plant analyzer, Max Adeyemi's pill, Emery Haldane's knife).
/datum/bot_scenario/bm8core/tank_not_into_apron
	name = "core: a fresh tank with nowhere to wear it doesn't shuffle what's in the apron"
	desc = "A botanist in its apron with the plant analyzer in the apron's storage, belt and pockets full, no bag, the tank in one hand and a cultivator in the other. The apron won't take the tank, and the analyzer stays put."
	job = "Botanist"
	time_limit = 6 SECONDS
	max_goal_attempts = 1
	kit_hands = list(/obj/item/tank/internals/emergency_oxygen, /obj/item/cultivator)
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/obj/item/plant_analyzer/analyzer
	var/swapped = FALSE

/datum/bot_scenario/bm8core/tank_not_into_apron/post_spawn()
	for(var/obj/item/tank/internals/other in bot.GetAllContents())
		if(!bot.is_holding(other))
			qdel(other)
	for(var/obj/item/I in list(bot.back, bot.belt, bot.l_store, bot.r_store, bot.s_store, bot.wear_suit))
		qdel(I)
	bot.equip_to_slot_or_del(new /obj/item/clothing/suit/apron(bot), ITEM_SLOT_OCLOTHING)
	analyzer = new(bot)
	bot.equip_to_slot_or_del(analyzer, ITEM_SLOT_SUITSTORE)
	bot.equip_to_slot_or_del(new /obj/item/storage/belt/utility(bot), ITEM_SLOT_BELT)
	bot.equip_to_slot_or_del(new /obj/item/pen(bot), ITEM_SLOT_LPOCKET)
	bot.equip_to_slot_or_del(new /obj/item/pen(bot), ITEM_SLOT_RPOCKET)
	if(!bot.get_item_by_slot(ITEM_SLOT_MASK))
		bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)

/datum/bot_scenario/bm8core/tank_not_into_apron/make_goal()
	return null

/datum/bot_scenario/bm8core/tank_not_into_apron/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!swapped)
		swapped = TRUE
		brain.swap_to_fresh_tank()
	if(bot.s_store != analyzer)
		fail_reason = "the plant analyzer's out of the apron ([analyzer ? bot_item_where(bot, analyzer) : "gone"])"
		return BOT_GYM_FAIL
	if(LAZYACCESS(brain.telemetry_flags, "equip_without_holding"))
		fail_reason = "put something on straight off the floor"
		return BOT_GYM_FAIL
	return world.time > start_time + 2 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Going round somebody, with water on the one side there's room
// ---------------------------------------------------------------------------------------------

/// Bot Shift fin1205b and fin1205c: twelve crew fell into the Fitness pool in 24 shifts, and three of them drowned there (Jude Marlowe, Max
/// Adeyemi, Blake Ferreira). Each time it was walking the poolside, with somebody stood on the dry tile ahead: "obstruction check: ... blocks the
/// floor - clearing", then "coughs!". The step round them (go_round() in bot_items.dm) took any free tile beside the one on the way, and the pool
/// water was one: a fall, six seconds on its back in it, and drowning (pool_main.dm Entered()). Nobody goes round somebody into the water.
/datum/bot_scenario/bm8core/round_not_into_water
	name = "core: stopped by somebody stood still on the poolside, it doesn't step round them into the water"
	desc = "A hall one wide with somebody stood in it (nobody to move, nobody to swap with), and the only tile beside theirs, between the bot and the way on, is pool water. It doesn't go in."
	time_limit = 12 SECONDS
	max_goal_attempts = 1
	layout = list(
		"###########",
		"###########",
		"#B...P...G#",
		"#....qqq..#",
		"###########")
	var/mob/living/carbon/human/who
	var/fell = FALSE

/datum/bot_scenario/bm8core/round_not_into_water/setup()
	for(var/turf/T as anything in markers["q"])
		T.ChangeTurf(/turf/open/pool)
	who = stand_in(first_marker("P"), "Poolside Stander")
	who.a_intent = INTENT_HARM //on help, walking into them swaps places (living/MobBump())
	ADD_TRAIT(who, TRAIT_PUSHIMMUNE, "bot_gym") //and Hippie lets a walk push anybody along

/datum/bot_scenario/bm8core/round_not_into_water/post_spawn()
	RegisterSignal(bot, COMSIG_MOVABLE_MOVED, PROC_REF(bot_moved))

/datum/bot_scenario/bm8core/round_not_into_water/make_goal()
	return null //driven from check()

/datum/bot_scenario/bm8core/round_not_into_water/proc/bot_moved(atom/movable/mover, atom/old_loc)
	SIGNAL_HANDLER
	if(istype(bot.loc, /turf/open/pool))
		fell = TRUE

/datum/bot_scenario/bm8core/round_not_into_water/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(fell)
		fail_reason = "stepped round the stander into the pool water"
		return BOT_GYM_FAIL
	if(QDELETED(who) || get_turf(who) != first_marker("P"))
		fail_reason = "the stander was moved or deleted"
		return BOT_GYM_FAIL
	if(world.time - start_time > 8 SECONDS)
		return BOT_GYM_PASS
	if(!brain.pursuing_kind)
		INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, pursue), first_marker("G"), "wander")
	return BOT_GYM_PENDING

/datum/bot_scenario/bm8core/round_not_into_water/release_run()
	if(bot)
		UnregisterSignal(bot, COMSIG_MOVABLE_MOVED)
	if(!QDELETED(who))
		qdel(who)
	return ..()

// ---------------------------------------------------------------------------------------------
// An oxygen canister with the toxins loop's plasma in it
// ---------------------------------------------------------------------------------------------

/// Bot Shift fin1205b run10, Kit Brannigan: an Atmospheric Technician filled his emergency tank from the "o2 canister" in the Toxins Mixing Lab,
/// put it back on, opened the valve and was dead eighteen seconds on of toxin and suffocation (35 and 158) with the tank still at 456 kPa. A
/// canister wrenched onto a connector port shares its air with the pipes it is on (datum_pipeline.dm), and that one had just been the scientists'
/// oxygen feed for the plasma burn: a type of oxygen canister by its label, plasma by its contents. Only a canister of plain oxygen is one to fill from.
/datum/bot_scenario/refill_internals/bm8_tainted_canister
	name = "core: it doesn't fill its tank from an oxygen canister that has plasma in it"
	desc = "An engineer's tank is down to 30% and the only canister near is an oxygen one with as much plasma as oxygen in it. The tank stays out of it."
	time_limit = 25 SECONDS
	job = "Atmospheric Technician"

/datum/bot_scenario/refill_internals/bm8_tainted_canister/setup()
	..()
	canister.air_contents.moles[/datum/gas/plasma] = canister.air_contents.moles[/datum/gas/oxygen]

/datum/bot_scenario/refill_internals/bm8_tainted_canister/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(tank.loc == canister || canister.holding == tank)
		fail_reason = "put its tank into a canister half full of plasma"
		return BOT_GYM_FAIL
	if(tank.air_contents.moles[/datum/gas/plasma] > 0.01)
		fail_reason = "its tank has plasma in it"
		return BOT_GYM_FAIL
	return world.time > start_time + 15 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/refill_internals/bm8_tainted_canister/on_timeout()
	return BOT_GYM_PASS

/// Bot Shift night8 run6, Pat Holloway: the same port, and this time the canister was mostly oxygen. The scientist ran plasma through it and
/// then put the oxygen canister on, so a few percent of plasma came along. That passed for oxygen, and Pat died on the tank filled from it.
/datum/bot_scenario/refill_internals/bm8_tainted_canister/trace
	name = "core: it doesn't fill its tank from an oxygen canister with a little plasma in it"
	desc = "An engineer's tank is down to 30% and the only canister near is an oxygen one with 5% plasma in it. The tank stays out of it."

/datum/bot_scenario/refill_internals/bm8_tainted_canister/trace/setup()
	..()
	canister.air_contents.moles[/datum/gas/plasma] = canister.air_contents.moles[/datum/gas/oxygen] * 0.05

// ---------------------------------------------------------------------------------------------
// The valve, opened and shut as the air comes and goes
// ---------------------------------------------------------------------------------------------

/// Bot Shift fin1205b run10 (and every shift of both batches): engineers, miners and atmos techs on their tanks shut the valve on the first good
/// tile and opened it on the next, along a hull with space beside it or through a breached room, 13 to 53 times a shift apiece, Wren
/// Gallagher's emergency tank from 1013 kPa down to 486 in a few minutes of it. emergency_internals() shut it only once the air had been fine for
/// a while (BOT_INTERNALS_CLEAN_FOR); manage_internals(), the one the working jobs go by, didn't. Here a room whose oxygen goes a little under what
/// lungs need and a little over it, once a second, and an engineer with a mask and a tank on it.
/datum/bot_scenario/bm8core/valve_in_patches
	name = "core: on its tank in air that comes and goes, an engineer keeps the valve open, not shut and open again"
	desc = "A room whose oxygen goes a little under and a little over what lungs need, back and forth each second, and an engineer with a mask and an emergency tank. It opens the valve once and leaves it open."
	job = "Station Engineer"
	time_limit = 40 SECONDS
	layout = list(
		"#######",
		"#B....#",
		"#.....#",
		"#######")
	var/flip = FALSE

/datum/bot_scenario/bm8core/valve_in_patches/post_spawn()
	brain.gym_scripted = FALSE
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	bot.equip_to_slot_or_del(new /obj/item/tank/internals/emergency_oxygen/engi(bot), ITEM_SLOT_LPOCKET)

/datum/bot_scenario/bm8core/valve_in_patches/make_goal()
	return null

/datum/bot_scenario/bm8core/valve_in_patches/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	flip = !flip
	// 15.6 kPa of oxygen and 16.8: a lung's limit is 16
	for(var/turf/open/T in get_area(bot))
		var/datum/gas_mixture/air = T.return_air()
		air.parse_gas_string(flip ? "o2=15.6;n2=88.4;TEMP=293.15" : "o2=16.8;n2=87.2;TEMP=293.15")
	return BOT_GYM_PENDING

/datum/bot_scenario/bm8core/valve_in_patches/on_timeout()
	var/opened = 0
	for(var/line in transcript)
		if(findtext(line, "opened the valve"))
			opened++
	if(!opened)
		fail_reason = "setup: it never opened the valve (nothing tested)"
		return BOT_GYM_FAIL
	if(opened > 2)
		fail_reason = "opened the valve [opened] times in 40 s, shutting it in between"
		return BOT_GYM_FAIL
	log_line("opened the valve [opened] time\s, [bot.internal ? "still open" : "shut"] at the end")
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// A stroll's pick that it found no way to
// ---------------------------------------------------------------------------------------------

/// Bot Shift fin1205b run10, Dana Petrov (Scientist): set off for the same pair of science goggles in R&D 89 times in two minutes of the log's
/// clock, each a route search for "no path found"; others nine times for one locker. A stroll's pick-up or locker that it found no way to is
/// let be for a while now (note_stroll_pick_failed(), bot_items.dm). Here a crowbar and a locker in a room the other side of a window, and the
/// stroll's own choice (find_item_goal()) asked for once a second, as handle_wander() does on 25% of its strolls.
/datum/bot_scenario/bm8core/stroll_pick_unreachable
	name = "core: a crowbar and a locker it strolled for and found no way to aren't set off for again a moment later"
	desc = "A crowbar on the floor and a locker in a room it can see into through a window and has no way to. It sets off for each once, finds no way, and leaves them be."
	time_limit = 25 SECONDS
	layout = list(
		"#########",
		"#B..W.cL#",
		"#########")
	var/picks = 0

/datum/bot_scenario/bm8core/stroll_pick_unreachable/make_goal()
	return null

/datum/bot_scenario/bm8core/stroll_pick_unreachable/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!brain.pursuing_kind)
		var/atom/goal = brain.find_item_goal()
		if(goal)
			picks++
			brain.pursue(goal, istype(goal, /obj/structure/closet) ? "locker" : "item")
	return BOT_GYM_PENDING

/datum/bot_scenario/bm8core/stroll_pick_unreachable/on_timeout()
	var/failed = 0
	for(var/line in transcript)
		if(findtext(line, "couldn't reach item") || findtext(line, "couldn't reach locker"))
			failed++
	if(!failed)
		fail_reason = "setup: it never set off for either (nothing tested)"
		return BOT_GYM_FAIL
	if(failed > 2)
		fail_reason = "set off for what it had no way to [failed] times in 25 s (picked [picks] times)"
		return BOT_GYM_FAIL
	log_line("set off for what it had no way to [failed] time\s")
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// A tank running low and no canister anywhere
// ---------------------------------------------------------------------------------------------

/// Bot Shift fin1205b run1, Val Castillo (Shaft Miner): a tank at 151 kPa with no oxygen canister it could get to, and the refill goal asked
/// for 560 times in a shift ("couldn't find a target for /datum/bot_goal/refill_internals"), several a second at the worst. A goal with no
/// target is never started, so its on_give_up() never set the minute's rest (no_refill_canister_until). Here an engineer with a tank drained
/// to a tenth of what it held, and no canister in the room.
/datum/bot_scenario/bm8core/refill_none_to_be_had
	name = "core: a tank run low and no canister to refill it from isn't asked about every few seconds"
	desc = "An engineer with an emergency tank drained to a tenth, in a room with no canister. It looks for one, finds none, and looks again no sooner than a minute on."
	job = "Station Engineer"
	time_limit = 70 SECONDS
	layout = list(
		"#######",
		"#B....#",
		"#.....#",
		"#######")
	var/obj/item/tank/tank
	var/drained = FALSE

/datum/bot_scenario/bm8core/refill_none_to_be_had/post_spawn()
	brain.gym_scripted = FALSE
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	tank = new /obj/item/tank/internals/emergency_oxygen/engi(bot)
	bot.equip_to_slot_or_del(tank, ITEM_SLOT_LPOCKET)

/datum/bot_scenario/bm8core/refill_none_to_be_had/make_goal()
	return null

/datum/bot_scenario/bm8core/refill_none_to_be_had/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	// it notes how full the tank is when it first looks, then the tank is let down: low by the half-way mark
	if(!drained && world.time > start_time + 4 SECONDS && !QDELETED(tank))
		drained = TRUE
		tank.air_contents.remove_ratio(0.9)
	return BOT_GYM_PENDING

/datum/bot_scenario/bm8core/refill_none_to_be_had/on_timeout()
	var/asked = 0
	for(var/line in transcript)
		if(findtext(line, "couldn't find a target for /datum/bot_goal/refill_internals"))
			asked++
	if(!asked)
		fail_reason = "setup: it never looked for a canister (nothing tested)"
		return BOT_GYM_FAIL
	if(asked > 2)
		fail_reason = "looked for a canister [asked] times in 70 s with none to be had"
		return BOT_GYM_FAIL
	log_line("looked for a canister [asked] time\s")
	return BOT_GYM_PASS

/// The same tank, already down to a tenth before the bot first looks at it. Its first reading was taken for full, and it never looked for a
/// canister (full gym 14, the case above failing when the bot's first look came after the drain).
/datum/bot_scenario/bm8core/refill_none_to_be_had/low_from_the_start
	name = "core: a tank already down to a tenth when it first looks counts as low"
	desc = "An engineer whose emergency tank is at a tenth from the start, in a room with no canister. It looks for one, finds none, and looks again no sooner than a minute on."

/datum/bot_scenario/bm8core/refill_none_to_be_had/low_from_the_start/post_spawn()
	..()
	tank.air_contents.remove_ratio(0.9)
	drained = TRUE

// ---------------------------------------------------------------------------------------------
// A cigarette lit: the pack put away, then the lighter
// ---------------------------------------------------------------------------------------------

/// Bot Shift fin1205b: 105 of the 874 instant_swap tells in the 12 shifts were at light_cigarette: the pack let go of and the lighter in the hand
/// in the same instant, which no hand does (the telemetry's tell, a pickup within two deciseconds of a drop). The same scenario as the smoker's
/// own (gym/scenarios_leisure.dm), failing on the tell.
/datum/bot_scenario/duty/leisure/smoke/core_one_input_at_a_time
	name = "core: lighting a cigarette, the pack is put away and the lighter drawn a beat later, not in the same instant"
	desc = "A pack and a lighter in the bag. It lights up, and the lighter is not in its hand the moment the pack leaves it."

/datum/bot_scenario/duty/leisure/smoke/core_one_input_at_a_time/check()
	. = ..()
	if(. == BOT_GYM_PASS && bot_transcript_said("tell: instant_swap"))
		fail_reason = "the lighter was drawn in the same instant the pack was put away (instant_swap)"
		return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// A drink or a snack from a machine: bought, put in the bag, drawn a beat later
// ---------------------------------------------------------------------------------------------

/// Bot Shift fin1205c run1: 20 of the 48 instant_swaps were at have_meal/eat_food and have_drink/drink_up. What a machine puts on its tray is
/// picked up and put in the bag (the botany pickup, take_botany_item()), and the first gulp or bite draws it from the bag a click later, one to
/// three deciseconds on: a thing put away and the next one taken, which no hand does (the telemetry's tell, a pickup within two deciseconds of
/// a drop). A third of the buys make it, so this buys eight in a row.
/datum/bot_scenario/bm8core/buys_one_input_at_a_time
	name = "core: a drink from the machine is put in the bag and drawn a beat later, not in the same instant"
	desc = "A hot drinks machine and a bot that buys eight cups one after another. Whatever it puts away on the way to a gulp, the cup is not drawn in the same instant."
	time_limit = 200 SECONDS
	layout = list(
		"#########",
		"#B.....H#",
		"#########")
	/// What it buys, and how many it drinks of it.
	var/goal_type = /datum/bot_goal/have_drink
	var/want = 8
	var/asked = 0

/datum/bot_scenario/bm8core/buys_one_input_at_a_time/setup()
	for(var/turf/T in markers["H"])
		place("H", new /obj/machinery/vending/coffee(T))
	for(var/turf/T in markers["N"])
		place("N", new /obj/machinery/vending/snack(T))

/datum/bot_scenario/bm8core/buys_one_input_at_a_time/post_spawn()
	give_job_id()
	// Pockets full, as a crewman's are (a PDA, a pen): with one free the cup goes in it and is drawn from it, which the telemetry doesn't count
	bot.equip_to_slot_or_del(new /obj/item/pen(bot), ITEM_SLOT_LPOCKET)
	bot.equip_to_slot_or_del(new /obj/item/lighter(bot), ITEM_SLOT_RPOCKET)

/datum/bot_scenario/bm8core/buys_one_input_at_a_time/make_goal()
	return null

/datum/bot_scenario/bm8core/buys_one_input_at_a_time/proc/bought()
	return goal_type == /datum/bot_goal/have_drink ? brain.drinks_drunk : brain.meals_eaten

/datum/bot_scenario/bm8core/buys_one_input_at_a_time/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("tell: instant_swap"))
		fail_reason = "a cup or a snack was drawn in the same instant something was put away (instant_swap), after [bought()] bought"
		return BOT_GYM_FAIL
	if(bought() >= want && !brain.current_goal)
		return BOT_GYM_PASS
	if(!brain.current_goal && asked <= bought() && asked < want)
		asked++
		bot.set_nutrition(150)
		bot.satiety = 0 //eight snacks in a row ran it under -150, where the game refuses junk food (snacks/attack()): the test's, not the stomach's
		brain.assign_goal(new goal_type())
	return BOT_GYM_PENDING

/datum/bot_scenario/bm8core/buys_one_input_at_a_time/on_timeout()
	fail_reason = "setup: only [bought()] of [want] bought and eaten or drunk in the time (nothing tested)"
	return BOT_GYM_FAIL

/datum/bot_scenario/bm8core/buys_one_input_at_a_time/snacks
	name = "core: a snack from the machine is put in the bag and drawn a beat later, not in the same instant"
	desc = "A snack machine and a bot that buys eight snacks one after another. Whatever it puts away on the way to a bite, the snack is not drawn in the same instant."
	layout = list(
		"#########",
		"#B.....N#",
		"#########")
	goal_type = /datum/bot_goal/have_meal

// ---------------------------------------------------------------------------------------------
// The tank it breathes from, in hand, when something else is drawn
// ---------------------------------------------------------------------------------------------

/// Bot Shift fin1205c run9, Remy Thackeray (Shaft Miner) on Lavaland: belt and pockets full, the oxygen tank it breathed from in one hand and
/// a looted spear in the other. Each rock on the way to a ruin drew the pickaxe, and ready_in_hand() put the active hand's load away: the
/// tank, whose valve the bag or the floor cuts off. It couldn't breathe, took the tank out and opened the valve again: 408 instant swaps.
/datum/bot_scenario/bm8core/breathing_tank_kept_in_hand
	name = "core: a miner drawing its pickaxe with its open tank in one hand and a flashlight in the other keeps the tank in hand"
	desc = "Mask on, the valve of the oxygen tank in its active hand open, a flashlight in the other hand, and a compact pickaxe in the bag. It draws the pickaxe: the flashlight goes, the tank stays in hand and on."
	job = "Shaft Miner"
	time_limit = 10 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/obj/item/tank/internals/oxygen/tank
	var/obj/item/pickaxe/mini/pick
	var/drawn = FALSE

/datum/bot_scenario/bm8core/breathing_tank_kept_in_hand/post_spawn()
	brain.being_issued_kit = TRUE //the setup's own hand-outs aren't the bot's tells
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	pick = new(get_turf(bot))
	bot.equip_to_slot_or_del(pick, ITEM_SLOT_BACKPACK)
	tank = new(get_turf(bot))
	bot.put_in_active_hand(tank)
	tank.toggle_internals(bot)
	bot.put_in_inactive_hand(new /obj/item/flashlight(get_turf(bot)))
	brain.being_issued_kit = FALSE
	brain.telemetry_last_pickup_time = 0 //nor is the setup's last pickup a burst with the bot's first

/datum/bot_scenario/bm8core/breathing_tank_kept_in_hand/make_goal()
	return null

/datum/bot_scenario/bm8core/breathing_tank_kept_in_hand/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!drawn)
		drawn = TRUE
		if(bot.internal != tank || bot.get_active_held_item() != tank || !bot.get_inactive_held_item() || !(pick in bot.GetAllContents()))
			fail_reason = "setup: tank open [bot.internal == tank], in the active hand [bot.get_active_held_item() == tank], pickaxe carried [(pick in bot.GetAllContents())]"
			return BOT_GYM_FAIL
		brain.ready_in_hand(pick)
	if(!(pick in bot.held_items))
		fail_reason = "never got the pickaxe in hand"
		return BOT_GYM_FAIL
	if(!(tank in bot.held_items))
		fail_reason = "put away the tank it breathes from for the pickaxe (now in [tank.loc]), cutting off its air"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS
