// Bot gym scenarios from the 2026-12-01 bot review, area "medical": Medbay: treating patients, surgery, cloning, chemistry and medicine.
//
// Each scenario here proves one behaviour fix of the review: it fails on the code before the fix and passes after
// (tools/bot_gym/ab_gym.sh). Anything only the fix adds is reached by name (text2path(), GLOB.vars[]) so the "before" build compiles.

// ---------------------------------------------------------------------------------------------
// Chemistry: where a brew's beakers come from (goals/synthesize_medicine.dm, ensure_beaker)
// ---------------------------------------------------------------------------------------------
// Batch bm5_ev1 (2026-12-01): 80 batches given up for "no empty beaker reachable" (52 in one shift, run12, with the techfab out of glass),
// and a chemist printing one beaker at a time at a techfab twenty tiles off with two boxes of beakers on its own table.

/// Nothing but dirty beakers: two lying about the lab and one in the bag, no box and no techfab. A player pours them out at the ChemMaster.
/datum/bot_scenario/chem_brew/dirty_beakers
	name = "chem: only dirty beakers about, it rinses one at the ChemMaster and makes its bicaridine"
	desc = "Run12 of bm5_ev1: every beaker in Medbay had something left in it (what batches given up leave, and what's set down in the lab), and six medics gave 52 batches up one after another. A player empties one into the ChemMaster's drain."
	time_limit = 120 SECONDS
	kit_backpack = list(/obj/item/reagent_containers/syringe)

/datum/bot_scenario/chem_brew/dirty_beakers/brew()
	return GLOB.bot_medicine_recipes[1] //bicaridine, a pill

/datum/bot_scenario/chem_brew/dirty_beakers/setup()
	for(var/i in 1 to 2)
		var/obj/item/reagent_containers/glass/beaker/B = new(first_marker("."))
		B.reagents.add_reagent(/datum/reagent/water, 20)

/datum/bot_scenario/chem_brew/dirty_beakers/post_spawn()
	..()
	var/obj/item/storage/backpack/bag = bot.back
	var/obj/item/reagent_containers/glass/beaker/B = new(bag)
	B.reagents.add_reagent(/datum/reagent/consumable/sugar, 20)

/datum/bot_scenario/chem_brew/dirty_beakers/check()
	if(bot_transcript_said("no empty beaker reachable"))
		fail_reason = "gave the batch up with dirty beakers in the room and a ChemMaster to rinse them in"
		return BOT_GYM_FAIL
	return ..()

/// A box of beakers on the table and none loose: it takes the box.
/datum/bot_scenario/chem_brew/beaker_box
	name = "chem: a box of beakers on the table and none loose, it takes the box and makes its bicaridine"
	desc = "Chemistry's table has two boxes of beakers in the game's maps and a chemist printed one at a time twenty tiles off (Jude Marlowe, run11 of bm5_ev1). The fetch only ever looked for loose beakers and lockers."
	time_limit = 120 SECONDS
	kit_backpack = list(/obj/item/reagent_containers/syringe)

/datum/bot_scenario/chem_brew/beaker_box/brew()
	return GLOB.bot_medicine_recipes[1] //bicaridine, a pill

/datum/bot_scenario/chem_brew/beaker_box/setup()
	new /obj/item/storage/box/beakers(first_marker("."))

/datum/bot_scenario/chem_brew/beaker_box/check()
	if(bot_transcript_said("no empty beaker reachable"))
		fail_reason = "gave the batch up with a box of beakers in the room"
		return BOT_GYM_FAIL
	return ..()

/// A brew that wants two beakers (the knockout smoke grenade's), none to be had but the techfab's: one trip, two prints.
/datum/bot_scenario/chem_brew/smoke/prints_two
	name = "chem: a grenade wants two beakers and only the techfab has any, so it prints both in one trip"
	desc = "Run11 of bm5_ev1: a chemist walked Chemistry -> Sleeper -> Chemistry for each beaker of a grenade's two, six trips in a few minutes. It prints as many as the brew has beaker steps left."
	layout = list(
		"#########",
		"#D.H.P.C#",
		"#.......#",
		"#.B...b.#",
		"#y.....M#",
		"#########")
	time_limit = 120 SECONDS
	kit_backpack = list(/obj/item/stack/cable_coil, /obj/item/screwdriver)

/datum/bot_scenario/chem_brew/smoke/prints_two/build_tile(turf/T, char)
	if(char == "y")
		var/obj/machinery/rnd/production/techfab/department/medical/fab = place(char, new /obj/machinery/rnd/production/techfab/department/medical(T))
		fab.materials?.mat_container?.insert_amount(10000, MAT_GLASS)
		return
	return ..()

/datum/bot_scenario/chem_brew/smoke/prints_two/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!brain.bot_ready_grenade())
		return BOT_GYM_PENDING
	var/trips = 0 //counted when the grenade's made: the next batch it starts after that is another brew's
	for(var/line in transcript)
		if(findtext(line, "no empty beaker about - printing"))
			trips++
	if(trips > 1)
		fail_reason = "went to the techfab [trips] times for a grenade's beakers"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// Chemistry: not trying again and again what can't work yet
// ---------------------------------------------------------------------------------------------

/// A batch given up with nothing made since the last one given up: the wait doubles, so a chemist who can't get a beaker isn't back at the
/// dispenser every two minutes. (The count's preset by name: "before" has no such var, and its wait stays the two minutes.)
/datum/bot_scenario/chem_brew/second_give_up
	name = "chem: the second batch given up in a row is left alone for longer than the first"
	desc = "Run12 of bm5_ev1: one chemist gave a batch up 14 times in 30 minutes, every two, for want of a beaker that wasn't coming. Each give-up with no batch made in between doubles the wait, to ten minutes."
	time_limit = 60 SECONDS
	kit_backpack = list(/obj/item/reagent_containers/syringe)

/datum/bot_scenario/chem_brew/second_give_up/brew()
	return GLOB.bot_medicine_recipes[1] //bicaridine, a pill

/datum/bot_scenario/chem_brew/second_give_up/post_spawn()
	..()
	if("chemistry_giveups" in brain.vars)
		brain.vars["chemistry_giveups"] = 1

/datum/bot_scenario/chem_brew/second_give_up/check()
	if(!bot_transcript_said("giving up on"))
		return BOT_GYM_PENDING
	var/waits = brain.chemistry_blocked_until - world.time
	if(waits < 3.5 MINUTES)
		fail_reason = "gave a second batch up in a row and would be back in [round(waits / 600, 0.1)] minutes"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// A dispenser it has found flat before, and finds flat again: the wait is longer each time.
/datum/bot_scenario/chem_brew/flat_again
	name = "chem: a dispenser found flat for the third time is left for longer than the first time"
	desc = "Run8 of bm5_ev1: Devon Whitfield read the same flat dispenser's screen nine times in twenty minutes, one every two. The wait doubles each time it's found flat since the bot last made a batch there."
	time_limit = 60 SECONDS

/datum/bot_scenario/chem_brew/flat_again/brew()
	return GLOB.bot_medicine_recipes[1] //bicaridine, a pill

/datum/bot_scenario/chem_brew/flat_again/setup()
	var/obj/machinery/chem_dispenser/D = first_placed("D")
	D.cell.charge = 60

/datum/bot_scenario/chem_brew/flat_again/post_spawn()
	..()
	var/obj/machinery/chem_dispenser/D = first_placed("D")
	if("dispenser_flat_finds" in brain.vars)
		brain.vars["dispenser_flat_finds"] = list(WEAKREF(D) = 2)

/datum/bot_scenario/chem_brew/flat_again/check()
	if(!bot_transcript_said("nearly flat"))
		return BOT_GYM_PENDING
	var/obj/machinery/chem_dispenser/D = first_placed("D")
	var/waits = brain.dispensers_flat[WEAKREF(D)] - world.time
	if(waits < 6 MINUTES)
		fail_reason = "found the dispenser flat a third time and would be back to it in [round(waits / 600, 0.1)] minutes"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS
