// Bot gym scenarios from the 2026-12-01 bot review, area "science": R&D, toxins, anomalies, xenobiology, nanites, genetics, robotics and mech building.
//
// Each scenario here proves one behaviour fix of the review: it fails on the code before the fix and passes after
// (tools/bot_gym/ab_gym.sh). Anything only the fix adds is reached by name (text2path(), GLOB.vars[]) so the "before" build compiles.

// ---------------------------------------------------------------------------------------------
// The experimentor (goals/experimentor.dm)
// ---------------------------------------------------------------------------------------------

/// Three different spare parts lying together, twenty tiles from the machine: one trip and one sitting for all three. Before the fix a
/// scientist took one part a trip (bm5_ev1, every run with a Scientist: seven or eight round trips in nine minutes).
/// Letters: M the machine, C an R&D console, q a capacitor, l a micro-laser, b a matter bin.
/datum/bot_scenario/duty/experimentor/batch
	name = "science: spare parts lying together all go to the experimentor in one trip and one sitting"
	desc = "A capacitor, a micro-laser and a matter bin in a heap at one end, the machine at the other. The scientist takes all three over, runs their tests in a single sitting, and doesn't go back for them a part at a time."
	time_limit = 150 SECONDS
	layout = list(
		"##############################",
		"#B.qlb...............MC.....#",
		"#............................#",
		"##############################")
	/// The run_experiment goals the bot has had, one per trip to the machine.
	var/list/sittings

/datum/bot_scenario/duty/experimentor/batch/setup()
	..()
	for(var/turf/T in markers["l"])
		place("l", new /obj/item/stock_parts/micro_laser(T))
	for(var/turf/T in markers["b"])
		place("b", new /obj/item/stock_parts/matter_bin(T))
	for(var/part_type in list(/obj/item/stock_parts/capacitor, /obj/item/stock_parts/micro_laser, /obj/item/stock_parts/matter_bin))
		GLOB.bot_experiment_notes -= part_type
		GLOB.bot_experiment_findings -= part_type
	var/obj/machinery/rnd/experimentor/machine = first_placed("M")
	if(machine)
		machine.badThingCoeff = 100 //no malfunctions: it's the trips that are being counted, not the machine's temper

/datum/bot_scenario/duty/experimentor/batch/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/datum/bot_goal/now = brain.current_goal
	if(istype(now, /datum/bot_goal/run_experiment) && !(now in sittings))
		LAZYADD(sittings, now)
	var/tried = 0
	for(var/part_type in list(/obj/item/stock_parts/capacitor, /obj/item/stock_parts/micro_laser, /obj/item/stock_parts/matter_bin))
		if(LAZYLEN(GLOB.bot_experiment_notes[part_type]))
			tried++
	if(tried < 3)
		return BOT_GYM_PENDING
	if(length(sittings) > 1)
		fail_reason = "went to the machine [length(sittings)] times for three parts"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS
