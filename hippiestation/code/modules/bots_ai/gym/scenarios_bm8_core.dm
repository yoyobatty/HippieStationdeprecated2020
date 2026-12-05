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
