// Bot Gym scenarios for being asked things (bot_asks.dm): a job called by its title, "wait", "what you in for?", a job nobody's on,
// pleading when arrested, "X is a traitor!", and asking the HoP for access.

/datum/bot_scenario/chat/title_called
	name = "asks: a job called by its title answers"
	desc = "A crew member says \"cap\" to the Captain. That's being called, like a name: it answers."
	job = "Captain"
	layout = list(
		"#######",
		"#B.C..#",
		"#######")

/datum/bot_scenario/chat/title_called/post_spawn()
	..()
	addtimer(CALLBACK(src, PROC_REF(visitor_says), "cap"), 2 SECONDS)

/datum/bot_scenario/chat/title_called/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return length(spoken()) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/chat/nobody_on_it
	name = "asks: a job nobody's on, somebody says so"
	desc = "A crew member calls for the lawyer and there isn't one. Somebody tells them, rather than the call going unanswered."
	layout = list(
		"#######",
		"#B.C..#",
		"#######")

/datum/bot_scenario/chat/nobody_on_it/post_spawn()
	..()
	GLOB.bot_nobody_said -= "Lawyer"
	addtimer(CALLBACK(src, PROC_REF(visitor_says), "lawyer?"), 2 SECONDS)

/datum/bot_scenario/chat/nobody_on_it/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in spoken())
		if(findtext(lowertext(line), "lawyer"))
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/chat/waits
	name = "asks: told to wait, it stops and listens"
	desc = "The bot is walking off down a corridor. A crew member beside it says its name and \"wait!\". It stops where it is and asks what's up."
	layout = list(
		"#####################",
		"#BC................G#",
		"#####################")
	var/turf/stopped_at
	var/answered_at

/datum/bot_scenario/chat/waits/issue_goal()
	var/datum/bot_goal/walk_up_to/G = new(first_marker("G"))
	brain.gym_scripted = FALSE
	brain.assign_goal(G)
	gym_on_step(1, CALLBACK(src, PROC_REF(visitor_says), "[bot.first_name()], wait!"))

/datum/bot_scenario/chat/waits/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!answered_at)
		if(!length(spoken()))
			return BOT_GYM_PENDING
		answered_at = world.time
		stopped_at = get_turf(bot)
		return BOT_GYM_PENDING
	if(world.time < answered_at + 4 SECONDS)
		return BOT_GYM_PENDING
	if(get_dist(bot, stopped_at) > 1)
		fail_reason = "walked on [get_dist(bot, stopped_at)] tiles after answering"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/chat/in_for
	name = "asks: a prisoner says what it's in for"
	desc = "Somebody asks a bot in cuffs what it's in for. It says the charge it was brigged on, not \"no idea\"."
	layout = list(
		"#######",
		"#B.C..#",
		"#######")

/datum/bot_scenario/chat/in_for/post_spawn()
	..()
	brain.last_charge = "Theft"
	bot.handcuffed = new /obj/item/restraints/handcuffs(bot)
	bot.update_handcuffed()
	addtimer(CALLBACK(src, PROC_REF(visitor_says), "hey [bot.first_name()], what you in for?"), 2 SECONDS)

/datum/bot_scenario/chat/in_for/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in spoken())
		if(findtext(lowertext(line), "theft"))
			return BOT_GYM_PASS
	return length(spoken()) ? BOT_GYM_FAIL : BOT_GYM_PENDING

/datum/bot_scenario/chat/plea
	name = "asks: arrested for hitting a traitor, it's let go on saying so"
	desc = "An officer's arresting a crew member for assault on somebody Security's after. The crew member says the other one's a traitor. The officer drops the charge."
	job = "Security Officer"
	kit_backpack = list(/obj/item/restraints/handcuffs)
	layout = list(
		"#########",
		"#B.C.T..#",
		"#########")
	var/mob/living/carbon/human/traitor

/datum/bot_scenario/chat/plea/post_spawn()
	..()
	traitor = stand_in(first_marker("T"), "Max Traitor")
	var/datum/bot_wanted/T = new
	T.crime = "Possession of Dangerous Equipment"
	T.severity = BOT_CRIME_MAJOR
	GLOB.bot_security_wanted[WEAKREF(traitor)] = T
	brain.file_crime(visitor, "Assault", "Punched Max Traitor.", BOT_CRIME_MINOR, traitor)
	brain.begin_arrest(visitor)
	addtimer(CALLBACK(src, PROC_REF(visitor_says), "why arrest me? he's a traitor!"), 2 SECONDS)

/datum/bot_scenario/chat/plea/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(visitor.handcuffed && bot_get_wanted_entry(visitor))
		return BOT_GYM_PENDING
	return bot_get_wanted_entry(visitor) ? BOT_GYM_PENDING : BOT_GYM_PASS

/datum/bot_scenario/chat/plea/release_run()
	GLOB.bot_security_wanted -= WEAKREF(traitor)
	GLOB.bot_security_wanted -= WEAKREF(visitor)
	return ..()

/datum/bot_scenario/chat/accused
	name = "asks: a hunter officer believes \"X is a traitor!\" and goes for them"
	desc = "A crew member tells a hunter-minded officer Max is a traitor. It believes it, files it and goes to arrest Max."
	job = "Security Officer"
	kit_backpack = list(/obj/item/restraints/handcuffs)
	layout = list(
		"#########",
		"#B.C...M#",
		"#########")
	var/mob/living/carbon/human/max

/datum/bot_scenario/chat/accused/post_spawn()
	..()
	brain.set_playstyle(BOT_STYLE_HUNTER)
	max = stand_in(first_marker("M"), "Max Adeyemi")
	addtimer(CALLBACK(src, PROC_REF(visitor_says), "Max is a traitor!"), 2 SECONDS)

/datum/bot_scenario/chat/accused/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return (brain.arrest_suspect == max || max.handcuffed) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/chat/accused/release_run()
	GLOB.bot_security_wanted -= WEAKREF(max)
	return ..()

/datum/bot_scenario/chat/hop_access
	name = "asks: the HoP asks what the access is for, then says to leave the card"
	desc = "A crew member asks the HoP for more access. It asks what for; told genetics, it agrees and says to put the ID on its desk."
	job = "Head of Personnel"
	layout = list(
		"#######",
		"#B.C..#",
		"#######")
	var/asked_why = FALSE

/datum/bot_scenario/chat/hop_access/post_spawn()
	..()
	// A name of its own: the HoP checks Security's records by name, and another arena's "Casey Visitor" was sometimes
	// set to arrest in them - the HoP refused this one as wanted (a full-run flake, every run).
	visitor.real_name = "Hollis Applicant"
	visitor.name = visitor.real_name
	addtimer(CALLBACK(src, PROC_REF(visitor_says), "hop, can I get a lot more access?"), 2 SECONDS)

/datum/bot_scenario/chat/hop_access/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/lines = spoken()
	if(!asked_why && length(lines))
		asked_why = TRUE
		addtimer(CALLBACK(src, PROC_REF(visitor_says), "for genetics, I'm cloning people"), 2 SECONDS)
	for(var/list/pending as anything in GLOB.bot_access_pending)
		var/datum/weakref/ref = pending[1]
		if(ref.resolve() == visitor)
			return length(lines) >= 2 ? BOT_GYM_PASS : BOT_GYM_PENDING
	return BOT_GYM_PENDING

/datum/bot_scenario/sleeper_check
	name = "medical rounds: a body left in a sleeper is taken out"
	desc = "Somebody died in a sleeper and is still in it. A doctor going round the machines opens it, so the body can go for cloning. In a played round two bodies stayed in Medbay's sleepers all shift with two doctors on."
	job = "Medical Doctor"
	layout = list(
		"#######",
		"#B...Y#",
		"#######")
	time_limit = 20 SECONDS
	var/obj/machinery/sleeper/sleeper
	var/mob/living/carbon/human/patient

/datum/bot_scenario/sleeper_check/setup()
	sleeper = new(first_marker("Y")) //S is space
	place("Y", sleeper)

/datum/bot_scenario/sleeper_check/post_spawn()
	give_job_id(list(ACCESS_MEDICAL))
	patient = stand_in(get_turf(sleeper), "Drew Patient")
	patient.death()
	sleeper.close_machine(patient)

/datum/bot_scenario/sleeper_check/make_goal()
	return new /datum/bot_goal/empty_machine()

/datum/bot_scenario/sleeper_check/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return (!sleeper.occupant && isturf(patient.loc)) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/sleeper_check/asleep
	name = "medical rounds: somebody asleep and unhurt isn't put in a sleeper"
	desc = "Somebody is out cold on the floor with nothing wrong with them, asleep on morphine. A sleeper does nothing for that, and a doctor going round lets anybody that well straight out of one: in a played round two doctors put a sleeping traitor in and out of a sleeper 94 times in four minutes. The doctor leaves them be."
	layout = list(
		"#########",
		"#B..P..Y#",
		"#########")

/datum/bot_scenario/sleeper_check/asleep/post_spawn()
	give_job_id(list(ACCESS_MEDICAL))
	patient = stand_in(first_marker("P"), "Sage Sleeper")
	patient.SetSleeping(60 SECONDS)

/datum/bot_scenario/sleeper_check/asleep/make_goal()
	return new /datum/bot_goal/escort_to_sleeper()

/datum/bot_scenario/sleeper_check/asleep/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(sleeper.occupant == patient || bot.pulling == patient)
		fail_reason = "took them [sleeper.occupant == patient ? "into the sleeper" : "in hand for the sleeper"], asleep and unhurt"
		return BOT_GYM_FAIL
	return world.time - start_time > 12 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/sleeper_check/punched
	name = "medical rounds: a doctor doesn't drag off somebody down who's just been hitting it"
	desc = "Somebody who has been punching the doctor is down in crit. It keeps clear of them rather than taking them to the sleeper between punches, as two doctors did with a robust traitor in a played round; another doctor can see to them."
	layout = list(
		"#########",
		"#B..P..Y#",
		"#########")

/datum/bot_scenario/sleeper_check/punched/post_spawn()
	give_job_id(list(ACCESS_MEDICAL))
	patient = stand_in(first_marker("P"), "Sage Puncher")
	patient.adjustBruteLoss(120)
	bot.bot_brain.add_grudge(patient, 8) //the punches it's had from them

/datum/bot_scenario/sleeper_check/punched/make_goal()
	return new /datum/bot_goal/escort_to_sleeper()

/datum/bot_scenario/sleeper_check/punched/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(sleeper.occupant == patient || bot.pulling == patient)
		fail_reason = "took them [sleeper.occupant == patient ? "into the sleeper" : "in hand for the sleeper"] straight after their punches"
		return BOT_GYM_FAIL
	if(patient.stat == CONSCIOUS)
		fail_reason = "the patient isn't down (health [patient.health])"
		return BOT_GYM_FAIL
	return world.time - start_time > 12 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/brigged
	name = "brig: a prisoner's things go in the locker, and they go in orange"
	desc = "An officer brigs somebody it's cuffed. Everything but their clothes goes in the cell's locker (bag, ID, headset, gloves, what's in their hands and what a thorough officer finds hidden up their back), and they're put in the prison jumpsuit and shoes, then uncuffed and the timer started."
	job = "Security Officer"
	kit_backpack = list(/obj/item/restraints/handcuffs)
	layout = list(
		"#########",
		"#BC..i..#",
		"####d####",
		"###...###",
		"###..l###",
		"#########")
	time_limit = 60 SECONDS
	var/mob/living/carbon/human/prisoner
	var/obj/machinery/door_timer/timer
	var/obj/structure/closet/secure_closet/brig/locker
	var/obj/item/hidden

/datum/bot_scenario/brigged/setup()
	var/id = "gymcell[rand(1, 99999)]"
	var/obj/machinery/door/window/brigdoor/door = new(first_marker("d"))
	door.dir = SOUTH
	door.id = id
	place("d", door)
	locker = new(first_marker("l"))
	locker.id = id
	place("l", locker)
	timer = new(first_marker("i"))
	timer.id = id
	timer.targets = list(door, locker)
	timer.stat &= ~BROKEN
	place("i", timer)

/datum/bot_scenario/brigged/post_spawn()
	give_job_id(list(ACCESS_SECURITY, ACCESS_BRIG))
	brain.strictness = 0.8 //a thorough one
	prisoner = stand_in(first_marker("C"), "Pat Prisoner")
	var/obj/item/card/id/card = new(prisoner)
	card.registered_name = prisoner.real_name
	prisoner.equip_to_slot_or_del(card, ITEM_SLOT_ID)
	prisoner.equip_to_slot_or_del(new /obj/item/radio/headset(prisoner), ITEM_SLOT_EARS)
	prisoner.equip_to_slot_or_del(new /obj/item/clothing/gloves/color/yellow(prisoner), ITEM_SLOT_GLOVES)
	prisoner.put_in_hands(new /obj/item/screwdriver(prisoner))
	var/obj/item/organ/butt/B = prisoner.getorgan(/obj/item/organ/butt)
	hidden = new /obj/item/lighter(prisoner)
	if(B)
		SEND_SIGNAL(B, COMSIG_TRY_STORAGE_INSERT, hidden, null, TRUE, TRUE)
	prisoner.handcuffed = new /obj/item/restraints/handcuffs(prisoner)
	prisoner.update_handcuffed()
	var/datum/bot_wanted/W = new
	W.crime = "Assault"
	W.severity = BOT_CRIME_MINOR
	GLOB.bot_security_wanted[WEAKREF(prisoner)] = W

/datum/bot_scenario/brigged/make_goal()
	var/datum/bot_goal/brig_prisoner/G = new()
	G.prisoner = prisoner
	return G

/datum/bot_scenario/brigged/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!timer.timing)
		return BOT_GYM_PENDING
	var/list/kept = list()
	for(var/obj/item/I in list(prisoner.back, prisoner.wear_id, prisoner.ears, prisoner.gloves) + prisoner.held_items)
		kept += I.name
	if(hidden.loc != locker && !(hidden in locker.contents))
		kept += "the hidden [hidden.name] ([hidden.loc])"
	if(!istype(prisoner.w_uniform, /obj/item/clothing/under/rank/prisoner))
		kept += "their own jumpsuit"
	if(length(kept))
		fail_reason = "the prisoner still has [english_list(kept)]"
		return BOT_GYM_FAIL
	return prisoner.handcuffed ? BOT_GYM_PENDING : BOT_GYM_PASS

/datum/bot_scenario/brigged/release_run()
	GLOB.bot_security_wanted -= WEAKREF(prisoner)
	// A running timer outlives the arena, and the next arena built on the same turfs reads as inside a cell: Security left anybody
	// standing there alone (brigged_by_another(), goals/security_patrol.dm)
	if(!QDELETED(timer) && timer.timing)
		timer.timer_end(forced = TRUE)
	GLOB.bot_brig_sentences -= timer
	return ..()

/datum/bot_scenario/brigged/perma_collect
	name = "brig: collecting a prisoner for the Prison Wing doesn't call them kill on sight"
	desc = "Round-14.43.45: Nico and then Lane, each sitting uncuffed in a cell after a permabrig ruling, were called kill on sight on the radio the moment the officer came to collect them. The AI then called the prisoner out on the cameras every 45 s and all five officers stormed the Brig each time, and Nico was beaten into crit and died in custody. The officer takes them out in cuffs, and nobody's told to kill them."
	time_limit = 40 SECONDS
	var/datum/bot_case/case

/datum/bot_scenario/brigged/perma_collect/post_spawn()
	..()
	brain.register_security()
	prisoner.uncuff()
	prisoner.forceMove(get_step(first_marker("l"), WEST))
	timer.set_timer(10 MINUTES)
	timer.timer_start()
	GLOB.bot_brig_sentences[timer] = WEAKREF(prisoner)
	GLOB.bot_security_wanted -= WEAKREF(prisoner) //sentenced: off the wanted list, as in the round
	case = new
	case.prisoner_ref = WEAKREF(prisoner)
	case.cell_ref = WEAKREF(timer)
	case.crime = "Murder"
	case.opened_at = world.time
	case.verdict = BOT_VERDICT_PERMABRIG
	case.ruled_by = "Gym Warden"
	GLOB.bot_cases += case

/datum/bot_scenario/brigged/perma_collect/make_goal()
	return new /datum/bot_goal/collect_prisoner(case)

/datum/bot_scenario/brigged/perma_collect/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/datum/bot_wanted/W = bot_get_wanted_entry(prisoner)
	if(W?.kill_on_sight)
		fail_reason = "the prisoner was called kill on sight"
		return BOT_GYM_FAIL
	if(prisoner.health < prisoner.maxHealth * 0.9)
		fail_reason = "the prisoner was hurt (health [prisoner.health])"
		return BOT_GYM_FAIL
	return prisoner.handcuffed ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/brigged/perma_collect/release_run()
	GLOB.bot_cases -= case
	return ..()

/// Bot Shift night2 run7, Jamie Novak: an officer with no way to the Brig was sent for a lifer every half minute, and gave up on "no path"
/// 16 times in seven minutes.
/datum/bot_scenario/brigged/perma_collect/cut_off
	name = "brig: an officer with no way to the cell gives the lifer up to somebody else after one try"
	desc = "The officer's walled off from the cell. Its walk for the lifer finds no way, and the case is passed on: it isn't sent again a few seconds later, and again."
	time_limit = 12 SECONDS
	layout = list(
		"#########",
		"#B#C.i..#",
		"####d####",
		"###...###",
		"###..l###",
		"#########")
	var/next_send = 0

/datum/bot_scenario/brigged/perma_collect/cut_off/make_goal()
	return null

/datum/bot_scenario/brigged/perma_collect/cut_off/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	// The duty (carry_out_verdict) sends whoever bot_warden() names, and that skips an officer the case is passed over by
	if(world.time >= next_send && !brain.current_goal && !case.passed_over_by(bot))
		next_send = world.time + 1 SECONDS
		brain.assign_goal(new /datum/bot_goal/collect_prisoner(case))
	if(world.time < start_time + time_limit - 1 SECONDS)
		return BOT_GYM_PENDING
	var/gave_up = 0
	for(var/line in transcript)
		if(findtext(line, "giving up on /datum/bot_goal/collect_prisoner"))
			gave_up++
	if(!gave_up)
		fail_reason = "SETUP: never set off for the cell"
		return BOT_GYM_FAIL
	if(gave_up > 1)
		fail_reason = "sent for the lifer and gave up [gave_up] times"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/area/security/prison/bot_gym
	name = "Prison Wing (gym)"
	requires_power = FALSE
	has_gravity = STANDARD_GRAVITY
	dynamic_lighting = DYNAMIC_LIGHTING_DISABLED

/// Bot Shift ev1204 run6 (MetaStation): Ollie Strand was booked into Cell 1 with Marlow Singh, held for murder. The Warden took Marlow out
/// for the Prison Wing and stopped the timer on the way, with Ollie still inside; the door that had opened for its ID shut behind it, and
/// Ollie, Discharged on paper, was shut in for the last 21 minutes of the shift.
/datum/bot_scenario/brigged/perma_collect/cellmate
	name = "brig: a lifer taken out of a shared cell leaves the cellmate serving their own time"
	desc = "Shift batch ev1204 run6: the Warden took a murderer out of Cell 1 for the Prison Wing and stopped the cell's timer on the way, with the cook booked in alongside still inside. The door shut behind the Warden and the cook, Discharged on paper, was shut in for the rest of the shift. A cell with the lifer and a cellmate in on two minutes, and a Prison Wing down the hall: the lifer is taken out and the timer runs on for the cellmate's own two minutes."
	time_limit = 60 SECONDS
	layout = list(
		"#############",
		"#BC..i..pppn#",
		"####d########",
		"###...#######",
		"###M.l#######",
		"#############")
	var/mob/living/carbon/human/cellmate
	var/obj/machinery/door/window/brigdoor/cell_door

/datum/bot_scenario/brigged/perma_collect/cellmate/setup()
	..()
	var/area/security/prison/bot_gym/prison = new
	for(var/turf/T as anything in markers["p"] + markers["n"])
		var/area/old_area = T.loc
		old_area.contents -= T
		prison.contents += T
		T.change_area(old_area, prison)
	place("n", new /obj/machinery/vending/sustenance(first_marker("n"))) //what bot_prison_spot() finds the Prison Wing by
	cell_door = locate() in first_marker("d")

/datum/bot_scenario/brigged/perma_collect/cellmate/post_spawn()
	..()
	cellmate = stand_in(first_marker("M"), "Olly Cellmate")
	if("bot_serving_until" in cellmate.vars) //not in a build from before it
		cellmate.vars["bot_serving_until"] = world.time + 2 MINUTES
	GLOB.bot_brig_cellmates[timer] = WEAKREF(cellmate)

/datum/bot_scenario/brigged/perma_collect/cellmate/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!timer.timing)
		fail_reason = "the cell's timer was stopped with the cellmate still serving in it ([cell_door?.density ? "the door shut on them" : "the door left open"])"
		return BOT_GYM_FAIL
	if(!bot_transcript_said("still serving in there"))
		return BOT_GYM_PENDING
	var/datum/weakref/ref = GLOB.bot_brig_sentences[timer]
	if(ref?.resolve() != cellmate)
		fail_reason = "the cell isn't on the books as the cellmate's"
		return BOT_GYM_FAIL
	if(timer.time_left() > 2 MINUTES)
		fail_reason = "the timer still has [round(timer.time_left(TRUE))] s on it, the lifer's time, for the cellmate's two minutes"
		return BOT_GYM_FAIL
	return (get_turf(prisoner) in bot_get_cell_interior(timer)) ? BOT_GYM_PENDING : BOT_GYM_PASS

/datum/bot_scenario/brigged/perma_collect/cellmate/on_timeout()
	. = ..()
	fail_reason = "never took the lifer out past the timer"

/datum/bot_scenario/brigged/perma_collect/cellmate/release_run()
	GLOB.bot_brig_cellmates -= timer
	return ..()

/// Bot Shift ev1204 run6 (MetaStation): Ollie Strand's headset went in the cell's locker with the rest of its things, and shut in Cell 1 with
/// the timer stopped it pressed nothing and said nothing for the last 21 minutes of the shift. With no radio, a bot shut in pressed an
/// airlock's request button (press_door_request(), bot_radio.dm), and a cell's door isn't an airlock.
/datum/bot_scenario/brigged/shut_in_no_radio
	name = "brig: shut in a cell with no radio, it calls out loud to be let out, and the officer in earshot opens up"
	desc = "Shift batch ev1204 run6: a cook's headset went in the cell's locker with its things, and when the timer stopped with the door shut on it, it asked nobody for the 21 minutes left of the shift. Shut in a cell, the timer not running and the radio down, it says so out loud, and the officer outside hears and opens the door."
	job = "Cook"
	kit_backpack = list()
	layout = list(
		"#########",
		"#...Oi..#",
		"####d####",
		"###.B.###",
		"###..l###",
		"#########")
	time_limit = 60 SECONDS
	var/mob/living/carbon/human/colleague
	var/obj/machinery/door/window/brigdoor/cell_door
	var/next_ask = 0

/datum/bot_scenario/brigged/shut_in_no_radio/setup()
	..()
	arena_area.radio_down = TRUE
	cell_door = locate() in first_marker("d")
	cell_door.req_access = list(ACCESS_BRIG) //a real cell's door is the Brig's

/datum/bot_scenario/brigged/shut_in_no_radio/post_spawn()
	colleague = colleague_with_a_card("O")
	brain.gym_asks_out = TRUE
	next_ask = world.time + 3 SECONDS

/datum/bot_scenario/brigged/shut_in_no_radio/issue_goal()
	return

/datum/bot_scenario/brigged/shut_in_no_radio/check()
	if(!cell_door.density)
		return BOT_GYM_PASS
	if(world.time >= next_ask && (get_turf(bot) in bot_get_cell_interior(timer)))
		// As maybe_ask_to_be_let_out() runs on the station every minute or so: an arena isn't on a station level, and call_for() keeps a
		// scripted bot quiet
		next_ask = world.time + 20 SECONDS
		log_line("the cook, shut in, looks for a way to be let out")
		brain.gym_scripted = FALSE
		brain.next_let_out_call = 0
		brain.shut_in_checked_at = -1000
		brain.maybe_ask_to_be_let_out()
		brain.gym_scripted = TRUE
	return BOT_GYM_PENDING

/// Being booked, or serving with the timer running: no call to be let out, and nobody opens the cell on one (bot_requests.dm
/// maybe_ask_to_be_let_out(), let_out door_for())
/datum/bot_scenario/brigged/shut_in_no_radio/serving
	name = "brig: a prisoner being booked doesn't call to be let out, and nobody lets one out once the timer's running"
	desc = "Bot Shift fin1205b run6, Sam Delacroix: being booked into Cell 3 it called out that it couldn't get the door open, the Warden took the call, and by the time it was at the door the timer had started: it let the prisoner out. Here, with an officer booking the cook, the cook makes no call; and with the timer running, the officer outside has no door to open for one."
	time_limit = 10 SECONDS

/datum/bot_scenario/brigged/shut_in_no_radio/serving/check()
	if(world.time < next_ask)
		return BOT_GYM_PENDING
	var/datum/bot_request_kind/let_out/K = locate() in GLOB.bot_request_kinds
	var/datum/bot_request/R = new
	R.kind = K
	R.caller_ref = WEAKREF(bot)
	R.detail = list(cell_door)
	if(K.door_for(colleague.bot_brain, R) != cell_door)
		fail_reason = "setup: the officer has no door to open for somebody not serving"
		return BOT_GYM_FAIL
	// Being booked: the officer's claim on the cook, with the brig goal on it, for the one look
	var/datum/bot_brain/booker = colleague.bot_brain
	var/datum/bot_goal/was_on = booker.current_goal
	var/datum/bot_goal/brig_prisoner/G = new
	G.prisoner = bot
	G.target = bot
	booker.current_goal = G
	GLOB.bot_work_claims[REF(bot)] = booker
	brain.gym_scripted = FALSE
	brain.next_let_out_call = 0
	brain.shut_in_checked_at = -1000
	brain.maybe_ask_to_be_let_out()
	brain.gym_scripted = TRUE
	GLOB.bot_work_claims -= REF(bot)
	booker.current_goal = was_on
	qdel(G)
	if(bot_transcript_said("called out loud") || bot_transcript_said("called for a"))
		fail_reason = "called to be let out while being booked"
		return BOT_GYM_FAIL
	// Serving: the timer running. Marked running for the one look, not started and ended: an ended sentence sets the Brig's release going,
	// and the officers in the arenas beside this one went off to it.
	timer.timing = TRUE
	GLOB.bot_brig_sentences[timer] = WEAKREF(bot)
	var/opens = K.door_for(colleague.bot_brain, R)
	timer.timing = FALSE
	GLOB.bot_brig_sentences -= timer
	if(opens)
		fail_reason = "the officer would open the cell for a prisoner serving"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/area/hallway/bot_gym
	name = "Hallway (gym)"
	requires_power = FALSE
	has_gravity = STANDARD_GRAVITY
	dynamic_lighting = DYNAMIC_LIGHTING_DISABLED

/// The user's ruling (2026-12-04, "Trapdoor, else escort"): where a cell has no trapdoor (MetaStation's), an officer walks the prisoner out.
/datum/bot_scenario/duty/see_out
	name = "brig: at time served in a cell with no trapdoor, an officer walks the prisoner out past the Brig's doors"
	desc = "MetaStation's cells have no trapdoor, and the Brig's two pairs of doors, which shut each other, want an officer's card: a released prisoner radioed to be let out and waited at each pair (Bot Shift ev1204: 38 game seconds out at the median, three minutes for one). A prisoner's time runs out in a cell beyond a lobby of two such doors: the officer comes to the cell, walks them out through both doors with them a step behind, and they end up in the hallway."
	job = "Security Officer"
	time_limit = 60 SECONDS
	layout = list(
		"#############",
		"#B..i.......#",
		"####d####D###",
		"###...###.###",
		"###q.l###D###",
		"#########hhh#",
		"#########hhh#",
		"#############")
	var/obj/machinery/door_timer/timer
	var/mob/living/carbon/human/prisoner
	var/noted = FALSE

/datum/bot_scenario/duty/see_out/setup()
	duty_type = text2path("/datum/bot_duty/see_out_released") //by name: a build without the fix has no such duty
	var/id = "gymseeout[rand(1, 99999)]"
	var/obj/machinery/door/window/brigdoor/door = new(first_marker("d"))
	door.dir = SOUTH
	door.id = id
	door.req_access = list(ACCESS_BRIG)
	place("d", door)
	var/obj/structure/closet/secure_closet/brig/locker = new(first_marker("l"))
	locker.id = id
	place("l", locker)
	timer = new(first_marker("i"))
	timer.id = id
	timer.targets = list(door, locker)
	timer.stat &= ~BROKEN
	place("i", timer)
	// The lobby's two doors as MetaStation's Brig has them: the officer's card opens them, and opening one shuts the other
	var/list/doors = placed["D"]
	var/obj/machinery/door/airlock/inner = doors[1]
	var/obj/machinery/door/airlock/outer = doors[2]
	if(outer.y > inner.y) //rows run top-down: the inner door's the higher one
		inner = doors[2]
		outer = doors[1]
	for(var/obj/machinery/door/airlock/A in list(inner, outer))
		A.req_access = list(ACCESS_BRIG)
	inner.cyclelinkeddir = SOUTH
	outer.cyclelinkeddir = NORTH
	inner.cyclelinkairlock()
	outer.cyclelinkairlock()
	var/area/hallway/bot_gym/hall = new
	for(var/turf/T as anything in markers["h"])
		var/area/old_area = T.loc
		old_area.contents -= T
		hall.contents += T
		T.change_area(old_area, hall)

/datum/bot_scenario/duty/see_out/post_spawn()
	..()
	give_job_id(list(ACCESS_SECURITY, ACCESS_BRIG))
	brain.register_security()
	prisoner = second_bot(first_marker("q"), "Pat Prisoner")
	prisoner.equip_to_slot_or_del(new /obj/item/clothing/under/rank/prisoner(prisoner), ITEM_SLOT_ICLOTHING)
	timer.set_timer(2 SECONDS)
	timer.timer_start() //served the rest already
	GLOB.bot_brig_sentences[timer] = WEAKREF(prisoner)

/datum/bot_scenario/duty/see_out/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(timer.timing)
		return BOT_GYM_PENDING
	if(!noted)
		noted = TRUE
		brain.check_finished_sentences() //the paperwork, as an officer's patrol does it (try_security_round())
	if(istype(get_area(prisoner), /area/hallway))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/see_out/release_run()
	GLOB.bot_brig_sentences -= timer
	if("bot_brig_released" in GLOB.vars)
		var/list/released = GLOB.vars["bot_brig_released"]
		released -= WEAKREF(prisoner)
	return ..()

/// Bot Shift fin1205 run10, MetaStation: the officer walked Ray Dubois out before he'd his things back, and through the Brig's doors his own
/// card doesn't open he found no way after it and stood still, while the officer waited on the far side; he took 488 game seconds to get
/// out. His ID's in the cell's locker here: he has it back before he's walked out, and both get through both doors.
/datum/bot_scenario/duty/see_out/things_back
	name = "brig: walked out at time served with the prisoner's ID in the cell locker: it's back on them first, and they're out in good time"
	desc = "The officer walked a released prisoner out before he had his things back, and through the Brig's doors his own card doesn't open he found no way after it and stood at them, while the officer waited on the far side; out after 488 game seconds (Bot Shift fin1205 run10, Ray Dubois). The prisoner's ID is in the cell's locker: it's back on them before they set off, and they're in the hallway with it inside 45 seconds."
	var/obj/item/card/id/card

/datum/bot_scenario/duty/see_out/things_back/post_spawn()
	..()
	var/obj/structure/closet/secure_closet/brig/locker = first_placed("l")
	if(!locker)
		log_line("SETUP: no locker")
		return
	card = prisoner.wear_id
	if(card)
		prisoner.temporarilyRemoveItemFromInventory(card, TRUE)
		card.forceMove(locker)
	else
		card = new /obj/item/card/id(locker)
		card.registered_name = prisoner.real_name
		card.assignment = "Assistant"
		card.update_label()
	prisoner.bot_brain?.gym_scripted = FALSE
	bot_note_confiscated(prisoner, card, ITEM_SLOT_ID, locker)
	if(ACCESS_BRIG in card.access)
		log_line("SETUP: the prisoner's card opens the Brig's doors")

/datum/bot_scenario/duty/see_out/things_back/check()
	if(bot_transcript_said("isn't coming"))
		fail_reason = "the officer gave up on walking them out"
		return BOT_GYM_FAIL
	. = ..()
	if(. != BOT_GYM_PASS)
		return
	if(QDELETED(card) || !(card in prisoner.GetAllContents()))
		fail_reason = "out in the hallway without its ID (left in [card?.loc])"
		return BOT_GYM_FAIL
	if(world.time - start_time > 45 SECONDS)
		fail_reason = "out, but [(world.time - start_time) / 10]s after the start"
		return BOT_GYM_FAIL

/datum/bot_scenario/brigged/trapdoor_open
	name = "brig: a cell whose trapdoor is still open from the last release isn't free"
	desc = "Shift base1108n: on the Hippie map every cell has a trapdoor that opens for two minutes when a sentence ends. The Warden picked Cell 4 a second after its last prisoner went down it, couldn't stand on the open trapdoor to swap with Lane Sorensen, and failed 'isn't inside Cell 4' eleven times before it closed. It takes the next cell."
	layout = list(
		"#############",
		"#BC..i....j.#",
		"####d#####k##",
		"###...###...#",
		"###.ql###..n#",
		"#############")
	var/obj/machinery/door_timer/timer_b
	var/obj/machinery/disposal/trapdoor/trap

/datum/bot_scenario/brigged/trapdoor_open/setup()
	..()
	var/id = "gymcellb[rand(1, 99999)]"
	var/obj/machinery/door/window/brigdoor/door = new(first_marker("k"))
	door.dir = SOUTH
	door.id = id
	place("k", door)
	var/obj/structure/closet/secure_closet/brig/locker_b = new(first_marker("n"))
	locker_b.id = id
	place("n", locker_b)
	timer_b = new(first_marker("j"))
	timer_b.id = id
	timer_b.targets = list(door, locker_b)
	timer_b.stat &= ~BROKEN
	place("j", timer_b)
	trap = new(first_marker("q"))
	place("q", trap)
	trap.open() //the last prisoner's just gone down it

/datum/bot_scenario/brigged/trapdoor_open/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("can't process them there"))
		fail_reason = "tried the cell with the open trapdoor: [prisoner] wouldn't go in"
		return BOT_GYM_FAIL
	if(timer.timing)
		fail_reason = "brigged them in the cell with the open trapdoor"
		return BOT_GYM_FAIL
	if(!timer_b.timing)
		return BOT_GYM_PENDING
	return (get_turf(prisoner) in bot_get_cell_interior(timer_b)) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/brigged/trapdoor_open/release_run()
	if(!QDELETED(timer_b) && timer_b.timing)
		timer_b.timer_end(forced = TRUE)
	GLOB.bot_brig_sentences -= timer_b
	if(trap)
		GLOB.bot_open_trapdoors -= get_turf(trap)
	return ..()

/datum/bot_scenario/sleeper_it_can_get_to
	name = "hurt: it goes to a sleeper it can get to, not the nearest one behind a door it can't open"
	desc = "Shift fix1109a: hurt crew with nothing to treat themselves with were sent to the nearest sleeper, behind Medbay's doors, found no way in and gave up, seven times. It picks one it can walk to."
	layout = list(
		"##########",
		"#B.....2.#",
		"#D########",
		"#.1#######",
		"##########")
	time_limit = 30 SECONDS
	var/obj/machinery/sleeper/locked_away
	var/obj/machinery/sleeper/open_one

/datum/bot_scenario/sleeper_it_can_get_to/setup()
	var/obj/machinery/door/airlock/A = locate() in first_marker("D")
	if(A)
		A.req_access = list(ACCESS_MEDICAL) //nobody without Medbay access gets in
	locked_away = new(first_marker("1"))
	place("1", locked_away)
	open_one = new(first_marker("2"))
	place("2", open_one)

/datum/bot_scenario/sleeper_it_can_get_to/post_spawn()
	bot.adjustBruteLoss(60)

/datum/bot_scenario/sleeper_it_can_get_to/make_goal()
	return new /datum/bot_goal/seek_medbay_healing()

/datum/bot_scenario/sleeper_it_can_get_to/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.loc == open_one)
		return BOT_GYM_PASS
	if(bot_transcript_said("giving up on /datum/bot_goal/seek_medbay_healing"))
		fail_reason = "went for the sleeper behind the door it can't open, and gave up"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/set_down_two
	name = "set down: going back for one thing, it doesn't switch to another halfway"
	desc = "Shift base1108n: a botanist with two seed packs set down went back and forth between them for over a minute, going for whichever came into view first each step. It finishes going for the one it set off for."
	layout = list(
		"############",
		"#B...a...b.#",
		"############")
	time_limit = 20 SECONDS
	var/obj/item/near_one
	var/obj/item/far_one

/datum/bot_scenario/set_down_two/post_spawn()
	near_one = new /obj/item/screwdriver(first_marker("a"))
	far_one = new /obj/item/wrench(first_marker("b"))
	// The far one first, as the shift had it: set down earlier, further on
	brain.set_down_items = list(far_one, near_one)
	// What its own brain does between jobs (process(), bot_brain.dm), called here: a gym bot left to its own brain answers the other
	// arenas' calls and requests, and twenty scenarios in the full run timed out
	go_back_tick()

/datum/bot_scenario/set_down_two/proc/go_back_tick()
	if(result != BOT_GYM_PENDING || QDELETED(bot))
		return
	if(brain.set_down_items && brain.state == BOT_STATE_WANDER)
		brain.go_back_for_set_down()
	gym_after(1, CALLBACK(src, PROC_REF(go_back_tick)))

/datum/bot_scenario/set_down_two/make_goal()
	return null

/datum/bot_scenario/set_down_two/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "back for the wrench"))
			fail_reason = "walked past the screwdriver it was going for, to the wrench that came into view"
			return BOT_GYM_FAIL
		if(findtext(line, "back for the screwdriver"))
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/barefoot_glass
	name = "barefoot: it walks round broken glass, not over it"
	desc = "A bot with no shoes on goes down a room with broken glass across the straight way. It goes round. Barefoot bots used to walk straight over it and cut their feet."
	layout = list(
		"##########",
		"#B..hh..G#",
		"#........#",
		"##########")
	time_limit = 20 SECONDS
	var/stepped_on_glass = FALSE

/datum/bot_scenario/barefoot_glass/setup()
	for(var/turf/T in markers["h"])
		place("h", new /obj/item/shard(T))

/datum/bot_scenario/barefoot_glass/post_spawn()
	qdel(bot.shoes)
	bot_refresh_hazards() //the glass on the map before it sets off: a scripted gym bot doesn't redraw it, the station's bots do

/datum/bot_scenario/barefoot_glass/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(locate(/obj/item/shard) in get_turf(bot))
		fail_reason = "walked over the glass barefoot"
		return BOT_GYM_FAIL
	return get_turf(bot) == first_marker("G") ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/finds_shoes
	name = "barefoot: it finds some shoes and puts them on"
	desc = "A bot that's lost its shoes (cloned, stripped) sees a pair on the floor and puts them on."
	duty_type = /datum/bot_duty/find_shoes
	layout = list(
		"#########",
		"#B....o.#",
		"#########")
	time_limit = 25 SECONDS

/datum/bot_scenario/duty/finds_shoes/setup()
	place("o", new /obj/item/clothing/shoes/sneakers/black(first_marker("o")))

/datum/bot_scenario/duty/finds_shoes/post_spawn()
	qdel(bot.shoes)

/datum/bot_scenario/duty/finds_shoes/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return bot.shoes ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/tidies_up
	name = "pursuits: out to keep the station nice, it bins the litter"
	desc = "A bot whose pursuit this part of the shift is keeping the station nice sees a crisp packet on the floor and puts it in the bin."
	duty_type = /datum/bot_duty/tidy_up
	layout = list(
		"#########",
		"#B..j..u#",
		"#########")
	time_limit = 25 SECONDS
	var/obj/item/litter
	var/obj/machinery/disposal/bin/bin

/datum/bot_scenario/duty/tidies_up/setup()
	litter = new /obj/item/trash/chips(first_marker("j"))
	place("j", litter)
	bin = new(first_marker("u"))
	place("u", bin)

/datum/bot_scenario/duty/tidies_up/post_spawn()
	brain.set_pursuit(BOT_PURSUIT_UPKEEP, 10 MINUTES, "the gym")

/datum/bot_scenario/duty/tidies_up/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return (litter.loc == bin) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/tidies_up/pockets_full
	name = "pursuits: with its pockets full the litter goes in its bag, and still gets to the bin"
	desc = "Something in each pocket, as most of the crew have by mid-shift, so the crisp packet goes in the bag. That counted as not having picked it up: it gave up there and carried the rubbish about."

/datum/bot_scenario/duty/tidies_up/pockets_full/post_spawn()
	..()
	bot.equip_to_slot_or_del(new /obj/item/pen(bot), ITEM_SLOT_LPOCKET)
	bot.equip_to_slot_or_del(new /obj/item/pen(bot), ITEM_SLOT_RPOCKET)

/datum/bot_scenario/duty/tidies_up/locked_bin
	name = "pursuits: the nearest bin is through a door it has no access to, so the litter goes in the one it can get to"
	desc = "Keeping the station nice, it picks up a crisp packet. The nearest bin is behind the kitchen door, which its ID doesn't open; the other is a few steps further along the corridor. An assistant set off for the kitchen's bin ten times in a shift, found no way to it, and gave up each time with the rubbish in its hand."
	job = "Assistant"
	layout = list(
		"###########",
		"#u...Bj.Dk#",
		"###########")

/datum/bot_scenario/duty/tidies_up/locked_bin/setup()
	litter = new /obj/item/trash/chips(first_marker("j"))
	place("j", litter)
	bin = new(first_marker("u"))
	place("u", bin)
	place("k", new /obj/machinery/disposal/bin(first_marker("k")))
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_KITCHEN)

/datum/bot_scenario/breaks_out
	name = "prisoner: a traitor in a cell gets its hidden crowbar out and goes at the window"
	desc = "A traitor locked in a cell, with a crowbar hidden up its back that the officer never looked for, and nobody about. It gets the crowbar out and breaks the cell window."
	layout = list(
		"#########",
		"#...i...#",
		"####d####",
		"###.Bw###",
		"###..l###",
		"#########")
	time_limit = 240 SECONDS
	var/obj/machinery/door_timer/timer
	var/obj/structure/window/window

/datum/bot_scenario/breaks_out/issue_goal()
	return

/datum/bot_scenario/breaks_out/setup()
	var/id = "gymcell[rand(1, 99999)]"
	var/obj/machinery/door/window/brigdoor/door = new(first_marker("d"))
	door.dir = SOUTH
	door.id = id
	var/obj/structure/closet/secure_closet/brig/locker = new(first_marker("l"))
	locker.id = id
	timer = new(first_marker("i"))
	timer.id = id
	timer.targets = list(door, locker)
	timer.stat &= ~BROKEN
	window = first_placed("w")

/datum/bot_scenario/breaks_out/post_spawn()
	brain.gym_scripted = FALSE
	brain.bot_traitor = TRUE
	brain.next_escape_try = world.time + 2 SECONDS
	var/obj/item/organ/butt/B = bot.getorgan(/obj/item/organ/butt)
	if(B)
		SEND_SIGNAL(B, COMSIG_TRY_STORAGE_INSERT, new /obj/item/crowbar/red(bot), null, TRUE, TRUE)
	timer.set_timer(10 MINUTES)
	timer.timer_start()

/datum/bot_scenario/breaks_out/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return QDELETED(window) ? BOT_GYM_PASS : BOT_GYM_PENDING

/// Not a test of any one answer: thirty-odd things a player says to somebody stood in front of them, one every few seconds, and
/// whether anything came back before the next. The transcript has each line and its answer, to read; it passes at two in three.
/datum/bot_scenario/chat/sweep
	name = "asks: a sweep of everyday lines, face to face"
	desc = "Hi, how are you, where's the captain, follow me, give me that, thanks, bye: what a player says to somebody stood in front of them. The user's \"bots need to respond to a lot more of my text\"."
	job = "Assistant"
	time_limit = 240 SECONDS
	layout = list(
		"#######",
		"#B.C..#",
		"#######")
	var/list/lines = list("hi", "hey", "how are you?", "what are you doing?", "where is the captain?", "can you help me?", "who are you?", "what's your job?", "do you have a crowbar?", "where's medbay?", "thanks", "lol", "are you a traitor?", "nice day isn't it", "i need a doctor", "have you seen the clown?", "what's going on?", "you there?", "excuse me", "sorry", "whats up", "can i have that?", "follow me", "wait here", "come with me", "are you ok?", "do you know where engineering is?", "what do you think of the captain?", "you're cool", "bye")
	var/next_line = 1
	var/list/said_at = list()
	var/pass_thirds = 2 //how many thirds of the lines need an answer to pass (a crowd leaves a bystander's hello to chance: sweep/user_lines/crowd)

/datum/bot_scenario/chat/sweep/post_spawn()
	..()
	addtimer(CALLBACK(src, PROC_REF(say_next)), 2 SECONDS)

/datum/bot_scenario/chat/sweep/proc/say_next()
	if(result != BOT_GYM_PENDING || next_line > length(lines))
		return
	said_at += length(transcript)
	visitor_says(lines[next_line++])
	addtimer(CALLBACK(src, PROC_REF(say_next)), 6 SECONDS)

/datum/bot_scenario/chat/sweep/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(next_line <= length(lines) || world.time < start_time + (length(lines) * 6 + 10) SECONDS)
		return BOT_GYM_PENDING
	var/answered = 0
	var/list/missed = list()
	for(var/i in 1 to length(said_at))
		var/first = said_at[i] + 1
		var/last = (i < length(said_at)) ? said_at[i + 1] : length(transcript)
		var/got = FALSE
		for(var/j in first to last)
			if(j <= length(transcript) && findtext(transcript[j], "said \""))
				got = TRUE
				break
		if(got)
			answered++
		else
			missed += lines[i]
	log_line("SWEEP: answered [answered] of [length(said_at)]; nothing back for: [english_list(missed)]")
	return answered * 3 >= length(said_at) * pass_thirds ? BOT_GYM_PASS : BOT_GYM_FAIL

/datum/bot_scenario/sleeper_crit
	name = "medical rounds: somebody in crit goes in a shut sleeper, with epinephrine"
	desc = "Somebody's down in crit on the floor, and the sleeper beside them is shut and empty. The doctor opens it, drags them in, and gives them epinephrine, which holds crit off, not bicaridine or kelotane at random. A shut one used to take nobody, and the patient died on the floor by it."
	job = "Medical Doctor"
	layout = list(
		"#########",
		"#B..C..Y#",
		"#########")
	time_limit = 40 SECONDS
	var/obj/machinery/sleeper/sleeper
	var/mob/living/carbon/human/patient

/datum/bot_scenario/sleeper_crit/setup()
	sleeper = new(first_marker("Y"))
	place("Y", sleeper)

/datum/bot_scenario/sleeper_crit/post_spawn()
	give_job_id(list(ACCESS_MEDICAL))
	sleeper.close_machine() //shut, nobody in it
	patient = stand_in(first_marker("C"), "Drew Patient")
	patient.apply_damage(130, BRUTE, BODY_ZONE_CHEST)

/datum/bot_scenario/sleeper_crit/make_goal()
	return new /datum/bot_goal/escort_to_sleeper()

/datum/bot_scenario/sleeper_crit/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(patient.stat == DEAD)
		fail_reason = "the patient died"
		return BOT_GYM_FAIL
	return (sleeper.occupant == patient && patient.reagents.has_reagent(/datum/reagent/medicine/epinephrine)) ? BOT_GYM_PASS : BOT_GYM_PENDING

/// Terry Mwangi's death (Bot Shift night8 run4): put in the sleeper in crit, and the doctor went off to a call from somebody on 87 health in
/// the Courtroom. Terry died in the sleeper.
/datum/bot_scenario/sleeper_crit/call_comes
	name = "medical rounds: running the sleeper for somebody in crit, a call from somebody lightly hurt doesn't take it off it"
	desc = "As the crit sleeper case, and once the doctor's running the sleeper, somebody on 87 health at the other end calls for a medic. It doesn't drop the sleeper for the call, and the patient's alive ten seconds after it."
	layout = list(
		"##############",
		"#K....B..C..Y#",
		"##############")
	time_limit = 60 SECONDS
	var/mob/living/carbon/human/light_case
	var/called_at = 0

/datum/bot_scenario/sleeper_crit/call_comes/post_spawn()
	..()
	light_case = stand_in(first_marker("K"), "Kim Caller")
	light_case.apply_damage(13, BRUTE, BODY_ZONE_L_ARM)
	brain.gym_duties = list(/datum/bot_duty/answer_call) //calls can take it off what it's doing, as they do on shift

/datum/bot_scenario/sleeper_crit/call_comes/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(patient.stat == DEAD)
		fail_reason = "the patient died"
		return BOT_GYM_FAIL
	if(bot_transcript_said("dropping /datum/bot_goal/run_sleeper - "))
		fail_reason = "dropped the sleeper (for the call?)"
		return BOT_GYM_FAIL
	if(!called_at)
		if(istype(brain.current_goal, /datum/bot_goal/run_sleeper))
			var/datum/bot_request_kind/medical/kind = locate() in GLOB.bot_request_kinds
			var/datum/bot_request/R = bot_new_request(kind, light_case, FREQ_MEDICAL, get_turf(light_case))
			log_line("the one on 87 health calls for a medic")
			bot_offer_request(R)
			called_at = world.time
		return BOT_GYM_PENDING
	return world.time >= called_at + 10 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/sleeper_crit/call_comes/on_timeout()
	fail_reason = called_at ? "timed out after the call" : "never ran the sleeper"
	return BOT_GYM_FAIL

/datum/bot_scenario/sleeper_crit/unreachable_first
	name = "medical rounds: one in crit sealed off where it can't get, another it can: it takes the one it can reach"
	desc = "Two people down in crit: the nearer one sealed in behind walls (Q), the other on the floor by the sleeper. It tries for the nearer one, finds no way, and takes the other to the sleeper. A doctor used to try for the same unreachable patient again and again, 23 times in one shift, and see to nobody else."
	layout = list(
		"##########",
		"#B.....CY#",
		"##########",
		"#Q########",
		"##########")
	time_limit = 60 SECONDS
	var/mob/living/carbon/human/sealed

/datum/bot_scenario/sleeper_crit/unreachable_first/post_spawn()
	..()
	sealed = stand_in(first_marker("Q"), "Sealed Patient")
	sealed.apply_damage(130, BRUTE, BODY_ZONE_CHEST)

/datum/bot_scenario/red_alert
	name = "security: a nanosuit at large, the HoS and the Captain take the station to red alert"
	desc = "A murderer in a nanosuit is wanted. The Head of Security calls red alert with the Captain: each goes to a keycard device, the HoS presses Red Alert and the Captain swipes inside the two seconds the devices give it. Red is when Space Law allows lethal force, and the comms console only goes to blue."
	job = "Head of Security"
	station_wide = TRUE
	layout = list(
		"###############",
		"#K..B.....C..k#",
		"#.............#",
		"#......N......#",
		"###############")
	time_limit = 60 SECONDS
	var/mob/living/carbon/human/captain
	var/mob/living/carbon/human/suspect

/datum/bot_scenario/red_alert/setup()
	for(var/c in list("K", "k"))
		for(var/turf/T in markers[c])
			place(c, new /obj/machinery/keycard_auth(T))

/datum/bot_scenario/red_alert/post_spawn()
	give_job_id(list(ACCESS_KEYCARD_AUTH, ACCESS_HEADS, ACCESS_SECURITY))
	set_security_level(SEC_LEVEL_GREEN)
	captain = second_bot(first_marker("C"), "Cap Tain")
	captain.mind.assigned_role = "Captain"
	suspect = stand_in(first_marker("N"), "Nano Suit")
	suspect.equip_to_slot_or_del(new /obj/item/clothing/suit/space/hardsuit/nano(suspect), ITEM_SLOT_OCLOTHING)
	brain.file_crime(suspect, "Murder", "Gym.", BOT_CRIME_MAJOR)

/datum/bot_scenario/red_alert/issue_goal()
	var/datum/bot_duty/red_alert/D = bot_duty_of(/datum/bot_duty/red_alert)
	D.try_start(brain)

/datum/bot_scenario/red_alert/check()
	if(bot_lost())
		set_security_level(SEC_LEVEL_GREEN)
		return BOT_GYM_FAIL
	if(GLOB.security_level >= SEC_LEVEL_RED)
		set_security_level(SEC_LEVEL_GREEN) //nothing after this runs at red
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/red_alert/on_timeout()
	set_security_level(SEC_LEVEL_GREEN)
	GLOB.bot_red_alert_plan = null
	return ..()

/datum/bot_scenario/sleeper_crit/medipen
	name = "medical rounds: somebody in crit gets the medipen before they're dragged to the sleeper"
	desc = "The same patient down in crit, further off, and the doctor has the epinephrine medipen out of a first aid kit. It goes in before the drag. One brought up from Engineering in crit ran up a hundred of suffocation on the way and died in the sleeper."
	kit_backpack = list(/obj/item/reagent_containers/hypospray/medipen)
	layout = list(
		"###############",
		"#B.........C.Y#",
		"###############")

/datum/bot_scenario/sleeper_crit/medipen/check()
	if(bot_lost() || patient.stat == DEAD)
		return BOT_GYM_FAIL
	if(sleeper.occupant != patient)
		return BOT_GYM_PENDING
	for(var/line in transcript)
		if(findtext(line, "epinephrine into [patient]"))
			return BOT_GYM_PASS
	fail_reason = "in the sleeper without the medipen first"
	return BOT_GYM_FAIL

/datum/bot_scenario/job_round
	name = "rounds: an engineer goes round the SMES and the power monitor and looks them over"
	desc = "Nothing wrong, nothing asked for: an engineer between jobs walks a round of what matters in Engineering, stopping at each for a look. The user: every job walks a round of what matters every 5-15 minutes, diligent ones more often."
	job = "Station Engineer"
	layout = list(
		"###########",
		"#B...m...s#",
		"#.........#",
		"###########")
	time_limit = 60 SECONDS

/datum/bot_scenario/job_round/setup()
	arena_area.department = "engineering"
	for(var/turf/T in markers["m"])
		place("m", new /obj/machinery/computer/monitor(T))
	for(var/turf/T in markers["s"])
		place("s", new /obj/machinery/power/smes(T))

/datum/bot_scenario/job_round/issue_goal()
	var/datum/bot_duty/job_round/D = bot_duty_of(/datum/bot_duty/job_round)
	D.try_start(brain)

/datum/bot_scenario/job_round/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "goal /datum/bot_goal/job_round succeeded"))
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/job_round/in_order
	name = "rounds: the stops are walked nearest first, not back and forth"
	desc = "The power monitor two steps off, the station alert console further, the SMES at the far end: the round goes to them in that order. The three stops of a round were walked in a shuffled order, back and forth across the department (batch bm3_pairO, 2026-11-28: 32 tiles to the first stop on the median, 73 for one in ten), and the judge's top walking tell is moves too long."
	layout = list(
		"#############",
		"#B.k...a...s#",
		"#...........#",
		"#############")
	time_limit = 10 SECONDS

/datum/bot_scenario/job_round/in_order/setup()
	arena_area.department = "engineering"
	for(var/turf/T in markers["k"])
		place("k", new /obj/machinery/computer/monitor(T))
	for(var/turf/T in markers["a"])
		place("a", new /obj/machinery/computer/station_alert(T))
	for(var/turf/T in markers["s"])
		place("s", new /obj/machinery/power/smes(T))

/datum/bot_scenario/job_round/in_order/check()
	var/datum/bot_goal/job_round/G = brain.current_goal
	if(!istype(G))
		return BOT_GYM_PENDING
	var/list/want = list(placed["k"][1], placed["a"][1], placed["s"][1])
	for(var/i in 1 to length(want))
		if(length(G.stops) < i || G.stops[i] != want[i])
			fail_reason = "stops in the order [english_list(G.stops)]"
			return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// The second half of the sweep: requests, orders and warnings rather than chat.
/datum/bot_scenario/chat/sweep/requests
	name = "asks: a sweep of requests, orders and warnings, face to face"
	desc = "What a player asks or tells somebody stood in front of them: open this, give me your ID, get back to work, watch out, heal me. Read the transcript for whether each answer fits."
	lines = list("can you open this door?", "give me your id", "drop it", "put your hands up", "what's your name?", "who's the captain?", "is the shuttle coming?", "get back to work", "you're fired", "watch out!", "run!", "fire!", "there's a breach!", "someone help", "i need insuls", "got any tools?", "can you fix this?", "heal me please", "i'm hurt", "can you clone me?", "do you know surgery?", "go away", "stop following me", "leave me alone", "shut up", "be quiet", "good morning", "how's the shift going?", "seen anything weird?", "take care")

/datum/bot_scenario/explorer_suit
	name = "pursuits: an explorer takes the explorer suit out of the suit storage and puts it on"
	desc = "Going out on Lavaland, the suit first: out of the mining suit storage unit and on, armour against what's out there. A raid for the lot left it in the bag."
	job = "Assistant"
	layout = list(
		"#######",
		"#B..U.#",
		"#######")
	time_limit = 30 SECONDS

/datum/bot_scenario/explorer_suit/setup()
	for(var/turf/T in markers["U"])
		place("U", new /obj/machinery/suit_storage_unit/mining(T))

/datum/bot_scenario/explorer_suit/make_goal()
	return new /datum/bot_goal/explorer_suit_up(first_placed("U"))

/datum/bot_scenario/explorer_suit/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return istype(bot.wear_suit, /obj/item/clothing/suit/hooded/explorer) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/lava_moat
	name = "pursuits: an explorer with lava between it and the ruin gives up on it, not pacing the edge"
	desc = "Out for a ruin on Lavaland, the way to it runs out at a lava river: lava ahead and to the side, one tile back. It tries that and gives the ruin up. Two explorers paced the same two tiles at the edge of a lava river for most of a minute, the best step from each being the other, and one burned to death there."
	job = "Assistant"
	layout = list(
		"##############",
		"#R.......ll###",
		"#........lB###",
		"#........l.###",
		"##############")
	time_limit = 25 SECONDS
	max_goal_attempts = 1
	var/obj/effect/landmark/ruin/ruin
	var/turf/was_at
	var/moves = 0

/datum/bot_scenario/lava_moat/setup()
	for(var/turf/T in markers["l"])
		T.ChangeTurf(/turf/open/lava/smooth)
	ruin = new(first_marker("R"), null)
	place("R", ruin)

/datum/bot_scenario/lava_moat/post_spawn()
	brain.set_pursuit(BOT_PURSUIT_EXPLORE, 10 MINUTES, "the gym")

/datum/bot_scenario/lava_moat/make_goal()
	return new /datum/bot_goal/explore_ruin(ruin)

/datum/bot_scenario/lava_moat/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/turf/T = get_turf(bot)
	if(was_at && T != was_at)
		moves++
	was_at = T
	if(istype(T, /turf/open/lava))
		fail_reason = "walked into the lava"
		return BOT_GYM_FAIL
	if(moves > 8)
		fail_reason = "paced the edge: [moves] steps without getting anywhere"
		return BOT_GYM_FAIL
	return istype(brain.current_goal, /datum/bot_goal/explore_ruin) ? BOT_GYM_PENDING : BOT_GYM_PASS

/datum/bot_scenario/lava_moat/Destroy()
	QDEL_NULL(ruin)
	return ..()

/datum/bot_scenario/floor_goes
	name = "space: the floor ahead turns to space mid-walk (a shuttle leaving its dock), and it doesn't walk on to it"
	desc = "The bot sets off down a corridor, and the stretch ahead becomes open space while it's on the way, the way a dock does when the shuttle it was walking to leaves. No suit, so it doesn't step out into it: explorers stepped off the mining shuttle that way and drifted off into space."
	layout = list(
		"#############",
		"#B....ss...G#",
		"#############")
	time_limit = 20 SECONDS
	var/went = FALSE
	/// A step from floor out on to space
	var/stepped_out = FALSE

/datum/bot_scenario/floor_goes/post_spawn()
	gym_on_step(1, CALLBACK(src, PROC_REF(open_up)))
	RegisterSignal(bot, COMSIG_MOVABLE_MOVED, PROC_REF(bot_stepped))

/datum/bot_scenario/floor_goes/proc/open_up()
	for(var/turf/T in markers["s"]) //"x" is a length of cable too (bot_gym.dm): two lay in the gap till night 2026-12-05
		T.ChangeTurf(/turf/open/space/basic)
	went = TRUE
	log_line("the floor ahead went to space, the bot at [bot_coord(get_turf(bot))]")

/// What's judged: a step from floor out on to space. In the g50 full gym (night 2026-12-05) the floor went from under the bot, which never
/// met floor then space at a step, and it was failed for standing on space; getting off it either way is right.
/datum/bot_scenario/floor_goes/proc/bot_stepped(atom/movable/mover, atom/oldloc, dir)
	SIGNAL_HANDLER
	if(isspaceturf(get_turf(bot)) && isturf(oldloc) && !isspaceturf(oldloc))
		stepped_out = TRUE
	// Each move once the floor's gone, with the air on the tile it left: a step of its own, or the air rushing out pushing it (night 2026-12-05)
	if(went && isopenturf(oldloc))
		var/turf/open/from = oldloc
		log_line("moved [dir2text(dir)] [bot_coord(from)] -> [bot_coord(get_turf(bot))]; the air there pushed [round(from.pressure_difference)] kPa [dir2text(from.pressure_direction)], last air push on cycle [bot.last_high_pressure_movement_air_cycle] of [SSair.times_fired]")

/datum/bot_scenario/floor_goes/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(stepped_out)
		fail_reason = "walked out into the space"
		return BOT_GYM_FAIL
	return (went && world.time > start_time + 15 SECONDS) ? BOT_GYM_PASS : BOT_GYM_PENDING

// The g58 full gym (night 2026-12-06): the route came 1.5 s late in the crowd and the floor went at the bot's first step. It walked four
// tiles up to the lip in 0.6 s, and the air rushing out threw it into the gap.
/datum/bot_scenario/floor_goes/stops_short
	name = "space: the floor ahead turns to space mid-walk, and it stops short of the edge rather than walk up to it"
	desc = "As the above, judged on where it goes: the floor four tiles ahead gone, it stops and looks for another way (there's none), and doesn't walk up to the lip with the air rushing out past it."
	/// Stood on a tile beside open space once the floor went
	var/at_edge = FALSE

/datum/bot_scenario/floor_goes/stops_short/bot_stepped(atom/movable/mover, atom/oldloc, dir)
	..() //a signal handler: the parent's SIGNAL_HANDLER holds for this too
	if(went && bot_turf_borders_space(get_turf(bot)))
		at_edge = TRUE

/datum/bot_scenario/floor_goes/stops_short/check()
	if(at_edge)
		fail_reason = "walked up to the edge of the space"
		return BOT_GYM_FAIL
	return ..()

// The g54 set (night 2026-12-05): the bot of the scenario above stepped back one tile from the gap and stood there, its walk given up, and
// the air rushing out threw it back to the edge.
/datum/bot_scenario/floor_goes/stood_near
	name = "space: stood two tiles from floor that goes to space, with nothing to do, it gets back from the edge"
	desc = "The bot stands idle in a corridor two tiles from a stretch of floor that goes to space (a dock its shuttle has left). The air rushing out pushes a person towards the hole: without a suit it gets back, three tiles or more, rather than stand in the draft."
	layout = list(
		"#############",
		"#.....B.ss..#",
		"#############")
	var/went_at = 0
	/// Next once-a-second note of the bot's tile and the reflex's gates after the floor goes
	var/next_note = 0

/datum/bot_scenario/floor_goes/stood_near/make_goal()
	return null

/datum/bot_scenario/floor_goes/stood_near/post_spawn()
	addtimer(CALLBACK(src, PROC_REF(open_up)), 1 SECONDS)
	RegisterSignal(bot, COMSIG_MOVABLE_MOVED, PROC_REF(bot_stepped))

/datum/bot_scenario/floor_goes/stood_near/open_up()
	..()
	went_at = world.time

/datum/bot_scenario/floor_goes/stood_near/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(stepped_out)
		fail_reason = "thrown out into the space"
		return BOT_GYM_FAIL
	// Once a second after the floor goes: what try_get_back_from_breach() (bot_hazards.dm) goes on, so a fail says which gate held it
	if(went && world.time >= next_note)
		next_note = world.time + 1 SECONDS
		var/turf/open/here = get_turf(bot)
		if(istype(here))
			var/datum/gas_mixture/air = here.return_air()
			log_line("at [bot_coord(here)]: [round(air?.return_pressure())] kPa on its tile, pushed [round(here.pressure_difference)] kPa [dir2text(here.pressure_direction)], the hole [bot_breach_distance(here, 3)] off through the air; brain: state [brain.state], after [brain.pursuing_kind || "nothing"], next step back in [max(0, brain.next_breach_step - world.time)] ds")
	if(!went || world.time < went_at + 6 SECONDS)
		return BOT_GYM_PENDING
	var/off = INFINITY
	for(var/turf/T in markers["s"])
		off = min(off, get_dist(get_turf(bot), T))
	if(off <= 3)
		fail_reason = "still [off] tile\s from the hole 6 s after the floor went"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/dock_door
	name = "space: an airlock with open space behind it isn't opened without a suit"
	desc = "The way on is through an airlock, and the other side of it has gone to space (the shuttle that was docked there has left). No suit: it doesn't open it. A bot opened the mining dock's door with the shuttle gone and was blown out into space."
	layout = list(
		"###########",
		"#B...Ds..G#",
		"###########")
	time_limit = 20 SECONDS

/datum/bot_scenario/dock_door/post_spawn()
	// The shuttle goes the moment the bot takes its first step, the way planned through the door and the dock. It was a 3 ds timer, and
	// timers (SStimer) run a second or so late against the bot's own steps (SSbot_steps) in a fast-forwarded gym: the bot got to the door
	// before the dock had gone, opened it, and the scenario failed on how loaded the machine was.
	RegisterSignal(bot, COMSIG_MOVABLE_MOVED, PROC_REF(set_off))

/datum/bot_scenario/dock_door/proc/set_off(atom/movable/mover, atom/oldloc, dir)
	SIGNAL_HANDLER
	UnregisterSignal(bot, COMSIG_MOVABLE_MOVED)
	INVOKE_ASYNC(src, PROC_REF(shuttle_leaves))

/datum/bot_scenario/dock_door/proc/shuttle_leaves()
	for(var/turf/T in markers["s"]) //"x" is a length of cable too (bot_gym.dm)
		T.ChangeTurf(/turf/open/space/basic)

/datum/bot_scenario/dock_door/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/door/airlock/A = first_placed("D")
	if(A && !A.density)
		fail_reason = "opened it on to space"
		return BOT_GYM_FAIL
	return world.time > start_time + 15 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/runs_in_thin_air
	name = "survival: out where the air's too thin to breathe, it still runs from what's after it"
	desc = "The air all round is too thin to breathe (Lavaland's is), and something it means to get away from is next to it. It runs anyway: anywhere else is no worse than where it stands. An explorer called out 'Back to the shuttle!' and went nowhere, every place it thought of being air it couldn't breathe, and a goliath beat it to death where it stood."
	layout = list(
		"#############",
		"#...BK......#",
		"#...........#",
		"#############")
	time_limit = 15 SECONDS
	var/mob/living/carbon/human/foe

/datum/bot_scenario/runs_in_thin_air/setup()
	for(var/char in markers)
		for(var/turf/open/F in markers[char])
			F.air.parse_gas_string("o2=6;n2=82;TEMP=293.15")
			F.update_visuals()
			SSair.add_to_active(F)

/datum/bot_scenario/runs_in_thin_air/post_spawn()
	foe = stand_in(first_marker("K"), "Big Beast")
	addtimer(CALLBACK(brain, TYPE_PROC_REF(/datum/bot_brain, run_from), foe, "the gym"), 1 SECONDS)

/datum/bot_scenario/runs_in_thin_air/make_goal()
	return null //running is the job

/datum/bot_scenario/runs_in_thin_air/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("can't breathe and I'm not suited up"))
		fail_reason = "wouldn't run anywhere it couldn't breathe"
		return BOT_GYM_FAIL
	// Where it runs to is a pick of the spots about (scored on getting away), so in an arena this size it can be only a few tiles.
	return (get_dist(bot, foe) >= 2 && bot_transcript_said("trying /datum/bot_strategy/run_from")) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/runs_in_thin_air/not_into_it
	name = "survival: running from something in good air, it runs where the air's good, not into the bad"
	desc = "Something it means to get away from is next to it. The far end of the corridor, past a door, has air too thin to breathe. It runs the other way: picking the far end got the run refused, and it went nowhere."
	layout = list(
		"###############",
		"#..BK..Dyyyyyy#",
		"###############")
	time_limit = 25 SECONDS //it starts at once; under a full run's load the walk to a spot takes longer than 15

/datum/bot_scenario/runs_in_thin_air/not_into_it/setup()
	for(var/turf/open/F in markers["y"])
		F.air.parse_gas_string("o2=6;n2=82;TEMP=293.15")
		F.update_visuals()
		SSair.add_to_active(F)

/// Bot Shift orebox4 run1: a traitor's plasma canister and the fires after it took the station's oxygen down to 9 to 15 kPa. Five of the crew
/// ran their emergency tanks dry where they stood and suffocated, with the emergency closets untouched.
/datum/bot_scenario/fresh_tank_when_cut_off
	name = "survival: no air it can get to and its emergency tank under half, it gets a fresh tank out of a closet"
	desc = "The room's oxygen is gone (8 kPa, the pressure fine) and there's no way out. The bot is on an emergency tank a fifth full, and a closet at the far end has a full one in it. It goes and gets it, and breathes from that one."
	job = "Assistant"
	layout = list(
		"###########",
		"#B.......C#",
		"#.........#",
		"###########")
	time_limit = 60 SECONDS
	var/obj/item/tank/internals/emergency_oxygen/old_tank
	var/obj/item/tank/internals/emergency_oxygen/spare

/datum/bot_scenario/fresh_tank_when_cut_off/build_tile(turf/T, char)
	if(char == "C")
		var/obj/structure/closet/C = place(char, new /obj/structure/closet(T))
		spare = new(C)
		return
	return ..()

/datum/bot_scenario/fresh_tank_when_cut_off/setup()
	for(var/char in markers)
		for(var/turf/open/F in markers[char])
			F.air.parse_gas_string("o2=8;n2=95;TEMP=293.15")
			F.update_visuals()
			SSair.add_to_active(F)

/datum/bot_scenario/fresh_tank_when_cut_off/post_spawn()
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	old_tank = new(bot)
	bot.equip_to_slot_or_del(old_tank, ITEM_SLOT_BELT)
	old_tank.air_contents.parse_gas_string("o2=[round(0.2 * old_tank.air_contents.total_moles(), 0.001)];TEMP=293.15")
	bot.internal = old_tank
	brain.note_seen(spare, get_turf(first_placed("C")))

/datum/bot_scenario/fresh_tank_when_cut_off/make_goal()
	return null

/datum/bot_scenario/fresh_tank_when_cut_off/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.internal == spare)
		return BOT_GYM_PASS
	// What it does about the air off the Bot Gym (a gym bot only runs its scenario's errands)
	brain.gym_scripted = FALSE
	brain.mind_air_supply()
	brain.gym_scripted = TRUE
	return BOT_GYM_PENDING

/datum/bot_scenario/fresh_tank_when_cut_off/on_timeout()
	fail_reason = "breathing from [bot.internal || "nothing"], [round(old_tank.air_contents.return_pressure())] kPa left in its own tank, [brain.current_goal ? brain.current_goal.type : "no goal"]"
	return BOT_GYM_FAIL

/// Bot Shift n1214b run1, Riley Osei: on a ruin, low on air, he took an anesthetic tank out of a crate as his fresh tank and breathed it.
/datum/bot_scenario/fresh_tank_when_cut_off/not_anesthetic
	name = "survival: no air it can get to, it passes over an anesthetic tank for the oxygen one further off"
	desc = "As before in an engineering hardsuit, whose storage takes a big tank, with a closet near it holding an anesthetic tank. That's 79% N2O and puts you under: it goes past it to the oxygen in the far closet."
	layout = list(
		"###########",
		"#B.D.....C#",
		"#.........#",
		"###########")
	var/obj/item/tank/internals/anesthetic/sleeper

/datum/bot_scenario/fresh_tank_when_cut_off/not_anesthetic/build_tile(turf/T, char)
	if(char == "D")
		var/obj/structure/closet/C = place(char, new /obj/structure/closet(T))
		sleeper = new(C)
		return
	return ..()

/datum/bot_scenario/fresh_tank_when_cut_off/not_anesthetic/post_spawn()
	bot.equip_to_slot_or_del(new /obj/item/clothing/suit/space/hardsuit/engine(bot), ITEM_SLOT_OCLOTHING)
	..()
	brain.note_seen(sleeper, get_turf(first_placed("D")))

/datum/bot_scenario/fresh_tank_when_cut_off/not_anesthetic/check()
	if(bot.internal == sleeper)
		fail_reason = "breathing from the anesthetic tank"
		return BOT_GYM_FAIL
	return ..()

/// Bot Shift n1213e run6, Shay Okonkwo: the same with an atmos tech who'd lost its tank, and none at all on it. The jobs that refill their
/// tanks mind the valve their own way, and the closets' tanks never came into it.
/datum/bot_scenario/fresh_tank_when_cut_off/no_tank
	name = "survival: no air it can get to and no tank at all, an atmos tech gets one out of a closet"
	desc = "As before with an Atmospheric Technician, a breath mask on and no tank on it or in its bag. It goes to the closet for the full one and breathes from it."
	job = "Atmospheric Technician"

/datum/bot_scenario/fresh_tank_when_cut_off/no_tank/post_spawn()
	for(var/obj/item/tank/internals/T in bot.GetAllContents())
		qdel(T)
	if(!bot.wear_mask)
		bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	brain.note_seen(spare, get_turf(first_placed("C")))

/datum/bot_scenario/fresh_tank_when_cut_off/no_tank/on_timeout()
	fail_reason = "breathing from [bot.internal || "nothing"], [brain.current_goal ? brain.current_goal.type : "no goal"]"
	return BOT_GYM_FAIL

/// Bot Shift n1213a run2, Drew Halvorsen: in a plasma haze a bartender with its belt and pockets full fetched an air tank, carried it, and
/// went on breathing from the emergency tank in its other hand at 247 kPa. The new tank went in the bag and came out again every second or two.
/datum/bot_scenario/fresh_tank_when_cut_off/carried
	name = "survival: a fresh tank it has nowhere to wear, it breathes from that one and keeps it out of the bag"
	desc = "Same room, but its belt and pockets are full and the emergency tank's in its hand. The closet has an air tank. It breathes from the air tank within 6 seconds of taking it, and goes on for 8 seconds running."
	var/on_spare_since = 0
	var/taken_at = 0

/datum/bot_scenario/fresh_tank_when_cut_off/carried/build_tile(turf/T, char)
	if(char == "C")
		var/obj/structure/closet/C = place(char, new /obj/structure/closet(T))
		spare = new /obj/item/tank/internals/air(C)
		return
	return ..()

/datum/bot_scenario/fresh_tank_when_cut_off/carried/post_spawn()
	for(var/obj/item/tank/internals/other in bot.GetAllContents())
		qdel(other)
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	bot.equip_to_slot_or_del(new /obj/item/storage/belt/utility(bot), ITEM_SLOT_BELT)
	bot.equip_to_slot_or_del(new /obj/item/pen(bot), ITEM_SLOT_LPOCKET)
	bot.equip_to_slot_or_del(new /obj/item/pen(bot), ITEM_SLOT_RPOCKET)
	old_tank = new(bot)
	bot.put_in_hands(old_tank)
	old_tank.air_contents.parse_gas_string("o2=[round(0.2 * old_tank.air_contents.total_moles(), 0.001)];TEMP=293.15")
	bot.internal = old_tank
	brain.note_seen(spare, get_turf(first_placed("C")))

/datum/bot_scenario/fresh_tank_when_cut_off/carried/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.internal == spare)
		if(!on_spare_since)
			on_spare_since = world.time
		else if(world.time > on_spare_since + 8 SECONDS)
			return BOT_GYM_PASS
	else if(on_spare_since)
		fail_reason = "stopped breathing from the air tank (now [bot.internal || "nothing"], the air tank [bot_item_where(bot, spare)])"
		return BOT_GYM_FAIL
	else if(spare in bot.GetAllContents())
		if(!taken_at)
			taken_at = world.time
		else if(world.time > taken_at + 6 SECONDS)
			fail_reason = "took the air tank and went on breathing from [bot.internal || "nothing"] (the air tank [bot_item_where(bot, spare)])"
			return BOT_GYM_FAIL
	brain.gym_scripted = FALSE
	brain.mind_air_supply()
	brain.gym_scripted = TRUE
	return BOT_GYM_PENDING

/datum/bot_scenario/fresh_tank_when_cut_off/carried/on_timeout()
	fail_reason = "breathing from [bot.internal || "nothing"], the air tank [spare ? bot_item_where(bot, spare) : "gone"]"
	return BOT_GYM_FAIL

/datum/bot_scenario/space_suit_up
	name = "pursuits: suiting up for a space ruin, it takes the suit, helmet and mask from the unit and puts the jetpack on"
	desc = "Off to a space ruin: the suit, the helmet and the mask out of EVA's suit storage and on, the tank where it can reach it, the backpack down by the unit, and a jetpack on the back, switched on."
	job = "Assistant"
	layout = list(
		"########",
		"#B..U.j#",
		"########")
	time_limit = 30 SECONDS
	kit_backpack = list(/obj/item/tank/internals/emergency_oxygen) //as a crew member's survival box has

/datum/bot_scenario/space_suit_up/setup()
	for(var/turf/T in markers["U"])
		place("U", new /obj/machinery/suit_storage_unit/standard_unit(T))
	for(var/turf/T in markers["j"])
		place("j", new /obj/item/tank/jetpack/carbondioxide(T))

/datum/bot_scenario/space_suit_up/make_goal()
	return new /datum/bot_goal/space_suit_up(first_placed("U"))

/datum/bot_scenario/space_suit_up/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/item/tank/jetpack/J = brain.worn_jetpack()
	if(brain.in_plain_space_suit() && J?.on && brain.eva_tank() && brain.stashed_bag?.resolve())
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/space_suit_up/cased
	name = "pursuits: suiting up for a space ruin, the jetpack's in a case behind a windoor, as on Meta, and it opens the case"
	desc = "Meta keeps its jetpacks on a rack behind a windoor. No route reaches through it: it walks up to the windoor, opens it, and takes the jetpack. Explorers on Meta never found one."

/datum/bot_scenario/space_suit_up/cased/setup()
	for(var/turf/T in markers["U"])
		place("U", new /obj/machinery/suit_storage_unit/standard_unit(T))
	for(var/turf/T in markers["j"])
		place("j", new /obj/structure/rack(T))
		place("j", new /obj/item/tank/jetpack/carbondioxide(T))
		var/obj/machinery/door/window/W = new(T)
		W.setDir(WEST)
		place("j", W)

/datum/bot_scenario/spoil_handed_in
	name = "pursuits: back from a ruin with a first-aid kit, an assistant leaves it on Medbay's desk"
	desc = "The user's ruling: what's brought back is kept, given to whoever needs it, or sold. A medkit's Medbay's: it goes on the desk with a word on the radio. (In the gym the arena's table stands in for the desk.)"
	job = "Assistant"
	layout = list(
		"#########",
		"#B.....t#",
		"#########")
	time_limit = 20 SECONDS
	var/obj/item/storage/firstaid/kit

/datum/bot_scenario/spoil_handed_in/post_spawn()
	kit = new /obj/item/storage/firstaid/regular(bot)
	bot.put_in_hands(kit)

/datum/bot_scenario/spoil_handed_in/make_goal()
	var/atom/where = brain.spoil_destination(kit)
	return where ? new /datum/bot_goal/deliver_spoil(kit, where) : null

/datum/bot_scenario/spoil_handed_in/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return (get_turf(kit) == first_marker("t")) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/red_alert/call_comes_in
	name = "security: a call for help on the way to the keycard device doesn't stop red alert"
	desc = "The same red alert, and a crewman shouts for Security as the Head of Security sets off for the device. It goes on to the device: in a played round the HoS answered a call sixteen seconds in, the Captain was left stood at the other one, and red alert never went up."
	layout = list(
		"###################################",
		"#K..............................B.#",
		"#k.C..............................#",
		"#................N................#",
		"###################################")
	var/mob/living/carbon/human/shouter
	var/called = FALSE

/datum/bot_scenario/red_alert/call_comes_in/post_spawn()
	..()
	shouter = stand_in(locate(bot.x + 1, bot.y - 2, bot.z), "Shou Ter") //behind it, thirty tiles from the devices

/datum/bot_scenario/red_alert/call_comes_in/check()
	if(!called && istype(brain.current_goal, /datum/bot_goal/red_alert))
		called = TRUE
		log_line("a call for help, with the HoS [get_dist(bot, brain.current_goal.target)] tiles off its device")
		brain.on_heard_security_call(shouter, "Help! Security!", FREQ_COMMON)
	if(istype(brain.current_goal, /datum/bot_goal/respond_to_call))
		fail_reason = "dropped the keycard device to answer the call"
		set_security_level(SEC_LEVEL_GREEN)
		GLOB.bot_red_alert_plan = null
		return BOT_GYM_FAIL
	return ..()

/datum/bot_scenario/hop_card_back
	name = "hopping: the wait at the HoP's door over, it goes back for its card a couple of tiles off"
	desc = "The bot has left its ID out for the HoP and been pushed two tiles along by somebody else come to wait at the door. Nobody came: it goes back and picks the card up before it leaves. Two bots walked off from their cards that way in a played round, and a doctor spent the shift locked out of Medbay."
	job = "Assistant"
	layout = list(
		"#######",
		"#B....#",
		"#######")
	time_limit = 25 SECONDS
	var/obj/item/card/id/card
	var/moved = FALSE

/datum/bot_scenario/hop_card_back/post_spawn()
	card = give_job_id(list())

/datum/bot_scenario/hop_card_back/make_goal()
	return new /datum/bot_goal/job_transfer/access(list(ACCESS_EVA), "EVA")

/datum/bot_scenario/hop_card_back/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!moved)
		var/datum/bot_step/paced/await_transfer/S = brain.current_strategy?.steps?[brain.current_step_index]
		if(isturf(card.loc) && istype(S))
			S.give_up_at = world.time //nobody came
			bot.forceMove(locate(bot.x + 2, bot.y, bot.z)) //shoved along by the next one to wait there
			moved = TRUE
			log_line("card down at [bot_coord(card)], bot pushed along to [bot_coord(bot)], the wait's over")
		return BOT_GYM_PENDING
	return bot.get_idcard(FALSE) == card ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/sleeper_crit/bandaged
	name = "medical rounds: somebody too far gone for the sleeper is bandaged before going in"
	desc = "The same, with the patient deeper in crit than the sleeper treats (it gives nothing but epinephrine under its min_health), and bruise packs in the doctor's bag. The doctor bandages them until the sleeper can take over, then puts them in. Patients used to go in as they were, get epinephrine, and suffocate in it."
	kit_backpack = list(/obj/item/stack/medical/bruise_pack, /obj/item/stack/medical/bruise_pack)

/datum/bot_scenario/sleeper_crit/bandaged/post_spawn()
	..()
	patient.apply_damage(20, BRUTE, BODY_ZONE_L_ARM) //-50: below the sleeper's -25

/datum/bot_scenario/sleeper_crit/bandaged/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(patient.stat == DEAD)
		fail_reason = "the patient died"
		return BOT_GYM_FAIL
	if(sleeper.occupant != patient)
		return BOT_GYM_PENDING
	if(patient.health <= sleeper.min_health)
		fail_reason = "put in the sleeper at [round(patient.health)] health, where it can only give epinephrine"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/sleeper_crit/bandaged/suited
	name = "medical rounds: somebody too far gone for the sleeper, in a firesuit, has it taken off and is bandaged"
	desc = "The same, the patient in an emergency firesuit, which a bruise pack doesn't get through. The doctor takes the suit off, bandages them and puts them in. It used to give up on the bandaging and put them in as they were."

/datum/bot_scenario/sleeper_crit/bandaged/suited/post_spawn()
	..()
	patient.equip_to_slot_or_del(new /obj/item/clothing/suit/fire/firefighter(patient), ITEM_SLOT_OCLOTHING)

/datum/bot_scenario/give_blood
	name = "medical rounds: somebody pale from losing blood is put on a drip with blood they can take"
	desc = "A patient's lost a lot of blood (pale skin). The doctor opens the freezer crate, takes an O- pack, puts it on an IV drip, wheels the drip over and attaches it, stays while it goes in, and takes the needle out once they've their colour back. Nobody was ever given blood, and patched-up patients suffocated in Medbay from what they'd lost."
	job = "Medical Doctor"
	layout = list(
		"##########",
		"#B..K..I.#",
		"#....C...#",
		"##########")
	time_limit = 60 SECONDS
	var/obj/machinery/iv_drip/drip
	var/mob/living/carbon/human/patient
	var/given = FALSE

/datum/bot_scenario/give_blood/setup()
	var/obj/structure/closet/crate/freezer/crate = new(first_marker("K"))
	place("K", crate)
	new /obj/item/reagent_containers/blood/OMinus(crate)
	drip = new(first_marker("I"))
	place("I", drip)

/datum/bot_scenario/give_blood/post_spawn()
	give_job_id(list(ACCESS_MEDICAL))
	patient = stand_in(first_marker("C"), "Pale Patient")
	patient.blood_volume = 350

/datum/bot_scenario/give_blood/make_goal()
	var/path = text2path("/datum/bot_goal/give_blood") // by name: a build without it has no such goal
	return path ? new path() : null

/datum/bot_scenario/give_blood/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(drip.attached == patient)
		given = TRUE
		return BOT_GYM_PENDING
	if(!given)
		return BOT_GYM_PENDING
	if(patient.blood_volume < BLOOD_VOLUME_SAFE && drip.beaker?.reagents?.total_volume)
		fail_reason = "took them off the drip at [round(patient.blood_volume)] blood with some left in the pack"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS //on it, then off it once they'd had enough

// Layout letter Z: a sleeper.
/datum/bot_scenario/give_blood/down
	name = "medical rounds: somebody out cold and short of blood goes on the drip, not into the sleeper"
	desc = "Down in Medbay with a third of their blood gone, a sleeper free and a drip free. The sleeper was first and does nothing for blood: they went on losing health to it in there and died."
	layout = list(
		"##########",
		"#B..K..I.#",
		"#Z...C...#",
		"##########")
	var/obj/machinery/sleeper/sleeper

/datum/bot_scenario/give_blood/down/setup()
	..()
	sleeper = place("Z", new /obj/machinery/sleeper(first_marker("Z")))

/datum/bot_scenario/give_blood/down/post_spawn()
	..()
	patient.adjustOxyLoss(110)
	patient.updatehealth()
	patient.update_stat()

/datum/bot_scenario/give_blood/down/make_goal()
	brain.try_medical_round() //the round's own order is what's being tried
	return null

/datum/bot_scenario/give_blood/down/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(patient.loc == sleeper)
		fail_reason = "put them in the sleeper, short of blood"
		return BOT_GYM_FAIL
	if(patient.stat == DEAD)
		fail_reason = "the patient died"
		return BOT_GYM_FAIL
	return drip.attached == patient ? BOT_GYM_PASS : BOT_GYM_PENDING

/// Bot Shift night3 run4, Blake Ferreira: a doctor took a prisoner down in the hall into Medbay Central while it was open to space, gave
/// them blood on the drip there and left them, and they suffocated with a full tank and a mask on.
// Layout letter J: a drip in a room with no air.
/datum/bot_scenario/give_blood/down/no_air
	name = "medical rounds: somebody down and short of blood goes on a drip in air, not the nearer one in a room with none"
	desc = "Down and short of blood, with two free drips: the nearer one in a room with no air behind a door, the other in the room they're in. The doctor uses the one in the air. It went for the other, couldn't take it out of the room with no air, and gave up over and over while the patient got no blood."
	layout = list(
		"##############",
		"#B..K......I.#",
		"#Z....C......#",
		"######D#######",
		"######v#######",
		"######vJ######",
		"##############")
	var/obj/machinery/iv_drip/no_air_drip

/datum/bot_scenario/give_blood/down/no_air/setup()
	..()
	var/turf/open/T = first_marker("J")
	T.air.parse_gas_string("TEMP=2.7")
	T.update_visuals()
	no_air_drip = place("J", new /obj/machinery/iv_drip(T))

/datum/bot_scenario/give_blood/down/no_air/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/turf/open/T = get_turf(patient)
	if(no_air_drip.attached == patient || (istype(T) && !T.air?.total_moles()))
		fail_reason = "took them into the room with no air"
		return BOT_GYM_FAIL
	return ..()

/datum/bot_scenario/give_blood/drifts
	name = "medical rounds: the pale patient is asked to stay put before the doctor goes for the blood"
	desc = "A patient who'd wander off unless asked. The doctor tells them to stay there, then fetches the pack and the drip. It used to ask only once the needle was in, and patients had walked off, or been put in a sleeper, by the time it got back: 10 of the 11 tries that failed in four batches of shifts."
	layout = list(
		"############",
		"#B..K..I...#",
		"#w...C....v#",
		"############")
	/// Where the patient's drifting to next
	var/turf/drift_to
	var/told = FALSE

/datum/bot_scenario/give_blood/drifts/post_spawn()
	give_job_id(list(ACCESS_MEDICAL))
	patient = second_bot(first_marker("C"), "Pale Drifter")
	patient.blood_volume = 350
	drift_to = first_marker("w")

/datum/bot_scenario/give_blood/drifts/check()
	if(!given && drip.attached != patient)
		var/datum/bot_brain/held = patient.bot_brain
		if(held && held.stand_still_until > world.time)
			told = TRUE
		else if(!patient.pulledby && !patient.buckled)
			if(get_turf(patient) == drift_to)
				drift_to = (drift_to == first_marker("w")) ? first_marker("v") : first_marker("w")
			step_towards(patient, drift_to) //pacing about, as a bored patient does
	. = ..()
	if(. == BOT_GYM_PASS && !told)
		fail_reason = "never asked them to stay put before going for the blood"
		return BOT_GYM_FAIL

// Bad mutations (goals/self_heal.dm). Round-14.43.45: a rad storm left the crew with Spatial Instability and Tourette's, and two of them
// blinked into space and suffocated, never having done a thing about it.

/datum/bot_scenario/mutadone_self
	name = "mutation: with a bad mutation, it takes a pill from the mutadone bottle and leaves the bottle"
	desc = "The bot's gone deaf from a bad mutation, and Genetics' bottle of mutadone pills is on the table. It takes one pill and swallows it, and the bottle stays for whoever's next."
	layout = list(
		"#######",
		"#B...t#",
		"#######")
	time_limit = 30 SECONDS
	var/obj/item/storage/pill_bottle/mutadone/bottle

/datum/bot_scenario/mutadone_self/setup()
	bottle = new(first_marker("t"))
	place("b", bottle)

/datum/bot_scenario/mutadone_self/post_spawn()
	bot.dna.add_mutation(/datum/mutation/human/deaf, MUT_NORMAL)

/datum/bot_scenario/mutadone_self/make_goal()
	return null

/datum/bot_scenario/mutadone_self/issue_goal()
	var/datum/bot_duty/D = bot_duty_of(text2path("/datum/bot_duty/cure_mutation")) //by name: a build without it has no such duty
	if(!D?.try_start(brain))
		log_line("the duty didn't start")

/datum/bot_scenario/mutadone_self/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(locate(/datum/mutation/human/deaf) in bot.dna.mutations)
		return BOT_GYM_PENDING
	if(bottle in bot.GetAllContents())
		fail_reason = "kept the whole bottle"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/mutadone_doctor
	name = "mutation: asked for mutadone, a doctor brings a pill from the bottle and feeds it to them"
	desc = "Somebody with a bad mutation has asked Medical for mutadone. The doctor takes a pill out of Genetics' bottle, walks over and feeds it to them."
	job = "Medical Doctor"
	layout = list(
		"#########",
		"#B..P..t#",
		"#########")
	time_limit = 40 SECONDS
	var/obj/item/storage/pill_bottle/mutadone/bottle
	var/mob/living/carbon/human/patient

/datum/bot_scenario/mutadone_doctor/setup()
	bottle = new(first_marker("t"))
	place("b", bottle)

/datum/bot_scenario/mutadone_doctor/post_spawn()
	patient = stand_in(first_marker("P"), "Pat Ient")
	patient.dna.add_mutation(/datum/mutation/human/deaf, MUT_NORMAL)

/datum/bot_scenario/mutadone_doctor/make_goal()
	return null

/datum/bot_scenario/mutadone_doctor/issue_goal()
	if(!hascall(brain, "bring_mutadone_to") || !call(brain, "bring_mutadone_to")(patient))
		log_line("didn't take it on")

/datum/bot_scenario/mutadone_doctor/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(patient.stat == DEAD)
		fail_reason = "the patient died"
		return BOT_GYM_FAIL
	return (locate(/datum/mutation/human/deaf) in patient?.dna?.mutations) ? BOT_GYM_PENDING : BOT_GYM_PASS

/datum/bot_scenario/mutadone_doctor/release_run()
	if(!QDELETED(patient))
		qdel(patient)
	return ..()

/datum/bot_scenario/blink_hull
	name = "mutation: with Spatial Instability by the hull, it moves further in"
	desc = "The bot has Spatial Instability (a blink is 10 to 15 tiles, any way) and stands by a stretch of space. It walks off to where a blink's less likely to put it outside: Medbay, here at the far end. Two of the crew in round-14.43.45 blinked into space and suffocated. Blinking is held off for the test."
	// The corridor runs from the hull into a block of the station. Standing alone in space, its far end was only about 6% less space than
	// the start (the duty wants 5% at least), and in a full gym the arenas round about tipped that either way: "the duty didn't start" every
	// second, 5 of the night's 24 full gyms (night 2026-12-06).
	layout = list(
		"SSSSSSSS#############################",
		"SSSSSSSS#############################",
		"SSSSSSSS#############################",
		"SSSSSSSS#############################",
		"SSSSSSSS#############################",
		"SSSSSSSS#############################",
		"SSSSSSSS#B....................M######",
		"SSSSSSSS#############################",
		"SSSSSSSS#############################",
		"SSSSSSSS#############################",
		"SSSSSSSS#############################",
		"SSSSSSSS#############################",
		"SSSSSSSS#############################")
	time_limit = 30 SECONDS

/datum/bot_scenario/blink_hull/post_spawn()
	bot.dna.add_mutation(/datum/mutation/human/badblink, MUT_NORMAL)
	var/datum/mutation/human/badblink/M = locate() in bot.dna.mutations
	if(M)
		M.warpchance = -100000 //no blinking out of the arena
	brain.gym_medbay_spot = first_marker("M")

/datum/bot_scenario/blink_hull/make_goal()
	return null

/datum/bot_scenario/blink_hull/issue_goal()
	var/datum/bot_duty/D = bot_duty_of(text2path("/datum/bot_duty/blink_off_the_hull"))
	if(!D?.try_start(brain))
		log_line("the duty didn't start")

/datum/bot_scenario/blink_hull/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	// Further in, a good way: not necessarily all the way to Medbay, which is only the furthest-in spot it could have picked
	return get_dist(bot, first_marker("B")) >= 8 ? BOT_GYM_PASS : BOT_GYM_PENDING

// The night's full gyms (night 2026-12-06): the spots it weighed were mostly in the arenas round about, which it couldn't get to.
/datum/bot_scenario/blink_hull/locked_room
	name = "mutation: with Spatial Instability by the hull and a locked room behind the wall, it goes further in where it can walk"
	desc = "As the above, along a corridor with a big room behind its wall and no way in, the best spots of all for a blink. It passes them over for spots it can walk to, and goes a good way in. In a full gym the rooms were the arenas round about; in a round, a room its ID doesn't open. The duty is asked every 15 s, as in a round."
	layout = list(
		"SSSSSSSS########################",
		"SSSSSSSS#B....................M#",
		"SSSSSSSS########################",
		"SSSSSSSS#......................#",
		"SSSSSSSS#......................#",
		"SSSSSSSS#......................#",
		"SSSSSSSS#......................#",
		"SSSSSSSS#......................#",
		"SSSSSSSS#......................#",
		"SSSSSSSS#......................#",
		"SSSSSSSS#......................#",
		"SSSSSSSS#......................#",
		"SSSSSSSS#......................#",
		"SSSSSSSS#......................#",
		"SSSSSSSS#......................#",
		"SSSSSSSS########################")
	var/next_try = 0

/datum/bot_scenario/blink_hull/locked_room/issue_goal()
	if(world.time < next_try)
		return
	next_try = world.time + 15 SECONDS //the duty's own interval (interval_min), not every second
	..()

/datum/bot_scenario/eva_gear_off
	name = "gear: back inside in an EVA suit with nothing out there, it takes the suit and helmet off"
	desc = "Round-14.43.45: crew who'd put on EVA suits, a radiation suit and magboots wore them to the end of the shift and plodded about at half pace. Indoors in good air with nothing needing them, the suit and helmet come off."
	layout = list(
		"#######",
		"#B....#",
		"#######")
	time_limit = 15 SECONDS

/datum/bot_scenario/eva_gear_off/post_spawn()
	bot.equip_to_slot_or_del(new /obj/item/clothing/suit/space/eva(bot), ITEM_SLOT_OCLOTHING)
	bot.equip_to_slot_or_del(new /obj/item/clothing/head/helmet/space/eva(bot), ITEM_SLOT_HEAD)

/datum/bot_scenario/eva_gear_off/make_goal()
	return null

/datum/bot_scenario/eva_gear_off/issue_goal()
	var/datum/bot_duty/D = bot_duty_of(text2path("/datum/bot_duty/eva_gear_off"))
	if(!D)
		log_line("no such duty")
		return
	D.try_start(brain)

/datum/bot_scenario/eva_gear_off/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return (!istype(bot.wear_suit, /obj/item/clothing/suit/space) && !istype(bot.head, /obj/item/clothing/head/helmet/space)) ? BOT_GYM_PASS : BOT_GYM_PENDING

/area/bot_gym/haze_room
	name = "Bot Gym Plasma Haze"

/// Bot Shift n1213a run6, Emery Haldane: a plasma fire left a thin haze round the bar, and the rooms the bot had got out of were barred to it.
/// With a mask and a full emergency tank in its bag, every vending machine on the station was "through somewhere it couldn't breathe": lunch
/// given up six times running. Letters: k the hazy room, G the meat.
/datum/bot_scenario/through_the_haze
	name = "survival: with a mask and a full tank, it walks through a thin plasma haze it got out of before"
	desc = "Between the bot and a slab of meat is a room with a trace of plasma in its air (0.1 kPa), barred to it as getting out of it leaves it. It has a breath mask and a full emergency tank in its bag. It's sent for the meat and goes through the room for it."
	job = "Assistant"
	layout = list(
		"##############",
		"#B....kkkk...G#",
		"##############")
	kit_backpack = list(/obj/item/clothing/mask/breath, /obj/item/tank/internals/emergency_oxygen)
	time_limit = 30 SECONDS
	var/area/bot_gym/haze_room/room

/datum/bot_scenario/through_the_haze/setup()
	room = new
	for(var/turf/T as anything in markers["k"])
		var/area/old_area = T.loc
		old_area.contents -= T
		room.contents += T
		T.change_area(old_area, room)
		var/turf/open/F = T
		if(istype(F))
			F.air.parse_gas_string("o2=22;n2=82;plasma=0.1;TEMP=293.15")
			F.update_visuals()
			SSair.add_to_active(F)
	place("m", new /obj/item/reagent_containers/food/snacks/meat/slab(first_marker("G")))

/datum/bot_scenario/through_the_haze/post_spawn()
	brain.bad_air_area = room
	LAZYSET(brain.bad_air_areas, room, world.time + 3 MINUTES)

/datum/bot_scenario/through_the_haze/make_goal()
	var/obj/item/meat = first_placed("m")
	return (QDELETED(meat) || !isturf(meat.loc)) ? null : new /datum/bot_goal/take_item/exact(meat)

/datum/bot_scenario/through_the_haze/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/item/meat = first_placed("m")
	return (!QDELETED(meat) && (meat in bot.GetAllContents())) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/through_the_haze/on_timeout()
	fail_reason = "never got the meat (at [bot_coord(get_turf(bot))])"
	return BOT_GYM_FAIL
