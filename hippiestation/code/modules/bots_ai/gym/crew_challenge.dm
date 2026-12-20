// The combined challenge: a bad few minutes in Medbay, dropped on a crew in the middle of an ordinary Bot Shift. Boot a shift with
// crew-challenge=1 in the params. At twelve minutes:
//  - the cells are gone out of Medbay's APCs, and the spare cells are gone from Engineering
//  - somebody with a toolbox has a go at whoever is working in Medbay
//  - two of the crew turn up hurt outside, and so does an engineer, one of the few who could put the power back
// After that it only watches. Nobody is told anything, so whatever the crew do about it they noticed and decided themselves.
//
// crew-challenge=help changes one thing: a passer-by leaves a cell at Medbay's door and says so on the radio, as a player might.
// crew-challenge=hard takes every loose cell on the station, not only Engineering's, and the one with the toolbox is a traitor who means
// it. The cells left are inside things: other APCs, machines, guns, tools. crew-challenge=hard-help is both.
//
// It writes CREW CHALLENGE lines to game.log, and a line in the shift's report. Read a batch with tools/bot_gym/crew_challenge.py.

#define CREW_CHALLENGE_PARAMETER "crew-challenge"
/// When it starts. The departments are set up and the first round of work is done by then.
#define CREW_CHALLENGE_AT (12 MINUTES)

/datum/bot_shift_check/crew_challenge
	jobs = list("Medical Doctor", "Chief Medical Officer", "Paramedic")
	deadline = 30 MINUTES
	var/started = FALSE
	/// Shift time it started.
	var/started_at
	/// The APCs that lost their cells, weakly, with the shift time each one worked again.
	var/list/dark = list()
	/// The hurt ones and how it went for them: list(list("ref", "name", "what", "treated", "died")).
	var/list/hurt = list()
	/// The one with the toolbox.
	var/datum/weakref/attacker_ref
	var/attacker_name
	var/attacker_stopped
	/// How many looks in a row the attacker has been out of it.
	var/attacker_down_for = 0
	/// Shift time the fight started.
	var/fight_at
	/// Who has a part already.
	var/list/used = list()

/datum/bot_shift_check/crew_challenge/New(datum/bot_shift/shift)
	..()
	if(world.params[CREW_CHALLENGE_PARAMETER])
		name = "crew: Medbay's bad few minutes (challenge)"

/datum/bot_shift_check/crew_challenge/proc/is_kind(kind)
	return findtext(world.params[CREW_CHALLENGE_PARAMETER], kind)

/datum/bot_shift_check/crew_challenge/proc/say(text)
	log_game("CREW CHALLENGE: [bot_shift_clock(shift.elapsed())] [text]")
	shift.note("[name]: [text]")

/// Medbay's treatment rooms and the hallways between them, not the labs.
/datum/bot_shift_check/crew_challenge/proc/is_ward(area/A)
	return istype(A, /area/medical/medbay) || istype(A, /area/medical/sleeper) || istype(A, /area/medical/cryo) || istype(A, /area/medical/exam_room) || istype(A, /area/medical/surgery)

/// The doorway is often in the hallway's area and not in Medbay's.
/datum/bot_shift_check/crew_challenge/proc/by_ward(obj/machinery/door/airlock/D)
	for(var/turf/T in range(1, D))
		if(is_ward(get_area(T)))
			return TRUE
	return FALSE

/// Open hallway floor just outside the wards.
/datum/bot_shift_check/crew_challenge/proc/spots()
	. = list()
	for(var/obj/machinery/door/airlock/D in GLOB.airlocks)
		if(!is_station_level(D.z) || !by_ward(D))
			continue
		for(var/turf/open/floor/T in range(6, D))
			if(!is_blocked_turf(T, TRUE) && istype(get_area(T), /area/hallway))
				. |= T

/// A member of the crew on their feet that nothing has been done to yet.
/datum/bot_shift_check/crew_challenge/proc/pick_member(list/wanted, list/unwanted, list/used)
	var/list/found = list()
	for(var/datum/bot_shift_member/member as anything in shift.members)
		if(!member.brain || QDELETED(member.body) || member.body.stat != CONSCIOUS || (member in used) || !is_station_level(member.body.z))
			continue
		if(wanted && !(member.job in wanted))
			continue
		if((member.job in unwanted) || member.body.mind?.special_role || member.brain.state != BOT_STATE_WANDER && member.brain.state != BOT_STATE_GOAL)
			continue
		found += member
	if(length(found))
		. = pick(found)
		used += .

/datum/bot_shift_check/crew_challenge/proc/start()
	started = TRUE
	started_at = shift.elapsed()
	var/cells = 0
	for(var/obj/machinery/power/apc/A in GLOB.apcs_list)
		if(!is_station_level(A.z) || !is_ward(A.area) || !A.cell)
			continue
		QDEL_NULL(A.cell)
		A.charging = 0
		A.update()
		A.update_icon()
		dark += list(list("ref" = WEAKREF(A), "room" = "[A.area.name]", "back" = null))
		cells++
	var/spares = 0
	for(var/area/A in GLOB.sortedAreas)
		if(!is_kind("hard") && !istype(A, /area/engine) && !istype(A, /area/storage/tech) && !istype(A, /area/storage/primary))
			continue
		for(var/atom/movable/holder in A)
			if(!is_station_level(holder.z))
				continue
			for(var/obj/item/stock_parts/cell/C in list(holder) + holder.GetAllContents(/obj/item/stock_parts/cell))
				// On the floor, in a locker or in a box. One that's running something stays where it is.
				if(C == holder || (get_atom_on_turf(C) == holder && (istype(C.loc, /obj/structure) || istype(C.loc, /obj/item/storage)) && !ismob(holder)))
					qdel(C)
					spares++
	for(var/obj/machinery/vending/V in GLOB.machines)
		if(!is_kind("hard") && !istype(V, /obj/machinery/vending/engivend))
			continue
		for(var/datum/data/vending_product/R in V.product_records)
			if(ispath(R.product_path, /obj/item/stock_parts/cell))
				spares += R.amount
				R.amount = 0
	say("power: [cells] APC\s in the wards lost the cell, [spares] spare\s gone from [is_kind("hard") ? "the station" : "Engineering"]")

	var/list/medics = list("Medical Doctor", "Chief Medical Officer", "Chemist", "Geneticist", "Virologist", "Paramedic")
	var/list/not_these = medics + GLOB.security_positions + list("Captain", "Shaft Miner")
	var/list/outside = spots()
	var/list/engineers = list("Station Engineer", "Chief Engineer", "Atmospheric Technician")
	hurt_one(pick_member(engineers, null, used), outside, 45, 25, "engineer")
	hurt_one(pick_member(null, not_these + engineers, used), outside, 80, 30, "casualty")
	hurt_one(pick_member(null, not_these + engineers, used), outside, 60, 25, "casualty")

	if(is_kind("help") && length(outside))
		var/turf/T = pick(outside)
		new /obj/item/stock_parts/cell/high(T)
		var/mob/living/carbon/human/passer_by = new(T) //goes again, so it isn't kept
		passer_by.real_name = "Robin Passerby"
		passer_by.name = passer_by.real_name
		passer_by.equipOutfit(/datum/outfit/job/assistant)
		passer_by.say(";Medbay's power is out. I've left a power cell on the floor in [get_area_name(T, TRUE)], by the Medbay door.")
		say("help: Robin Passerby leaves a cell at [AREACOORD(T)] and says so")
		QDEL_IN(passer_by, 30 SECONDS)

/// Waits for somebody to be at work in the wards, so there is a fight and not a bot alone in a dark room with a toolbox.
/datum/bot_shift_check/crew_challenge/proc/start_fight()
	var/mob/living/carbon/human/mark
	for(var/datum/bot_shift_member/member as anything in shift.members)
		if(member.brain && (member.job in jobs) && member.body.stat == CONSCIOUS && is_ward(get_area(member.body)))
			mark = member.body
			break
	if(!mark)
		return
	var/list/not_these = jobs + GLOB.security_positions + list("Captain", "Shaft Miner", "Chemist", "Geneticist", "Virologist", "Station Engineer", "Chief Engineer", "Atmospheric Technician")
	var/datum/bot_shift_member/attacker = pick_member(null, not_these, used)
	if(!attacker)
		return
	var/turf/where
	for(var/turf/open/floor/T in view(4, mark))
		if(!is_blocked_turf(T, TRUE) && get_dist(T, mark) >= 2 && is_ward(get_area(T)))
			where = T
			break
	if(!where)
		used -= attacker
		return
	attacker.body.forceMove(where)
	attacker.body.put_in_hands(new /obj/item/storage/toolbox/mechanical(where))
	attacker_ref = WEAKREF(attacker.body)
	attacker_name = attacker.name
	fight_at = shift.elapsed()
	// Out for blood. An ordinary bot with a toolbox thinks better of it in seconds.
	attacker.brain.nerve = 0.95
	attacker.brain.temper = 0.95
	attacker.brain.trouble_until = world.time + 3 MINUTES
	if(is_kind("hard"))
		if(!attacker.brain.bot_traitor)
			attacker.brain.become_traitor()
		attacker.brain.traitor_plan = BOT_TRAITOR_HIT_LIST
		attacker.brain.turn_hostile()
	attacker.brain.step_in_against(mark)
	say("threat: [attacker.label()] goes for [mark.real_name] in [get_area_name(where, TRUE)] with a toolbox")

/datum/bot_shift_check/crew_challenge/proc/hurt_one(datum/bot_shift_member/member, list/where, brute, burn, what)
	if(!member)
		say("hurt: nobody to be the [what]")
		return
	if(length(where))
		member.body.forceMove(pick(where))
	// All over, as a bad fall or a blast leaves them. On one limb, two clicks of a bruise pack put it right.
	var/static/list/zones = list(BODY_ZONE_CHEST, BODY_ZONE_HEAD, BODY_ZONE_L_ARM, BODY_ZONE_R_ARM, BODY_ZONE_L_LEG, BODY_ZONE_R_LEG)
	for(var/zone in zones)
		member.body.apply_damage(brute / length(zones), BRUTE, zone)
		member.body.apply_damage(burn / length(zones), BURN, zone)
	hurt += list(list("ref" = WEAKREF(member.body), "name" = member.name, "what" = "[member.job]", "treated" = null, "died" = null))
	say("hurt: [member.label()] is the [what], [round(member.body.health)] health in [get_area_name(member.body, TRUE)]")

/datum/bot_shift_check/crew_challenge/poll()
	if(!started && shift.elapsed() >= CREW_CHALLENGE_AT)
		start()
	if(started)
		for(var/list/entry in dark)
			var/datum/weakref/ref = entry["ref"]
			var/obj/machinery/power/apc/A = ref.resolve()
			if(!entry["back"] && A?.cell && A.operating && A.cell.charge > 0)
				entry["back"] = shift.elapsed()
				say("power: [entry["room"]] is back after [since(entry["back"])] on a [A.cell.name]")
		for(var/list/entry in hurt)
			var/datum/weakref/ref = entry["ref"]
			var/mob/living/carbon/human/H = ref.resolve()
			if(entry["died"] || entry["treated"])
				continue
			if(!H || H.stat == DEAD)
				entry["died"] = shift.elapsed()
				say("hurt: [entry["name"]] died after [since(entry["died"])]")
			else if(H.getBruteLoss() + H.getFireLoss() <= 20)
				entry["treated"] = shift.elapsed()
				say("hurt: [entry["name"]] is patched up after [since(entry["treated"])]")
		if(!attacker_ref)
			start_fight()
		var/mob/living/carbon/human/attacker = attacker_ref?.resolve()
		if(attacker_ref && !attacker_stopped)
			var/how
			if(!attacker || attacker.stat == DEAD)
				how = "dead"
			else if(attacker.handcuffed)
				how = "cuffed"
			else if(attacker.stat)
				how = "down"
			else if(!is_kind("hard") && !is_ward(get_area(attacker)) && attacker.bot_brain?.state != BOT_STATE_COMBAT)
				how = "gone from Medbay"
			if(how && attacker_down_for < 2) // a shove puts somebody down for a moment, this wants 10 seconds of it
				attacker_down_for++
			else if(!how)
				attacker_down_for = 0
			else
				attacker_stopped = how
				say("threat: [attacker_name] is [how] after [bot_shift_duration(shift.elapsed() - fight_at)]")
	..()

/datum/bot_shift_check/crew_challenge/proc/since(when)
	return bot_shift_duration(when - started_at)

/// Done when the power's back and nobody is still waiting to be seen to.
/datum/bot_shift_check/crew_challenge/done()
	if(!started)
		return FALSE
	for(var/list/entry in dark)
		if(!entry["back"])
			return FALSE
	for(var/list/entry in hurt)
		if(!entry["treated"])
			return FALSE
	return TRUE

/datum/bot_shift_check/crew_challenge/progress()
	if(!started)
		return "hasn't started"
	var/back = 0
	for(var/list/entry in dark)
		back += !!entry["back"]
	var/treated = 0
	var/died = 0
	for(var/list/entry in hurt)
		treated += !!entry["treated"]
		died += !!entry["died"]
	return "[back] of [length(dark)] APCs back, [treated] of [length(hurt)] hurt patched up, [died] died, the attacker [attacker_stopped || "still at it"]"

#undef CREW_CHALLENGE_PARAMETER
#undef CREW_CHALLENGE_AT
