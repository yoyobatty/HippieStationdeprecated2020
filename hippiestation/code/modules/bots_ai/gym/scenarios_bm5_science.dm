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

// ---------------------------------------------------------------------------------------------
// Slime extracts (goals/xeno_extracts.dm)
// ---------------------------------------------------------------------------------------------

/// Hands full and the bag full, an extract lying about, and the beaker, plasma and dropper to find: it needs the beaker and the plasma
/// through the grinder first, then the dropper, and only then the extract. Done in the old order (extract, beaker, plasma, dropper) it
/// needed three things in two hands, set one down to take the next, and went back for it until the stage ran out of tries (bm5_ev1 run8,
/// Toni Achebe: the purple extract given up four times in eleven minutes). Letters: e the metal extract on the floor, G a grinder,
/// h a sheet of plasma, b an empty beaker, d a dropper, N a protolathe.
/datum/bot_scenario/duty/xeno_extract_metal/hands_full
	name = "xenobiology: hands and bag full, it still sets off the extract without setting things down and going back for them"
	desc = "A spare extract and a flashlight in its hands, a bag with no room, a metal extract on the floor, a grinder, plasma, a beaker and a dropper. The extract is set off in one go: no stage given up, no extract or sheet left on the floor to go back for."
	time_limit = 150 SECONDS
	kit_hands = list(/obj/item/slime_extract/green, /obj/item/flashlight)
	kit_backpack = list(/obj/item/crowbar, /obj/item/crowbar, /obj/item/crowbar, /obj/item/crowbar, /obj/item/crowbar, /obj/item/crowbar, /obj/item/crowbar, /obj/item/crowbar, /obj/item/crowbar, /obj/item/crowbar, /obj/item/pen)
	layout = list(
		"###########",
		"#B..e..G..#",
		"#..h.b.d..#",
		"#........N#",
		"###########")

/datum/bot_scenario/duty/xeno_extract_metal/hands_full/setup()
	for(var/turf/T in markers["e"])
		place("e", new /obj/item/slime_extract/metal(T))
	for(var/turf/T in markers["G"])
		place("G", new /obj/machinery/reagentgrinder(T))
	for(var/turf/T in markers["h"])
		place("h", new /obj/item/stack/sheet/mineral/plasma(T, 3))
	for(var/turf/T in markers["b"])
		place("b", new /obj/item/reagent_containers/glass/beaker(T))
	for(var/turf/T in markers["d"])
		place("d", new /obj/item/reagent_containers/dropper(T))
	for(var/turf/T in markers["N"])
		lathe = new(T)
		place("N", lathe)

/datum/bot_scenario/duty/xeno_extract_metal/hands_full/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.xeno_extract_rest_until) //set only when an errand with the extracts is given up
		fail_reason = "gave up on the extract"
		return BOT_GYM_FAIL
	var/datum/component/material_container/stores = lathe?.materials?.mat_container
	return stores?.amount(MAT_METAL) ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// The RPED round (goals/rnd_bench.dm)
// ---------------------------------------------------------------------------------------------

/// A wrench in the other hand while the RPED goes round the machines: the screwdriver has to come out for each panel, and with the RPED
/// in one hand and a wrench in the other the RPED was put on the floor for every draw of the screwdriver and picked up again for the
/// next click (bm5_ev1 run8, Ollie Strand: 33 pickups of the RPED in four minutes). The wrench goes away first; the RPED stays in the
/// hand till the round's done and it's put down on the table.
/datum/bot_scenario/duty/bench/round/busy_hand
	name = "upgrades: a wrench in its other hand is put away, and the RPED isn't put on the floor for each machine"
	desc = "The upgrade round of two rechargers, a cell charger and the lathe, with a wrench in the bot's off hand. The wrench goes in the bag before the round, and the RPED stays in the hand between machines."
	kit_hands = list(/obj/item/wrench)
	/// Times the RPED left the bot's hands.
	var/rped_drops = 0

/datum/bot_scenario/duty/bench/round/busy_hand/post_spawn()
	..()
	for(var/obj/item/storage/part_replacer/R in world)
		if(in_arena(get_turf(R)))
			RegisterSignal(R, COMSIG_ITEM_DROPPED, PROC_REF(rped_dropped))

/datum/bot_scenario/duty/bench/round/busy_hand/proc/rped_dropped(datum/source, mob/user)
	SIGNAL_HANDLER
	rped_drops++

/datum/bot_scenario/duty/bench/round/busy_hand/check()
	. = ..()
	// Once down on the table at the end, and once more for the pick-up from the lathe if it set it down for something on the way
	if(. == BOT_GYM_PASS && rped_drops > 3)
		fail_reason = "the RPED left its hands [rped_drops] times"
		return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// Toxins (goals/toxins.dm)
// ---------------------------------------------------------------------------------------------

/// A stage that keeps failing: the lab rests longer after each round of failures, and is given up for the shift after the fourth. The lab
/// is the station's, so this runs the lab's own bookkeeping on a lab of its own and nothing else (bm5_ev1: one scientist failed stage 10
/// nine times in three rounds in run1, a traitor scientist stage 1 twelve times in four rounds in run2, a five-minute rest each time).
/datum/bot_scenario/toxins_failures
	name = "toxins: a stage that keeps failing is rested longer each round, and given up for the shift after four"
	desc = "No bomb is built: the lab's record of failed tries is fed twelve failures, three to a round. The rest after each round is longer than the one before, and after the fourth round the lab is left alone."
	job = "Scientist"
	time_limit = 15 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")

/datum/bot_scenario/toxins_failures/make_goal()
	return null //the scenario drives it

/datum/bot_scenario/toxins_failures/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/datum/bot_toxins/lab = new
	STOP_PROCESSING(SSprocessing, lab) //not the station's, and nothing to forget
	var/list/rests = list()
	for(var/round in 1 to 4)
		for(var/try_number in 1 to 3)
			lab.failed(brain)
		rests += max(0, lab.rest_until - world.time)
	var/gave_up = lab.finished
	qdel(lab)
	if(!gave_up)
		fail_reason = "still going at the lab after four rounds of failures"
		return BOT_GYM_FAIL
	if(rests[2] <= rests[1] || rests[3] <= rests[2])
		fail_reason = "rested [english_list(rests)] ds after rounds one to four: no longer each time"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS
