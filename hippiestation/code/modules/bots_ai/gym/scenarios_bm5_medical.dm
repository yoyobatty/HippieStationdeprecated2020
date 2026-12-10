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
		var/obj/machinery/rnd/production/techfab/department/medical/fab = place(char, new /obj/machinery/rnd/production/techfab/department/medical/steady(T))
		fab.materials?.mat_container?.insert_amount(10000, MAT_GLASS)
		return
	return ..()

/datum/bot_scenario/chem_brew/smoke/prints_two/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!brain.bot_ready_grenade())
		return BOT_GYM_PENDING
	var/trips = 0 //up to the line that says the grenade's made: the next batch it starts after that is another brew's, and the check can run late
	for(var/line in transcript)
		if(findtext(line, "made a knockout smoke grenade"))
			break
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

// ---------------------------------------------------------------------------------------------
// Chemistry: a machine somebody else is using
// ---------------------------------------------------------------------------------------------
// Batch bm5_ev1 (2026-12-01): 61 batches given up at the heater (a second chemist found somebody's beaker in it, with its own ingredients already
// poured), and 25 "the mix didn't yield any [medicine]" at the ChemMaster, two chemists making their pills out of the same beaker.

/// The heater has somebody's beaker in it for the first fifteen seconds: a player stands there and waits.
/datum/bot_scenario/chem_brew/heater_busy
	name = "chem: somebody else's beaker is in the heater, so it waits its turn and makes its sleep toxin"
	desc = "Run3 of bm5_ev1: Toni Achebe, Ray Dubois and Dana Petrov each found Alexis Byrne's beaker in the one heater inside a minute, and gave their batches up with the ingredients poured. The beaker comes out of the heater after fifteen seconds."
	label = "sleep toxin"
	time_limit = 150 SECONDS
	/// The beaker in the machine for the first fifteen seconds, and whether it's out again.
	var/obj/item/reagent_containers/glass/beaker/theirs
	var/freed = FALSE

/datum/bot_scenario/chem_brew/heater_busy/setup()
	var/obj/machinery/chem_heater/H = first_placed("H")
	theirs = new(H)
	theirs.reagents.add_reagent(/datum/reagent/water, 30)
	H.beaker = theirs
	H.update_icon()

/datum/bot_scenario/chem_brew/heater_busy/post_spawn()
	..()
	// Whose beaker it is, stood at the heater. A beaker left in a heater with nobody at it gets taken out (heater_left below).
	var/obj/machinery/chem_heater/H = first_placed("H")
	var/mob/living/carbon/human/chemist = stand_in(locate(H.x + 1, H.y, H.z), "Alexis Byrne")
	ADD_TRAIT(chemist, TRAIT_PUSHIMMUNE, "bot_gym")
	chemist.setDir(get_dir(chemist, H))

/datum/bot_scenario/chem_brew/heater_busy/check()
	var/obj/machinery/chem_heater/H = first_placed("H")
	if(!freed && world.time >= start_time + 15 SECONDS)
		freed = TRUE
		H.replace_beaker()
	if(bot_transcript_said("giving up on"))
		fail_reason = "gave the batch up at a heater somebody else was using"
		return BOT_GYM_FAIL
	return ..()

/// Bot Shift orebox5 run11: a chemist knocked off its spot at the heater gave its batch up with its beaker still in the heater. Shay Okonkwo,
/// Rowan Kessler and Emery Haldane each waited ninety seconds for that beaker, and each gave their batch up.
/datum/bot_scenario/chem_brew/heater_left
	name = "chem: a beaker's been left in the heater with nobody at it, so it takes it out and makes its sleep toxin"
	desc = "A beaker of water in the heater, nobody's batch and nobody stood at the heater, and it stays there. A player takes it out and gets on with their own."
	label = "sleep toxin"
	time_limit = 150 SECONDS
	var/obj/item/reagent_containers/glass/beaker/left

/datum/bot_scenario/chem_brew/heater_left/setup()
	var/obj/machinery/chem_heater/H = first_placed("H")
	left = new(H)
	left.reagents.add_reagent(/datum/reagent/water, 30)
	H.beaker = left
	H.update_icon()

/datum/bot_scenario/chem_brew/heater_left/check()
	if(bot_transcript_said("giving up on"))
		fail_reason = "gave the batch up at a heater with a beaker left in it"
		return BOT_GYM_FAIL
	return ..()

/// The ChemMaster has somebody's batch in it for fifteen seconds.
/datum/bot_scenario/chem_brew/master_busy
	name = "chem: somebody else's batch is in the ChemMaster, so it waits and makes its own bicaridine"
	desc = "Run3 and run9 of bm5_ev1: a chemist found a beaker in the ChemMaster, took it for its own, and made its pills out of somebody else's batch (the mix didn't yield any). The beaker is taken out after fifteen seconds."
	time_limit = 120 SECONDS
	var/obj/item/reagent_containers/glass/beaker/theirs
	var/freed = FALSE
	/// How long before somebody's beaker comes out of the machine (never, for the stale one).
	var/stays_for = 15 SECONDS

/datum/bot_scenario/chem_brew/master_busy/brew()
	return GLOB.bot_medicine_recipes[1] //bicaridine, a pill

/datum/bot_scenario/chem_brew/master_busy/setup()
	var/obj/machinery/chem_master/M = first_placed("M")
	theirs = new(M)
	theirs.reagents.add_reagent(/datum/reagent/water, 30)
	M.beaker = theirs
	M.update_icon()

/datum/bot_scenario/chem_brew/master_busy/check()
	var/obj/machinery/chem_master/M = first_placed("M")
	if(stays_for && !freed && world.time >= start_time + stays_for)
		freed = TRUE
		M.replace_beaker()
	if(bot_transcript_said("didn't yield"))
		fail_reason = "made its pills out of the beaker somebody else had in the ChemMaster"
		return BOT_GYM_FAIL
	return ..()

/// Nobody comes for it: after a minute and a half it takes it out and sets it down on the side.
/datum/bot_scenario/chem_brew/master_busy/stale
	name = "chem: a beaker nobody comes back for sits in the ChemMaster, so after a wait it's taken out and the bicaridine made"
	time_limit = 180 SECONDS
	stays_for = 0

/// A brew of two pours with a heating between, and the dispenser's energy for the first and not the second: the screen's read for the lot
/// before the first pour, so nothing's poured and no energy spent on a batch that can't be finished.
/datum/bot_scenario/chem_brew/flat_for_the_second_pour
	name = "chem: a dispenser with energy for a brew's first pour and not its second is left alone, nothing poured"
	desc = "Sodium fluoride pours 30u, heats, then pours 40u more. Batch bm5_ev1 (2026-12-01): 67 give-ups at a pour, many of them the later ones, after the energy for the first was spent and a beaker half filled. The dispenser here has 500 charge (50u of pouring) and the brew needs 70u."
	label = "sodium fluoride"
	time_limit = 90 SECONDS

/datum/bot_scenario/chem_brew/flat_for_the_second_pour/setup()
	var/obj/machinery/chem_dispenser/D = first_placed("D")
	D.cell.charge = 500

/datum/bot_scenario/chem_brew/flat_for_the_second_pour/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/chem_dispenser/D = first_placed("D")
	if(D.cell.charge < 480) //the first pour's 30u would be 300 of it
		fail_reason = "poured the first stage with the brew's second out of the dispenser's reach ([round(D.cell.charge)] charge left of 500)"
		return BOT_GYM_FAIL
	if(bot_transcript_said("nearly flat"))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// Pushed three tiles from the heater a few seconds into a heat (the lab's crowded, and chemists swap places): it steps back up to the machine
/// and the heat is done when the screen says it is, not called done from where it's been shoved to.
/datum/bot_scenario/chem_brew/pushed_off_the_heater
	name = "chem: knocked away from the heater part way through a heat, it steps back and finishes the sleep toxin"
	desc = "Run7 of bm5_ev1 (Blake Ferreira): the heat was ended at 445 K of 470 because the chemist had been jostled two tiles off, its last click on the heater was from there, and the batch was 'the mix didn't yield any'. 26 batches in twelve shifts."
	label = "sleep toxin"
	time_limit = 150 SECONDS
	var/pushed = FALSE
	/// When its beaker went into the heater.
	var/heating_since = 0

/datum/bot_scenario/chem_brew/pushed_off_the_heater/check()
	var/list/steps = brain.current_strategy?.steps
	var/datum/bot_step/paced/run_chem_machine/step = (length(steps) >= brain.current_step_index && brain.current_step_index > 0) ? steps[brain.current_step_index] : null
	if(!pushed && istype(step) && step.machine_beaker())
		heating_since = heating_since || world.time
		if(world.time >= heating_since + 8 SECONDS)
			var/obj/machinery/chem_heater/H = first_placed("H")
			var/turf/far = H && locate(H.x + 3, H.y - 1, H.z)
			if(far && !far.density)
				pushed = TRUE
				bot.forceMove(far)
	if(bot_transcript_said("didn't yield"))
		fail_reason = "ended the heat short, from where it had been pushed to"
		return BOT_GYM_FAIL
	return ..()

/// The chemist's wait after two batches given up is on, and somebody asks it for a medicine: once the first wait's over it makes it.
/datum/bot_scenario/chem_planned/picks/asked/after_give_ups
	name = "chem picks: asked for a medicine while its wait after two give-ups is on, the chemist makes it"
	desc = "Its wait (8 minutes after the second batch it gave up on, the last of them three minutes ago) is on. Whoever asks it for perfluorodecalin shouldn't have to wait it out: after the first two minutes of it the order's taken."
	time_limit = 240 SECONDS

/datum/bot_scenario/chem_planned/picks/asked/after_give_ups/post_spawn()
	..()
	brain.chemistry_blocked_until = world.time + 8 MINUTES
	if("chemistry_gave_up_at" in brain.vars)
		brain.vars["chemistry_gave_up_at"] = world.time - 3 MINUTES

// ---------------------------------------------------------------------------------------------
// Medbay's cryo tubes
// ---------------------------------------------------------------------------------------------

/// An empty cryo cell and a beaker of plain water in Medbay, no cryoxadone: the water stays where it is.
/datum/bot_scenario/cryo_goes_without/junk_beaker
	name = "cryo: only a beaker of water about for an empty cell, so the doctor leaves it and Medbay's gone without cryoxadone"
	desc = "The doctor used to load any beaker with something in it into the cryo tube, 'better than an empty cell': water or a chemist's leftovers sat in the cell doing nothing, and with a beaker in it the cell was no longer empty for the cryoxadone, the demand for which wasn't noted while there was any beaker about."

/datum/bot_scenario/cryo_goes_without/junk_beaker/setup()
	var/obj/item/reagent_containers/glass/beaker/B = new(first_marker("."))
	B.reagents.add_reagent(/datum/reagent/water, 30)

/datum/bot_scenario/cryo_goes_without/junk_beaker/check()
	var/obj/machinery/atmospherics/components/unary/cryo_cell/C = first_placed("Y")
	if(C?.beaker)
		fail_reason = "put [C.beaker] in the cryo cell with no cryoxadone in it"
		return BOT_GYM_FAIL
	return ..()

// ---------------------------------------------------------------------------------------------
// Who makes the medicine
// ---------------------------------------------------------------------------------------------

/// A doctor in the lab with nothing else on, and a chemist aboard: the doctor leaves the medicine to it. (Batch bm5_ev1: doctors were 55% of the
/// batches started, three or four of them and the chemists crowding one dispenser and one heater.)
/datum/bot_scenario/chem_brew/doctor_leaves_it
	name = "chem: a doctor with nothing on leaves the medicine to the chemist who's aboard"
	desc = "Its round has nothing in it, and it's not asked: with a chemist on duty a doctor doesn't start a batch."
	job = "Medical Doctor"
	time_limit = 12 SECONDS
	/// The chemist about.
	var/mob/living/carbon/human/chemist
	var/asked = FALSE

/datum/bot_scenario/chem_brew/doctor_leaves_it/make_goal()
	return null

/datum/bot_scenario/chem_brew/doctor_leaves_it/post_spawn()
	..()
	chemist = second_bot(get_step(first_marker("."), EAST), "Casey Chemist")
	chemist.mind.assigned_role = "Chemist"

/datum/bot_scenario/chem_brew/doctor_leaves_it/check()
	if(!asked && world.time >= start_time + 3 SECONDS)
		asked = TRUE
		brain.try_medical_round()
	if(istype(brain.current_goal, /datum/bot_goal/synthesize_medicine))
		fail_reason = "started a batch with a chemist on duty"
		return BOT_GYM_FAIL
	return asked && world.time >= start_time + 8 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/// The same, with no chemist: the doctor makes it.
/datum/bot_scenario/chem_brew/doctor_leaves_it/no_chemist
	name = "chem: a doctor with nothing on makes the medicine when there's no chemist aboard"
	desc = "The same lab and the same empty round, and nobody else aboard: the doctor starts a batch."

/datum/bot_scenario/chem_brew/doctor_leaves_it/no_chemist/post_spawn()
	..()
	if(!QDELETED(chemist))
		qdel(chemist)

/datum/bot_scenario/chem_brew/doctor_leaves_it/no_chemist/check()
	if(!asked && world.time >= start_time + 3 SECONDS)
		asked = TRUE
		brain.try_medical_round()
	if(istype(brain.current_goal, /datum/bot_goal/synthesize_medicine))
		return BOT_GYM_PASS
	if(world.time >= start_time + 8 SECONDS)
		fail_reason = "a doctor on its own, with a lab to hand, didn't start a batch"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/// The real Chemistry with every loose beaker taken out of it and out of the chemist's bag: its two boxes of beakers are what's left, and it
/// should take one (MAP=hippiestation, by name only, as the other station-lab scenarios).
/datum/bot_scenario/real_lab_brew/boxes_only
	name = "station lab and bar: a chemist in the station's own Chemistry with no loose beaker takes a box of them (MAP=hippiestation)"
	desc = "Chemistry's glass table has two boxes of beakers (hippiestation.dmm) and the chemist walked 20 tiles to Medbay's techfab for one beaker at a time (bm5_ev1 run11). With the loose ones gone it takes a box and makes its medicine."

/datum/bot_scenario/real_lab_brew/boxes_only/post_spawn()
	..()
	if(!lab)
		return
	for(var/obj/item/reagent_containers/glass/beaker/B in bot.GetAllContents(/obj/item/reagent_containers/glass/beaker))
		qdel(B)
	for(var/obj/item/reagent_containers/glass/beaker/B in lab)
		if(isturf(B.loc))
			qdel(B)

/datum/bot_scenario/real_lab_brew/boxes_only/check()
	. = ..()
	if(. == BOT_GYM_PASS && lab && !bot_transcript_said("picked up the box of beakers"))
		fail_reason = "made its medicine without taking one of the boxes of beakers on the table"
		return BOT_GYM_FAIL

/// The dispenser's last fifth of energy is for orders, not for more stock: with what the screen showed at 20%, a chemist whose fridge is short of
/// everything doesn't start a batch (it asked: it does).
/datum/bot_scenario/chem_planned/picks/reserve
	name = "chem picks: with the dispenser's screen last read at a fifth, the chemist doesn't start more stock for the fridge"
	desc = "Medbay's fridge is short of charcoal and antitoxin, and the chemist last saw the dispenser at 20% energy. Batch bm5_ev1: stock batches took the energy to nothing and chemists then walked to a flat dispenser a hundred times. The last of it is for orders."
	left_out = list(/datum/reagent/medicine/charcoal, /datum/reagent/medicine/antitoxin)
	wanted_any = list(/datum/reagent/medicine/charcoal, /datum/reagent/medicine/antitoxin)
	time_limit = 40 SECONDS

/datum/bot_scenario/chem_planned/picks/reserve/post_spawn()
	..()
	var/obj/machinery/chem_dispenser/D = first_placed("D")
	if("dispenser_screen_seen" in brain.vars)
		brain.vars["dispenser_screen_seen"] = list(WEAKREF(D) = list(200, 1000, world.time))

/datum/bot_scenario/chem_planned/picks/reserve/check()
	if(istype(brain.current_goal, /datum/bot_goal/synthesize_medicine) || ..() == BOT_GYM_PASS)
		fail_reason = "started more stock with the dispenser at a fifth of its energy"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/chem_planned/picks/reserve/on_timeout()
	return BOT_GYM_PASS

/// Asked for something with the same fifth: it makes it.
/datum/bot_scenario/chem_planned/picks/asked/reserve
	name = "chem picks: asked for a medicine with the dispenser's screen last read at a fifth, the chemist makes it"
	desc = "The last of the energy is what an order is for."
	time_limit = 240 SECONDS

/datum/bot_scenario/chem_planned/picks/asked/reserve/post_spawn()
	..()
	var/obj/machinery/chem_dispenser/D = first_placed("D")
	if("dispenser_screen_seen" in brain.vars)
		brain.vars["dispenser_screen_seen"] = list(WEAKREF(D) = list(200, 1000, world.time))

/// The brew's beaker on the floor at its feet, with something in it (it came out of a machine from too far off for a hand to take it, bm5_ev1 run12:
/// ten batches given up for "no beaker with the brew in it on me"): it picks it up again.
/datum/bot_scenario/chem_brew/beaker_on_the_floor
	name = "chem: the beaker with the brew in it lying on the floor at its feet, it picks it up and goes on"
	desc = "Part way through a batch the beaker came out of the heater on to the floor, because the chemist had been knocked two tiles off when it pressed eject. It used to give the batch up with 'no beaker with the brew in it on me'."
	time_limit = 30 SECONDS
	max_goal_attempts = 1

/datum/bot_scenario/chem_brew/beaker_on_the_floor/make_goal()
	return null

/datum/bot_scenario/chem_brew/beaker_on_the_floor/check()
	if(world.time < start_time + 2 SECONDS)
		return BOT_GYM_PENDING
	var/datum/bot_goal/synthesize_medicine/goal = new
	var/obj/item/reagent_containers/glass/beaker/B = new(get_turf(bot))
	B.reagents.add_reagent(/datum/reagent/water, 20)
	goal.loaded_beaker = B
	brain.current_goal = goal
	var/obj/item/got = hascall(brain, "recover_brew_beaker") ? call(brain, "recover_brew_beaker")() : null
	brain.current_goal = null
	if(got != B || !(B in bot.GetAllContents()))
		fail_reason = "left the brew's beaker on the floor at its feet"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// Two chemists, one heater
// ---------------------------------------------------------------------------------------------

/// Two chemists at two dispensers each making sodium fluoride (the heater twice) with one heater and one ChemMaster between them: what the
/// real Chemistry is at the start of a shift (bm5_ev1: three chemists inside a minute at one heater, run3).
/datum/bot_scenario/chem_brew/crowd
	name = "chem: two chemists make sodium fluoride at one heater and one ChemMaster, and each gets its pills"
	desc = "Two dispensers, one heater, one ChemMaster, two chemists each with their own beaker and the same batch. Before the review the one who found the heater or the ChemMaster in use gave up, or made its pills out of the other's batch, or had its beaker taken."
	layout = list(
		"###########",
		"#D...D....#",
		"#...H.....#",
		"#..B...c..#",
		"#........M#",
		"###########")
	label = "sodium fluoride"
	time_limit = 240 SECONDS
	var/list/crowd = list()
	/// The chemists that have made their pills.
	var/list/made = list()

/datum/bot_scenario/chem_brew/crowd/post_spawn()
	..()
	var/list/spots = list(first_marker("c"))
	var/i = 0
	for(var/turf/T in spots)
		i++
		var/mob/living/carbon/human/H = second_bot(T, "Chemist [i]")
		H.mind.assigned_role = "Chemist"
		var/datum/bot_brain/other = H.bot_brain
		other.job_is_chemist_for_gym = TRUE
		other.set_playstyle(BOT_STYLE_POWERGAMER)
		H.equip_to_slot_or_del(new /obj/item/reagent_containers/glass/beaker/large(H), ITEM_SLOT_BACKPACK)
		var/datum/bot_goal/synthesize_medicine/fixed/G = new
		G.brew = brew()
		crowd += H
		addtimer(CALLBACK(other, TYPE_PROC_REF(/datum/bot_brain, assign_goal), G), 1 SECONDS)

/datum/bot_scenario/chem_brew/crowd/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/chemists = list(bot)
	chemists += crowd
	for(var/mob/living/carbon/human/H in chemists)
		if(H in made)
			continue
		for(var/obj/item/reagent_containers/pill/P in H.GetAllContents(/obj/item/reagent_containers/pill))
			if(P.reagents.get_reagent_amount(/datum/reagent/medicine/sodiumf) >= 5)
				made += H //a batch of its own, once it has pills: what it does with them after isn't the test
				break
	return length(made) >= 2 ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/chem_brew/crowd/on_timeout()
	. = ..()
	var/list/who = list()
	var/list/chemists = list(bot)
	chemists += crowd
	for(var/mob/living/carbon/human/H in chemists)
		var/list/held = list()
		for(var/obj/item/reagent_containers/pill/P in H.GetAllContents(/obj/item/reagent_containers/pill))
			held += "[P.reagents.get_reagent_amount(/datum/reagent/medicine/sodiumf)]u of sodium fluoride ([P.reagents.total_volume]u in all)"
		who += "[H == bot ? "the first" : "the second"] chemist has [length(held) ? english_list(held) : "no pills"][(H in made) ? " (counted)" : ""]"
	fail_reason += ": [english_list(who)]"

/// Two chemists, no beaker on either, one box of beakers on the table and a techfab with glass: one takes the box, the other prints, and both get their pills.
/datum/bot_scenario/chem_brew/crowd/no_beakers
	name = "chem: two chemists with no beaker, a box on the table and a techfab, make sodium fluoride and each gets its pills"
	desc = "The beakers' sources shared: one chemist takes the box of beakers, the other prints its own at the techfab. Before the review neither source was used and both gave up."
	layout = list(
		"###########",
		"#D...D....#",
		"#...H....y#",
		"#..B.k.c..#",
		"#........M#",
		"###########")
	kit_backpack = list(/obj/item/reagent_containers/syringe)

/datum/bot_scenario/chem_brew/crowd/no_beakers/build_tile(turf/T, char)
	if(char == "y")
		var/obj/machinery/rnd/production/techfab/department/medical/fab = place(char, new /obj/machinery/rnd/production/techfab/department/medical/steady(T))
		fab.materials?.mat_container?.insert_amount(10000, MAT_GLASS)
		return
	if(char == "k")
		new /obj/item/storage/box/beakers(T)
		return
	return ..()

/datum/bot_scenario/chem_brew/crowd/no_beakers/post_spawn()
	..()
	for(var/mob/living/carbon/human/H in crowd)
		for(var/obj/item/reagent_containers/glass/beaker/B in H.GetAllContents(/obj/item/reagent_containers/glass/beaker))
			qdel(B)

/// Shoved three tiles from the ChemMaster while it makes the pills: it steps back and the pills come out (before, the create button did nothing
/// for somebody not beside the machine, and the batch was "produced 0x").
/datum/bot_scenario/chem_brew/pushed_off_the_chemmaster
	name = "chem: knocked away from the ChemMaster while it makes the pills, it steps back and makes them"
	desc = "bm5_ev1 had two 'produced 0x pill' give-ups: the machine's own canUseTopic() refuses a click from a tile off. The chemist is moved three tiles away from the machine the moment its ChemMaster step begins."
	time_limit = 90 SECONDS
	var/pushed = FALSE

/datum/bot_scenario/chem_brew/pushed_off_the_chemmaster/brew()
	return GLOB.bot_medicine_recipes[1] //bicaridine, a pill

/datum/bot_scenario/chem_brew/pushed_off_the_chemmaster/check()
	var/list/steps = brain.current_strategy?.steps
	var/datum/bot_step/produce_medicine/step = (length(steps) >= brain.current_step_index && brain.current_step_index > 0) ? steps[brain.current_step_index] : null
	if(!pushed && istype(step))
		var/obj/machinery/chem_master/M = first_placed("M")
		var/turf/far = M && locate(M.x - 3, M.y + 1, M.z)
		if(far && !far.density)
			pushed = TRUE
			bot.forceMove(far)
	if(pushed && bot_transcript_said("produced 0x"))
		fail_reason = "pressed create from a tile off and made nothing"
		return BOT_GYM_FAIL
	return ..()

/// Somebody else's medicine left in the ChemMaster's buffer: the chemist's own pills come out of it clean (the buffer is the machine's, and what
/// it holds is mixed into whatever is made next; before the review the leftover went into the pills).
/datum/bot_scenario/chem_brew/buffer_leftovers
	name = "chem: somebody's charcoal left in the ChemMaster's buffer, so the bicaridine pills are made clean"
	desc = "What doesn't make a whole pill stays in the buffer, and the next batch's pills take it. The buffer has six units of charcoal in it when the chemist comes."
	time_limit = 120 SECONDS

/datum/bot_scenario/chem_brew/buffer_leftovers/brew()
	return GLOB.bot_medicine_recipes[1] //bicaridine, a pill

/datum/bot_scenario/chem_brew/buffer_leftovers/setup()
	var/obj/machinery/chem_master/M = first_placed("M")
	M.reagents.add_reagent(/datum/reagent/medicine/charcoal, 6)

/datum/bot_scenario/chem_brew/buffer_leftovers/check()
	var/list/B = brew()
	for(var/obj/item/reagent_containers/pill/P in bot.GetAllContents(/obj/item/reagent_containers/pill))
		for(var/datum/reagent/R in P.reagents.reagent_list)
			if(R.type != B["reagent"])
				fail_reason = "a pill with [R.volume]u of [R.name] in it, from the ChemMaster's buffer"
				return BOT_GYM_FAIL
	return ..()

/// The same with the machine left in its destroy setting (a player's), where a transfer to the beaker would throw the leftovers away unseen.
/datum/bot_scenario/chem_brew/buffer_leftovers/destroy_setting
	name = "chem: the ChemMaster left on destroy with charcoal in its buffer, so the bicaridine pills are made clean"

/datum/bot_scenario/chem_brew/buffer_leftovers/destroy_setting/setup()
	..()
	var/obj/machinery/chem_master/M = first_placed("M")
	M.mode = FALSE

/// A medical techfab that doesn't malfunction. Hippie's does about one print in forty (machinery/_machinery.dm, "scientist cremation": it sizzles
/// and sets the room alight a moment later), and a scenario that prints beakers and fails on the fire is testing the dice.
/obj/machinery/rnd/production/techfab/department/medical/steady

/obj/machinery/rnd/production/techfab/department/medical/steady/malfunction_act()
	return

// ---------------------------------------------------------------------------------------------
// The techfab sizzles
// ---------------------------------------------------------------------------------------------

/// A medical techfab that malfunctions at its first print (the chance is about 2.5% a print in the game), and counts them.
/obj/machinery/rnd/production/techfab/department/medical/sizzles
	var/malfunctions = 0

/obj/machinery/rnd/production/techfab/department/medical/sizzles/process_malfunction(amount, malfunction_chance)
	return ..(amount, malfunctions ? 0 : 100)

/obj/machinery/rnd/production/techfab/department/medical/sizzles/malfunction_act()
	malfunctions++
	return ..()

/// A chemist with no beaker prints one at a techfab that sizzles, with its dispenser and ChemMaster within the fire's reach of the machine: a
/// warning when the print's done, and a second and a half later every tile within four is alight. Before bm5 it stayed at its work and caught
/// light; now it steps out of the reach, waits, and comes back to make its pills (the fab malfunctions the once).
/datum/bot_scenario/chem_brew/techfab_sizzles
	name = "chem: the techfab sizzles as the chemist prints a beaker, so it steps out of the fire's reach and comes back to make its bicaridine"
	desc = "Hippie's techfab malfunction (machinery/_machinery.dm): a warning, then the room alight within four tiles. A person who sees the sizzle steps back."
	layout = list(
		"############",
		"#D.........#",
		"#y.........#",
		"#M.........#",
		"#....B.....#",
		"############")
	time_limit = 180 SECONDS
	max_goal_attempts = 40 //each look while it's keeping clear of the fire is one
	kit_backpack = list(/obj/item/reagent_containers/syringe)

/datum/bot_scenario/chem_brew/techfab_sizzles/brew()
	return GLOB.bot_medicine_recipes[1] //bicaridine, a pill

/// No errand while it's keeping clear: the gym hands the goal back the moment the bot has none, a thing its own brain wouldn't do.
/datum/bot_scenario/chem_brew/techfab_sizzles/make_goal()
	if(brain && ("sizzle_until" in brain.vars) && brain.vars["sizzle_until"] > world.time) //(by name: the before build has no such var)
		return null
	return ..()

/datum/bot_scenario/chem_brew/techfab_sizzles/build_tile(turf/T, char)
	if(char == "y")
		var/obj/machinery/rnd/production/techfab/department/medical/sizzles/fab = place(char, new /obj/machinery/rnd/production/techfab/department/medical/sizzles(T))
		fab.materials?.mat_container?.insert_amount(10000, MAT_GLASS)
		return
	return ..()

/datum/bot_scenario/chem_brew/techfab_sizzles/check()
	if(bot.on_fire || bot_transcript_said("in the flames"))
		fail_reason = "stood in the techfab's fire"
		return BOT_GYM_FAIL
	. = ..()
	if(. == BOT_GYM_PASS)
		var/obj/machinery/rnd/production/techfab/department/medical/sizzles/fab = first_placed("y")
		if(!fab?.malfunctions)
			fail_reason = "the techfab never malfunctioned"
			return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// A last pill with nothing in it
// ---------------------------------------------------------------------------------------------

/// A ChemMaster that hands out one pill too many, with nothing in it: what 167 of the 413 batches of bm5_after_1 came out with (attack.log:
/// "transferred reagents (no reagents)" for the last pill of a batch). The machine's own count is fine in every run the gym has made of it, so the
/// cause isn't known; this is the symptom.
/obj/machinery/chem_master/short_changes

/obj/machinery/chem_master/short_changes/ui_act(action, params)
	. = ..()
	if(action == "create" && .)
		var/obj/item/reagent_containers/pill/empty = new(drop_location())
		empty.name = "bicaridine pill"

/// A bicaridine batch at a ChemMaster that makes a pill too many: the empty one isn't carried to the fridge.
/datum/bot_scenario/chem_brew/empty_last_pill
	name = "chem: the ChemMaster leaves an empty pill with the batch, so the chemist throws it away and keeps the full ones"
	desc = "bm5_after_1: a quarter of the multi-pill batches had a last pill with nothing in it, and doctors took them from the fridge by name."
	time_limit = 90 SECONDS

/datum/bot_scenario/chem_brew/empty_last_pill/brew()
	return GLOB.bot_medicine_recipes[1] //bicaridine, a pill

/datum/bot_scenario/chem_brew/empty_last_pill/build_tile(turf/T, char)
	if(char == "M")
		place(char, new /obj/machinery/chem_master/short_changes(T))
		return
	return ..()

/datum/bot_scenario/chem_brew/empty_last_pill/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!bot_transcript_said("produced")) //(the line the batch ends with)
		return BOT_GYM_PENDING
	for(var/obj/item/reagent_containers/pill/P in bot.GetAllContents(/obj/item/reagent_containers/pill))
		if(P.reagents.total_volume < 0.5)
			fail_reason = "carried an empty pill"
			return BOT_GYM_FAIL
	return ..()


/// The "empty last pill" of the review was a log line: reagents/log_list() said "no reagents" whenever the source was left empty, so the
/// pill that emptied a ChemMaster's buffer was logged "transferred reagents (no reagents) ... to [the pill]" with its dose in it. 167 of 413
/// batches read as an empty last pill (bm5_after_1); the bots' own check for empty pills found none in 324 (bm6_after_1).
/datum/bot_scenario/bm5_pill_log
	name = "chem: the last pill of a batch, the one that empties the buffer, is logged with what went into it"
	desc = "A transfer that empties its source is logged with what was moved, not as no reagents: log_list() of the moved amounts, with the source empty."
	job = "Chemist"
	time_limit = 10 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")

/datum/bot_scenario/bm5_pill_log/make_goal()
	return null

/datum/bot_scenario/bm5_pill_log/check()
	var/obj/item/reagent_containers/glass/beaker/buffer = new(get_turf(bot))
	var/obj/item/reagent_containers/pill/P = new(get_turf(bot))
	buffer.reagents.add_reagent(/datum/reagent/medicine/bicaridine, 10)
	var/list/moved = list(/datum/reagent/medicine/bicaridine = 10)
	buffer.reagents.trans_to(P, 10)
	var/line = buffer.reagents.log_list(moved)
	var/in_pill = P.reagents.total_volume
	qdel(buffer)
	qdel(P)
	if(in_pill < 9)
		fail_reason = "the pill got [in_pill]u"
		return BOT_GYM_FAIL
	if(findtext(line, "no reagents"))
		fail_reason = "the pill got [in_pill]u and the transfer reads \"[line]\""
		return BOT_GYM_FAIL
	return BOT_GYM_PASS
