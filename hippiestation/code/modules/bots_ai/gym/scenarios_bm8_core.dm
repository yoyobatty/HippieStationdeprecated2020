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
