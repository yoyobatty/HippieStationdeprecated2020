// A prisoner who's down (in crit, or out cold) or pale from losing blood (examine says "pale skin" under BLOOD_VOLUME_SAFE) goes to
// Medbay, not to a cell, and one an officer sees collapsed in a cell is let out and taken there. A cell is where nobody comes: the
// doctors walk by the doors their ID opens, and neither the Brig's nor a cell's are among them. Prisoners brought in short of blood
// after a fight collapsed in their cells and died there of it, with 11 brute on one of them: 5 of the 18 crit deaths (suffocation
// 80 or more, in good air) in three batches of six shifts were in the Brig. In cuffs in Medbay's lobby, a doctor gets to them.
//
// Entry points: start_medevac() and start_brig_care() (start_brig_escort(), goals/security_patrol.dm) and the prisoner_down duty
//   (somebody collapsed in a cell).

/datum/bot_brain
	/// Bot Gym: where Medbay is in the arena (the station's is on another level)
	var/turf/gym_medbay_spot
	/// Bot Gym: where a prisoner's kept in the Brig for a doctor, in the arena
	var/turf/gym_brig_spot
	/// Prisoners it's kept in the Brig for a doctor: who -> when
	var/list/brig_care_tried
	/// Prisoners it took to Medbay that no doctor came for: who -> when it'll take them again
	var/list/medevac_nobody_came

/// Down, or pale from losing blood: wants a doctor, not a cell
/proc/bot_prisoner_needs_medbay(mob/living/carbon/human/H)
	if(!istype(H) || H.stat == DEAD)
		return FALSE
	if(H.health <= 0 || H.stat == UNCONSCIOUS)
		return TRUE
	return H.blood_volume < BLOOD_VOLUME_SAFE && !(NOBLOOD in H.dna?.species?.species_traits)

/// Whether this is somewhere in Medbay.
/proc/bot_in_medbay(atom/A)
	return istype(get_area(A), /area/medical)

/// A bit of floor in Medbay's lobby, or failing that its central room, to leave somebody for a doctor: by doors this bot's ID opens.
/// The nearest first: none of the maps here has a lobby area, and the near side of Medbay Central is where its public entrance is,
/// where the far side is behind doors only Medical opens (picked at random, three tries out of four found no way there).
/// The nearest it can get to, by one flood of everywhere its doors let it walk. The four nearest as the crow flies were tried instead, and
/// were behind Medbay's own doors: an engineer stood at 40 places about Hippie Station was found a spot from 8, where 36 had a way in (Box 25
/// of 36, Meta 30 of 37; 2026-12-27).
/datum/bot_brain/proc/medbay_drop_spot()
	if(gym_medbay_spot)
		return gym_medbay_spot
	for(var/area_type in list(/area/medical/medbay/lobby, /area/medical/medbay/central))
		var/area/A = GLOB.areas_by_type[area_type]
		if(!A)
			continue
		var/list/spots = list()
		for(var/turf/open/floor/T in A)
			if(T.z == owner.z && !is_blocked_turf(T, TRUE) && !(locate(/obj/machinery/door) in T))
				spots[T] = get_dist(owner, T)
		if(!length(spots))
			continue
		var/tailgating = pathing_no_tailgating
		pathing_no_tailgating = !is_shut_in() //as can_walk_lawfully_to() has it
		var/region = bot_flood_reachable(owner, get_turf(owner), /turf/proc/bot_reachable_strict, route_card(), !can_path_through_space())
		pathing_no_tailgating = tailgating
		for(var/turf/T as anything in spots)
			if(path_region_has(region, T) == 0) //a flood too big to keep, or gone stale, rules nothing out
				spots -= T
		for(var/tries in 1 to 4)
			var/turf/nearest
			for(var/turf/T as anything in spots)
				if(!nearest || spots[T] < spots[nearest])
					nearest = T
			if(!nearest)
				break
			spots -= nearest
			if(can_walk_lawfully_to(nearest)) //bot_doors.dm
				return nearest
	return null

/// Off to Medbay with a prisoner who needs a doctor (out of the cell they're in, if they're in one). FALSE if there's no way there.
/datum/bot_brain/proc/start_medevac(mob/living/carbon/human/P, obj/machinery/door_timer/T)
	if(bot_in_medbay(P))
		LAZYSET(failed_brig_targets, P, world.time + 3 MINUTES) //there already: the doctors' turn
		return FALSE
	var/datum/bot_goal/brig_prisoner/medevac/G = new(P, T)
	if(assign_goal(G))
		bot_log(src, "[P] needs a doctor, not a cell - taking them to Medbay")
		return TRUE
	return FALSE

// A kind of escort to the brig, so everything that leaves an escort be (an arrest of the same prisoner seen again, a call, a
// witness) leaves this one be too: as its own goal, an officer seeing its own cuffed prisoner again dropped it and started over, 59
// times in one batch. cell_timer is the cell they're in, if they're in one.
/datum/bot_goal/brig_prisoner/medevac
	doing = "taking a prisoner to Medbay"
	var/turf/drop_spot

/datum/bot_goal/brig_prisoner/medevac/New(mob/living/carbon/human/P, obj/machinery/door_timer/T)
	. = ..()
	target = P
	prisoner = P
	cell_timer = T

/datum/bot_goal/brig_prisoner/medevac/resolve_target(datum/bot_brain/bot)
	var/mob/living/carbon/human/P = target
	if(QDELETED(P) || P.stat == DEAD)
		target = null
		return
	drop_spot = bot.medbay_drop_spot()
	if(!drop_spot)
		bot_log(bot, "no way to Medbay by doors I can open for [P]")
		target = null

/datum/bot_goal/brig_prisoner/medevac/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/medevac/S = new
	var/datum/bot_step/move_to/to_medbay = new
	to_medbay.step_target = drop_spot
	S.steps = list()
	if(cell_timer && !QDELETED(cell_timer) && cell_timer.timing)
		var/datum/bot_step/move_to/to_timer = new
		to_timer.step_target = cell_timer
		S.steps += list(to_timer, new /datum/bot_step/open_cell_for_medic(src))
	S.steps += list(new /datum/bot_step/move_to(), new /datum/bot_step/grab_patient())
	S.steps += list(to_medbay, new /datum/bot_step/leave_at_medbay(src), new /datum/bot_step/paced/guard_in_medbay(src))
	return list(S)

/datum/bot_goal/brig_prisoner/medevac/on_give_up(datum/bot_brain/bot)
	bot.owner.stop_pulling()
	if(target)
		LAZYSET(bot.failed_brig_targets, target, world.time + 1 MINUTES)

/datum/bot_strategy/medevac/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/// The cell's timer stopped, so the door opens: as door_timer's "stop" does it (brigdoors.dm)
/datum/bot_step/open_cell_for_medic
	var/datum/bot_goal/brig_prisoner/medevac/goal

/datum/bot_step/open_cell_for_medic/New(datum/bot_goal/brig_prisoner/medevac/G)
	. = ..()
	goal = G

/datum/bot_step/open_cell_for_medic/execute(datum/bot_brain/bot)
	var/obj/machinery/door_timer/T = goal.cell_timer
	if(!istype(T) || QDELETED(T) || !bot.owner.Adjacent(T))
		return GOAL_STEP_FAIL
	if(!T.timing)
		return GOAL_STEP_SUCCESS
	bot.human_pause(T)
	if(QDELETED(T) || !bot.owner.Adjacent(T) || !T.allowed(bot.owner))
		return GOAL_STEP_FAIL
	bot.owner.face_atom(T)
	bot.telemetry_ui_action(T, "stop")
	T.timer_end(forced = TRUE)
	GLOB.bot_brig_sentences -= T
	bot_log(bot, "opened [T] - [goal.target] is down in there")
	return GOAL_STEP_SUCCESS

/datum/bot_step/leave_at_medbay
	var/datum/bot_goal/brig_prisoner/medevac/goal

/datum/bot_step/leave_at_medbay/New(datum/bot_goal/brig_prisoner/medevac/G)
	. = ..()
	goal = G

/datum/bot_step/leave_at_medbay/execute(datum/bot_brain/bot)
	var/mob/living/carbon/human/P = goal.target
	var/brought = bot.owner.pulling == P
	bot.owner.stop_pulling()
	if(!istype(P) || QDELETED(P) || !brought || get_dist(bot.owner, P) > 1)
		return GOAL_STEP_FAIL //lost hold of them on the way
	bot_log(bot, "brought [P] to [get_area_name(P, TRUE)] for a doctor, and staying with them")
	bot_tally("prisoners taken to Medbay")
	// Theirs now: the claim on them (goal.exclusive, assign_goal()) goes, so a doctor's work on them isn't turned down as "already being
	// seen to". Four doctors left a prisoner at -21 to the officer guarding him, and he died there (Bot Shift watch2 run3; the Bot Watch's
	// crit_untreated). The officer stays with them all the same (guard_in_medbay).
	bot.release_claim(goal)
	bot_say(bot.owner, ":m [P.name] is [P.stat == CONSCIOUS ? "white as a sheet" : "down"][P.handcuffed ? " and in cuffs" : ""] - I've brought them to [get_area_name(P, TRUE)]. They need a doctor. I'll wait with them.")
	return GOAL_STEP_SUCCESS

/// With them in Medbay until they've been seen to, then back to the Brig. The user's ruling (2026-11-05), "Stay with them": the
/// Warden left the janitor, a traitor, cuffed in Medbay and went to eat, and the user, not knowing he was a prisoner, uncuffed him.
/datum/bot_step/paced/guard_in_medbay
	max_clicks = 20
	var/datum/bot_goal/brig_prisoner/medevac/goal
	var/until = 0
	var/seen_to = FALSE
	/// No doctor came in the time: back to the Brig with them
	var/nobody_came = FALSE
	var/asked_at = 0
	var/patched = 0
	/// Where the prisoner was when there was no way to them
	var/turf/no_way_at

/datum/bot_step/paced/guard_in_medbay/New(datum/bot_goal/brig_prisoner/medevac/G)
	. = ..()
	goal = G

/datum/bot_step/paced/guard_in_medbay/start(datum/bot_brain/bot)
	// Inside the three minutes the stall check gives a step (handle_goal(), bot_goals.dm). It was four, the check failed the step first, and
	// the officer walked off and left the prisoner cuffed in Medbay (Bot Shift night3 run9, Emery Haldane).
	until = world.time + 150 SECONDS
	asked_at = world.time
	return TRUE

/datum/bot_step/paced/guard_in_medbay/do_click(datum/bot_brain/bot)
	var/mob/living/carbon/human/P = goal.target
	if(!istype(P) || QDELETED(P) || P.stat == DEAD)
		return FALSE
	if(!bot_prisoner_needs_medbay(P) && bot_bleed_rate(P) <= 0)
		seen_to = TRUE
		return FALSE
	// A doctor's put them on a drip: kept here till it's in
	if(bot_on_a_drip(P))
		until = max(until, world.time + 20 SECONDS)
		wait_for = 20
		return TRUE
	if(world.time > until)
		nobody_came = !bot_medic_at(P)
		return FALSE
	// A minute and no doctor on the way: it patches them up with what it has on it, as it does by the Brig's front door (brig_care_wait)
	if(world.time > asked_at + 1 MINUTES && !bot_medical_coming_for(P))
		if(patched < 8 && bot_bleed_rate(P) > 0 && bot.owner.Adjacent(P))
			bot.aim_at_worst_wound(P) //treat_patient.dm
			var/obj/item/I = bot.pick_treatment_item(P)
			if(I)
				patched++
				bot_log(bot, "no doctor yet - patching up [P] with [I] myself")
				bot.use_item_on(I, P)
				return TRUE
		if(world.time > asked_at + 90 SECONDS)
			nobody_came = TRUE
			bot_log(bot, "no doctor's coming for [P] - back to the Brig with them")
			bot_say(bot.owner, ":m Nobody's come for [P.name]. I'm taking them back to the Brig.")
			bot_tally("taken to Medbay, nobody came")
			return FALSE
	// Taken somewhere its card doesn't open (Surgery): it waits where it is till they're moved, not a search every look (25 of the
	// repeated "no path" searches in 12 Bot Shifts, mule3)
	if(get_dist(bot.owner, P) > 2 && !(bot.no_way_to(P) && get_turf(P) == no_way_at))
		bot.pursue(P, "follow", force = TRUE)
		no_way_at = bot.no_way_to(P) ? get_turf(P) : null
	wait_for = 30
	return TRUE

/datum/bot_step/paced/guard_in_medbay/finish(datum/bot_brain/bot)
	var/mob/living/carbon/human/P = goal.target
	if(!istype(P) || QDELETED(P))
		return GOAL_STEP_SUCCESS
	if((seen_to || nobody_came) && P.handcuffed)
		if(seen_to)
			bot_log(bot, "[P]'s been seen to - back to the Brig with them")
		else
			LAZYSET(bot.medevac_nobody_came, P, world.time + 5 MINUTES) //seen to in the cell meanwhile, not walked straight back
		bot.continue_goal_chain(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, start_brig_escort), P))
	else
		LAZYSET(bot.failed_brig_targets, P, world.time + 3 MINUTES) //the cell once they're seen to
	return GOAL_STEP_SUCCESS

// ---------------------------------------------------------------------------------------------
// Kept in the Brig
// ---------------------------------------------------------------------------------------------

// The user's ruling, 2026-11-05: Security heals its own prisoners, and the dangerous ones never leave it. "Bringing more violent
// prisoners and suspected/real traitors outside of sec could be disastrous, especially if another traitor wishes to collab. Med
// should come to heal or just drop off supplies." One who needs a doctor is kept just inside Security's front door with the officer
// by them, patched where it can be, and Medical is called and let in there (bot_requests.dm answer_call, the door). Anybody else
// is still taken to Medbay, with the officer staying until they've been seen to.

/// Wanted for hurting people or for something major: the ones that don't leave Security
/proc/bot_prisoner_dangerous(mob/living/carbon/human/H)
	var/datum/bot_wanted/W = bot_get_wanted_entry(H)
	return W && (W.severity >= BOT_CRIME_MAJOR || bot_crime_is_violent(W.crime))

/// How long an officer keeps somebody by the door for a doctor with nobody having answered, before it puts them in a cell and patches them
/// up there. In three batches of Bot Shift (gen1116e, gen1116f, play1114b) a doctor got to 11 of 59 prisoners kept for one; the other 48
/// stood with an officer for two and a half minutes (a median of 100 game seconds, 27 over two minutes) with nobody coming.
#define BOT_CARE_NO_ANSWER (45 SECONDS)

/// A doctor on their way to this prisoner, or near enough to be: somebody's taken the call for them, a medic is at a job for them (gone for
/// a drip, say), or a medic is in sight of them.
/proc/bot_medical_coming_for(mob/living/carbon/human/P)
	for(var/datum/bot_request/R as anything in GLOB.bot_requests)
		if(R.caller_ref?.resolve() == P && istype(R.kind, /datum/bot_request_kind/medical) && R.taken_by && !QDELETED(R.taken_by.owner))
			return TRUE
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(QDELETED(B) || QDELETED(B.owner) || B.owner.stat != CONSCIOUS || !bot_is_medic(B.owner))
			continue
		if(B.current_goal?.target == P || B.suspended_goal?.target == P)
			return TRUE
	for(var/mob/living/carbon/human/doc in view(8, P))
		if(doc != P && doc.stat == CONSCIOUS && !doc.restrained() && bot_is_medic(doc))
			return TRUE
	return FALSE

/// Just inside Security's front door, out of the doorway: where a doctor let in gets to them first
/datum/bot_brain/proc/brig_care_spot()
	if(gym_brig_spot)
		return gym_brig_spot
	var/obj/machinery/door/airlock/door = find_front_door("security")
	if(!door)
		return null
	for(var/direction in GLOB.cardinals)
		var/turf/T = get_step(door, direction)
		if(!isopenturf(T) || bot_department_of(get_area(T)) != "security" || is_blocked_turf(T, TRUE))
			continue
		var/turf/further = get_step(T, direction)
		if(isopenturf(further) && bot_department_of(get_area(further)) == "security" && !is_blocked_turf(further, TRUE))
			T = further
		if(can_walk_lawfully_to(T))
			return T
	return null

/// Starts keeping a dangerous prisoner who needs a doctor in the Brig, by its front door, for Medical to come (the brig_care goal
/// below). Noted in brig_care_tried so it isn't asked again for five minutes. TRUE if the goal started.
/datum/bot_brain/proc/start_brig_care(mob/living/carbon/human/P, obj/machinery/door_timer/T)
	var/datum/bot_goal/brig_prisoner/brig_care/G = new(P, T)
	if(assign_goal(G))
		LAZYSET(brig_care_tried, P, world.time)
		bot_log(src, "[P] needs a doctor and isn't leaving Security - keeping them by the front door for Medical")
		return TRUE
	return FALSE

/datum/bot_goal/brig_prisoner/brig_care
	doing = "keeping a hurt prisoner in the Brig for a doctor"
	var/turf/care_spot
	var/patched = 0

/datum/bot_goal/brig_prisoner/brig_care/New(mob/living/carbon/human/P, obj/machinery/door_timer/T)
	. = ..()
	target = P
	prisoner = P
	cell_timer = T

/datum/bot_goal/brig_prisoner/brig_care/resolve_target(datum/bot_brain/bot)
	var/mob/living/carbon/human/P = target
	if(QDELETED(P) || P.stat == DEAD)
		target = null
		return
	care_spot = bot.brig_care_spot()
	if(!care_spot && bot_department_of(get_area(P)) == "security")
		care_spot = get_turf(P)
	if(!care_spot)
		bot_log(bot, "nowhere in Security to keep [P] for a doctor")
		target = null

/datum/bot_goal/brig_prisoner/brig_care/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/medevac/S = new
	var/datum/bot_step/move_to/to_spot = new
	to_spot.step_target = care_spot
	S.steps = list()
	if(cell_timer && !QDELETED(cell_timer) && cell_timer.timing) //collapsed in a cell: out of it first
		var/datum/bot_step/move_to/to_timer = new
		to_timer.step_target = cell_timer
		S.steps += list(to_timer, new /datum/bot_step/open_cell_for_medic(src))
	S.steps += list(new /datum/bot_step/move_to(), new /datum/bot_step/grab_patient(), to_spot, new /datum/bot_step/paced/brig_care_wait(src))
	return list(S)

/datum/bot_goal/brig_prisoner/brig_care/on_success(datum/bot_brain/bot)
	..()
	if(!QDELETED(prisoner) && prisoner.stat != DEAD && prisoner.handcuffed)
		bot.continue_goal_chain(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, start_brig_escort), prisoner)) //to the cell

/// Waiting with them for a doctor: Medical called once, what bleeds patched, until they've been seen to or it's been a while
/datum/bot_step/paced/brig_care_wait
	max_clicks = 12
	var/datum/bot_goal/brig_prisoner/brig_care/goal
	var/until = 0
	var/asked_at = 0

/datum/bot_step/paced/brig_care_wait/New(datum/bot_goal/brig_prisoner/brig_care/G)
	. = ..()
	goal = G

/datum/bot_step/paced/brig_care_wait/start(datum/bot_brain/bot)
	var/mob/living/carbon/human/P = goal.target
	if(!istype(P) || QDELETED(P))
		return FALSE
	// Inside three minutes: three on the one step with nothing done and the stall check (handle_goal(), bot_goals.dm) fails it as gone
	// quiet. All seven waits in Bot Shift bugs1112base ended that way, the prisoner left cuffed by the door for the next officer to wait
	// on again, and the end below was never reached. Ending here runs finish() and on_success(): into a cell, as start_brig_escort()
	// means to when no doctor has got to them in the time.
	until = world.time + 150 SECONDS
	asked_at = world.time
	// What's still in its hands from the job before goes away, a weapon or cuffs staying (bot_keeps_in_hand()): it stood the whole wait with an
	// epinephrine medipen it never used in its hand (batches bm3_pairO/Q and janA, 2026-11-28: 1333 of 1685 samples), the goal chained on
	// to the last with no tidy-up between, and these waits were the Turing judge's least human windows of all (0.19, both hands full).
	for(var/obj/item/I in bot.owner.held_items)
		if(!bot_keeps_in_hand(I) && bot.put_away(I))
			bot.hand_beat()
	var/said_at = world.time
	bot_say(bot.owner, ":m [P.name] is [P.stat == CONSCIOUS ? "white as a sheet" : "down"] in cuffs in [get_area_name(P, TRUE)], just inside the front door. Can a doctor come? I'll let you in.")
	//bot_radio.dm: the prisoner's the patient, not the officer; asked for if the call gets out
	bot_radio_then(bot.owner, said_at, CALLBACK(GLOBAL_PROC, GLOBAL_PROC_REF(bot_ask_medical_for), WEAKREF(P), FREQ_MEDICAL))
	bot_tally("prisoners kept in the Brig for a doctor")
	return TRUE

/datum/bot_step/paced/brig_care_wait/do_click(datum/bot_brain/bot)
	var/mob/living/carbon/human/P = goal.target
	if(!istype(P) || QDELETED(P) || P.stat == DEAD || world.time > until)
		return FALSE
	if(!bot_prisoner_needs_medbay(P) && bot_bleed_rate(P) <= 0)
		bot_log(bot, "[P]'s been seen to")
		return FALSE
	// On a drip a doctor's brought them: kept here till it's in, not walked off to a cell with the needle torn out (iv_drip/process())
	if(bot_on_a_drip(P))
		until = max(until, world.time + 20 SECONDS)
		wait_for = 20
		return TRUE
	if(goal.patched < 8 && bot_bleed_rate(P) > 0 && bot.owner.Adjacent(P))
		bot.aim_at_worst_wound(P) //treat_patient.dm
		var/obj/item/I = bot.pick_treatment_item(P)
		if(I)
			goal.patched++
			bot_log(bot, "patching up [P] with [I] while we wait")
			bot.use_item_on(I, P)
			return TRUE
	// Nobody's answered, and nobody's near: not stood here for two minutes more. Into a cell, as the wait's end does, and patched up there.
	if(world.time > asked_at + BOT_CARE_NO_ANSWER && !bot_medical_coming_for(P))
		bot_log(bot, "no doctor's coming for [P] - into a cell, and patched up there")
		bot_say(bot.owner, ":m No answer from Medical. I'm putting [P.name] in a cell and patching them up there.")
		bot_tally("kept for a doctor, nobody came")
		return FALSE
	// A doctor at the door: let in. The spot is two steps in from the front door (brig_care_spot()), and only a door a step away was
	// looked at: doctors asked to be let in at Hippie's Labor Shuttle door three times over, two steps from the officer waiting for
	// one, and went (Bot Shift bugs1112base, run11 and run5). Over to it, letting go of them for the moment, and open it. Not a door the
	// doctor's own ID opens (the Courtroom's is public: they come in by themselves), not for a medic in cuffs, not for one on this side
	// of it, and not for a doctor bot going by on other business: the one at the door is the one who's come for them.
	for(var/obj/machinery/door/airlock/D in range(2, bot.owner))
		if(!D.density || D.operating || !D.allowed(bot.owner))
			continue
		var/turf/doorway = get_turf(D)
		var/my_side = bot_door_side(doorway, get_turf(bot.owner))
		for(var/mob/living/carbon/human/doc in range(1, D))
			if(doc == bot.owner || doc == P || doc.stat != CONSCIOUS || doc.restrained() || !bot_is_medic(doc) || D.allowed(doc))
				continue
			if(bot_door_side(doorway, get_turf(doc)) == my_side)
				continue //one on this side of it isn't waiting to come in
			// On the call for them, or back with what they need (a drip, give_blood)
			var/datum/bot_goal/coming = doc.bot_brain?.current_goal
			var/datum/bot_goal/answer_call/answering = coming
			if(doc.bot_brain && !(istype(answering) && answering.request?.caller_ref?.resolve() == P) && coming?.target != P)
				continue
			if(!bot.owner.Adjacent(D))
				var/turf/inside
				for(var/direction in GLOB.cardinals)
					var/turf/T = get_step(doorway, direction)
					if(isopenturf(T) && !is_blocked_turf(T, TRUE) && bot_door_side(doorway, T) == my_side)
						inside = T
						break
				if(!inside)
					continue
				if(bot.owner.pulling == P)
					bot.owner.stop_pulling()
				bot.pursue(inside, "follow")
				wait_for = 10
				return TRUE
			bot_log(bot, "letting [doc] in for [P]")
			bot.use_atom(D)
			wait_for = 20
			return TRUE
	// A doctor in here with them: out of their way. Nobody gets past somebody holding a prisoner, nor on to a held prisoner's tile
	// (living/MobBump()), and a doctor's walk ends on the prisoner's own tile: doctors who'd come into Hippie's Courtroom walked into the
	// officer or the prisoner and gave up stuck, eight of them over five waits in twelve shifts (bugs1112base). Still theirs while the
	// doctor works (the goal's claim on them keeps a sleeper run or a carry out of Security off them), and held again once they've gone.
	for(var/mob/living/carbon/human/medic in range(3, P))
		if(medic == bot.owner || medic == P || medic.stat != CONSCIOUS || medic.restrained() || !bot_is_medic(medic) || bot_department_of(get_area(medic)) != bot_department_of(get_area(P)))
			continue
		if(bot.owner.pulling == P)
			bot_log(bot, "letting go of [P] for [medic]")
			bot.owner.stop_pulling()
		if(!medic.Adjacent(P) && get_dist(medic, bot.owner) <= 1)
			bot.step_aside_for(medic) //bot_chatter.dm
		wait_for = 10
		return TRUE
	if(get_dist(bot.owner, P) > 1)
		bot.pursue(P, "follow", force = TRUE)
	else if(bot.owner.pulling != P && !P.pulledby && !P.buckled && bot.owner.Adjacent(P) && P.can_be_pulled(bot.owner, 0, bot.owner.move_force))
		bot_log(bot, "taking hold of [P] again") //no doctor about now: held, as before one came
		bot.owner.start_pulling(P)
	wait_for = 10 //looked at every second: a doctor who's walked into somebody gives up in about four
	return TRUE

/// A doctor beside them
/proc/bot_medic_at(mob/living/carbon/human/P)
	for(var/mob/living/carbon/human/doc in range(1, P))
		if(doc != P && doc.stat == CONSCIOUS && !doc.restrained() && bot_is_medic(doc))
			return TRUE
	return FALSE

/// Somebody down in a cell, seen: let out and taken to Medbay
/datum/bot_duty/prisoner_down
	name = "seeing to a prisoner who's collapsed"
	jobs = list("Security Officer", "Warden", "Head of Security")
	tier = BOT_DUTY_URGENT
	priority = 60
	interval_min = 50
	interval_max = 100

/datum/bot_duty/prisoner_down/try_start(datum/bot_brain/bot)
	if(bot.state != BOT_STATE_WANDER)
		return FALSE
	for(var/obj/machinery/door_timer/T in GLOB.bot_brig_sentences)
		if(QDELETED(T) || !T.timing || T.z != bot.owner.z)
			continue
		var/datum/weakref/ref = GLOB.bot_brig_sentences[T]
		var/mob/living/carbon/human/P = ref?.resolve()
		if(!P || P.stat == DEAD || (P.stat == CONSCIOUS && P.health > 0))
			continue
		if(!(P in view(7, bot.owner)) || bot.taken_by_another(P))
			continue
		if(bot_prisoner_dangerous(P)) //not out of Security: seen to here
			var/tried = LAZYACCESS(bot.brig_care_tried, P)
			if((!tried || world.time > tried + 5 MINUTES) && bot.start_brig_care(P, T))
				bot_say(bot.owner, ":s [P.name]'s collapsed in [T.name] - getting them out for a doctor.")
				return TRUE
			continue
		if(LAZYACCESS(bot.medevac_nobody_came, P) > world.time)
			continue
		if(bot.start_medevac(P, T))
			bot_say(bot.owner, ":s [P.name]'s collapsed in [T.name] - getting them to Medbay.")
			return TRUE
	return FALSE

// ---------------------------------------------------------------------------------------------
// Breath on the way
// ---------------------------------------------------------------------------------------------
// Shift batch bm_early run4: an officer walked a prisoner in crit (-34 to -65) from Customs to the Brig to Medbay over forty seconds and
// never stopped, and they suffocated on the way. A player stops, and breathes for them: three seconds a go of CPR gives back more than
// the two or three a second they lose. What stops an officer is the same for anybody pulling somebody in crit, doctors and the rest included.

/// How much suffocation a person in crit pulled along has to have before it stops to breathe for them, and the least that keeps it at it
#define BOT_BREATHE_FOR_AT 12
#define BOT_BREATHE_FOR_UNTIL 3

/datum/bot_brain
	/// When it next looks at whether to breathe for somebody it's pulling, and whether it's at it now
	var/next_breath_for_time = 0
	var/breathing_for = FALSE

/// Pulling somebody who's in crit and short of breath: it stops, takes off what's over their mouth if it has to, and gives them CPR, then
/// goes on. TRUE if it's stopped for them this tick (nothing else is done in it).
/datum/bot_brain/proc/try_breathe_for_the_dragged()
	var/mob/living/carbon/human/P = owner.pulling
	if(!istype(P) || world.time < next_breath_for_time || P.stat == DEAD || P.stat == CONSCIOUS || P.health > P.crit_threshold)
		breathing_for = FALSE
		return FALSE
	var/oxy = P.getOxyLoss()
	if(oxy < (breathing_for ? BOT_BREATHE_FOR_UNTIL : BOT_BREATHE_FOR_AT))
		breathing_for = FALSE
		return FALSE
	if(owner.incapacitated() || owner.is_mouth_covered() || !owner.Adjacent(P) || state == BOT_STATE_COMBAT || state == BOT_STATE_ARREST)
		return FALSE
	if(!turf_air_is_breathable(get_turf(P)) || HAS_TRAIT(P, TRAIT_NOBREATH))
		return FALSE //nothing to give them in air they can't breathe
	var/obj/item/clothing/cover = P.is_mouth_covered() ? mouth_cover_to_remove(P) : null //goals/treat_patient.dm
	if(P.is_mouth_covered() && !cover)
		return FALSE
	breathing_for = TRUE
	next_breath_for_time = world.time + (cover ? 8 SECONDS : 5 SECONDS)
	stand_still_until = max(stand_still_until, world.time + (cover ? 8 SECONDS : 4 SECONDS))
	INVOKE_ASYNC(src, PROC_REF(breathe_for), P, cover)
	return TRUE

/// One rescue breath into P through whatever covers their mouth (the mask held over it, or a gap), as CPR does: for a prisoner
/// not breathing on the way to Medbay.
/datum/bot_brain/proc/breathe_for(mob/living/carbon/human/P, obj/item/clothing/cover)
	if(QDELETED(owner) || QDELETED(P))
		return
	owner.face_atom(P)
	if(cover && !take_mouth_cover_off(P, cover)) //goals/treat_patient.dm
		return
	if(QDELETED(P) || owner.pulling != P || P.stat == DEAD)
		return
	bot_log(src, "stopped to give [P], who's at [round(P.health)] and [round(P.getOxyLoss())] short of breath, CPR on the way")
	bot_tally("breaths given on the way")
	telemetry_clicked(P)
	owner.do_cpr(P)

#undef BOT_BREATHE_FOR_AT
#undef BOT_BREATHE_FOR_UNTIL
#undef BOT_CARE_NO_ANSWER
