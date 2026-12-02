// Bot gym scenarios from the 2026-12-01 bot review, area "engineering": Engineering, the engines, repairs, silicons, circuits and disposals.
//
// Each scenario here proves one behaviour fix of the review: it fails on the code before the fix and passes after
// (tools/bot_gym/ab_gym.sh). Anything only the fix adds is reached by name (text2path(), GLOB.vars[]) so the "before" build compiles.

// ---------------------------------------------------------------------------------------------
// Switching an emitter on (stand_clear_of_emitter, goals/setup_tesla_engine.dm; the supermatter's and the tesla's emitters share it)
// ---------------------------------------------------------------------------------------------

/// Switches the emitter this scenario made on, by the strategy the engine goals use.
/datum/bot_goal/gym_light_emitter
	lawful = TRUE
	doing = "switching an emitter on"
	var/obj/machinery/power/emitter/emitter
	var/done = FALSE

/datum/bot_goal/gym_light_emitter/resolve_target(datum/bot_brain/bot)
	target = emitter

/datum/bot_goal/gym_light_emitter/get_strategies(datum/bot_brain/bot)
	return list(new /datum/bot_strategy/activate_emitter())

/datum/bot_goal/gym_light_emitter/on_success(datum/bot_brain/bot)
	done = TRUE

/datum/bot_scenario/emitter_from_the_muzzle
	name = "emitter: with no side to stand on but its muzzle, it's switched on from there and the bot steps out of the line"
	desc = "An emitter with a tile behind it nobody can get to, and the tile in front of it, in a room, the only way up to it. Standing in front of it, the engineer set off for the far side, found no way, and gave the emitter up with its hand a tile from the switch (Meta's third supermatter emitter, bm5_ev1 run10: three engineers, 28 give-ups in 71 minutes). It switches it on from the muzzle and steps off the line of fire."
	layout = list(
		"#######",
		"#B.....#",
		"#......#",
		"###e###",
		"###.###",
		"#######")
	job = "Station Engineer"
	time_limit = 20 SECONDS
	max_goal_attempts = 1
	forbidden_tells = list()
	var/obj/machinery/power/emitter/emitter
	var/datum/bot_goal/gym_light_emitter/lighting
	/// When the goal said it was done.
	var/lit_at = 0

/datum/bot_scenario/emitter_from_the_muzzle/setup()
	emitter = place("e", new /obj/machinery/power/emitter/anchored(first_marker("e")))
	emitter.setDir(NORTH) //its muzzle is the tile above it, the one tile the bot can reach
	emitter.active_power_usage = 0 //there's no wire under it here, and without one it switches itself off again

/datum/bot_scenario/emitter_from_the_muzzle/make_goal()
	lighting = new
	lighting.emitter = emitter
	return lighting

/datum/bot_scenario/emitter_from_the_muzzle/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(lighting?.done)
		if(!lit_at)
			lit_at = world.time
		if(world.time < lit_at + 4 SECONDS)
			return BOT_GYM_PENDING
		if(bot.x == emitter.x && bot.y > emitter.y)
			fail_reason = "still on the emitter's line of fire four seconds after switching it on"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	if(!brain.current_goal && world.time > start_time + 3 SECONDS)
		fail_reason = "gave the emitter up"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/emitter_from_the_muzzle/release_run()
	if(!QDELETED(emitter))
		emitter.active = FALSE
	bot_refresh_hazards()
	return ..()

/// A one-tile alcove: nothing beside the muzzle to step to but along the beam. Switching it on there, the bot would be walking away down
/// the line of fire (a Chief Engineer did that, took four beams and died), so it's left alone.
/datum/bot_scenario/emitter_from_the_muzzle/alcove
	name = "emitter: in a one-tile alcove with nowhere to step off the line, it's left switched off"
	desc = "An emitter whose muzzle is in a corridor one tile wide: whoever switched it on would be walking away along its beam. It isn't switched on."
	layout = list(
		"#####",
		"#.B.#",
		"##.##",
		"##e##",
		"##.##",
		"#####")

/datum/bot_scenario/emitter_from_the_muzzle/alcove/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(lighting?.done || emitter.active)
		fail_reason = "switched an emitter on with nowhere to go but along its beam"
		return BOT_GYM_FAIL
	return world.time > start_time + 8 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Atmospherics pumps, a click each (setup_atmospherics.dm)
// ---------------------------------------------------------------------------------------------

/// A pump that writes down when it was first switched on.
/obj/machinery/atmospherics/components/binary/pump/bm5_watched
	var/switched_on_at = 0

/obj/machinery/atmospherics/components/binary/pump/bm5_watched/update_icon()
	. = ..()
	if(on && !switched_on_at)
		switched_on_at = world.time

/// Seen to the way the Atmospherics goal does: the nearest of the room's pumps that's wrong, then the next.
/datum/bot_goal/gym_atmos_pumps
	lawful = TRUE
	doing = "switching the pumps on"

/datum/bot_goal/gym_atmos_pumps/resolve_target(datum/bot_brain/bot)
	var/best_dist
	for(var/obj/machinery/atmospherics/components/binary/pump/bm5_watched/P in view(7, bot.owner))
		if(bot.atmos_pump_needs_action(P) && (!target || get_dist(bot.owner, P) < best_dist))
			target = P
			best_dist = get_dist(bot.owner, P)

/datum/bot_goal/gym_atmos_pumps/get_strategies(datum/bot_brain/bot)
	return list(new /datum/bot_strategy/activate_atmos_pump())

/datum/bot_goal/gym_atmos_pumps/on_success(datum/bot_brain/bot)
	bot.continue_goal_chain(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, gym_next_pumps)))

/// The next of them, as continue_atmos_round() does.
/datum/bot_brain/proc/gym_next_pumps()
	return assign_goal(new /datum/bot_goal/gym_atmos_pumps())

/datum/bot_scenario/atmos_pumps_a_click_each
	name = "atmos: two pumps side by side are switched on a click apart, not in the same breath"
	desc = "Atmospherics' pumps stand in a row. The technician went down it flipping one a tick, no look and no click between (instant bursts: a player's clicks come a few tenths of a second apart at the quickest). The bm5 review's check of every machine-flipping step."
	layout = list(
		"#######",
		"#B.pp.#",
		"#######")
	job = "Atmospheric Technician"
	time_limit = 20 SECONDS
	forbidden_tells = list()

/datum/bot_scenario/atmos_pumps_a_click_each/setup()
	var/obj/machinery/atmospherics/components/binary/pump/bm5_watched/first = place("p", new /obj/machinery/atmospherics/components/binary/pump/bm5_watched(first_marker("p")))
	first.name = "Air to Distro"
	var/obj/machinery/atmospherics/components/binary/pump/bm5_watched/second = place("p", new /obj/machinery/atmospherics/components/binary/pump/bm5_watched(markers["p"][2]))
	second.name = "Waste In"

/datum/bot_scenario/atmos_pumps_a_click_each/make_goal()
	return new /datum/bot_goal/gym_atmos_pumps()

/datum/bot_scenario/atmos_pumps_a_click_each/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/times = list()
	for(var/obj/machinery/atmospherics/components/binary/pump/bm5_watched/P in placed["p"])
		if(!P.switched_on_at)
			return BOT_GYM_PENDING
		times += P.switched_on_at
	var/gap = abs(times[1] - times[2])
	if(gap < 5)
		fail_reason = "the second pump went on [gap] ds after the first"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// A dented cyborg waiting in Robotics (robot_repairs.dm)
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/griefed/borg/waits_for_robotics
	name = "cyborg: dented, it waits in Robotics for a welder that never comes, then gets on with its work"
	desc = "A janitor cyborg knocked about past the line goes to Robotics and stands there for a welder. With nobody in Robotics to come, it stood there for the rest of the shift, and the blood at its feet stayed. Now it waits five minutes (here a few seconds) and goes back to work. One run at a time: Robotics' tiles are one list for the whole level (bot_borg_post_turfs()), so more than one copy of this has the cyborgs setting off for each other's."
	borg_module = /obj/item/robot_module/janitor
	time_limit = 50 SECONDS
	layout = list(
		"#############",
		"#R.......qqq#",
		"#B........bC#",
		"#############")
	/// The bay the arena's end is made into, for the borg to wait in
	var/area/science/robotics/bay
	var/post_key

/datum/bot_scenario/griefed/borg/waits_for_robotics/setup()
	for(var/turf/T in markers["b"])
		place("b", new /obj/effect/decal/cleanable/blood(T))
	// Robotics, a few tiles of it: the east end of the corridor, with the last tile the cyborg is sent to, as the station's is a room it
	// picks a tile of (bot_borg_post_turfs() is worked out once per area type and level, so it's written in by hand here)
	bay = new
	for(var/turf/T in markers["q"])
		bay.contents += T
	var/list/spots = markers["q"]
	var/turf/last = spots[length(spots)]
	post_key = "[/area/science/robotics]|[last.z]"
	GLOB.bot_borg_post_turfs[post_key] = list(last)

/datum/bot_scenario/griefed/borg/waits_for_robotics/post_spawn()
	. = ..()
	var/datum/bot_silicon/borg/B = borg.bot_silicon
	if("repair_wait_time" in B.vars) //the build before the fix hasn't got it, and waits for as long as there's a shift
		B.vars["repair_wait_time"] = 6 SECONDS
	borg.adjustBruteLoss(borg.maxHealth * 0.5)

/datum/bot_scenario/griefed/borg/waits_for_robotics/check()
	. = ..()
	if(. != BOT_GYM_PENDING)
		return
	for(var/obj/effect/decal/cleanable/C in placed["b"])
		if(!QDELETED(C))
			return
	return BOT_GYM_PASS

/datum/bot_scenario/griefed/borg/waits_for_robotics/release_run()
	GLOB.bot_borg_post_turfs -= post_key
	for(var/turf/T in markers["q"])
		arena_area.contents += T
	qdel(bay)
	return ..()
