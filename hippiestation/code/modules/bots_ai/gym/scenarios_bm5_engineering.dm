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
	name = "emitter: with no side to stand on but its muzzle, it's switched on from there"
	desc = "An emitter in a one-tile alcove: the only way to it is the tile in front of it, and the tile behind is shut off. Standing in front of it, the engineer set off for a side it had no way to, gave the emitter up, and was never let back (Meta's third supermatter emitter, bm5_ev1 run10: three engineers, 28 give-ups in 71 minutes)."
	layout = list(
		"#####",
		"#.B.#",
		"##.##",
		"##e##",
		"##.##",
		"#####")
	job = "Station Engineer"
	time_limit = 20 SECONDS
	max_goal_attempts = 1
	forbidden_tells = list()
	var/obj/machinery/power/emitter/emitter

/datum/bot_scenario/emitter_from_the_muzzle/setup()
	emitter = place("e", new /obj/machinery/power/emitter/anchored(first_marker("e")))
	emitter.setDir(NORTH) //its muzzle is the tile above it, the one tile the bot can reach

/datum/bot_scenario/emitter_from_the_muzzle/make_goal()
	var/datum/bot_goal/gym_light_emitter/G = new
	G.emitter = emitter
	return G

/datum/bot_scenario/emitter_from_the_muzzle/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!emitter.active && !brain.current_goal && world.time > start_time + 3 SECONDS)
		fail_reason = "gave the emitter up"
		return BOT_GYM_FAIL
	return emitter.active ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/emitter_from_the_muzzle/release_run()
	if(!QDELETED(emitter))
		emitter.active = FALSE
	bot_refresh_hazards()
	return ..()
