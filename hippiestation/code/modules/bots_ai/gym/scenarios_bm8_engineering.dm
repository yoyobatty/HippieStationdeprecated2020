// Bot gym scenarios from the 2026-12-05 bot round (bm8), area engineering and antagonists: engines, repairs, atmos, silicons, traitors and sabotage.
//
// Each scenario here proves one behaviour fix of the round: it fails on the code before the fix and passes after
// (tools/bot_gym/ab_gym.sh). Anything only the fix adds is reached by name (text2path(), GLOB.vars[], call()) so the "before" build compiles.

// ---------------------------------------------------------------------------------------------
// A step that wakes after its goal was dropped (bot_goals.dm run_current_step())
// ---------------------------------------------------------------------------------------------

/// A step that takes a second over it and then fails, as a craft or a human pause does.
/datum/bot_step/bm8_slow_fail/execute(datum/bot_brain/bot)
	sleep(10)
	return GOAL_STEP_FAIL

/// A step that waits for good.
/datum/bot_step/bm8_wait/execute(datum/bot_brain/bot)
	return GOAL_STEP_PENDING

/datum/bot_strategy/bm8_test/is_feasible(datum/bot_brain/bot)
	return TRUE

/datum/bot_goal/bm8_slow_fail
	doing = "a slow job"

/datum/bot_goal/bm8_slow_fail/resolve_target(datum/bot_brain/bot)
	target = bot.owner

/datum/bot_goal/bm8_slow_fail/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/bm8_test/S = new
	S.steps = list(new /datum/bot_step/bm8_slow_fail())
	return list(S)

/datum/bot_goal/bm8_wait
	doing = "a long job"

/datum/bot_goal/bm8_wait/resolve_target(datum/bot_brain/bot)
	target = bot.owner

/datum/bot_goal/bm8_wait/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/bm8_test/S = new
	S.steps = list(new /datum/bot_step/bm8_wait())
	return list(S)

// Fin1205c run10, the supermatter's loop switched off: Noel Abernathy and Riley Osei were dropped from a craft and a camera job for the pumps
// ("the crystal's failing can't wait"), the old step woke a few hundredths of a second later with FAIL, and run_current_step() gave that to the
// pump goal, which was given up on in the tick it began. Both gave up on "Mix to Gas", and it was left alone for minutes.
/datum/bot_scenario/stale_step
	name = "goals: a step that wakes after its goal was dropped doesn't fail the goal that took its place"
	desc = "An engineer is on a job whose step takes a second and then fails, and an urgent duty drops it for another goal half a second in. The first step's FAIL came back to the second goal, whose single strategy was given up on at once."
	time_limit = 8 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/datum/bot_goal/second
	var/swapped_at = 0

/datum/bot_scenario/stale_step/issue_goal()
	if(swapped_at)
		return //the scenario's own once; the gym's re-issue after a give-up would hide the bug
	INVOKE_ASYNC(src, PROC_REF(play_it))

/datum/bot_scenario/stale_step/proc/play_it()
	INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, assign_goal), new /datum/bot_goal/bm8_slow_fail())
	sleep(4)
	brain.drop_goals("something can't wait")
	second = new /datum/bot_goal/bm8_wait()
	swapped_at = world.time
	if(!brain.assign_goal(second))
		fail_reason = "the second goal wasn't taken on"

/datum/bot_scenario/stale_step/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(fail_reason)
		return BOT_GYM_FAIL
	if(!swapped_at)
		return BOT_GYM_PENDING
	if(brain.current_goal != second)
		fail_reason = "the goal that took the first one's place was ended [round((world.time - swapped_at) / 10, 0.1)] s in: the first step's FAIL landed on it"
		return BOT_GYM_FAIL
	return world.time >= swapped_at + 30 ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// The supermatter's loop switched off under a crystal that's still whole (setup_supermatter.dm next_sm_job())
// ---------------------------------------------------------------------------------------------

// Fin1205c run10: the traitor Toni Achebe switched off the loop's pumps the moment the crystal was lit. All four engineers at the engine set
// off for the emitters (the engine room was dark: "Emitter lost power" four times), two for a radiation suit across the station, and the pumps
// were left to whoever came back; the crystal had been in its own gas at 6,366 K by then and went five game minutes on.
/datum/bot_scenario/loop_off_pump_first
	name = "supermatter: its loop switched off under a crystal that's still whole, the engineer goes for the pump before the emitter"
	desc = "A lit crystal at full integrity, a loop pump five tiles off and switched off, and a firing emitter ten tiles off. The emitter was first on the list, so it was the first thing anybody went to, and the cooling waited."
	job = "Station Engineer"
	station_wide = TRUE //it stands in for the station's own crystal while it runs
	time_limit = 15 SECONDS
	layout = list(
		"##############",
		"#B..p.....e..#",
		"##############",
		"#Yn###########",
		"##############")
	var/obj/machinery/power/supermatter_crystal/crystal
	var/obj/machinery/power/supermatter_crystal/stations_own
	var/obj/machinery/atmospherics/components/unary/portables_connector/port
	var/obj/machinery/portable_atmospherics/canister/nitrogen/canister
	var/started = FALSE

/datum/bot_scenario/loop_off_pump_first/issue_goal()
	return

/datum/bot_scenario/loop_off_pump_first/setup()
	crystal = place("Y", new /obj/machinery/power/supermatter_crystal/shard/hugbox(first_marker("Y")))
	crystal.anchored = TRUE
	SSair.stop_processing_machine(crystal)
	crystal.power = 120 //lit (BOT_SM_LIT_POWER), but short of throwing radiation (BOT_HAZARD_RADS_FROM): nobody needs a suit for this
	crystal.damage = 0
	stations_own = GLOB.main_supermatter_engine
	GLOB.main_supermatter_engine = crystal
	port = place("n", new /obj/machinery/atmospherics/components/unary/portables_connector(first_marker("n")))
	canister = place("n", new /obj/machinery/portable_atmospherics/canister/nitrogen(first_marker("n")))
	canister.connected_port = port //on the loop, as far as the engineers can tell: that's all next_sm_job() looks at
	var/obj/machinery/atmospherics/components/binary/pump/pump = place("p", new /obj/machinery/atmospherics/components/binary/pump(first_marker("p")))
	pump.name = "Gas to Chamber"
	pump.on = FALSE
	var/obj/machinery/power/emitter/anchored/emitter = place("e", new /obj/machinery/power/emitter/anchored(first_marker("e")))
	emitter.dir = EAST //its muzzle on the wall at the end of the corridor
	emitter.state = 2 //EMITTER_WELDED (that define is private to emitter.dm): a bolted-down but unwelded one switches itself off at its first process()
	emitter.active_power_usage = 0 //and with no wire under it here, so does this
	emitter.active = TRUE
	bot_refresh_hazards()

/datum/bot_scenario/loop_off_pump_first/post_spawn()
	if(started)
		return
	started = TRUE
	INVOKE_ASYNC(src, PROC_REF(start_it))

/datum/bot_scenario/loop_off_pump_first/proc/start_it()
	if(!brain.assign_goal(new /datum/bot_goal/setup_supermatter()))
		fail_reason = "the crystal's emergency wasn't taken on at all"

/// The first line of the transcript with this in it, or 0.
/datum/bot_scenario/loop_off_pump_first/proc/line_of(text)
	for(var/i in 1 to length(transcript))
		if(findtext(transcript[i], text))
			return i
	return 0

/datum/bot_scenario/loop_off_pump_first/check()
	if(bot_lost() || fail_reason)
		return BOT_GYM_FAIL
	var/pumped = line_of("maxed out Gas to Chamber")
	var/stopped = line_of("switched off the emitter")
	if(stopped && (!pumped || stopped < pumped))
		fail_reason = "went for the emitter first and switched it off with the loop still down"
		return BOT_GYM_FAIL
	return pumped ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/loop_off_pump_first/release_run()
	if(GLOB.main_supermatter_engine == crystal)
		GLOB.main_supermatter_engine = stations_own
	if(canister)
		canister.connected_port = null
	. = ..()
	bot_refresh_hazards()

/// Bot Shift night8 run8 (and night2 run12, orebox3 run2, mfboss1 run12, all MetaStation): space dust broke the crystal's loop and its
/// nitrogen ran out. Nobody noticed until its pipes burst at 6,000 K, and it was losing integrity by then. The monitor showed the coolant going
/// minutes before that. The emitters go off then, and stay off while it's gone.
/datum/bot_scenario/loop_off_pump_first/coolant_gone
	name = "supermatter: the gas round a lit crystal has lost its nitrogen, the engineer switches the emitter off and leaves it off"
	desc = "A lit crystal at full integrity with its loop running, a firing emitter, and the gas round the crystal a quarter nitrogen. The emitters were only switched off once it lost integrity, and by then it was too late."
	time_limit = 25 SECONDS
	var/stopped_at = 0

/datum/bot_scenario/loop_off_pump_first/coolant_gone/setup()
	..()
	var/obj/machinery/atmospherics/components/binary/pump/pump = locate() in first_marker("p")
	pump.on = TRUE
	crystal.has_been_powered = TRUE
	set_chamber_air()

/// The pocket the crystal stands in, with this much nitrogen in its gas
/datum/bot_scenario/loop_off_pump_first/coolant_gone/proc/set_chamber_air(nitrogen = 10)
	for(var/turf/open/T in list(first_marker("Y"), first_marker("n")))
		T.air.moles[/datum/gas/nitrogen] = nitrogen
		T.air.moles[/datum/gas/oxygen] = 30
		T.air.temperature = T20C
		T.air_update_turf()

/datum/bot_scenario/loop_off_pump_first/coolant_gone/check()
	if(bot_lost() || fail_reason)
		return BOT_GYM_FAIL
	var/stopped = line_of("switched off the emitter")
	if(!stopped)
		return BOT_GYM_PENDING
	if(line_of("fired up") > stopped)
		fail_reason = "fired the emitter back up with the coolant still gone"
		return BOT_GYM_FAIL
	stopped_at = stopped_at || world.time
	return world.time > stopped_at + 8 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/// The same with the gas as it should be: the emitter keeps firing.
/datum/bot_scenario/loop_off_pump_first/coolant_gone/fine
	name = "supermatter: the gas round a lit crystal is mostly nitrogen, nobody switches its emitter off"
	desc = "A lit crystal at full integrity with its loop running and a firing emitter, and the gas round it four parts in five nitrogen. Nothing to do."
	time_limit = 15 SECONDS

/datum/bot_scenario/loop_off_pump_first/coolant_gone/fine/set_chamber_air(nitrogen)
	..(120)

/datum/bot_scenario/loop_off_pump_first/coolant_gone/fine/start_it()
	brain.assign_goal(new /datum/bot_goal/setup_supermatter())

/datum/bot_scenario/loop_off_pump_first/coolant_gone/fine/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(line_of("switched off the emitter"))
		fail_reason = "switched the emitter off with the coolant fine"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/loop_off_pump_first/coolant_gone/fine/on_timeout()
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// A pipe fitting nobody can get at (goals/engineering_projects.dm fit_pipe, bot_pipe_note_stuck())
// ---------------------------------------------------------------------------------------------

// Fin1205c run10 after the engine blew: Corey Ishikawa and Riley Osei took turns walking to two fittings beyond a blown-off airlock assembly,
// each giving up at the end of the walk ("can't get past the blown-off engineering airlock assembly") and trying again three minutes later,
// six times each in the 13 minutes the evidence counts.
/datum/bot_scenario/duty/pipe_wreck/walled_off
	name = "pipes: a fitting that can't be got at is tried a few times, not every three minutes"
	desc = "A line of pipe with a gap, all of it behind a wall with no door. The technician tries once or twice and then leaves it for a long while."
	layout = list(
		"################",
		"#B.....#ppqpp..#",
		"#......#.......#",
		"################")
	time_limit = 480 SECONDS //the gym's own ceiling is ten minutes. A flat three-minute rest gives a third go at about 370 s, a doubling one at about 550
	max_goal_attempts = 20 //the scenario's own count is the judge, not the gym's cap

/datum/bot_scenario/duty/pipe_wreck/walled_off/setup()
	..()
	var/obj/item/pipe/fitting = locate() in first_marker("q")
	if(fitting)
		GLOB.bot_wreck_alarms[REF(fitting)] = list("since" = 0, "notice" = 0) //noticed already: the first go isn't left to the dice

/datum/bot_scenario/duty/pipe_wreck/walled_off/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(goal_attempts > 2)
		fail_reason = "went for the fitting it couldn't get at [goal_attempts] times in [round((world.time - start_time) / 600, 0.1)] minutes"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/pipe_wreck/walled_off/on_timeout()
	if(!goal_attempts)
		fail_reason = "never went for the fitting at all, so this proved nothing"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// Gear that's nowhere to be had (goals/engineer_gear.dm)
// ---------------------------------------------------------------------------------------------

// Fin1205c run10: the Chief Engineer's cloak was burned in the blast and there was no other, and Ollie Strand went for it four times in 21
// minutes, through the emergency toolbox and the emergency closet and every closet on the way, the check coming round every 30-60 s.
/datum/bot_scenario/gear_none_to_be_had
	name = "engineer gear: gloves that are nowhere to be had are looked for once, not every minute"
	desc = "A station engineer with no insulated gloves and none anywhere in the room. It looks for them once and then leaves it for a good while."
	job = "Station Engineer"
	layout = list(
		"#########",
		"#B......#",
		"#########")
	time_limit = 300 SECONDS
	var/next_check = 0

/// The gym's bot does nothing between goals, so the idle check that bot_brain.dm makes every 30-60 s is made here, at the same rate; what's
/// judged is what it does with it (try_engineer_gear_round()).
/datum/bot_scenario/gear_none_to_be_had/issue_goal()
	if(world.time < next_check)
		return
	next_check = world.time + rand(300, 600)
	if(brain.try_engineer_gear_round())
		log_line("the gear check set it going")

/// How many times it looked for the gloves: set off for them, or found it knew of none (goals/engineer_gear.dm wear_item: a look
/// with nowhere it knows of makes no trip).
/datum/bot_scenario/gear_none_to_be_had/proc/trips()
	. = 0
	for(var/line in transcript)
		if(findtext(line, "going to get insulated gloves to wear") || findtext(line, "couldn't find insulated gloves"))
			.++

/datum/bot_scenario/gear_none_to_be_had/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/went = trips()
	if(went > 1)
		fail_reason = "went looking for gloves that weren't there [went] times in [round((world.time - start_time) / 10)] s"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/gear_none_to_be_had/on_timeout()
	if(!trips())
		fail_reason = "never went looking for the gloves, so this proved nothing"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Bot Shift night4 run5, Noel Abernathy: a Chief Engineer with its arm cut off fetched its gloves, couldn't put them on (they want two
/// hands) and went on trying, four times in eight minutes. Letters: y insulated gloves.
/datum/bot_scenario/gear_one_arm
	name = "engineer gear: a station engineer with an arm cut off doesn't go for the gloves it can't put on"
	desc = "A station engineer missing its left arm, with insulated gloves on the floor a few tiles off. Gloves go on two hands, so it leaves them be."
	job = "Station Engineer"
	layout = list(
		"#########",
		"#B..y...#",
		"#########")
	time_limit = 150 SECONDS
	var/next_check = 0
	var/checks = 0

/datum/bot_scenario/gear_one_arm/setup()
	for(var/turf/T as anything in markers["y"])
		place("y", new /obj/item/clothing/gloves/color/yellow(T))

/datum/bot_scenario/gear_one_arm/post_spawn()
	var/obj/item/bodypart/arm = bot.get_bodypart(BODY_ZONE_L_ARM)
	arm?.drop_limb()
	qdel(arm)

/// The idle check bot_brain.dm makes every 30-60 s, as gear_none_to_be_had makes it
/datum/bot_scenario/gear_one_arm/issue_goal()
	if(world.time < next_check || brain.current_goal)
		return
	next_check = world.time + rand(300, 600)
	checks++
	if(brain.try_engineer_gear_round())
		log_line("the gear check set it going")

/datum/bot_scenario/gear_one_arm/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.get_num_arms(FALSE) >= 2)
		fail_reason = "SETUP: the arm is still on"
		return BOT_GYM_FAIL
	if(bot_transcript_said("going to get insulated gloves"))
		fail_reason = "went for gloves it can't put on one-handed"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/gear_one_arm/on_timeout()
	if(checks < 2)
		fail_reason = "the gear check was only made [checks] time\s"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Bot Shift night4 run5, Noel Abernathy again: with the arm gone its one hand held a first-aid kit and its bag was full, and every crowbar,
/// flash and flashlight it went for after that wouldn't go in its hand, ten minutes of it. Letters: c crowbar.
/datum/bot_scenario/one_arm_hand_full
	name = "one arm: an assistant with its one hand full sets it down for the crowbar it's sent for"
	desc = "An assistant missing its left arm, a first-aid kit in its right hand and no bag, sent for a crowbar on the floor. It sets the kit down, takes the crowbar and keeps it."
	job = "Assistant"
	layout = list(
		"#########",
		"#B...c..#",
		"#########")
	time_limit = 90 SECONDS
	var/obj/item/storage/firstaid/regular/kit
	var/carried_since = 0
	var/setup_checked = FALSE

/datum/bot_scenario/one_arm_hand_full/setup()
	for(var/obj/item/crowbar/C in placed["c"])
		bot_note_mapped(C)

/datum/bot_scenario/one_arm_hand_full/post_spawn()
	var/obj/item/bodypart/arm = bot.get_bodypart(BODY_ZONE_L_ARM)
	arm?.drop_limb()
	qdel(arm)
	qdel(bot.back)
	for(var/obj/item/I in bot.held_items)
		qdel(I)
	kit = new(get_turf(bot))
	bot.put_in_r_hand(kit)
	bot.swap_hand(2)

/datum/bot_scenario/one_arm_hand_full/make_goal()
	var/datum/bot_goal/acquire_item_type/G = new
	G.item_type = /obj/item/crowbar
	return G

/datum/bot_scenario/one_arm_hand_full/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.get_num_arms(FALSE) >= 2)
		fail_reason = "SETUP: the arm is still on"
		return BOT_GYM_FAIL
	if(!setup_checked)
		setup_checked = TRUE
		if(!bot.is_holding(kit))
			fail_reason = "SETUP: the kit isn't in its hand"
			return BOT_GYM_FAIL
	var/obj/item/crowbar/C = locate() in bot.held_items
	if(!C)
		C = locate() in bot.GetAllContents()
	if(C)
		if(!carried_since)
			carried_since = world.time
			log_line("got the crowbar")
		else if(world.time > carried_since + 10 SECONDS)
			return BOT_GYM_PASS
	else if(carried_since)
		fail_reason = "let go of the crowbar again"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/one_arm_hand_full/on_timeout()
	fail_reason = "never got the crowbar"
	return BOT_GYM_FAIL

// Bot Shift night25 crew 40 (2026-12-05): no officer's locker on that map, and the officer's trip for a security belt went to the Chief
// Engineer's toolbox: acquire_tool's fallback for a job that wants any tool (goals/engineer_gear.dm wear_item).
/// Letters: q a mechanical toolbox.
/datum/bot_scenario/gear_none_to_be_had/officer_belt
	name = "security gear: no security belt to be had, the officer doesn't go to a toolbox for one"
	desc = "A security officer with no belt and none anywhere, a mechanical toolbox on the floor beside it. It knows of no belt, so it makes no trip for one, and leaves it for a good while."
	job = "Security Officer"
	layout = list(
		"#########",
		"#B.q....#",
		"#########")
	time_limit = 120 SECONDS

/datum/bot_scenario/gear_none_to_be_had/officer_belt/setup()
	place("q", new /obj/item/storage/toolbox/mechanical(first_marker("q")))

/datum/bot_scenario/gear_none_to_be_had/officer_belt/release_run()
	for(var/obj/item/storage/toolbox/T in placed["q"])
		qdel(T)
	return ..()

/// Trips it set off on for a belt.
/datum/bot_scenario/gear_none_to_be_had/officer_belt/trips()
	. = 0
	for(var/line in transcript)
		if(findtext(line, "to get /obj/item/storage/belt/security"))
			.++

/datum/bot_scenario/gear_none_to_be_had/officer_belt/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(trips())
		fail_reason = "set off for a security belt it knew of nowhere"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/gear_none_to_be_had/officer_belt/on_timeout()
	if(!bot_transcript_said("couldn't find security belt"))
		fail_reason = "never looked for a belt, so this proved nothing"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// Bot Shift night23 crew 100 and 120 (2026-12-05): an engineer's one trip for insulated gloves came back without them (a heads-only door on
// the way; a coworker took the pair first), and it left gloves alone for the 20-minute rest meant for gear that's nowhere to be had, with
// more pairs about that it knew of ("insulated gloves on" at 20:53 and 7:48, limit 5:00).
/datum/bot_scenario/gear_taken_first
	name = "engineer gear: the pair it went for taken first, it goes on to the other pair it knows of"
	desc = "A station engineer with no insulated gloves, a pair partway down the hall and another at the far end. A coworker takes the near pair as it sets off for it. It goes on to the far pair and puts it on."
	job = "Station Engineer"
	layout = list(
		"########################",
		"#B.........a.........b.#",
		"#..........k...........#",
		"########################")
	time_limit = 90 SECONDS
	var/obj/item/clothing/gloves/color/yellow/near
	var/obj/item/clothing/gloves/color/yellow/far
	var/mob/living/carbon/human/taker
	var/took = FALSE
	var/next_check = 0

/datum/bot_scenario/gear_taken_first/setup()
	near = new(first_marker("a"))
	far = new(first_marker("b"))
	taker = stand_in(first_marker("k"), "Casey Coworker")

/datum/bot_scenario/gear_taken_first/post_spawn()
	RegisterSignal(bot, COMSIG_MOVABLE_MOVED, PROC_REF(on_bot_moved))

/// The idle gear check, as in gear_none_to_be_had.
/datum/bot_scenario/gear_taken_first/issue_goal()
	if(world.time < next_check)
		return
	next_check = world.time + rand(300, 600)
	if(brain.try_engineer_gear_round())
		log_line("the gear check set it going")

/// Its first step towards the near pair: the coworker beside it takes it.
/datum/bot_scenario/gear_taken_first/proc/on_bot_moved()
	SIGNAL_HANDLER
	if(took || QDELETED(near) || !isturf(near.loc))
		return
	var/datum/bot_goal/acquire_tool/AT = brain?.current_goal
	if(istype(AT) && AT.target == near)
		took = TRUE
		INVOKE_ASYNC(src, PROC_REF(take_near))

/datum/bot_scenario/gear_taken_first/proc/take_near()
	if(QDELETED(taker) || QDELETED(near))
		return
	taker.put_in_hands(near)
	log_line("Casey Coworker took the near pair")

/datum/bot_scenario/gear_taken_first/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(istype(bot.gloves, /obj/item/clothing/gloves/color/yellow))
		if(!took)
			fail_reason = "put on the near pair before anybody took it, so this proved nothing"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/gear_taken_first/on_timeout()
	fail_reason = took ? "no gloves on [round((world.time - start_time) / 10)] s in, with the far pair it knew of still there" : "never set off for the near pair"
	return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// "Steal 28 moles of plasma": the tank to fill comes out of a dispenser (goals/traitor_objectives.dm, goals/anomalies.dm)
// ---------------------------------------------------------------------------------------------

// Fin1205c run4, Vic Sorrento: a plasma canister and no plasma tank anywhere the traitor knew of (the station's are in its tank dispensers), and
// the goal set off for the canister and gave up at its first step, 0.001 s later, thirty times in fifteen minutes.
/datum/bot_scenario/duty/traitor/plasma_tank/fill/from_dispenser
	name = "traitor: after 28 moles of plasma with no tank about it takes one out of a tank dispenser and fills it from a canister"
	desc = "The objective is 28 moles of plasma in a tank. There's no tank on the floor, a tank dispenser with plasma tanks in it and a plasma canister across the room. The traitor takes a tank out of the dispenser to the canister, fills it and takes it out again with the 28 moles in."
	layout = list(
		"###############",
		"#B............#",
		"#...d.......C.#",
		"###############")
	time_limit = 150 SECONDS

/datum/bot_scenario/duty/traitor/plasma_tank/fill/from_dispenser/setup()
	for(var/turf/T in markers["d"])
		place("d", new /obj/structure/tank_dispenser/plasma(T))
	for(var/turf/T in markers["C"])
		place("C", new /obj/machinery/portable_atmospherics/canister/toxins(T))

/// And with a canister and nothing to fill from it, it leaves the objective alone instead of setting off for the canister again and again.
/datum/bot_scenario/duty/traitor/plasma_tank/fill/nothing_to_fill
	name = "traitor: after 28 moles of plasma with a canister and no tank to be had it doesn't set off at all"
	desc = "The same objective and a plasma canister, with no plasma tank on the floor and no dispenser. There's nothing to put the plasma in, so it doesn't go to the canister and give up on it."
	layout = list(
		"###############",
		"#B..........C.#",
		"###############")
	time_limit = 60 SECONDS

/datum/bot_scenario/duty/traitor/plasma_tank/fill/nothing_to_fill/setup()
	for(var/turf/T in markers["C"])
		place("C", new /obj/machinery/portable_atmospherics/canister/toxins(T))

/datum/bot_scenario/duty/traitor/plasma_tank/fill/nothing_to_fill/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/gave_up = 0
	for(var/line in transcript)
		if(findtext(line, "giving up on /datum/bot_goal/traitor_fill_plasma"))
			gave_up++
	if(gave_up)
		fail_reason = "set off for the canister with nothing to fill and gave up [gave_up] time\s"
		return BOT_GYM_FAIL
	return world.time >= start_time + 40 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Holes to patch and no suit to be had (goals/repair_hull.dm ensure_suit_for_hull)
// ---------------------------------------------------------------------------------------------

// Fin1205c run10 after the engine blew: Jo Sandoval, an assistant helping, went for a hole, found no suit to be had and gave up, then for the
// next hole the same, five times in 80 seconds and then on and off for fourteen minutes: only the hole it gave up on was let be.
/datum/bot_scenario/duty/no_suit_for_the_holes
	name = "hull: three holes and no suit anywhere, the engineer gives up on the lot, not hole by hole"
	desc = "Three holes to space with airless floor around them, no space suit in the room, and the engineer just turned away from the suits. It leaves the holes for a while, and doesn't set off for each of the three in turn."
	job = "Station Engineer"
	time_limit = 25 SECONDS
	kit_backpack = list(/obj/item/stack/sheet/metal/ten)
	layout = list(
		"###############",
		"#B............#",
		"#.....vvvvvvv.#",
		"#.....vSvSvSv.#",
		"#.....vvvvvvv.#",
		"###############")

/datum/bot_scenario/duty/no_suit_for_the_holes/New()
	. = ..()
	duty_type = text2path("/datum/bot_duty/patch_hull")

/datum/bot_scenario/duty/no_suit_for_the_holes/setup()
	for(var/turf/T in markers["S"])
		bot_note_breach(T)

/datum/bot_scenario/duty/no_suit_for_the_holes/post_spawn()
	..()
	brain.eva_gearing_blocked_until = world.time + 5 MINUTES //it has just been turned away from the suits (gear_up_for_eva's own wait), as Jo Sandoval had

/datum/bot_scenario/duty/no_suit_for_the_holes/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/gave_up = 0
	for(var/line in transcript)
		if(findtext(line, "giving up on /datum/bot_goal/patch_hull"))
			gave_up++
	if(gave_up > 1)
		fail_reason = "gave up on [gave_up] holes one after the other with no suit to be had"
		return BOT_GYM_FAIL
	for(var/turf/T in markers["S"])
		if(!istype(T, /turf/open/space))
			fail_reason = "patched a hole with no suit"
			return BOT_GYM_FAIL
	return (gave_up && world.time >= start_time + 15 SECONDS) ? BOT_GYM_PASS : BOT_GYM_PENDING

// The last full gym's crowd (night 2026-12-05): the duty's pick of a hole slept 1.5 s in its route search, and the gym's tick, seeing the bot
// idle, started the duty a second time meanwhile. Both were past the five-minute rest before the first gave up and set it: two give-ups.
/datum/bot_scenario/duty/no_suit_for_the_holes/slow_pick
	name = "hull: three holes and no suit, the hole picked slowly as on a loaded server, and the engineer still gives up on the lot once"
	desc = "As above, with the duty's pick of a hole taking 1.5 s, as its route search did on a loaded server. The duty isn't started a second time while the first is still picking."

/datum/bot_scenario/duty/no_suit_for_the_holes/slow_pick/issue_goal()
	var/datum/bot_duty/D = bot_duty_of(duty_type)
	if(!length(GLOB.bot_hull_breaches) || world.time < brain.hull_work_blocked_until) //try_start(), goals/repair_hull.dm
		return
	sleep(1.5 SECONDS) //pick_breach()'s route search, as long as it took in the crowd
	var/turf/hole = brain.pick_breach()
	if(hole && brain.assign_goal(new /datum/bot_goal/patch_hull(hole, brain.repair_door_plan)))
		goal_attempts++
		log_line("[D.name]: started on [brain.current_goal ? brain.current_goal.type : "it"] (attempt [goal_attempts]/[max_goal_attempts])")

// ---------------------------------------------------------------------------------------------
// Looking in on an emitter (bot_departments.dm stand_over_engine)
// ---------------------------------------------------------------------------------------------

// Fin1205c run9, Alexis Byrne: the engineers' look at the running tesla went to the emitter by the nearest tile, the one in front of its muzzle,
// and he stood there for the 45 s watch with the emitter firing: five beams in six seconds, dead.
/datum/bot_scenario/watch_emitter_muzzle
	name = "engine: the look at a firing emitter isn't taken from in front of its muzzle"
	desc = "An emitter in an alcove, firing along the row, the only tile beside it open the one in front of its muzzle. The engineer sent to have a look at it doesn't stand there to be shot."
	job = "Station Engineer"
	time_limit = 30 SECONDS
	layout = list(
		"############",
		"#e.........#",
		"###........#",
		"###..B.....#",
		"############")
	var/obj/machinery/power/emitter/emitter

/datum/bot_scenario/watch_emitter_muzzle/setup()
	emitter = place("e", new /obj/machinery/power/emitter/anchored(first_marker("e")))
	emitter.dir = EAST
	emitter.state = 2 //EMITTER_WELDED (private to emitter.dm)
	emitter.active_power_usage = 0 //no wire under it here
	emitter.active = TRUE
	emitter.powered = TRUE
	bot_refresh_hazards()

/datum/bot_scenario/watch_emitter_muzzle/make_goal()
	return new /datum/bot_goal/stand_over_engine(emitter)

/datum/bot_scenario/watch_emitter_muzzle/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.getFireLoss() > 10 || bot.getBruteLoss() > 10)
		fail_reason = "was shot by the emitter it went to look at ([round(bot.getFireLoss())] burn)"
		return BOT_GYM_FAIL
	if(world.time < start_time + 25 SECONDS)
		return BOT_GYM_PENDING
	if(!emitter.last_shot)
		fail_reason = "the emitter never fired, so this proved nothing"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// With a side to stand at, it takes the look from there: the whole watch, and not a burn.
/datum/bot_scenario/watch_emitter_muzzle/from_the_side
	name = "engine: the look at a firing emitter in the open is taken from beside it, unhurt, to the end"
	desc = "An emitter firing along a hall with room beside it. The engineer comes along the hall towards its muzzle and stands to the side of it for the watch."
	time_limit = 70 SECONDS
	layout = list(
		"##############",
		"#............#",
		"#e...........#",
		"#............#",
		"#..........B.#",
		"##############")

/datum/bot_scenario/watch_emitter_muzzle/from_the_side/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.getFireLoss() > 10 || bot.getBruteLoss() > 10)
		fail_reason = "was shot by the emitter it went to look at ([round(bot.getFireLoss())] burn)"
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "goal /datum/bot_goal/stand_over_engine succeeded"))
			return emitter.last_shot ? BOT_GYM_PASS : BOT_GYM_FAIL
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// A powergamer's trip to the nanite chamber (goals/powergame.dm try_power_nanites(), get_nanites)
// ---------------------------------------------------------------------------------------------

/// A scientist's own exclusive job that never ends: it can't be dropped for a call.
/datum/bot_goal/bm8_wait/busy
	exclusive = TRUE
	doing = "a job that can't be left"

// Fin1205c, 12 runs: 20 of the 38 trips to the nanite chamber ended "nobody to put nanites in me" at the bot's first word, a call it couldn't make
// (one had gone out in the last five minutes, or the radio was dead after one nobody heard): it had walked there, climbed in and sat.
/datum/bot_scenario/powergame_nanites/no_call_to_make
	name = "powergame: a powergamer that can't ask Science just now doesn't walk to the chamber and climb in to sit"
	desc = "A powergamer with no nanites whose last call on the radio was a minute ago, so it can't make another yet. It set off for the chamber, got in, and gave up at once with nobody asked."
	time_limit = 30 SECONDS
	var/started_at = 0

/datum/bot_scenario/powergame_nanites/no_call_to_make/post_spawn()
	..()
	brain.next_call_time = world.time + 5 MINUTES //its last call was a minute ago

/datum/bot_scenario/powergame_nanites/no_call_to_make/issue_goal()
	if(started_at)
		return
	started_at = world.time
	INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, try_power_nanites))

/datum/bot_scenario/powergame_nanites/no_call_to_make/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!started_at)
		return BOT_GYM_PENDING
	if(bot_transcript_said("/datum/bot_goal/get_nanites") || istype(brain.current_goal, /datum/bot_goal/get_nanites))
		fail_reason = "set off for the nanite chamber with no call to make"
		return BOT_GYM_FAIL
	if(world.time < started_at + 15 SECONDS)
		return BOT_GYM_PENDING //try_power_nanites() may sleep in its route check: the rung's rest isn't what it will be till it's done
	var/rest = LAZYACCESS(brain.power_rests, "nanites") - world.time
	if(rest > 3 MINUTES || rest < 20 SECONDS)
		fail_reason = "the rung's rest is [round(rest / 600, 0.1)] minutes: not the short look-again it should be (it may not have got as far as the call check)"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Nobody comes, twice: the second wait is put off for longer than the first.
/datum/bot_scenario/powergame_nanites/nobody_comes
	name = "powergame: nobody in Science comes for the nanites, and the next try is put off longer each time"
	desc = "A powergamer in the nanite chamber and a scientist who is stuck on a job of its own and can't come. It gives up, and the next time round (the rest run out) it gives up again; the second rest has to be longer than the first, not another eight minutes."
	time_limit = 240 SECONDS
	var/phase = 0
	var/first_rest = 0
	var/second_rest = 0

/datum/bot_scenario/powergame_nanites/nobody_comes/post_spawn()
	..()
	scientist.bot_brain?.assign_goal(new /datum/bot_goal/bm8_wait/busy())

/datum/bot_scenario/powergame_nanites/nobody_comes/issue_goal()
	if(phase)
		return
	phase = 1
	INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, try_power_nanites))

/datum/bot_scenario/powergame_nanites/nobody_comes/proc/give_ups()
	. = 0
	for(var/line in transcript)
		if(findtext(line, "giving up on /datum/bot_goal/get_nanites"))
			.++

/datum/bot_scenario/powergame_nanites/nobody_comes/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/n = give_ups()
	if(phase == 1 && n >= 1)
		first_rest = LAZYACCESS(brain.power_rests, "nanites") - world.time
		phase = 2 //the rest has run out
		brain.power_rests = null
		brain.next_call_time = 0
		brain.radio_dead_until = 0
		INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, try_power_nanites))
	else if(phase == 2 && n >= 2)
		second_rest = LAZYACCESS(brain.power_rests, "nanites") - world.time
		if(second_rest < first_rest * 1.5)
			fail_reason = "the second rest was [round(second_rest / 600, 0.1)] minutes after the first's [round(first_rest / 600, 0.1)]: no longer"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// The wait for Genetics that nobody answers, twice: the second rest is longer than the first.
/datum/bot_scenario/powergame_genes_nobody_comes
	name = "powergame: waiting on Genetics that never comes, the next ask is put off longer each time"
	desc = "A powergamer that asked Genetics for a power and stands where it said it would be, with nobody to come. It gives up, and when the rest has run out and it asks again and gives up again, the second rest has to be longer than the first, not another eight minutes."
	job = "Assistant"
	time_limit = 240 SECONDS
	layout = list(
		"######",
		"#B...#",
		"######")
	/// The wait to give; the pills one is the same wait for Chemistry.
	var/goal_type = /datum/bot_goal/await_activator
	var/rung = "genes"
	var/phase = 0
	var/first_rest = 0

/datum/bot_scenario/powergame_genes_nobody_comes/post_spawn()
	brain.set_playstyle(BOT_STYLE_POWERGAMER)

/datum/bot_scenario/powergame_genes_nobody_comes/proc/ask()
	LAZYSET(brain.power_rests, rung, world.time + 8 MINUTES) //as try_power_genes() / try_power_heals() set it on the way in
	brain.assign_goal(new goal_type())

/datum/bot_scenario/powergame_genes_nobody_comes/issue_goal()
	if(phase)
		return
	phase = 1
	INVOKE_ASYNC(src, PROC_REF(ask))

/datum/bot_scenario/powergame_genes_nobody_comes/proc/give_ups()
	. = 0
	for(var/line in transcript)
		if(findtext(line, "giving up on [goal_type]"))
			.++

/datum/bot_scenario/powergame_genes_nobody_comes/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/n = give_ups()
	if(phase == 1 && n >= 1)
		first_rest = LAZYACCESS(brain.power_rests, rung) - world.time
		phase = 2 //the rest has run out
		INVOKE_ASYNC(src, PROC_REF(ask))
	else if(phase == 2 && n >= 2)
		var/second_rest = LAZYACCESS(brain.power_rests, rung) - world.time
		if(second_rest < first_rest * 1.5)
			fail_reason = "the second rest was [round(second_rest / 600, 0.1)] minutes after the first's [round(first_rest / 600, 0.1)]: no longer"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/powergame_genes_nobody_comes/pills
	name = "powergame: waiting on Chemistry that never comes, the next ask is put off longer each time"
	desc = "The same wait for heal pills from Chemistry."
	goal_type = /datum/bot_goal/await_activator/pills
	rung = "heals"

// ---------------------------------------------------------------------------------------------
// A cracked vending machine still standing (goals/engineering_projects.dm rebuild_machine)
// ---------------------------------------------------------------------------------------------

// Fin1205c: "rebuild_machine failed (target: the Getmore Chocolate Corp @ nonexistent location)", Pwr Game Vendor, Space Cola Vendor (the bar's
// cola/random and snack/random machines): the engineer took the cracked vendor apart, picked up its board and its restocking unit, and the
// job was called failed in the same breath. The plain one below is the control: it worked.
/datum/bot_scenario/duty/machine_wreck/cracked_vendor
	name = "rebuild: a cracked vending machine still standing is taken apart and put back, not left in pieces"
	desc = "A snack vendor that stands with its screen cracked. The engineer opens the panel, takes it apart, and puts the frame, board, parts and restocking unit together again."
	machine_type = /obj/machinery/vending/snack

/datum/bot_scenario/duty/machine_wreck/cracked_vendor/wreck(obj/machinery/M, turf/T)
	M.obj_break("bomb") //cracked, and still standing

/// Done is the goal's own word for it, not the machine standing there (it stands there cracked from the start).
/datum/bot_scenario/duty/machine_wreck/cracked_vendor/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("giving up on /datum/bot_goal/rebuild_machine"))
		fail_reason = "gave the job up, the machine is [machine_back(first_marker("M"), machine_type) ? "standing" : "in pieces"]"
		return BOT_GYM_FAIL
	for(var/obj/machinery/M in first_marker("M"))
		if(!QDELETED(M) && (M.stat & BROKEN))
			return BOT_GYM_PENDING //not yet taken apart and put together
	return (bot_transcript_said("goal /datum/bot_goal/rebuild_machine succeeded") && machine_back(first_marker("M"), machine_type)) ? BOT_GYM_PASS : BOT_GYM_PENDING

/// One of the brands a "random" vendor comes up as: the board builds the kind's base type, so what comes out isn't the type that stood there.
/datum/bot_scenario/duty/machine_wreck/cracked_vendor/brand
	name = "rebuild: a cracked vending machine of one of the brands comes out as the kind's base machine, and that's the job done"
	desc = "A cola vendor of the Space Cola brand, cracked. Its board builds the plain cola vendor. The engineer put it back and called the job failed, because what stood there was not the brand it had been."
	machine_type = /obj/machinery/vending/cola/red

/// Bot Shift night4 run2, Jean Kovac: the power cell inside the tablet computer in its bag counted as the soda dispenser's. It put the rest of
/// the parts in, found no cell to put in and gave the job up, four times.
/datum/bot_scenario/duty/machine_wreck/no_cell
	name = "rebuild: a soda dispenser with its cell gone and a tablet computer in the engineer's bag, it fetches a cell and builds it"
	desc = "A destroyed soda dispenser with its power cell taken away, a spare cell a few tiles off, and a tablet computer in the engineer's bag. The cell inside the tablet isn't one it can put in."
	machine_type = /obj/machinery/chem_dispenser/drinks

/datum/bot_scenario/duty/machine_wreck/no_cell/setup()
	..()
	for(var/turf/T in markers["M"])
		for(var/obj/item/stock_parts/cell/C in range(1, T))
			qdel(C)
	for(var/turf/T in markers["p"])
		new /obj/item/stock_parts/cell/high(T)

/datum/bot_scenario/duty/machine_wreck/no_cell/post_spawn()
	..()
	var/obj/item/storage/backpack/bag = bot.back
	if(istype(bag))
		new /obj/item/modular_computer/tablet/preset/cheap(bag)

/datum/bot_scenario/duty/machine_wreck/no_cell/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("giving up on /datum/bot_goal/rebuild_machine"))
		fail_reason = "gave the job up with the spare cell lying there"
		return BOT_GYM_FAIL
	return ..()



// ---------------------------------------------------------------------------------------------
// At a door asking to be let in, with no call to be made (goals/repair_damage.dm ask_ai_for_door)
// ---------------------------------------------------------------------------------------------

/// No AI, and the call for somebody with access can't go out: its last let-in call was a minute ago. The wait for somebody walking over
/// was ninety seconds on a call nobody heard.
/datum/bot_scenario/duty/wall/behind_door/no_ai/no_call_to_make
	name = "repairs: at a door to be let in with no AI and no call to be made, it doesn't wait ninety seconds for somebody who was never called"
	desc = "The locked room with no AI aboard, and the engineer's last call to be let in was a minute ago, so it can't make another yet. It stood at the door the full ninety seconds of the wait for somebody to come."
	time_limit = 200 SECONDS
	var/at_door = 0
	station_wide = TRUE //no AI anywhere for it: another arena's AI, by name and alone, would be asked

/datum/bot_scenario/duty/wall/behind_door/no_ai/no_call_to_make/post_spawn()
	..()
	brain.next_let_out_call = world.time + 2 MINUTES

/datum/bot_scenario/duty/wall/behind_door/no_ai/no_call_to_make/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/datum/bot_goal/G = brain.current_goal
	if(!at_door && G?.ask_door_step)
		at_door = world.time //the goal that's to get it in is on: the walk to the door is a few seconds of it
	if(bot_transcript_said("called for a locked in"))
		fail_reason = "a call went out, so this proved nothing"
		return BOT_GYM_FAIL
	if(!at_door)
		return BOT_GYM_PENDING
	if(bot_transcript_said("and nobody did"))
		var/waited = world.time - at_door
		if(waited > 40 SECONDS)
			fail_reason = "stood at the door [round(waited / 10)] s before giving up with nobody called"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	if(world.time > at_door + 100 SECONDS)
		fail_reason = "still at the door after 100 s with nobody called"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// A paced step that was asleep in a click when its goal was dropped (tend_hydroponics.dm paced/continue_clicks())
// ---------------------------------------------------------------------------------------------

/// A click, a second's wait on a timer, and then a click that takes a moment (a search for a mark, a pause) and has nothing more to do.
/datum/bot_step/paced/bm8_slow_click
	var/clicked_once = FALSE

/datum/bot_step/paced/bm8_slow_click/do_click(datum/bot_brain/bot)
	if(!clicked_once)
		clicked_once = TRUE
		wait_for = 10
		return TRUE
	sleep(15)
	return FALSE

/datum/bot_goal/bm8_slow_click
	doing = "a job with a slow click in it"

/datum/bot_goal/bm8_slow_click/resolve_target(datum/bot_brain/bot)
	target = bot.owner

/datum/bot_goal/bm8_slow_click/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/bm8_test/S = new
	S.steps = list(new /datum/bot_step/paced/bm8_slow_click())
	return list(S)

// Fin1205b run3, Blake Ferreira, a traitor stalking the Captain: the stalk step was in a click (a search for the mark) when a locked-in call
// was answered and "dropping traitor_kill/lift - the door's open" put a walk in its place. The click came back, the step ended with SUCCESS
// and advance_goal_step() gave that to whatever the bot was on: the strike step began under the walk_up_to goal ("undefined proc or verb
// victim()", and "undefined variable sword", the timer chain gone).
/datum/bot_scenario/paced_step_wakes_after_its_goal_is_dropped
	name = "goals: a paced step that wakes after its goal was dropped doesn't end the goal that took its place"
	desc = "An engineer is on a goal whose step waits a second and then makes a click that takes a second and a half. An urgent duty drops the goal during that click and starts another. The first step's SUCCESS came back to the second goal, which ended as done in the tick."
	time_limit = 10 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/datum/bot_goal/second
	var/swapped_at = 0

/datum/bot_scenario/paced_step_wakes_after_its_goal_is_dropped/issue_goal()
	if(swapped_at)
		return //the scenario's own once: the gym's re-issue after the goal is gone would hide the bug
	INVOKE_ASYNC(src, PROC_REF(play_it))

/datum/bot_scenario/paced_step_wakes_after_its_goal_is_dropped/proc/play_it()
	INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, assign_goal), new /datum/bot_goal/bm8_slow_click())
	sleep(14) //the timer went at 10: the click is a few tenths in
	brain.drop_goals("something can't wait")
	second = new /datum/bot_goal/bm8_wait()
	swapped_at = world.time
	if(!brain.assign_goal(second))
		fail_reason = "the second goal wasn't taken on"

/datum/bot_scenario/paced_step_wakes_after_its_goal_is_dropped/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(fail_reason)
		return BOT_GYM_FAIL
	if(!swapped_at)
		return BOT_GYM_PENDING
	if(brain.current_goal != second)
		fail_reason = "the goal that took the dropped one's place was ended [round((world.time - swapped_at) / 10, 0.1)] s in: the dropped step's result landed on it"
		return BOT_GYM_FAIL
	return world.time >= swapped_at + 30 ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// The plutonium core and the supermatter sliver (goals/traitor_objectives.dm). Letters: N the station's self-destruct, c a crowbar, k a
// welder, M a supermatter crystal.
// ---------------------------------------------------------------------------------------------

/// The user's ruling (2026-12-05): traitors had no bot code for "steal the plutonium core" and did nothing about it all shift.
/datum/bot_scenario/duty/traitor/plutonium_core
	name = "traitor takes the plutonium core out of the self-destruct with the kit"
	desc = "The objective's kit in the bag (the special screwdriver and the core container), a crowbar and a welder on the floor, and the station's self-destruct across the room. Screws out, panel off, inner plate cut and pried off, and the core goes into the container, a tool at a time."
	layout = list(
		"##########",
		"#B.c.k...#",
		"#.......N#",
		"##########")
	time_limit = 150 SECONDS

/datum/bot_scenario/duty/traitor/plutonium_core/setup()
	for(var/turf/T in markers["N"])
		place("N", new /obj/machinery/nuclearbomb/selfdestruct(T))
	for(var/turf/T in markers["k"])
		place("k", new /obj/item/weldingtool/largetank(T))

/datum/bot_scenario/duty/traitor/plutonium_core/post_spawn()
	..()
	set_steal_objective(/obj/item/nuke_core)
	brain.being_issued_kit = TRUE //the objective's kit, as add_antag_datum() hands it out (bot_round_type.dm)
	bot.equip_in_one_of_slots(new /obj/item/storage/box/syndie_kit/nuke, list("backpack" = ITEM_SLOT_BACKPACK))
	brain.being_issued_kit = FALSE

/datum/bot_scenario/duty/traitor/plutonium_core/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/item/nuke_core_container/box = locate() in bot.GetAllContents()
	if(!box?.core)
		return BOT_GYM_PENDING
	var/obj/machinery/nuclearbomb/N = first_placed("N")
	if(world.time - start_time < 15 SECONDS) //the kit's screwdriver is quick: 20 s in all, walking included
		fail_reason = "the core out in [(world.time - start_time) / 10] s: quicker than the tools take"
		return BOT_GYM_FAIL
	return (N?.deconstruction_state == NUKESTATE_CORE_REMOVED) ? BOT_GYM_PASS : BOT_GYM_PENDING

/// The user's ruling (2026-12-05): traitors had no bot code for "steal a sliver of a supermatter crystal".
/datum/bot_scenario/duty/traitor/supermatter_sliver
	name = "traitor scrapes a sliver off the supermatter with the kit, and never touches it"
	desc = "The objective's kit in the bag (scalpel, tongs and bin) and a supermatter crystal across the room. The scalpel takes a sliver off, the tongs pick it up, and the tongs go into the bin. Nobody's dusted."
	layout = list(
		"##########",
		"#B.......#",
		"#.......M#",
		"##########")
	time_limit = 90 SECONDS

/datum/bot_scenario/duty/traitor/supermatter_sliver/setup()
	for(var/turf/T in markers["M"])
		place("M", new /obj/machinery/power/supermatter_crystal(T))

/datum/bot_scenario/duty/traitor/supermatter_sliver/post_spawn()
	..()
	set_steal_objective(/obj/item/nuke_core/supermatter_sliver)
	brain.being_issued_kit = TRUE //the objective's kit, as add_antag_datum() hands it out (bot_round_type.dm)
	bot.equip_in_one_of_slots(new /obj/item/storage/box/syndie_kit/supermatter, list("backpack" = ITEM_SLOT_BACKPACK))
	brain.being_issued_kit = FALSE

/datum/bot_scenario/duty/traitor/supermatter_sliver/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/item/nuke_core_container/supermatter/bin = locate() in bot.GetAllContents()
	if(!bin?.sliver)
		return BOT_GYM_PENDING
	if(world.time - start_time < 6 SECONDS)
		fail_reason = "the sliver in the bin in [(world.time - start_time) / 10] s: quicker than the scalpel takes"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS


/// Bot Shift night2 run12, Quinn Larsen: an atmos tech cuffed in a brig cell set off for every air alarm the station pushed to it and gave
/// each up on "no path", 21 times in 13 minutes.
/datum/bot_scenario/cuffed_alarm
	name = "atmos: a cuffed atmos tech hears the station's air alarms and goes for none of them"
	desc = "An atmos tech in cuffs. The station pushes it an air alarm, and it doesn't take the job on. Out of the cuffs, the next alarm is looked at."
	job = "Atmospheric Technician"
	time_limit = 10 SECONDS
	layout = list(
		"#####",
		"#.B.#",
		"#####")
	var/uncuffed_at = 0

/datum/bot_scenario/cuffed_alarm/make_goal()
	return null

/datum/bot_scenario/cuffed_alarm/post_spawn()
	bot.handcuffed = new /obj/item/restraints/handcuffs(bot)
	bot.update_handcuffed()

/datum/bot_scenario/cuffed_alarm/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time < start_time + 1 SECONDS)
		return BOT_GYM_PENDING
	if(!uncuffed_at)
		brain.triggerAlarm("Atmosphere", arena_area, null, null)
		if(bot_transcript_said("clean_contamination"))
			fail_reason = "took on an air alarm in its cuffs"
			return BOT_GYM_FAIL
		QDEL_NULL(bot.handcuffed)
		bot.update_handcuffed()
		uncuffed_at = world.time
		return BOT_GYM_PENDING
	brain.triggerAlarm("Atmosphere", arena_area, null, null)
	if(bot_transcript_said("clean_contamination"))
		return BOT_GYM_PASS
	fail_reason = "out of the cuffs, never looked at the alarm either"
	return BOT_GYM_FAIL


/// Bot Shift night2 run6, Cam Oyelaran: a saboteur set off for the radiation suit closet in a lab it had no way into, four times in 18
/// minutes. Each time the engine part that needed the suit was picked again.
/datum/bot_scenario/rad_suit_not_got
	name = "sabotage: a radiation suit it went for and couldn't get doesn't count for a while"
	desc = "A radiation suit on the floor it knows of. Its suit-up step's fetch came back with none, and the suit no longer counts as one it can get, so the parts in among the crystal's radiation aren't picked again straight away."
	job = "Assistant"
	time_limit = 5 SECONDS
	layout = list(
		"#####",
		"#B.r#",
		"#####")

/datum/bot_scenario/rad_suit_not_got/make_goal()
	return null

/datum/bot_scenario/rad_suit_not_got/post_spawn()
	new /obj/item/clothing/suit/radiation(first_marker("r"))

/datum/bot_scenario/rad_suit_not_got/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time < start_time + 1 SECONDS)
		return BOT_GYM_PENDING
	brain.glance_at_items()
	if(!brain.find_rad_suit())
		fail_reason = "SETUP: doesn't know of the suit on the floor"
		return BOT_GYM_FAIL
	var/datum/bot_step/suit_up_for_rads/step = new
	step.fetched = TRUE
	if(step.execute(brain) != GOAL_STEP_FAIL)
		fail_reason = "SETUP: the step didn't fail with no suit fetched"
		return BOT_GYM_FAIL
	if(brain.find_rad_suit())
		fail_reason = "still counts the suit it couldn't get"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS
