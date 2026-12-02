// Bot gym scenarios from the 2026-12-01 bot review, area "security": Security, Space Law, fighting, custody and the brig, the HoP.
//
// Each scenario here proves one behaviour fix of the review: it fails on the code before the fix and passes after
// (tools/bot_gym/ab_gym.sh). Anything only the fix adds is reached by name (text2path(), GLOB.vars[]) so the "before" build compiles.
// BEGIN block1

// ---------------------------------------------------------------------------------------------
// A prisoner doesn't report the officer who subdued them (goals/security_patrol.dm bot_call_security())
// ---------------------------------------------------------------------------------------------

/// Base for the scenarios below: a bot in (or by) a brig cell with its timer, and a second bot as the officer. No name: it isn't run itself.
/datum/bot_scenario/bm5sec
	job = "Assistant"
	layout = list(
		"#########",
		"#C..i...#",
		"####d####",
		"###B..###",
		"###..l###",
		"#########")
	time_limit = 20 SECONDS
	/// The officer, a second bot with Security's role.
	var/mob/living/carbon/human/officer
	var/obj/machinery/door_timer/timer
	var/obj/structure/closet/secure_closet/brig/locker

/// A cell as /datum/bot_scenario/brigged builds one: a windoor opening south into it, a locker inside, the timer outside.
/datum/bot_scenario/bm5sec/setup()
	var/id = "gymcell[rand(1, 99999)]"
	var/obj/machinery/door/window/brigdoor/door = new(first_marker("d"))
	door.dir = SOUTH
	door.id = id
	place("d", door)
	locker = new(first_marker("l"))
	locker.id = id
	place("l", locker)
	timer = new(first_marker("i"))
	timer.id = id
	timer.targets = list(door, locker)
	timer.stat &= ~BROKEN
	place("i", timer)

/datum/bot_scenario/bm5sec/issue_goal()
	return //the scenarios here ask what the bot does by itself

/datum/bot_scenario/bm5sec/release_run()
	// A running timer outlives the arena, and the next arena built on these turfs would read as inside a cell
	if(!QDELETED(timer) && timer.timing)
		timer.timer_end(forced = TRUE)
	GLOB.bot_brig_sentences -= timer
	GLOB.bot_brig_cell_interiors -= timer
	return ..()

/datum/bot_scenario/bm5sec/prisoner_reports
	name = "brig: a prisoner who went for the Warden and got flashed for it doesn't call the Warden in"
	desc = "bm5_ev1 run6: Corey Ishikawa, brigged in Cell 1 by the Warden, went for her as the cuffs came off and was flashed. Wanted goes off the record once the sentence starts, so he radioed Security that she'd attacked him, the HoS arrested the Warden for Assault and put her in the same cell. A prisoner serving a sentence doesn't report an officer's stun or flash."
	/// When the officer's blow lands.
	var/blow_at = 0

/datum/bot_scenario/bm5sec/prisoner_reports/post_spawn()
	officer = second_bot(first_marker("C"), "Wanda Warden")
	officer.mind.assigned_role = "Warden"
	brain.greytider = TRUE //the sort that goes at the officer rather than protesting, and so reaches the call to Security
	timer.set_timer(10 MINUTES)
	timer.timer_start()
	GLOB.bot_brig_sentences[timer] = WEAKREF(bot)
	addtimer(CALLBACK(src, PROC_REF(flash)), 2 SECONDS)

/datum/bot_scenario/bm5sec/prisoner_reports/proc/flash()
	if(result != BOT_GYM_PENDING || QDELETED(bot))
		return
	if(!(get_turf(bot) in bot_get_cell_interior(timer)))
		fail_reason = "SETUP: the prisoner isn't inside the cell"
		return
	blow_at = world.time
	// The officer was the first to lay hands on them, at the arrest: the self-defence window doesn't clear the prisoner
	GLOB.bot_recent_aggression["[REF(officer)]>[REF(bot)]"] = world.time - 5 SECONDS
	GLOB.bot_recent_aggression["[REF(bot)]>[REF(officer)]"] = world.time - 1 SECONDS
	brain.on_attacked(officer, "flashed", null)

/datum/bot_scenario/bm5sec/prisoner_reports/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(fail_reason)
		return BOT_GYM_FAIL
	if(!blow_at)
		return BOT_GYM_PENDING
	if(brain.next_assault_report_time > 0 || bot_get_wanted_entry(officer))
		fail_reason = "the prisoner reported the Warden to Security"
		return BOT_GYM_FAIL
	return world.time > blow_at + 8 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// No strolls into an empty cell or the holding cell (bot_brain.dm is_wanderable_turf(), goals/security_patrol.dm bot_in_idle_cell())
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/bm5sec/idle_cell
	name = "brig: an officer with nothing to do doesn't pick a tile in an empty cell or the holding cell to stand in"
	desc = "bm5_ev1: Wardens and officers with no goal stood in MetaStation's holding cell (113-116,163) for 29-37 s a time in five shifts, and Hippie's empty cells for 22-24 s. With no sentence running, a cell and the holding cell are still no place to stroll to; the hall beside them is."
	job = "Security Officer"
	layout = list(
		"###############",
		"#B....i.......#",
		"####d###h######",
		"###...#...#####",
		"###..l#...#####",
		"###############")

/datum/bot_scenario/bm5sec/idle_cell/setup()
	..()
	var/obj/machinery/door/window/brigdoor/security/holding/door = new(first_marker("h"))
	door.dir = SOUTH
	door.name = "Holding Cell" //as MetaStation's is called
	place("h", door)

/datum/bot_scenario/bm5sec/idle_cell/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/inside = bot_get_cell_interior(timer)
	if(!length(inside))
		fail_reason = "SETUP: no interior found for the cell"
		return BOT_GYM_FAIL
	var/list/holding = list() //the three tiles across and two deep behind the holding door
	var/turf/hd = first_marker("h")
	for(var/dx in -1 to 1)
		for(var/dy in -2 to -1)
			holding += locate(hd.x + dx, hd.y + dy, hd.z)
	if(!length(holding))
		fail_reason = "SETUP: no tiles found in the holding cell"
		return BOT_GYM_FAIL
	for(var/turf/T as anything in inside + holding)
		if(brain.is_wanderable_turf(T))
			fail_reason = "a stroll could pick [bot_coord(T)], in [(T in inside) ? "an empty cell" : "the holding cell"]"
			return BOT_GYM_FAIL
	if(!brain.is_wanderable_turf(first_marker("B")))
		fail_reason = "SETUP: the hall isn't somewhere to stroll to either"
		return BOT_GYM_FAIL
	for(var/i in 1 to 30)
		var/turf/pick = brain.pick_local_destination()
		if(pick && ((pick in inside) || (pick in holding)))
			fail_reason = "picked [bot_coord(pick)], in a cell, to stroll to"
			return BOT_GYM_FAIL
	return world.time > start_time + 4 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

// END block1
