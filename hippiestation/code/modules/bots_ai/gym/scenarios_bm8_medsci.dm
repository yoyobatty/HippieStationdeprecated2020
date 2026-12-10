// Bot gym scenarios from the 2026-12-05 bot round (bm8), area medical and science: treatment, chemistry, cloning, surgery, R&D, toxins, xenobiology, robotics.
//
// Each scenario here proves one behaviour fix of the round: it fails on the code before the fix and passes after
// (tools/bot_gym/ab_gym.sh). Anything only the fix adds is reached by name (text2path(), GLOB.vars[], call()) so the "before" build compiles.

// ---------------------------------------------------------------------------------------------
// Doctors and a patient's suit that won't come off (goals/treat_patient.dm uncover_patient())
// ---------------------------------------------------------------------------------------------

/// fin1205c: doctors said "that nanosuit has to come off" and went at it 14 times in the shift batch, 11 of them ending at once on "it appears to
/// be stuck" - nobody but its wearer takes a nanosuit off (TRAIT_NODROP). Lee Montague did it three times in one minute at Toni Achebe (run6).
/datum/bot_scenario/patient/nanosuit_patient
	name = "doctor: a patient in a nanosuit isn't told to hold still while the suit's taken off"
	desc = "The patient is hurt under a nanosuit, which nobody else can take off, and the doctor has only bruise packs. It doesn't announce that the suit has to come off or go at it with the strip menu: it sees it won't come off, and leaves the patient be."
	layout = list(
		"#########",
		"#B..C...#",
		"#########")
	kit_backpack = list(/obj/item/stack/medical/bruise_pack, /obj/item/stack/medical/ointment)
	suit_type = /obj/item/clothing/suit/space/hardsuit/nano
	time_limit = 20 SECONDS

/datum/bot_scenario/patient/nanosuit_patient/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("has to come off") || bot_transcript_said("hold still"))
		fail_reason = "told the patient the nanosuit has to come off, when nobody else can take one off"
		return BOT_GYM_FAIL
	if(bot_transcript_said("off to get at the wound"))
		fail_reason = "went at taking a nanosuit off a patient"
		return BOT_GYM_FAIL
	return world.time > start_time + 10 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/// Bot Shift night2 run3, Harper Nwosu: a doctor walked back to the same patient in a nanosuit each time its 3 minute rest ran out.
/datum/bot_scenario/patient/nanosuit_patient/left_be
	name = "doctor: a patient in a nanosuit is left be for longer than a patient it just couldn't treat"
	desc = "As above. Once it has seen the suit won't come off, the patient is left be for ten minutes, since the suit won't come off later either."

/datum/bot_scenario/patient/nanosuit_patient/left_be/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!bot_transcript_said("won't come off") || brain.current_goal)
		if(world.time > start_time + 18 SECONDS)
			fail_reason = "never saw the nanosuit won't come off, which proves nothing"
			return BOT_GYM_FAIL
		return BOT_GYM_PENDING
	var/left_be = LAZYACCESS(brain.untreatable_patients, WEAKREF(patient)) - world.time
	if(left_be < 8 MINUTES)
		fail_reason = "left the patient be for only [round(left_be / 600, 0.1)] minutes"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// fin1205c: the engineering and atmospherics hardsuits were stripped off patients 21 times and 12 of those failed, several within 20 ms: the strip
/// menu stops when the patient steps off, and these patients were on their feet (run5 Drew Halvorsen at Sam Delacroix's hardsuit).
/datum/bot_scenario/patient/hardsuit_walker
	name = "doctor: a patient on their feet in a hardsuit is asked to hold still while it's taken off"
	desc = "The patient is a crew member of the bot kind, hurt and strolling up and down in an engineering hardsuit, which takes eight seconds to strip off and stops if they move. The doctor asks them to hold still, takes the suit off, and patches them up."
	layout = list(
		"#############",
		"#B....C.....#",
		"#...........#",
		"#############")
	kit_backpack = list(/obj/item/stack/medical/bruise_pack, /obj/item/stack/medical/ointment)
	suit_type = /obj/item/clothing/suit/space/hardsuit/engine
	time_limit = 90 SECONDS
	var/datum/bot_brain/patient_brain

/datum/bot_scenario/patient/hardsuit_walker/post_spawn()
	..()
	patient.mind_initialize()
	patient.mind.assigned_role = "Assistant"
	patient_brain = new(patient)
	patient_brain.gym_run = src
	patient.key = "bot-pat-patient"
	stroll()

/// The patient walks up and down the corridor except while they've been asked to stay put (the walk of a bot's brain waits out stand_still_until,
/// bot_movement.dm), as one in a real shift does between jobs.
/datum/bot_scenario/patient/hardsuit_walker/proc/stroll()
	if(result != BOT_GYM_PENDING || QDELETED(patient) || QDELETED(patient_brain))
		return
	if(world.time >= patient_brain.stand_still_until)
		step(patient, pick(EAST, WEST))
	addtimer(CALLBACK(src, PROC_REF(stroll)), 3)

/datum/bot_scenario/patient/hardsuit_walker/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(QDELETED(patient) || patient.stat == DEAD)
		fail_reason = "the patient died"
		return BOT_GYM_FAIL
	if(!patched_up())
		return BOT_GYM_PENDING
	// The patient is a bot, and puts the suit back on once it's over (put_clothing_back_on()): the transcript says it came off
	if(patient.wear_suit && !bot_transcript_said("back on"))
		fail_reason = "healed them with the hardsuit still on"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// Surgery with no tools to be had (goals/surgery.dm)
// ---------------------------------------------------------------------------------------------

/// fin1205c run6, Nico Faulkner at 08:51:35: the one scalpel was in another doctor's bag, "knows of no scalpel to get" ended the operation, and the
/// very same patient was picked for the very same operation four times in 45 ms, until the give-up rest (5 minutes) caught it.
/datum/bot_scenario/patient/operate_no_tools
	name = "surgery: a patient it couldn't start on for want of tools isn't picked again at once"
	desc = "Somebody out cold and badly hurt, an operating table, and no scalpel, retractor, hemostat or cautery to be had anywhere. The doctor gives the operation up. It doesn't go and pick the same patient for the same operation again the moment it has: it leaves them for a couple of minutes, as it does a patient it can't walk to."
	layout = list(
		"##########",
		"#B..o..C.#",
		"#........#",
		"##########")
	time_limit = 40 SECONDS
	max_goal_attempts = 1
	var/gave_up_at = 0

/datum/bot_scenario/patient/operate_no_tools/setup()
	for(var/turf/T in markers["o"])
		place("o", new /obj/structure/table/optable(T))

/datum/bot_scenario/patient/operate_no_tools/post_spawn()
	..()
	patient.apply_damage(70, BRUTE, BODY_ZONE_CHEST)
	patient.Unconscious(300 SECONDS)
	patient.update_stat() //the status alone doesn't put them out until their next Life()
	give_job_id(list(ACCESS_MEDICAL)) //a lawful walk to them needs an ID that opens the way

/datum/bot_scenario/patient/operate_no_tools/make_goal()
	return new /datum/bot_goal/operate()

/datum/bot_scenario/patient/operate_no_tools/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.current_goal || brain.suspended_goal || brain.goal_chain_pending)
		return BOT_GYM_PENDING //still at it: fetching tools, giving up, putting them back
	// The give-up itself, not a brain with no goal: in a full gym's crowd the first look, which starts the goal, came 2.85 s in, and this took
	// the goal not yet started for the operation over (2.5 s in, 5 of the night's 15 full gyms, night 2026-12-05)
	if(!bot_transcript_said("giving up on /datum/bot_goal/operate"))
		return BOT_GYM_PENDING
	if(!gave_up_at)
		gave_up_at = world.time
		return BOT_GYM_PENDING
	if(world.time < gave_up_at + 2 SECONDS)
		return BOT_GYM_PENDING
	if(call(brain, "find_surgery_patient")() == patient) //not another scenario's patient, with the runs of the gym going at once
		fail_reason = "the operation ended for want of tools and the same patient was picked for it again at once"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// Tonight's full gyms (night 2026-12-05): the goal's start slept 2.85 s (the route search's queue), and the check took the bot with no goal
// meanwhile for the operation given up.
/datum/bot_scenario/patient/operate_no_tools/slow_start
	name = "surgery: as a patient it couldn't start on for want of tools, with the goal's start taking 3 s as in a full gym's crowd"
	desc = "As the above with the operation's start held 3 seconds before it's handed over, as the route search's queue held it in a full gym. It's judged on the give-up, not on the goal not yet started."

/datum/bot_scenario/patient/operate_no_tools/slow_start/make_goal()
	return new /datum/bot_goal/operate/gym_slow_start()

/// The operation, its patient found 3 s after it's handed over: the route search's queue in a full gym's crowd (assign_goal() -> resolve_target())
/datum/bot_goal/operate/gym_slow_start/resolve_target(datum/bot_brain/bot)
	sleep(3 SECONDS)
	return ..()

// ---------------------------------------------------------------------------------------------
// Somebody down in the pool (goals/treat_patient.dm grab_patient(), drag_out_of_the_pool())
// ---------------------------------------------------------------------------------------------

/// fin1205c run5: Jude Marlowe died in the pool, and eight doctors in turn took hold of the body, took a step and "let go of Jude Marlowe, 2 tiles
/// back - going back for it", over 30 times in all (clone_body, carry_casualty, morgue_body); run3 did the same with Max Adeyemi, drowning at the
/// poolside. Nothing living that's in the water can be pulled over the edge (/turf/open/floor/CanPass(), pool_main.dm): a player drags them onto the
/// dry floor with the mouse (MouseDrop_T()), two seconds, and then pulls them away.
/datum/bot_scenario/duty/carry_casualty/in_the_pool
	name = "a body in the pool is dragged up onto the poolside, then out to Medbay"
	desc = "Somebody out cold in the middle of the pool, with a colleague who can get to them. Nobody can pull a body over the edge of the water: the colleague drags them up onto the dry floor by the edge, as a player does, and then takes them to Medbay's door."
	layout = list(
		"##############",
		"#B..........G#",
		"#....qqq.....#",
		"#....qCq.....#",
		"#............#",
		"##############")
	time_limit = 60 SECONDS

/datum/bot_scenario/duty/carry_casualty/in_the_pool/setup()
	for(var/turf/T in markers["q"])
		T.ChangeTurf(/turf/open/pool)
	for(var/turf/T in markers["C"])
		T.ChangeTurf(/turf/open/pool)

/datum/bot_scenario/duty/carry_casualty/in_the_pool/post_spawn()
	..()
	casualty.swimming = TRUE
	if(!istype(casualty.loc, /turf/open/pool))
		log_line("casualty isn't in the water: [casualty.loc]")

// ---------------------------------------------------------------------------------------------
// Hand-outs for another department (goals/rnd_analysis.dm start_science_handout())
// ---------------------------------------------------------------------------------------------

/// fin1205c run10, Marlow Singh: "the lathe wouldn't print Health Scanner HUD", six times, and no hand-out printed in the whole batch. Science's
/// department protolathe is keyed to Science's own designs; the health HUD is Medbay's, and user_try_print_id() turns it down. A lathe that is
/// keyed for it (or none: the hand-out is left to Medbay's own lathe) is what the scientist should have gone to.
/// The second lathe here stands for a station's main protolathe: a subtype of the department one, so that the lathe list (which runs through
/// the types in order) reaches Science's own first, as it would on a map that has nothing else.
/obj/machinery/rnd/production/protolathe/department/science/gym_medical_keys
	name = "protolathe (keyed for Medbay)"
	allowed_department_flags = DEPARTMENTAL_FLAG_ALL|DEPARTMENTAL_FLAG_MEDICAL

/datum/bot_scenario/duty/science_handout_keyed_lathe
	name = "science: a hand-out the department lathe isn't keyed for is printed at a lathe that is"
	desc = "The Health Scanner HUD researched (Medbay's design), Science's department protolathe nearest the scientist and a lathe keyed for Medbay farther along, both stocked. The department one turns the design down, so the scientist takes it to the other and prints it there."
	duty_type = /datum/bot_duty/rnd_analysis
	job = "Scientist"
	time_limit = 60 SECONDS
	station_wide = TRUE //one run, named on its own: what's been handed out and what's researched is the game's, shared with the other hand-out scenario's runs
	layout = list(
		"############",
		"#B.k....h..#",
		"#..........#",
		"############")

/datum/bot_scenario/duty/science_handout_keyed_lathe/setup()
	// The game's list of what's been handed out is left as it is, this one's mark alone cleared (the hand-out scenario of
	// scenarios_bm_perf.dm resets the whole list for its runs)
	GLOB.bot_science_handouts_given["health_hud"] = FALSE
	SSresearch.science_tech.research_node_id("integrated_HUDs", TRUE, FALSE)
	for(var/turf/T in markers["k"])
		var/obj/machinery/rnd/production/protolathe/department/science/L = place("k", new /obj/machinery/rnd/production/protolathe/department/science(T))
		L.update_research()
		for(var/mat in list(MAT_METAL, MAT_GLASS))
			L.materials?.mat_container?.insert_amount(MINERAL_MATERIAL_AMOUNT * 10, mat)
	for(var/turf/T in markers["h"])
		var/obj/machinery/rnd/production/protolathe/department/science/gym_medical_keys/L = place("h", new /obj/machinery/rnd/production/protolathe/department/science/gym_medical_keys(T))
		L.update_research()
		for(var/mat in list(MAT_METAL, MAT_GLASS))
			L.materials?.mat_container?.insert_amount(MINERAL_MATERIAL_AMOUNT * 10, mat)

/datum/bot_scenario/duty/science_handout_keyed_lathe/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("wouldn't print"))
		fail_reason = "went to a lathe that wasn't keyed for the design and was turned down"
		return BOT_GYM_FAIL
	if(brain.designs_printed)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// A canister to put on its port, with somebody stood on the port (goals/toxins.dm park_on_port)
// ---------------------------------------------------------------------------------------------

/// fin1205c run4, Sage Whitlock: "froze for 3m 0s" on toxins/place, park_on_port. Blake Ferreira stood on the port, talking, and the pull onto it
/// was tried every 0.4 s for the whole three minutes (a paced step doesn't count the clicks that wait). The step now counts them, gives the
/// placing up inside a dozen seconds and says so, and the toxins lab's own retries take it from there.
/// Letters: B the scientist, stood on the port with its canister beside it (the walk to the port is done); c the canister.
/datum/bot_scenario/canister_port_blocked
	name = "toxins: a canister that can't go on its port for somebody stood on it is given up on, not pulled at for ever"
	desc = "The scientist stood on the connector port with its canister beside it, and somebody who stays where they are on the port tile too. It steps off for the canister to follow it onto the port, and the canister can't. It gives the placing up inside a dozen seconds (the toxins lab tries again later), not every half second for three minutes."
	job = "Scientist"
	time_limit = 40 SECONDS
	station_wide = TRUE //GLOB.bot_toxins is the one lab
	kit_hands = list(/obj/item/wrench)
	layout = list(
		"##########",
		"#..kB....#",
		"#........#",
		"##########")
	var/datum/bot_toxins/lab
	var/obj/machinery/portable_atmospherics/canister/can
	var/obj/machinery/atmospherics/components/unary/portables_connector/port
	var/mob/living/carbon/human/blocker

/datum/bot_scenario/canister_port_blocked/setup()
	lab = new
	STOP_PROCESSING(SSprocessing, lab)
	lab.stage = 3
	lab.rest_until = world.time + 10 MINUTES
	GLOB.bot_toxins = lab
	can = place("k", new /obj/machinery/portable_atmospherics/canister/oxygen(first_marker("k")))
	port = place("B", new /obj/machinery/atmospherics/components/unary/portables_connector(first_marker("B")))

/datum/bot_scenario/canister_port_blocked/post_spawn()
	blocker = new(get_turf(port))
	blocker.anchored = TRUE //stays where they are, as somebody in the middle of a talk does

/datum/bot_scenario/canister_port_blocked/make_goal()
	if(goal_attempts > 1)
		return null
	return new /datum/bot_goal/toxins/place(lab, can, port)

/datum/bot_scenario/canister_port_blocked/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(can.loc == get_turf(port))
		fail_reason = "the canister is on the port with somebody stood on it"
		return BOT_GYM_FAIL
	if(bot_transcript_said("couldn't get"))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/canister_port_blocked/release_run()
	if(lab)
		STOP_PROCESSING(SSprocessing, lab)
		if(GLOB.bot_toxins == lab)
			GLOB.bot_toxins = null
	return ..()

/datum/bot_scenario/sleeper_check/scrambled
	name = "medical rounds: an emagged sleeper whose dose went in as something else isn't dosed from again"
	desc = "Somebody hurt is in a sleeper whose panel was emagged: its bicaridine button gives morphine. A doctor going round presses it once, sees the bicaridine didn't go in, and leaves that panel alone. Before, the button's own chem never rose, so every round pressed it again: 10u more morphine each time (found reading goals/medical_rounds.dm, 2026-12-05)."
	layout = list(
		"#######",
		"#B...Y#",
		"#######")
	time_limit = 90 SECONDS
	/// Rounds of the doctor's after the first
	var/rounds = 0

/datum/bot_scenario/sleeper_check/scrambled/post_spawn()
	give_job_id(list(ACCESS_MEDICAL))
	patient = stand_in(get_turf(sleeper), "Drew Scrambled")
	patient.adjustBruteLoss(60)
	sleeper.close_machine(patient)
	sleeper.scrambled_chems = TRUE
	sleeper.chem_buttons[/datum/reagent/medicine/bicaridine] = /datum/reagent/medicine/morphine

/datum/bot_scenario/sleeper_check/scrambled/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/morphine = patient.reagents.get_reagent_amount(/datum/reagent/medicine/morphine)
	if(morphine > 15)
		fail_reason = "pressed the scrambled bicaridine button again: [round(morphine, 0.1)]u of morphine in the patient after [rounds + 1] rounds"
		return BOT_GYM_FAIL
	if(morphine <= 0 && !rounds)
		return BOT_GYM_PENDING //the first round's dose isn't in yet
	if(bot.bot_brain.current_goal || bot.bot_brain.state == BOT_STATE_GOAL)
		return BOT_GYM_PENDING
	if(rounds >= 4)
		return BOT_GYM_PASS
	rounds++
	bot.bot_brain.assign_goal(new /datum/bot_goal/empty_machine())
	return BOT_GYM_PENDING

/// Bot Shift bm8a: a geneticist with a monkey in tow, bound for the DNA scanner, met another monkey of the pen stood on the one tile in
/// front of it. The walk waited on it ("waiting for them to move"), and the look ahead before each step counted it as three failures to get
/// past in a fifteenth of a second and gave research up: 33 give-ups in 12 shifts (run5 Toni Achebe, run1, run4, run10).
/datum/bot_scenario/duty/genetics/monkey_in_front_of_the_scanner
	name = "genetics: a monkey stood in front of the scanner, the geneticist waits with its own in tow"
	desc = "The scanner sits in a nook with one tile in front of it, across the room from the monkey. Once the geneticist is on its way with the monkey in tow, another monkey stands on that tile and stays put for twelve seconds. The geneticist waits with its monkey, then puts it in the scanner. No giving up on the monkey in the way."
	layout = list(
		"##########",
		"#Bq......#",
		"#........#",
		"#......#n#",
		"#......GY#",
		"##########")
	/// the monkey that comes to stand in front of the scanner: out of the world (nobody's to pick it) until then
	var/mob/living/carbon/monkey/in_the_way
	/// when it came
	var/hauling_at

/datum/bot_scenario/duty/genetics/monkey_in_front_of_the_scanner/setup()
	. = ..()
	in_the_way = new(null)
	RegisterSignal(first_placed("q"), COMSIG_MOVABLE_MOVED, PROC_REF(subject_moved))

/// The monkey to go in the scanner moved: once it's in tow, the other one comes and stands in front of the scanner. The bot is quick, so
/// check() would see it only once it's in.
/datum/bot_scenario/duty/genetics/monkey_in_front_of_the_scanner/proc/subject_moved(mob/living/carbon/monkey/subject)
	SIGNAL_HANDLER
	var/turf/n = first_marker("n")
	if(hauling_at || !bot || bot.pulling != subject || get_turf(bot) == n || get_turf(subject) == n || QDELETED(in_the_way))
		return
	hauling_at = world.time
	in_the_way.forceMove(n)
	in_the_way.Immobilize(30 SECONDS)
	log_line("a monkey comes and stands in front of the scanner")

/datum/bot_scenario/duty/genetics/monkey_in_front_of_the_scanner/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("can't get past the monkey"))
		fail_reason = "gave up on the monkey in front of the scanner"
		return BOT_GYM_FAIL
	var/obj/machinery/dna_scannernew/S = first_placed("Y")
	if(!S)
		fail_reason = "the scanner is gone"
		return BOT_GYM_FAIL
	if(hauling_at && world.time - hauling_at > 12 SECONDS && !QDELETED(in_the_way) && get_turf(in_the_way) == first_marker("n"))
		in_the_way.SetImmobilized(0)
		in_the_way.forceMove(first_marker("B"))
		log_line("the monkey in front of the scanner wanders off")
	if(!S.occupant)
		return BOT_GYM_PENDING
	if(!hauling_at)
		fail_reason = "the monkey went in before the other one came"
		return BOT_GYM_FAIL
	if(!bot_transcript_said("waiting for them to move"))
		fail_reason = "the monkey went in, but it never waited on the one in the way"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/duty/genetics/monkey_in_front_of_the_scanner/release_run()
	var/subject = first_placed("q")
	if(subject)
		UnregisterSignal(subject, COMSIG_MOVABLE_MOVED)
	if(!QDELETED(in_the_way))
		qdel(in_the_way)
	return ..()

/// The user's ruling (2026-12-05): a Roboticist does research when no scientist is alive. Bot Shift bm8a runs 5 and 12 had no Scientist
/// or Research Director all shift, and the points sat in the bank.
/datum/bot_scenario/duty/science/stand_in
	duty_type = /datum/bot_duty/research/stand_in
	job = "Roboticist"
	name = "science: a Roboticist does the research when nobody in Science is alive"
	desc = "Points in the bank, an R&D console down the corridor, and no Scientist or Research Director anywhere. The Roboticist walks over and unlocks what the department can afford, a node a click."
	layout = list(
		"#########",
		"#B.....C#",
		"#########")

/datum/bot_scenario/duty/science/stand_in/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return (brain.nodes_researched && brain.state == BOT_STATE_WANDER) ? BOT_GYM_PASS : BOT_GYM_PENDING

/// A Scientist about: the research is theirs, and the Roboticist leaves it to them.
/datum/bot_scenario/duty/science/stand_in/scientist_about
	name = "science: a Roboticist leaves the research to a Scientist who's alive"
	desc = "As above, with a Scientist stood at the far end of the room. Twenty seconds on, the Roboticist hasn't touched the console."
	layout = list(
		"#########",
		"#B.....C#",
		"#s......#",
		"#########")
	time_limit = 30 SECONDS
	var/mob/living/carbon/human/scientist

/datum/bot_scenario/duty/science/stand_in/scientist_about/post_spawn()
	..()
	scientist = second_bot(first_marker("s"), "Robin Labcoat")
	scientist.mind.assigned_role = "Scientist"

/datum/bot_scenario/duty/science/stand_in/scientist_about/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.nodes_researched || bot_transcript_said("nobody in Science"))
		fail_reason = "did the research with a Scientist stood there"
		return BOT_GYM_FAIL
	return world.time - start_time > 20 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/science/stand_in/scientist_about/release_run()
	if(!QDELETED(scientist))
		qdel(scientist)
	return ..()

/// A full gym's arenas are all on one map level, and the check for a Scientist alive counted every arena's: in the crowd the Roboticist
/// never started (8 of 13 full gyms, night 2026-12-05). One in a walled room of its own, as another arena is, isn't in its department.
/datum/bot_scenario/duty/science/stand_in/other_arena
	name = "science: a Scientist in another of the gym's arenas doesn't keep the Roboticist from the research"
	desc = "As a Roboticist doing the research with nobody in Science, with a Scientist alive behind the wall in a room of its own, as in another arena of a full gym. The Roboticist does the research."
	layout = list(
		"#########",
		"#B.....C#",
		"#########",
		"#kkkkkks#",
		"#########")
	var/mob/living/carbon/human/scientist

/datum/bot_scenario/duty/science/stand_in/other_arena/setup()
	..()
	var/area/room = new /area/bot_gym_locked_room
	for(var/char in list("k", "s"))
		for(var/turf/T as anything in markers[char])
			var/area/old_area = T.loc
			old_area.contents -= T
			room.contents += T
			T.change_area(old_area, room)

/datum/bot_scenario/duty/science/stand_in/other_arena/post_spawn()
	..()
	scientist = second_bot(first_marker("s"), "Robin Labcoat")
	scientist.mind.assigned_role = "Scientist"

/datum/bot_scenario/duty/science/stand_in/other_arena/release_run()
	if(!QDELETED(scientist))
		qdel(scientist)
	return ..()
