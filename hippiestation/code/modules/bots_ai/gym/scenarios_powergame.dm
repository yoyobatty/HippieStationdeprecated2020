// Bot Gym scenarios for powergaming (goals/powergame.dm).

/// A DNA scanner at `scanner_at` and its console at `console_at` (side by side), with a gene stored on the console.
/datum/bot_scenario/proc/build_genetics(turf/scanner_at, turf/console_at, stored_type)
	var/obj/machinery/dna_scannernew/S = new(scanner_at)
	var/obj/machinery/computer/scan_consolenew/C = new(console_at)
	if(!C.connected)
		C.connected = S
	C.stored_mutations += new stored_type()
	place("s", S)
	place("k", C)
	return C

/datum/bot_scenario/powergame_mutator
	name = "powergame: prints itself a mutator at Genetics and injects it"
	desc = "A powergamer with the run of Genetics. The console has Strength stored. It prints a mutator off it and injects it."
	job = "Assistant"
	layout = list(
		"#########",
		"#B....sk#",
		"#.......#",
		"#########")
	time_limit = 60 SECONDS

/datum/bot_scenario/powergame_mutator/setup()
	build_genetics(first_marker("s"), first_marker("k"), /datum/mutation/human/strong)

/datum/bot_scenario/powergame_mutator/post_spawn()
	brain.set_playstyle(BOT_STYLE_POWERGAMER)

/datum/bot_scenario/powergame_mutator/make_goal()
	if(goal_attempts > 1)
		return null
	var/datum/bot_duty/D = bot_duty_of(text2path("/datum/bot_duty/power_ladder"))
	if(!D)
		log_line("there's no such duty")
	else
		LAZYSET(brain.power_rests, "access", world.time + 1 HOURS) //this one's about the powers
		if(!D.try_start(brain))
			log_line("the duty didn't start")
	return null

/datum/bot_scenario/powergame_mutator/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.dna?.get_mutation(/datum/mutation/human/strong))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/powergame_access
	name = "powergame: asks the HoP for more access"
	desc = "A powergamer whose card opens next to nothing puts it down for the HoP and asks for maintenance and the departments with the good stuff in them."
	job = "Assistant"
	layout = list(
		"#######",
		"#B....#",
		"#######")
	time_limit = 20 SECONDS

/datum/bot_scenario/powergame_access/post_spawn()
	brain.set_playstyle(BOT_STYLE_POWERGAMER)
	give_job_id(list(ACCESS_MAINT_TUNNELS))

/datum/bot_scenario/powergame_access/make_goal()
	if(goal_attempts > 1)
		return null
	var/datum/bot_duty/D = bot_duty_of(text2path("/datum/bot_duty/power_ladder"))
	if(!D)
		log_line("there's no such duty")
	else if(!D.try_start(brain))
		log_line("the duty didn't start")
	return null

/datum/bot_scenario/powergame_access/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/item/card/id/card = locate() in get_turf(bot)
	if(!card)
		for(var/obj/item/card/id/C in range(1, bot))
			if(isturf(C.loc))
				card = C
	if(!card)
		return BOT_GYM_PENDING
	for(var/line in transcript)
		if(findtext(line, "research") && findtext(line, "access"))
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/powergame_geneticist
	name = "powergame: the Geneticist brings over a mutator somebody asked for"
	desc = "Somebody asks Genetics on the radio for a power. The Geneticist prints a mutator off a gene stored on its console and puts it down at their feet."
	job = "Geneticist"
	layout = list(
		"##########",
		"#B..sk...#",
		"#.......C#",
		"##########")
	time_limit = 60 SECONDS
	var/mob/living/carbon/human/visitor

/datum/bot_scenario/powergame_geneticist/setup()
	build_genetics(first_marker("s"), first_marker("k"), /datum/mutation/human/strong)

/datum/bot_scenario/powergame_geneticist/post_spawn()
	visitor = stand_in(first_marker("C"), "Casey Visitor")
	addtimer(CALLBACK(src, PROC_REF(ask)), 2 SECONDS)

/datum/bot_scenario/powergame_geneticist/make_goal()
	return null

/datum/bot_scenario/powergame_geneticist/proc/ask()
	if(result != BOT_GYM_PENDING || QDELETED(visitor))
		return
	var/kind_type = text2path("/datum/bot_request_kind/genes")
	var/datum/bot_request_kind/kind = kind_type ? (locate(kind_type) in GLOB.bot_request_kinds) : null
	if(!kind)
		log_line("there's no such request")
		return
	log_line("visitor (over the radio): \"Genetics, could I get a Strength mutator?\"")
	var/datum/bot_request/R = bot_new_request(kind, visitor, null, visitor)
	bot_offer_request(R)

/datum/bot_scenario/powergame_geneticist/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/obj/item/dnainjector/activator/I in range(1, visitor))
		if(isturf(I.loc) && bot_injector_gives(I, visitor))
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/powergame_chemist
	name = "powergame: a chemist brings heal pills to whoever asked"
	desc = "Somebody asks Chemistry on the radio for tricord. The chemist has three tricordrazine pills on it, takes one over and puts it down at their feet."
	job = "Chemist"
	layout = list(
		"##########",
		"#B.......#",
		"#.......C#",
		"##########")
	time_limit = 40 SECONDS
	var/mob/living/carbon/human/visitor

/datum/bot_scenario/powergame_chemist/post_spawn()
	for(var/i in 1 to 3)
		var/obj/item/reagent_containers/pill/P = new(bot)
		P.name = "tricordrazine pill"
		P.reagents.add_reagent(/datum/reagent/medicine/tricordrazine, 15)
		bot.equip_to_slot_or_del(P, ITEM_SLOT_BACKPACK)
	visitor = stand_in(first_marker("C"), "Casey Visitor")
	addtimer(CALLBACK(src, PROC_REF(ask)), 2 SECONDS)

/datum/bot_scenario/powergame_chemist/make_goal()
	return null

/datum/bot_scenario/powergame_chemist/proc/ask()
	if(result != BOT_GYM_PENDING || QDELETED(visitor))
		return
	var/kind_type = text2path("/datum/bot_request_kind/heal_chems")
	var/datum/bot_request_kind/kind = kind_type ? (locate(kind_type) in GLOB.bot_request_kinds) : null
	if(!kind)
		log_line("there's no such request")
		return
	log_line("visitor (over the radio): \"Chemistry, could I get a couple of tricord pills?\"")
	bot_offer_request(bot_new_request(kind, visitor, null, visitor))

/datum/bot_scenario/powergame_chemist/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/obj/item/reagent_containers/pill/P in range(1, visitor))
		if(isturf(P.loc) && P.reagents.has_reagent(/datum/reagent/medicine/tricordrazine))
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/powergame_virus
	name = "powergame: a virologist brews itself a healing virus and drinks it"
	desc = "A powergamer Virologist, the virus fridge (f) with its flu and plasma, and the PanDEMIC (p). It works the flu up a drop of plasma at a time until the virus heals and does nothing worse than a cough, and takes a gulp. If the plasma runs out first it leaves it: that's a pass too, as long as it never drank a bad one."
	job = "Virologist"
	time_limit = 150 SECONDS
	kit_backpack = list(/obj/item/reagent_containers/glass/beaker/large)
	layout = list(
		"##############",
		"#B..f..p.....#",
		"#............#",
		"##############")

/datum/bot_scenario/powergame_virus/build_tile(turf/T, char)
	switch(char)
		if("f")
			place(char, new /obj/machinery/smartfridge/chemistry/virology/preloaded(T))
		if("p")
			place(char, new /obj/machinery/computer/pandemic(T))
		else
			return ..()

/datum/bot_scenario/powergame_virus/post_spawn()
	brain.set_playstyle(BOT_STYLE_POWERGAMER)

/datum/bot_scenario/powergame_virus/make_goal()
	if(goal_attempts > 1)
		return null
	var/datum/bot_duty/D = bot_duty_of(text2path("/datum/bot_duty/power_ladder"))
	if(!D)
		log_line("there's no such duty")
		return null
	for(var/rung in list("access", "genes", "heals", "gun"))
		LAZYSET(brain.power_rests, rung, world.time + 1 HOURS) //this one's about the virus
	if(!D.try_start(brain))
		log_line("the duty didn't start")
	return null

/datum/bot_scenario/powergame_virus/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/datum/disease/advance/D in bot.diseases)
		if(!bot_virus_good(D))
			fail_reason = "drank a virus that isn't all good: [bot_virus_symptoms(D)]"
			return BOT_GYM_FAIL
		log_line("infected with [bot_virus_symptoms(D)]")
		return BOT_GYM_PASS
	for(var/line in transcript)
		if(findtext(line, "no good to me"))
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/self_heal_patch
	name = "self-heal: one patch, and a wait for it to work"
	desc = "Hurt with three brute patches in its bag. It puts one on and lets it work, rather than three in a row and a give-up because it wasn't better the moment after each."
	job = "Assistant"
	layout = list(
		"#######",
		"#B....#",
		"#######")
	time_limit = 25 SECONDS

/datum/bot_scenario/self_heal_patch/post_spawn()
	for(var/i in 1 to 3)
		bot.equip_to_slot_or_del(new /obj/item/reagent_containers/pill/patch/styptic(bot), ITEM_SLOT_BACKPACK)
	bot.adjustBruteLoss(40)

/datum/bot_scenario/self_heal_patch/make_goal()
	if(goal_attempts > 1)
		return null
	if(!brain.try_self_heal_round())
		log_line("didn't start healing")
	return null

/datum/bot_scenario/self_heal_patch/proc/patches_left()
	. = 0
	for(var/obj/item/reagent_containers/pill/patch/styptic/P in bot.GetAllContents())
		.++

/datum/bot_scenario/self_heal_patch/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(patches_left() < 2)
		fail_reason = "used [3 - patches_left()] patches"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/self_heal_patch/on_timeout()
	if(patches_left() == 2)
		return BOT_GYM_PASS
	fail_reason = "used [3 - patches_left()] patches"
	return BOT_GYM_FAIL

/datum/bot_scenario/powergame_laser_eyes
	name = "powergame: laser eyes at somebody across the room"
	desc = "A bot with the laser eyes mutation and no gun is attacked from across the room. It fires its eyes at them rather than only running in to punch."
	job = "Assistant"
	layout = list(
		"##########",
		"#B.....C.#",
		"##########")
	time_limit = 15 SECONDS
	var/mob/living/carbon/human/foe

/datum/bot_scenario/powergame_laser_eyes/post_spawn()
	bot.dna.add_mutation(/datum/mutation/human/laser_eyes, MUT_EXTRA)
	foe = stand_in(first_marker("C"), "Casey Assailant")
	brain.on_attacked(foe, "shot", null)

/datum/bot_scenario/powergame_laser_eyes/make_goal()
	return null

/datum/bot_scenario/powergame_laser_eyes/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return (!QDELETED(foe) && foe.getFireLoss() > 0) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/powergame_hulk_gun
	name = "powergame: a hulk with a gun closes in and punches"
	desc = "A bot with Hulk and a laser gun in its hand is attacked from across the room. A hulk's fingers don't fit the trigger, so it goes in with its fists instead of clicking the gun at them."
	job = "Assistant"
	layout = list(
		"##########",
		"#B.....C.#",
		"##########")
	time_limit = 20 SECONDS
	var/mob/living/carbon/human/foe

/datum/bot_scenario/powergame_hulk_gun/post_spawn()
	bot.dna.add_mutation(HULK, MUT_EXTRA)
	bot.put_in_hands(new /obj/item/gun/energy/laser(bot))
	foe = stand_in(first_marker("C"), "Casey Assailant")
	brain.on_attacked(foe, "shot", null)

/datum/bot_scenario/powergame_hulk_gun/make_goal()
	return null

/datum/bot_scenario/powergame_hulk_gun/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "attacking Casey Assailant") || findtext(line, "hitting Casey Assailant"))
			return BOT_GYM_PASS //in with its hands: a shove or a punch
	return BOT_GYM_PENDING

/datum/bot_scenario/self_heal_right_kit
	name = "self-heal: the kit with bandages in it, not the nearer oxygen kit"
	desc = "Cut about, nothing on it, an oxygen kit two steps off and a first-aid kit with bruise packs further along. It took the nearest kit of any kind, found nothing in it for cuts, and gave itself up."
	job = "Assistant"
	time_limit = 40 SECONDS
	max_goal_attempts = 1
	layout = list(
		"##########",
		"#B.o....k#",
		"##########")

/datum/bot_scenario/self_heal_right_kit/setup()
	place("o", new /obj/item/storage/firstaid/o2(first_marker("o")))
	place("k", new /obj/item/storage/firstaid/regular(first_marker("k")))

/datum/bot_scenario/self_heal_right_kit/post_spawn()
	bot.apply_damage(45, BRUTE, BODY_ZONE_CHEST)

/datum/bot_scenario/self_heal_right_kit/make_goal()
	return new /datum/bot_goal/self_heal()

/datum/bot_scenario/self_heal_right_kit/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "nothing reachable to restock"))
			fail_reason = "went for the oxygen kit and found nothing for cuts in it"
			return BOT_GYM_FAIL
	return bot.getBruteLoss() < 35 ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/powergame_nanites
	name = "powergame: gets in the nanite chamber and asks Science, and comes out with nanites"
	desc = "A powergamer with no nanites, a nanite chamber with its console, and a scientist about. It gets in, asks on the radio, the scientist works the console, and it comes out on the cloud."
	job = "Assistant"
	// Over BOT_SHUT_IN_TILES of floor, or the scientist counted itself shut in (bot_doors.dm is_shut_in()) and wouldn't take a call for a
	// chamber it can't walk onto, and the scenario never got its answer: it failed at the 12-05 base too.
	layout = list(
		"################",
		"#B...NK........#",
		"#......C.......#",
		"#..............#",
		"#..............#",
		"#..............#",
		"#..............#",
		"################")
	time_limit = 60 SECONDS
	var/mob/living/carbon/human/scientist

/datum/bot_scenario/powergame_nanites/setup()
	place("N", new /obj/machinery/nanite_chamber(first_marker("N")))
	var/obj/machinery/computer/nanite_chamber_control/C = place("K", new /obj/machinery/computer/nanite_chamber_control(first_marker("K")))
	C.find_chamber()

/datum/bot_scenario/powergame_nanites/post_spawn()
	brain.set_playstyle(BOT_STYLE_POWERGAMER)
	brain.gym_scripted = FALSE //it asks on the radio (call_for())
	scientist = second_bot(first_marker("C"), "Sci Entist")
	scientist.mind.assigned_role = "Scientist"

/datum/bot_scenario/powergame_nanites/make_goal()
	var/obj/machinery/nanite_chamber/N = first_placed("N")
	return bot_has_nanites(bot) ? null : new /datum/bot_goal/get_nanites(N)

/datum/bot_scenario/powergame_nanites/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return (bot_has_nanites(bot) && isturf(bot.loc)) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/self_heal_aim
	name = "self-heal: the bruise pack goes on the cut, not on the burnt arm"
	desc = "A cut on the chest and a worse burn on the right arm, and only a bruise pack on it. It aimed at the arm, the worst off of the two, where a bruise pack does nothing, three times over, and gave up."
	job = "Assistant"
	time_limit = 30 SECONDS
	max_goal_attempts = 1
	kit_backpack = list(/obj/item/stack/medical/bruise_pack)
	layout = list(
		"######",
		"#B...#",
		"######")

/datum/bot_scenario/self_heal_aim/post_spawn()
	bot.apply_damage(12, BRUTE, BODY_ZONE_CHEST)
	bot.apply_damage(13, BURN, BODY_ZONE_R_ARM)

/datum/bot_scenario/self_heal_aim/make_goal()
	return new /datum/bot_goal/self_heal()

/datum/bot_scenario/self_heal_aim/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "isn't doing anything for me"))
			fail_reason = "bandaged the burnt arm, where a bruise pack does nothing"
			return BOT_GYM_FAIL
	return bot.getBruteLoss() < 5 ? BOT_GYM_PASS : BOT_GYM_PENDING

/// Asked while busy. In round-13.09.35 the chemist took three calls for pills while brewing, said "On my way with them" to each, and
/// brought none: the hand-over only started for a chemist with nothing on. The atmos tech who asked stood 90 s in Engineering SMES.
/datum/bot_scenario/powergame_chemist/busy
	name = "powergame: a chemist asked for heal pills while busy brings them"
	desc = "The same call, while the chemist's standing waiting on something of its own. It leaves that and takes a pill over. It used to say \"On my way\" and never come."

/datum/bot_scenario/powergame_chemist/busy/make_goal()
	return new /datum/bot_goal/await_activator

/datum/bot_scenario/powergame_chemist/busy/ask()
	log_line("chemist busy: [brain.state == BOT_STATE_GOAL ? "yes, [brain.current_goal?.type]" : "no"]")
	return ..()
