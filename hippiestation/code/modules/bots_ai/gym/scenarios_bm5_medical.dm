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
