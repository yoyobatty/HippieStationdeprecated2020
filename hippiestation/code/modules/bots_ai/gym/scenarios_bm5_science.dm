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
	/// The RPED whose drops are counted.
	var/obj/item/storage/part_replacer/watched

/datum/bot_scenario/duty/bench/round/busy_hand/post_spawn()
	..()
	for(var/obj/item/storage/part_replacer/R in world)
		if(in_arena(get_turf(R)))
			watched = R
			RegisterSignal(R, COMSIG_ITEM_DROPPED, PROC_REF(rped_dropped))

/datum/bot_scenario/duty/bench/round/busy_hand/proc/rped_dropped(datum/source, mob/user)
	SIGNAL_HANDLER
	rped_drops++

/// Stops counting once the run's over: the round's own put-down of the RPED at the end is nothing to the verdict.
/datum/bot_scenario/duty/bench/round/busy_hand/proc/stop_watching()
	if(watched)
		UnregisterSignal(watched, COMSIG_ITEM_DROPPED)
		watched = null

/datum/bot_scenario/duty/bench/round/busy_hand/check()
	. = ..()
	// Once down on the table at the end, and once more for the pick-up from the lathe if it set it down for something on the way
	if(. == BOT_GYM_PASS && rped_drops > 3)
		fail_reason = "the RPED left its hands [rped_drops] times"
		. = BOT_GYM_FAIL
	if(. != BOT_GYM_PENDING)
		stop_watching()

/datum/bot_scenario/duty/bench/round/busy_hand/release_run()
	stop_watching()
	return ..()

// ---------------------------------------------------------------------------------------------
// Anomalies (goals/anomalies.dm)
// ---------------------------------------------------------------------------------------------

/// A flux anomaly behind a wall with no door: no kit fetched, no walk started, no give-up. Before the fix the scientist went for the
/// analyser and signaller, found "no path", gave the goal up and tried again two minutes later (bm5_ev1 run6, Jean Kovac and Skyler Voss,
/// a flux anomaly in the engine room). Letters: Z the anomaly.
/datum/bot_scenario/duty/anomaly_flux/walled_off
	name = "science: a flux anomaly it has no way to isn't gone after, and the goal isn't started to be given up"
	desc = "A flux anomaly in a room with no door, an analyser and a signaller in the bag. The scientist leaves it alone: no goal is started and given up."
	time_limit = 12 SECONDS
	layout = list(
		"#########",
		"#B..#...#",
		"#...#.Z.#",
		"#...#...#",
		"#########")

/datum/bot_scenario/duty/anomaly_flux/walled_off/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.anomaly_rest_until)
		fail_reason = "went for an anomaly it couldn't reach and gave the goal up"
		return BOT_GYM_FAIL
	return world.time - start_time > 8 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Nanites (goals/nanites.dm)
// ---------------------------------------------------------------------------------------------

/// A nanite chamber console the operator has no way to (a wall, no door), with a volunteer on the chamber's side who could get in: no goal
/// is started and given up. Before the fix the scientist set off for the console, found no path, gave up, and went again three minutes
/// later (bm5_ev1 run6, Jean Kovac shut in Chemistry: five give-ups on the console). Run by name: whether anybody has nanites is station-wide.
/// Letters: N the chamber, K its console, C the volunteer.
/datum/bot_scenario/duty/nanites_unreachable
	name = "science: a nanite console it has no way to isn't gone for, with a volunteer there who could get in"
	desc = "The chamber and its console behind a wall with no door, a volunteer beside them. The scientist leaves it: no goal is started and given up."
	duty_type = /datum/bot_duty/nanites
	job = "Scientist"
	time_limit = 15 SECONDS
	layout = list(
		"##########",
		"#B...#NK.#",
		"#....#..C#",
		"##########")
	var/mob/living/carbon/human/volunteer

/datum/bot_scenario/duty/nanites_unreachable/setup()
	place("N", new /obj/machinery/nanite_chamber(first_marker("N")))
	var/obj/machinery/computer/nanite_chamber_control/K = place("K", new /obj/machinery/computer/nanite_chamber_control(first_marker("K")))
	K.find_chamber()
	SSresearch.science_tech.research_node_id("nanite_base", TRUE)

/datum/bot_scenario/duty/nanites_unreachable/post_spawn()
	..()
	volunteer = second_bot(first_marker("C"), "Vera Volunteer")
	GLOB.bot_crew_members |= volunteer

/datum/bot_scenario/duty/nanites_unreachable/release_run()
	GLOB.bot_crew_members -= volunteer
	return ..()

/datum/bot_scenario/duty/nanites_unreachable/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.nanite_blocked_until) //set only when a nanite errand is given up
		fail_reason = "went for a console it couldn't reach and gave the goal up"
		return BOT_GYM_FAIL
	return world.time - start_time > 10 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/// A spare part in a room with no door while the machine is reachable: no fetch, no give-up (bm5_ev1: "no path to the plating
/// (Experimentation Lab)" and "couldn't find a target for take_item/exact", then five minutes' rest, again and again). Letters as the
/// other experimentor scenarios: M the machine, C the console, q a capacitor.
/datum/bot_scenario/duty/experimentor/walled_off
	name = "science: a spare part in a room it has no way into isn't fetched for the experimentor"
	desc = "The machine and its console on the bot's side, a capacitor behind a wall with no door. The scientist leaves the part: no goal is started and given up."
	time_limit = 12 SECONDS
	layout = list(
		"###########",
		"#B..M#.q..#",
		"#...C#....#",
		"###########")

/datum/bot_scenario/duty/experimentor/walled_off/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.experiment_blocked_until) //set only when a sitting is given up
		fail_reason = "went for a part it couldn't reach and gave the goal up"
		return BOT_GYM_FAIL
	return world.time - start_time > 8 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Xenobiology (goals/xenobiology.dm)
// ---------------------------------------------------------------------------------------------

/// The slime console behind a wall with no door, the cubes on the bot's side: no fetch of the box, no walk, no give-up (bm5_ev1 run12: the
/// processor given up four times, "no path to the floor (Xenobiology Lab)"). Letters as the other slime scenarios: X the console, y a slime
/// behind glass, k the cubes, n the camera.
/datum/bot_scenario/duty/slimes/walled_off
	name = "xenobiology: a slime console it has no way to isn't gone for, with the cubes in reach"
	desc = "The cubes on the bot's side, the console and the pen behind a wall with no door. The scientist leaves the lab alone: no goal is started and given up."
	time_limit = 12 SECONDS
	layout = list(
		"###########",
		"#B.k#..X..#",
		"#...#wwwww#",
		"#...#y...n#",
		"###########")

/datum/bot_scenario/duty/slimes/walled_off/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.xeno_blocked_until) //set when an errand in the lab is given up
		fail_reason = "went for a console it couldn't reach and gave the goal up"
		return BOT_GYM_FAIL
	return world.time - start_time > 8 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Vending machines Cargo was told about (goals/rped_rounds.dm)
// ---------------------------------------------------------------------------------------------

/// A nearly empty vending machine that's then destroyed is no longer on the list of ones to restock. The list holds it strongly, and one
/// destroyed with nobody to look at it stayed there until the garbage collector gave up and hard-deleted it.
/datum/bot_scenario/vendor_destroyed
	name = "cargo: a vending machine on the restock list that's destroyed leaves the list"
	desc = "A vending machine put on the list of nearly empty ones, then destroyed. It's off the list."
	job = "Cargo Technician"
	time_limit = 15 SECONDS
	layout = list(
		"#####",
		"#B.V#",
		"#####")

/datum/bot_scenario/vendor_destroyed/make_goal()
	return null //the scenario drives it

/datum/bot_scenario/vendor_destroyed/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/low = GLOB.vars["bot_vendors_low"]
	var/obj/machinery/vending/V = first_placed("V")
	if(QDELETED(V) || !islist(low))
		return BOT_GYM_PENDING
	low[V] = world.time
	qdel(V)
	if(V in low)
		low -= V //the next run's own look, not this one's
		fail_reason = "the destroyed machine is still on the restock list"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Asked into the nanite chamber with nobody to work the console: it lets itself out. The waits inside don't count against the step's
/// clicks, so before the fix it sat shut in until somebody opened the machine, with the operator dead or gone. Run by name (the
/// chamber is station-wide state). Letters: N the chamber.
/datum/bot_scenario/nanite_sitter_forgotten
	name = "science: asked into the nanite chamber and the operator never comes, it lets itself out"
	desc = "The bot is asked to step into the chamber and nobody works the console. After a minute it opens the machine and gets out."
	job = "Scientist"
	time_limit = 100 SECONDS
	layout = list(
		"#######",
		"#B..N.#",
		"#######")
	var/was_in = FALSE

/datum/bot_scenario/nanite_sitter_forgotten/setup()
	place("N", new /obj/machinery/nanite_chamber(first_marker("N")))

/datum/bot_scenario/nanite_sitter_forgotten/make_goal()
	return new /datum/bot_goal/step_into_chamber(first_placed("N"), bot) //its own operator: the step never looks at them

/datum/bot_scenario/nanite_sitter_forgotten/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/nanite_chamber/N = first_placed("N")
	if(bot.loc == N)
		was_in = TRUE
	if(was_in && isturf(bot.loc))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Limbs for Medbay (bot_collabs.dm, the roboticist's duty)
// ---------------------------------------------------------------------------------------------

/// Medbay already has the set, loose: the roboticist doesn't print another (bm5_ev1: every roboticist printed its own three, 62 prints,
/// 35 of them given up). In a gym arena the arena is Medbay. Letters: R the fabricator, e metal, u a robotic right arm, y a left leg,
/// z a right leg.
/datum/bot_scenario/duty/robotics/limbs_there
	name = "robotics: Medbay already has the limbs lying there, so the roboticist doesn't print its own set"
	desc = "A fabricator with metal to hand and a robotic right arm, left leg and right leg already on the floor of the department's room. The roboticist leaves the limbs duty alone: no print."
	duty_type = /datum/bot_duty/limbs_for_medbay
	time_limit = 15 SECONDS
	layout = list(
		"##########",
		"#B.R..uyz#",
		"#........#",
		"#e.......#",
		"##########")

/datum/bot_scenario/duty/robotics/limbs_there/setup()
	..()
	for(var/turf/T in markers["u"])
		place("u", new /obj/item/bodypart/r_arm/robot(T))
	for(var/turf/T in markers["y"])
		place("y", new /obj/item/bodypart/l_leg/robot(T))
	for(var/turf/T in markers["z"])
		place("z", new /obj/item/bodypart/r_leg/robot(T))

/datum/bot_scenario/duty/robotics/limbs_there/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(istype(brain.current_goal, /datum/bot_goal/print_limb) || istype(brain.current_goal, /datum/bot_goal/drop_off))
		fail_reason = "went to print (or carry) limbs Medbay already had"
		return BOT_GYM_FAIL
	return world.time - start_time > 10 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/// Another roboticist is printing the right arm: this one prints the next of the set, not the same one again. The claim is put in by name so
/// the build before the fix compiles. (It isn't cleared at the end: runs share the list, and it runs out by itself.)
/datum/bot_scenario/duty/robotics/limbs_claimed
	name = "robotics: another roboticist is already printing Medbay's right arm, so this one prints the next limb of the set"
	desc = "A fabricator with metal to hand, and the right arm claimed by another roboticist. The roboticist prints the left leg, not a second right arm."
	duty_type = /datum/bot_duty/limbs_for_medbay
	station_wide = TRUE //the claims are shared, a run's own print claims the next limb: one run
	time_limit = 60 SECONDS
	layout = list(
		"##########",
		"#B.R.....#",
		"#........#",
		"#e.......#",
		"##########")

/datum/bot_scenario/duty/robotics/limbs_claimed/setup()
	..()
	var/list/claims = GLOB.vars["bot_medbay_limbs_claimed"]
	if(islist(claims))
		claims[/obj/item/bodypart/r_arm/robot] = world.time + 5 MINUTES

/datum/bot_scenario/duty/robotics/limbs_claimed/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/datum/bot_goal/print_limb/G = brain.current_goal
	if(!istype(G))
		return BOT_GYM_PENDING
	if(G.limb_type == /obj/item/bodypart/r_arm/robot)
		fail_reason = "printed the right arm another roboticist was already printing"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// No metal in the fabricator and none on a table: the roboticist doesn't walk over to print what it can't, and give up. (Before, the
/// stock step failed in a second, the five minute rest followed, and it was tried again, in every roboticist.)
/datum/bot_scenario/duty/robotics/limbs_no_metal
	name = "robotics: no metal for a limb, so the roboticist doesn't start a print it can't finish"
	desc = "A fabricator with nothing in its stores, no metal on any table, and Medbay with no limbs. The roboticist leaves the limbs duty alone: no print goal started and given up."
	duty_type = /datum/bot_duty/limbs_for_medbay
	time_limit = 15 SECONDS
	layout = list(
		"##########",
		"#B.R.....#",
		"#........#",
		"##########")

/datum/bot_scenario/duty/robotics/limbs_no_metal/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.robotics_blocked_until) //set only when a print goal is given up
		fail_reason = "started a print with no metal for it and gave it up"
		return BOT_GYM_FAIL
	return world.time - start_time > 10 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/// A traitor scientist whose health sensor is in a room it can't get into: the next try is for a timer, which is lying in Science, and the
/// kit's done. Before the fix it asked for the sensor every try and never had one (bm5_ev1 run2: twelve failures of stage 1 in four rounds).
/// Letters: n the valve and the timer on a table in (a made-up) Science, h a health sensor behind the wall.
/datum/bot_scenario/toxins_traitor_kit
	name = "toxins: a traitor with no way to a health sensor builds on the timer that's lying in Science"
	desc = "A valve and a timer on a table in Science, the only health sensor behind a wall. The traitor scientist fails to get the sensor once, then takes the timer."
	job = "Scientist"
	station_wide = TRUE //GLOB.bot_toxins is the one lab
	time_limit = 60 SECONDS
	max_goal_attempts = 6
	layout = list(
		"##########",
		"#B.n.#h..#",
		"##########")
	var/datum/bot_toxins/lab

/datum/bot_scenario/toxins_traitor_kit/setup()
	lab = new
	STOP_PROCESSING(SSprocessing, lab)
	lab.stage = 1
	lab.rest_until = world.time + 10 MINUTES
	GLOB.bot_toxins = lab
	var/turf/there = first_marker("n")
	place("n", new /obj/item/transfer_valve(there))
	place("n", new /obj/item/assembly/timer(there))
	var/area/science/lab_area = new
	lab_area.name = "Gym Science [run_index]"
	lab_area.contents += there
	place("h", new /obj/item/assembly/health(first_marker("h")))

/datum/bot_scenario/toxins_traitor_kit/post_spawn()
	bot.mind.add_antag_datum(/datum/antagonist/traitor)

/datum/bot_scenario/toxins_traitor_kit/make_goal()
	return new /datum/bot_goal/toxins/kit(lab)

/datum/bot_scenario/toxins_traitor_kit/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.find_carried_tool(/obj/item/assembly/timer) && brain.find_carried_tool(/obj/item/transfer_valve))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// The Ripley chassis (goals/mech_build.dm)
// ---------------------------------------------------------------------------------------------

/// The chassis printed into a nook, a one-wide channel under the fabricator with a dead end below it, goes dense when it's whole and walls
/// the channel: the roboticist on the wrong side of it had no way out (bm5_ev1, "can't get past the Ripley chassis" 14 times, 8
/// print_design/for_mech give-ups). The roboticist drags it out into the open lab before the first part goes on. The parts are on the
/// floor; the fabricator has no part of the build to do. Letters as the Ripley scenario: k the fabricator, a metal, h tools, y boards and
/// parts; n the chassis, already printed, in the nook next to the fabricator's print tile.
/datum/bot_scenario/mech_ripley/nook
	name = "robotics: the Ripley chassis printed into a nook is dragged out into the lab before it's built"
	desc = "A chassis standing in a one-wide channel under the fabricator, a dead end below it, and the parts on the floor. The roboticist moves the chassis out to open floor first: a frame left there walls the channel across when it's whole."
	time_limit = 90 SECONDS
	layout = list(
		"##############",
		"#B...........#",
		"#.aaau.......#",
		"#.hhy........#",
		"#.#####k######",
		"#.......n#####",
		"#######.######",
		"#######.######",
		"##############")

/datum/bot_scenario/mech_ripley/nook/setup()
	..()
	place("n", new /obj/item/mecha_parts/chassis/ripley(first_marker("n")))

/// How many of the chassis tile's four sides are open floor, counted here so the build before the fix compiles.
/datum/bot_scenario/mech_ripley/nook/proc/open_sides(turf/T)
	. = 0
	for(var/direction in GLOB.cardinals)
		var/turf/next = get_step(T, direction)
		if(next && isopenturf(next) && !is_blocked_turf(next, TRUE))
			.++

/datum/bot_scenario/mech_ripley/nook/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/item/mecha_parts/chassis/ripley/C = first_placed("n")
	if(QDELETED(C))
		fail_reason = "the chassis was built on in its nook"
		return BOT_GYM_FAIL
	if(isturf(C.loc) && open_sides(C.loc) >= 3)
		return BOT_GYM_PASS
	if(world.time - start_time > 60 SECONDS)
		fail_reason = "the chassis is still in its nook after a minute"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// The destructive analyzer left with a part in it (goals/rnd_bench.dm)
// ---------------------------------------------------------------------------------------------

/// The scientist's RPED is full, and just as it starts making room somebody leaves a part in the destructive analyzer for good. The step
/// that feeds the analyzer waited for it to empty with no limit (waits aren't counted by max_clicks): the scientist stood there, and the
/// R&D bench with it. It gives the analyzer a minute and goes on.
/datum/bot_scenario/duty/bench/full_rped/analyzer_stuck
	name = "upgrades: a part left in the analyzer for good doesn't hold the scientist at it"
	desc = "The RPED is full and the scientist comes to the destructive analyzer to clear it, but somebody's part is stuck in it. It waits a minute for it, then gives up and goes on instead of standing there."
	time_limit = 200 SECONDS
	/// When the part was put in the analyzer (the first time the scientist was on the errand).
	var/stuck_at

/datum/bot_scenario/duty/bench/full_rped/analyzer_stuck/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(isnull(stuck_at))
		if(istype(brain.current_goal, /datum/bot_goal/put_rped_back) && !brain.items_analyzed)
			var/obj/machinery/rnd/destructive_analyzer/D = first_placed("A")
			var/obj/item/stuck = new /obj/item/screwdriver(D)
			D.loaded_item = stuck
			stuck_at = world.time
		return BOT_GYM_PENDING
	if(brain.items_analyzed)
		fail_reason = "put a part through an analyzer that had somebody's in it"
		return BOT_GYM_FAIL
	if(world.time < stuck_at + 100 SECONDS)
		return BOT_GYM_PENDING
	if(istype(brain.current_goal, /datum/bot_goal/put_rped_back))
		fail_reason = "still at the analyzer a hundred seconds after the part stuck in it"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Bot Shift batch bm6_after_1 run6 (MetaStation's inlet port): a canister pulled aside off a port in a cramped corner stopped beside it, on
/// the port's last open side, and the next canister couldn't be put on. Here a room two tiles deep above a port: the bot can't get the old
/// canister three tiles off, and drags it clear of the port instead (pull_aside, drag_clear_of_port()). The step is run straight, its clicks one
/// after another.
/datum/bot_scenario/bm5sci_pull_aside_clear
	name = "toxins: a canister pulled aside off a port in a cramped corner isn't left beside the port"
	desc = "A port at the bottom of a room two tiles deep, a canister on it, the bot above. Pulled aside as far as the room allows, the canister ends up a tile clear of the port, not beside it where it shuts the port's last open side."
	job = "Scientist"
	time_limit = 10 SECONDS
	layout = list(
		"#####",
		"#...#",
		"#.B.#",
		"##z##",
		"#####")

/datum/bot_scenario/bm5sci_pull_aside_clear/make_goal()
	return null

/datum/bot_scenario/bm5sci_pull_aside_clear/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/turf/port_turf = first_marker("z")
	var/obj/machinery/atmospherics/components/unary/portables_connector/C = new(port_turf)
	var/obj/machinery/portable_atmospherics/canister/can = new(port_turf)
	bot.start_pulling(can)
	var/datum/bot_step/paced/pull_aside/S = new(can)
	if(!S.start(brain))
		fail_reason = "couldn't start pulling the canister"
		qdel(can)
		qdel(C)
		return BOT_GYM_FAIL
	for(var/i in 1 to 8)
		if(!S.do_click(brain))
			break
	var/dist = get_dist(can, port_turf)
	S.finish(brain)
	qdel(can)
	qdel(C)
	if(dist < 2)
		fail_reason = "the canister was left [dist ? "beside" : "on"] the port"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Bot Shift ev1204 run6: two scientists handing out prints at the Science protolathe took it in turns to find it busy with the other's
/// print and give up, four times each (Parker Osei, Morgan Vance). The lathe's busy when it gets there: it waits its turn, then prints.
/datum/bot_scenario/lathe_busy_waits
	name = "science: a lathe busy with somebody else's print when it gets there, it waits its turn and prints"
	desc = "Sent to print a beaker at the techfab, which goes busy for five seconds as it sets off. It waits at the lathe without giving the print up, and prints once the lathe's free."
	job = "Scientist"
	time_limit = 40 SECONDS
	layout = list(
		"#########",
		"#B.....y#",
		"#########")
	var/obj/machinery/rnd/production/techfab/department/medical/fab
	var/busy_until = 0

/datum/bot_scenario/lathe_busy_waits/build_tile(turf/T, char)
	if(char == "y")
		fab = place(char, new /obj/machinery/rnd/production/techfab/department/medical/steady(T))
		fab.materials?.mat_container?.insert_amount(10000, MAT_GLASS)
		return
	return ..()

/datum/bot_scenario/lathe_busy_waits/make_goal()
	return new /datum/bot_goal/print_design(fab, SSresearch.techweb_design_by_id("beaker"), 1)

/datum/bot_scenario/lathe_busy_waits/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!busy_until && istype(brain.current_goal, /datum/bot_goal/print_design))
		busy_until = world.time + 5 SECONDS
		fab.busy = TRUE //somebody else's print
	else if(busy_until && world.time >= busy_until && fab.busy && !bot_transcript_said("printing 1 "))
		fab.busy = FALSE
	if(bot_transcript_said("giving up on /datum/bot_goal/print_design"))
		fail_reason = "gave the print up at the busy lathe"
		return BOT_GYM_FAIL
	return bot_transcript_said("printing 1 ") ? BOT_GYM_PASS : BOT_GYM_PENDING

/// Taylor Huang's death (Bot Shift batch hood_sweep5 run2): the experimentor drew 50 brute out of her, she ran the next test, it drew 50 more,
/// and she went down beside it. Hurt by it mid-sitting, a scientist leaves it. Run by name:
/// tools/bot_gym/run_bot_gym.sh "hurt by the experimentor mid-sitting" 1
/datum/bot_scenario/duty/experimentor/batch/draws_blood
	name = "science: hurt by the experimentor mid-sitting, the scientist stops and gets away from it"
	desc = "Three spare parts by the machine. After the first test the scientist takes 40 brute, as from the machine drawing blood. No test is run after that, and it leaves the machine."
	time_limit = 60 SECONDS
	layout = list(
		"##########",
		"#B.qlb.MC#",
		"#........#",
		"##########")
	/// Smoke on it after the first test, not a wound (Skyler Voss, run1: acid smoke from a grenade the machine made)
	var/by_smoke = FALSE
	var/hurt_at = 0
	var/tests_when_hurt = 0

/datum/bot_scenario/duty/experimentor/batch/draws_blood/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!hurt_at)
		if(brain.experiments_run < 1)
			return BOT_GYM_PENDING
		hurt_at = world.time
		tests_when_hurt = brain.experiments_run
		if(by_smoke)
			new /obj/effect/particle_effect/smoke(get_turf(bot))
		else
			bot.adjustBruteLoss(40)
		log_line("[by_smoke ? "smoke on it" : "hurt to [bot.health]"] after test [tests_when_hurt]")
		return BOT_GYM_PENDING
	if(brain.experiments_run > tests_when_hurt)
		fail_reason = "ran another test after it went wrong"
		return BOT_GYM_FAIL
	if(world.time < hurt_at + 8 SECONDS)
		return BOT_GYM_PENDING
	if(istype(brain.current_goal, /datum/bot_goal/run_experiment))
		fail_reason = "still sat at the machine"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/duty/experimentor/batch/draws_blood/smoke
	name = "science: smoke from the experimentor mid-sitting, the scientist stops and gets away from it"
	desc = "As the case before, with smoke on it after the first test instead of a wound."
	by_smoke = TRUE
