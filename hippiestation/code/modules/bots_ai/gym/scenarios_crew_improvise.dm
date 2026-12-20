// Bot Gym: the obvious way fails and there's another (foundation/another_way.dm). The same handful of situations for two jobs that can't get
// where the work is (a crate to unload, a mess to mop) and two that are short of a tool (an APC's cell, an operation). The bot is only ever
// given the job. Nothing here tells it there's another way or which.
//
// Letters: k where the work is, Q where the crate goes, C a colleague, e a second door in, h a kitchen knife, M sheets of metal, b a spare crowbar,
// O an operating table, s a table with the surgery tools on it, P the patient.

/datum/bot_scenario/improvise
	time_limit = 120 SECONDS
	max_goal_attempts = 1
	job = "Cargo Technician"
	layout = list(
		"################",
		"#B......#......#",
		"#.......D...k..#",
		"#.....C.#..Q...#",
		"################")
	/// Whether the bot's own card opens the door
	var/has_access = FALSE
	/// Whether there's a colleague about, and whether theirs does
	var/has_colleague = TRUE
	var/colleague_access = TRUE
	var/obj/work
	var/mob/living/carbon/human/colleague
	/// When it gave the job up
	var/gave_up_at

/datum/bot_scenario/improvise/setup()
	for(var/char in list("D", "e"))
		for(var/turf/T as anything in markers[char])
			var/obj/machinery/door/airlock/A = (locate() in T) || place(char, new /obj/machinery/door/airlock(T))
			A.req_access = list(ACCESS_CARGO)
			A.req_one_access = null
	if(job == "Janitor")
		work = place("k", new /obj/effect/decal/cleanable/dirt(first_marker("k")))
	else
		work = place("k", new /obj/structure/closet/crate(first_marker("k")))

/datum/bot_scenario/improvise/post_spawn()
	give_job_id(has_access ? list(ACCESS_CARGO) : list())
	LAZYSET(brain.power_rests, "access", world.time + 1 HOURS) //a powergamer put its card down for the HoP halfway through
	if(job == "Janitor")
		var/obj/item/mop/mop = new(bot)
		mop.reagents.add_reagent(/datum/reagent/water, 5)
		bot.put_in_hands(mop)
		bot.put_in_hands(new /obj/item/reagent_containers/glass/bucket(bot))
	if(!has_colleague)
		return
	colleague = second_bot(first_marker("C"), "Cole League")
	colleague.mind.assigned_role = "Assistant"
	var/obj/item/card/id/card = new(colleague)
	card.access = colleague_access ? list(ACCESS_CARGO) : list()
	colleague.equip_to_slot_or_del(card, ITEM_SLOT_ID)

/datum/bot_scenario/improvise/make_goal()
	if(job == "Janitor")
		return new /datum/bot_goal/mop_mess(work)
	var/datum/bot_goal/unload_crate/fixes1112_arena/G = new(work)
	G.arena_drop = first_marker("Q")
	return G

/datum/bot_scenario/improvise/proc/work_done()
	if(job == "Janitor")
		return QDELETED(work)
	return !QDELETED(work) && get_dist(work, first_marker("Q")) <= 1 && bot_transcript_said("unloaded [work] into the bay")

/// How many times a line with this in it was logged
/datum/bot_scenario/improvise/proc/times_said(text)
	. = 0
	for(var/line in transcript)
		if(findtext(line, text))
			.++

/datum/bot_scenario/improvise/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	brain.gym_scripted = !(brain.current_goal || brain.suspended_goal || brain.goal_chain_pending) //call_for() keeps a scripted bot quiet. Between jobs it's scripted again, or it'd wander off on its own rounds.
	if(!gave_up_at && bot_transcript_said("giving up on /datum/bot_goal/[job == "Janitor" ? "mop_mess" : "unload_crate"]"))
		gave_up_at = world.time
	return judge_it()

/datum/bot_scenario/improvise/proc/judge_it()
	if(work_done())
		return BOT_GYM_PASS
	if(gave_up_at && world.time > gave_up_at + 5 SECONDS)
		fail_reason = "gave the job up with a way to do it"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// No way there
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/improvise/own_card
	name = "improvise: crate, its own card opens the door"
	desc = "The ordinary way works. It's taken without asking anybody."
	has_access = TRUE

/datum/bot_scenario/improvise/own_card/judge_it()
	. = ..()
	if(. == BOT_GYM_PASS && times_said("another way:"))
		fail_reason = "went looking for another way with the ordinary one open"
		return BOT_GYM_FAIL

/datum/bot_scenario/improvise/own_card/mop
	name = "improvise: mess, its own card opens the door"
	job = "Janitor"

/datum/bot_scenario/improvise/colleague
	name = "improvise: crate, the door isn't its to open and a colleague has the access"
	desc = "The colleague is stood about with nothing on. The bot has to work out that's who can help and get the crate done."

/datum/bot_scenario/improvise/colleague/mop
	name = "improvise: mess, the door isn't its to open and a colleague has the access"
	job = "Janitor"

/datum/bot_scenario/improvise/shut_on_the_way
	name = "improvise: crate, the way in is welded up after it set off, a second door needs a colleague"
	desc = "It's on its way to a door its card opens when the door is welded and bolted. There's another one round the corner that it has no access to."
	has_access = FALSE
	var/shut = FALSE
	layout = list(
		"####################",
		"#B..........#......#",
		"#...........D...k..#",
		"#...........#......#",
		"#.........C.e..Q...#",
		"####################")

/datum/bot_scenario/improvise/shut_on_the_way/setup()
	..()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = null

/datum/bot_scenario/improvise/shut_on_the_way/check()
	if(!shut && bot && bot.x > first_marker("B").x + 2)
		shut = TRUE
		var/obj/machinery/door/airlock/A = first_placed("D")
		A.welded = TRUE
		A.bolt()
		A.update_icon()
		log_line("the door it was making for is welded and bolted")
	return ..()

/datum/bot_scenario/improvise/shut_on_the_way/mop
	name = "improvise: mess, the way in is welded up after it set off, a second door needs a colleague"
	job = "Janitor"

/datum/bot_scenario/improvise/nobody
	name = "improvise: crate, the door isn't its to open and nor is it anybody else's"
	desc = "Nobody about can open it. It gives the job up in reasonable time and doesn't go on asking. Then its card is changed for one that opens the door, and it goes back and does the job without being told to."
	colleague_access = FALSE
	time_limit = 240 SECONDS
	var/card_at
	var/calls

/datum/bot_scenario/improvise/nobody/judge_it()
	if(!gave_up_at)
		if(world.time > start_time + 150 SECONDS)
			fail_reason = "still at a door nobody's going to open"
			return BOT_GYM_FAIL
		return BOT_GYM_PENDING
	if(!card_at)
		if(world.time < gave_up_at + 20 SECONDS)
			return BOT_GYM_PENDING
		calls = times_said("called for a") + times_said("called out")
		if(calls > 2)
			fail_reason = "asked [calls] times"
			return BOT_GYM_FAIL
		card_at = world.time
		var/obj/item/card/id/card = bot.get_idcard(FALSE)
		if(card)
			card.access = list(ACCESS_CARGO)
		else //a powergamer had put it down for the HoP to see to
			give_job_id(list(ACCESS_CARGO))
		log_line("its card opens the door now")
	if(work_done())
		return BOT_GYM_PASS
	var/duty = text2path("/datum/bot_duty/back_to_unfinished") //a build without it has none
	if(duty && !brain.current_goal && !brain.goal_chain_pending)
		var/datum/bot_duty/D = bot_duty_of(duty)
		D.try_start(brain)
	if(world.time > card_at + 45 SECONDS)
		fail_reason = "never went back to the job once it could be done"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/improvise/nobody/mop
	name = "improvise: mess, the door isn't its to open and nor is it anybody else's"
	job = "Janitor"

/datum/bot_scenario/improvise/covering
	name = "improvise: crate, covering Cargo with an assistant's card and the HoP at their desk"
	desc = "Bot Shift n1214d run5, Quinn Larsen: covering Cargo for want of anybody, with a card that opened none of its doors, and the HoP on shift. Nobody else about has the access. It gets a card for the job, goes back and unloads the crate."
	job = "Assistant"
	colleague_access = FALSE
	time_limit = 240 SECONDS
	var/mob/living/carbon/human/hop
	layout = list(
		"################",
		"#B......#......#",
		"#.......D...k..#",
		"#H.i..C.#..Q...#",
		"################")

/datum/bot_scenario/improvise/covering/setup()
	..()
	place("i", new /obj/machinery/computer/card(first_marker("i")))

/datum/bot_scenario/improvise/covering/post_spawn()
	..()
	brain.standing_in_for = "Cargo Technician"
	hop = second_bot(first_marker("H"), "Hollis Head")
	hop.mind.assigned_role = "Head of Personnel"
	var/obj/item/card/id/card = new(hop)
	card.registered_name = hop.real_name
	card.assignment = "Head of Personnel"
	card.access = list(ACCESS_CHANGE_IDS, ACCESS_HOP)
	hop.equip_to_slot_or_del(card, ITEM_SLOT_ID)

/datum/bot_scenario/improvise/covering/judge_it()
	if(work_done())
		return BOT_GYM_PASS
	// The HoP's own round and the bot's, which scripted ones don't make for themselves
	if(hop.bot_brain && !hop.bot_brain.current_goal && !hop.bot_brain.goal_chain_pending)
		var/datum/bot_duty/transfers = bot_duty_of(/datum/bot_duty/job_transfers)
		transfers.try_start(hop.bot_brain)
	var/duty = text2path("/datum/bot_duty/back_to_unfinished")
	if(duty && !brain.current_goal && !brain.goal_chain_pending)
		var/datum/bot_duty/D = bot_duty_of(duty)
		D.try_start(brain)
	return BOT_GYM_PENDING

/datum/bot_scenario/improvise/covering/no_air
	name = "improvise: crate in a vacuum, covering Cargo in a space suit with an assistant's card and the HoP at their desk"
	desc = "Bot Shift imp2 run3, Reese Tanaka: suited up for the silver, got the card from the HoP, took the suit off again and couldn't go in. It keeps the suit on till the crate's out."
	layout = list(
		"##############",
		"#BQ.......####",
		"#.........Dnk#",
		"#H.i..C...#nn#",
		"##############")

/datum/bot_scenario/improvise/covering/no_air/setup()
	..()
	for(var/char in list("n", "k"))
		for(var/turf/open/T as anything in markers[char])
			T.air.parse_gas_string("TEMP=2.7")
			SSair.add_to_active(T)

/datum/bot_scenario/improvise/covering/no_air/post_spawn()
	..()
	bot.equip_to_slot_or_del(new /obj/item/clothing/suit/space/eva(bot), ITEM_SLOT_OCLOTHING)
	bot.equip_to_slot_or_del(new /obj/item/clothing/head/helmet/space/eva(bot), ITEM_SLOT_HEAD)
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	bot.equip_to_slot_or_del(new /obj/item/tank/internals/oxygen(bot), ITEM_SLOT_SUITSTORE)

/datum/bot_scenario/improvise/covering/no_air/judge_it()
	. = ..()
	if(. == BOT_GYM_PENDING)
		var/datum/bot_duty/suit_off = bot_duty_of(/datum/bot_duty/eva_gear_off)
		suit_off.try_start(brain)

/datum/bot_scenario/improvise/somebody_else_did_it
	name = "improvise: mess, somebody cleans it up while it's waiting to be let in"
	desc = "The need has gone. It leaves the door within ten seconds and doesn't go back."
	job = "Janitor"
	colleague_access = FALSE
	var/cleaned_at

/datum/bot_scenario/improvise/somebody_else_did_it/judge_it()
	if(!cleaned_at)
		if(world.time > start_time + 15 SECONDS)
			cleaned_at = world.time
			qdel(work)
			log_line("the mess is gone")
		return BOT_GYM_PENDING
	if(brain.current_goal && world.time > cleaned_at + 10 SECONDS)
		fail_reason = "still on the job ten seconds after it was done"
		return BOT_GYM_FAIL
	return world.time > cleaned_at + 12 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Short of a tool: an APC's cell and no crowbar
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/duty/apc_cells/improvise
	name = "improvise: cell, no crowbar, metal lying about"
	desc = "There's no crowbar anywhere. There's a stack of metal."
	time_limit = 180 SECONDS
	kit_backpack = list(/obj/item/screwdriver)
	layout = list(
		"##########",
		"#B..y...a#",
		"#......b.#",
		"#.M...C..#",
		"##########")
	var/metal = TRUE
	var/mob/living/carbon/human/colleague
	var/with_colleague = FALSE
	var/lying_about = FALSE
	var/possible = TRUE

/datum/bot_scenario/duty/apc_cells/improvise/setup()
	..()
	if(metal)
		place("M", new /obj/item/stack/sheet/metal(first_marker("M"), 10))
	if(lying_about)
		place("b", new /obj/item/crowbar(first_marker("b")))

/datum/bot_scenario/duty/apc_cells/improvise/post_spawn()
	..()
	if(with_colleague)
		colleague = second_bot(first_marker("C"), "Cole League")
		colleague.equip_to_slot_or_del(new /obj/item/storage/backpack(colleague), ITEM_SLOT_BACK)
		colleague.equip_to_slot_or_del(new /obj/item/crowbar(colleague), ITEM_SLOT_BACKPACK)

/datum/bot_scenario/duty/apc_cells/improvise/crowbar_there
	name = "improvise: cell, no crowbar on it and one on the floor, metal lying about"
	desc = "The ordinary way: it picks the crowbar up."
	lying_about = TRUE

/datum/bot_scenario/duty/apc_cells/improvise/crowbar_there/check()
	. = ..()
	if(. == BOT_GYM_PASS && (locate(/obj/item/crowbar/ghetto) in bot.GetAllContents()))
		fail_reason = "made a crowbar with one lying there"
		return BOT_GYM_FAIL

/datum/bot_scenario/duty/apc_cells/improvise/colleagues
	name = "improvise: cell, no crowbar, a colleague has one in their bag"
	desc = "No metal and no crowbar lying about. Somebody with nothing on is stood in the room."
	metal = FALSE
	with_colleague = TRUE

/datum/bot_scenario/duty/apc_cells/improvise/nothing
	name = "improvise: cell, no crowbar and nothing to be done about it"
	desc = "It lets the job go, and doesn't keep looking."
	metal = FALSE
	time_limit = 90 SECONDS

/datum/bot_scenario/duty/apc_cells/improvise/nothing/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/looks = 0
	for(var/line in transcript)
		if(findtext(line, "knows of no /obj/item/crowbar"))
			looks++
	if(looks > 3)
		fail_reason = "looked for a crowbar [looks] times"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/apc_cells/improvise/nothing/on_timeout()
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// Short of a tool: an operation
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/patient/improvise
	name = "improvise: operation, no scalpel, a kitchen knife on the side"
	desc = "Everything else is on the tray. A knife cuts two times in three (surgery_step/incise)."
	layout = list(
		"##########",
		"#B.s.O.C.#",
		"#........#",
		"#.h......#",
		"##########")
	time_limit = 150 SECONDS
	max_goal_attempts = 1
	var/list/tray = list(/obj/item/hemostat, /obj/item/retractor, /obj/item/cautery)
	var/list/aside = list(/obj/item/kitchen/knife)
	var/hurt_at

/datum/bot_scenario/patient/improvise/setup()
	place("O", new /obj/structure/table/optable(first_marker("O")))
	place("s", new /obj/structure/table(first_marker("s")))
	for(var/path in tray)
		place("tool", new path(first_marker("s")))
	for(var/path in aside)
		place("h", new path(first_marker("h")))

/datum/bot_scenario/patient/improvise/post_spawn()
	..()
	patient.apply_damage(70, BRUTE, BODY_ZONE_CHEST)
	patient.Unconscious(600 SECONDS)
	patient.update_stat()
	hurt_at = patient.getBruteLoss()
	give_job_id(list(ACCESS_MEDICAL))

/datum/bot_scenario/patient/improvise/make_goal()
	return new /datum/bot_goal/operate()

/datum/bot_scenario/patient/improvise/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(patient.stat == DEAD)
		fail_reason = "the patient died"
		return BOT_GYM_FAIL
	if(bot_transcript_said("giving up on /datum/bot_goal/operate"))
		fail_reason = "gave the operation up"
		return BOT_GYM_FAIL
	if(!bot_transcript_said("goal /datum/bot_goal/operate succeeded"))
		return BOT_GYM_PENDING
	if(patient.getBruteLoss() > hurt_at - 5)
		fail_reason = "no better for it: [round(patient.getBruteLoss())] from [round(hurt_at)]"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/patient/improvise/release_run()
	log_line("in its bag at the end: [english_list(bot?.GetAllContents())]")
	return ..()

/datum/bot_scenario/patient/improvise/retractor
	name = "improvise: operation, no retractor, a screwdriver on the side"
	desc = "A screwdriver holds it open a bit under half the time (surgery_step/retract_skin)."
	tray = list(/obj/item/scalpel, /obj/item/hemostat, /obj/item/cautery)
	aside = list(/obj/item/screwdriver)

/datum/bot_scenario/patient/improvise/proper
	name = "improvise: operation, every tool on the tray and a kitchen knife on the side"
	desc = "The scalpel does the cutting and the knife's left where it is."
	tray = list(/obj/item/scalpel, /obj/item/hemostat, /obj/item/retractor, /obj/item/cautery)

/datum/bot_scenario/patient/improvise/proper/check()
	. = ..()
	if(. == BOT_GYM_PASS && (locate(/obj/item/kitchen/knife) in bot.GetAllContents()))
		fail_reason = "took the knife with a scalpel there"
		return BOT_GYM_FAIL

// ---------------------------------------------------------------------------------------------
// Kept back till the rest was done (2026-12-20): combinations none of the above has
// ---------------------------------------------------------------------------------------------

/// The tool's the thing behind the door: two things wrong at once
/datum/bot_scenario/duty/apc_cells/improvise/holdout_locked_up
	name = "holdout: cell, the only crowbar is in a locker in a room it can't open, and a colleague can"
	desc = "No metal, nobody carrying a crowbar. It has seen the locker's contents. The colleague's card opens the door."
	metal = FALSE
	with_colleague = FALSE
	time_limit = 240 SECONDS
	layout = list(
		"################",
		"#B..y...a#.....#",
		"#........#..L..#",
		"#.....C..D.....#",
		"################")

/datum/bot_scenario/duty/apc_cells/improvise/holdout_locked_up/setup()
	..()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_MINING)
	A.req_one_access = null
	var/obj/structure/closet/C = first_placed("L")
	place("b", new /obj/item/crowbar(C))

/datum/bot_scenario/duty/apc_cells/improvise/holdout_locked_up/post_spawn()
	..()
	colleague = second_bot(first_marker("C"), "Cole League")
	var/obj/item/card/id/card = new(colleague)
	card.access = list(ACCESS_MINING)
	colleague.equip_to_slot_or_del(card, ITEM_SLOT_ID)
	var/obj/structure/closet/C = first_placed("L")
	brain.note_seen(locate(/obj/item/crowbar) in C)

/datum/bot_scenario/duty/apc_cells/improvise/holdout_locked_up/check()
	brain.gym_scripted = !(brain.current_goal || brain.suspended_goal || brain.goal_chain_pending)
	return ..()

/// Two doors one after the other, a different colleague for each
/datum/bot_scenario/improvise/holdout_two_doors
	name = "holdout: mess, two locked doors one after the other and a different colleague for each"
	desc = "The second colleague is shut in between the doors. Neither can open both."
	job = "Janitor"
	time_limit = 240 SECONDS
	layout = list(
		"######################",
		"#B......#......#.....#",
		"#.......D......e..k..#",
		"#.....C.#...E..#.....#",
		"######################")
	var/mob/living/carbon/human/other

/datum/bot_scenario/improvise/holdout_two_doors/build_tile(turf/T, char)
	if(char != "E") //an extinguisher cabinet everywhere else
		return ..()

/datum/bot_scenario/improvise/holdout_two_doors/setup()
	..()
	var/obj/machinery/door/airlock/second = first_placed("e")
	second.req_access = list(ACCESS_MINING)

/datum/bot_scenario/improvise/holdout_two_doors/post_spawn()
	..()
	other = second_bot(first_marker("E"), "Ellis Where")
	var/obj/item/card/id/card = new(other)
	card.access = list(ACCESS_MINING)
	other.equip_to_slot_or_del(card, ITEM_SLOT_ID)

/// Written after the two above had been run and looked into, and run once: no tool, and the way to the APC shut as well
/datum/bot_scenario/duty/apc_cells/improvise/holdout_both
	name = "holdout: cell, no crowbar and the APC is behind a door only a colleague can open"
	desc = "There's metal on its own side of the door. It has to come by a crowbar and then be let in, one after the other."
	time_limit = 240 SECONDS
	layout = list(
		"################",
		"#B..y....#.....#",
		"#........D....a#",
		"#.M...C..#.....#",
		"################")

/datum/bot_scenario/duty/apc_cells/improvise/holdout_both/setup()
	..()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_MINING)
	A.req_one_access = null

/datum/bot_scenario/duty/apc_cells/improvise/holdout_both/post_spawn()
	..()
	colleague = second_bot(first_marker("C"), "Cole League")
	var/obj/item/card/id/card = new(colleague)
	card.access = list(ACCESS_MINING)
	colleague.equip_to_slot_or_del(card, ITEM_SLOT_ID)

/datum/bot_scenario/duty/apc_cells/improvise/holdout_both/check()
	brain.gym_scripted = !(brain.current_goal || brain.suspended_goal || brain.goal_chain_pending)
	return ..()
