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
