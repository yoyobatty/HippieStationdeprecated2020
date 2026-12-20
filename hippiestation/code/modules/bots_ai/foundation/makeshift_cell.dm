// Holding somebody for Security with no handcuffs (crew night, 2026-12-20).
//
// A crewmember who won a fight with somebody wanted stood over them and shoved them down every time they got up, for two minutes, and
// Security came to find them gone as often as not. What a player does with no cuffs is look round the room:
//  - fifteen lengths of cable make a pair of cable restraints (the coil's own menu). An engineer has the coil on it.
//  - a locker its own card locks. Grab them hard (a second click on grab intent: they can't walk off till they've wrestled free), pull them on to the open locker's tile, shut it, lock it.
//  - any other locker and a welder: stuffed in, and welded shut.
// Breaking out of a locked or welded locker takes two minutes of leaning on the door (closet/container_resist()), and everybody in the room
// can hear it. It stays by the locker, says over the radio which one it is, and opens it when an officer turns up.
//
// Anybody but a beginner thinks of it (BOT_CELL_SKILL). Not for somebody who needs a doctor.
//
// Entry point: make_do_without_cuffs(), from the hold_down step (bot_playstyles.dm).

#define BOT_CELL_SKILL 0.35
/// How far it'll drag them to a locker
#define BOT_CELL_REACH 6
/// The least health somebody's shut in a locker with
#define BOT_CELL_MIN_HEALTH 45
/// How long it waits by a locker it's shut somebody in: longer than the break-out takes
#define BOT_CELL_HOLD_TIME (3 MINUTES)
/// Fuel a weld on a locker wants
#define BOT_CELL_FUEL 5

/datum/bot_step/paced/hold_down
	max_clicks = 220
	/// The locker it's putting them in, and whether they're shut in it
	var/obj/structure/closet/cell
	var/cell_shut = FALSE
	/// It won't try a locker (again)
	var/no_cell = FALSE
	var/cell_tries = 0
	/// It's told the officer who came they can have them, and when it told them which locker
	var/handed_over = FALSE
	var/told_officer_at = 0

/// An officer's come for them. Beside them, they're held till the cuffs are on; otherwise down with them and out of the officer's way.
/// TRUE if it's done here.
/datum/bot_step/paced/hold_down/proc/hand_over_to_officer(datum/bot_brain/bot, mob/living/carbon/human/C)
	var/mob/living/carbon/human/officer = bot_officer_to_hand_to(C, bot.owner)
	if(!officer || bot.owner.pulling != C)
		return FALSE
	if(C.handcuffed)
		bot.owner.stop_pulling()
		return TRUE
	if(officer.Adjacent(C))
		return FALSE
	if(!handed_over)
		handed_over = TRUE
		bot_say(bot.owner, pick("All yours.", "Here, take them.", "Got them. They're all yours."))
		bot_tally("handed somebody they'd held over")
	bot.shove_back(C)
	bot.owner.stop_pulling()
	bot.step_back_from(C) //goals/security_tactics.dm
	return TRUE

/// An officer on their feet within two tiles of A, or null
/proc/bot_officer_to_hand_to(atom/A, mob/except)
	for(var/mob/living/carbon/human/officer in view(2, A))
		if(officer != except && officer != A && officer.stat == CONSCIOUS && bot_is_officer(officer) && !officer.handcuffed)
			return officer
	return null

/// No handcuffs. TRUE if it made something of the room this click.
/datum/bot_step/paced/hold_down/proc/make_do_without_cuffs(datum/bot_brain/bot, mob/living/carbon/human/C)
	if(!bot.skill_at_least(BOT_CELL_SKILL))
		return FALSE
	if(bot.carried_stack(/obj/item/stack/cable_coil, 15) && bot.is_subdued(C))
		if(bot.make_from_stack(/obj/item/stack/cable_coil, /obj/item/restraints/handcuffs/cable)) //goals/crafting.dm
			bot_log(bot, "no handcuffs - made a pair out of cable for [C]")
			bot_tally("made cable restraints to hold somebody")
			wait_for = 3
			return TRUE
	if(no_cell || C.health < BOT_CELL_MIN_HEALTH || bot_bleeding_out(C))
		return FALSE
	if(!cell)
		cell = bot.locker_for_holding(C)
		if(!cell)
			no_cell = TRUE
			return FALSE
		bot_log(bot, "no handcuffs - [cell] at [bot_coord(get_turf(cell))] will do to hold [C]")
	if(QDELETED(cell) || ++cell_tries > 30 || !bot.locker_would_hold(cell, C))
		give_up_on_cell(bot)
		return FALSE
	return drag_into_cell(bot, C)

/datum/bot_step/paced/hold_down/proc/give_up_on_cell(datum/bot_brain/bot)
	no_cell = TRUE
	cell = null
	bot.stop_pursuit()
	bot.owner.stop_pulling()

/// The next click of getting them in there. Always TRUE: it's done something, or it's waiting a beat.
/datum/bot_step/paced/hold_down/proc/drag_into_cell(datum/bot_brain/bot, mob/living/carbon/human/C)
	. = TRUE
	var/mob/living/carbon/human/H = bot.owner
	wait_for = 3
	if(!bot.is_subdued(C) && C.pulledby != H) //up again: back down first
		bot.stop_pursuit()
		bot.shove_back(C)
		wait_for = CLICK_CD_MELEE
		return
	if(!bot.has_a_grip_on(C))
		bot.stop_pursuit()
		bot.get_a_grip(C)
		return
	if(!H.Adjacent(cell) || (cell.loc == H.loc))
		if(bot.pursuing_kind != "follow" || bot.pursue_target != cell)
			bot.pursue(cell, "follow", force = TRUE)
		wait_for = 5
		return
	bot.stop_pursuit()
	if(!cell.opened)
		if(cell.locked)
			cell.togglelock(H)
			return
		bot.use_atom(cell)
		return
	if(cell.secure && !cell.broken && cell.allowed(H))
		// Its card locks it: a pull on to the open locker's tile, the door, and the lock, quicker than they can get up
		if(C.loc != cell.loc)
			H.Move_Pulled(cell.loc)
			wait_for = 2
			return
		H.stop_pulling()
		bot.use_atom(cell)
		if(C.loc == cell && !cell.locked)
			bot.hand_beat()
			cell.togglelock(H)
	else
		// Stuffed in, which knocks the wind out of them for long enough to weld it
		var/obj/item/weldingtool/W = bot.find_carried_tool(/obj/item/weldingtool)
		bot.equip_welding_eye_protection()
		if(W && !W.isOn())
			bot.toggle_in_hand(W) //lit beforehand: they've got their wind back in four seconds and the weld takes four
		cell.MouseDrop_T(C, H) //four seconds
		if(!QDELETED(C) && !QDELETED(W) && C.loc == cell && W.isOn())
			bot.use_item_on(W, cell)
		if(!QDELETED(W) && W.isOn() && (QDELETED(C) || C.loc == cell))
			bot.toggle_in_hand(W)
	if(QDELETED(C) || QDELETED(cell) || C.loc != cell || !(cell.locked || cell.welded))
		return
	cell_shut = TRUE
	ends_at = world.time + BOT_CELL_HOLD_TIME
	next_call = world.time + 10
	bot_log(bot, "[cell.welded ? "welded" : "locked"] [C] in [cell]")
	bot_tally("locked somebody in a locker for Security")
	bot_say(H, pick("In you go. Cool off.", "You can wait in there.", "Stay put. Security's coming.", "Best cell I've got."))

/// Stood by the locker with them in it. FALSE when it's done here.
/datum/bot_step/paced/hold_down/proc/guard_cell(datum/bot_brain/bot, mob/living/carbon/human/C)
	var/mob/living/carbon/human/H = bot.owner
	if(QDELETED(cell) || C.loc != cell)
		bot_log(bot, "[C] is out of [cell || "the locker"]")
		cell_shut = FALSE
		give_up_on_cell(bot)
		if(isturf(C.loc))
			bot.get_a_grip(C)
		return TRUE
	if(world.time > ends_at)
		bot_say(H, ";[C.name] is still in the [cell.name] in [get_area_name(cell, TRUE)]. I've got things to do.")
		return FALSE
	wait_for = 10
	if(!H.Adjacent(cell))
		if(bot.pursuing_kind != "follow" || bot.pursue_target != cell)
			bot.pursue(cell, "follow", force = TRUE)
		return TRUE
	bot.stop_pursuit()
	var/mob/living/carbon/human/officer = bot_officer_to_hand_to(cell, H)
	if(officer)
		if(!hand_over_cell(bot, C, officer))
			return TRUE
		cell_shut = FALSE
		give_up_on_cell(bot)
		return TRUE
	if(world.time >= next_call)
		next_call = world.time + 40 SECONDS
		H.face_atom(cell)
		bot_say(H, ";[C.name] is [cell.welded ? "welded" : "locked"] in a locker in [get_area_name(cell, TRUE)]. Security, come and get them!")
		bot_log(bot, "called Security to come and get [C]")
		bot_tally("held for Security")
	return TRUE

/// Opens the locker for an officer. TRUE once it's open.
/datum/bot_step/paced/hold_down/proc/hand_over_cell(datum/bot_brain/bot, mob/living/carbon/human/C, mob/living/carbon/human/officer)
	var/mob/living/carbon/human/H = bot.owner
	if(!told_officer_at)
		told_officer_at = world.time
		bot_say(H, pick("They're in here. Ready?", "In the locker, [officer.first_name()]. Say when.", "Got them in here for you. Ready?"))
		officer.bot_brain?.told_of_locker(C, cell)
	wait_for = 4
	if(!(officer.Adjacent(cell) && officer.get_active_held_item()) && world.time < told_officer_at + 6 SECONDS)
		return FALSE //not till they're stood at it with something in their hand
	if(cell.welded)
		var/obj/item/weldingtool/W = bot.find_carried_tool(/obj/item/weldingtool)
		if(!W)
			return FALSE
		if(!W.isOn())
			bot.toggle_in_hand(W)
		if(W.isOn())
			bot.use_item_on(W, cell)
			bot.toggle_in_hand(W)
		return FALSE
	if(cell.locked)
		cell.togglelock(H)
		return FALSE
	bot.use_atom(cell)
	if(!cell.opened)
		return FALSE
	officer.bot_brain?.locker_opened_on(C)
	if(C.loc == cell.loc)
		bot.hand_beat()
		bot.get_a_grip(C)
		wait_for = 3
	bot_log(bot, "opened [cell] for [officer] to take [C]")
	bot_tally("handed somebody in a locker over")
	return TRUE

/// Holding L hard: an aggressive grab or better
/datum/bot_brain/proc/has_a_grip_on(mob/living/L)
	return owner.pulling == L && owner.grab_state >= GRAB_AGGRESSIVE

/// Somebody at its elbow says who it's after is in that locker: it's here to arrest them, and stands at it till it's opened.
/datum/bot_brain/proc/told_of_locker(mob/living/carbon/human/C, obj/structure/closet/L)
	if(!is_security_job() || !begin_arrest(C))
		return
	arrest_last_seen = world.time
	arrest_last_seen_turf = get_turf(L)
	waiting_on_locker = world.time + 8 SECONDS

/datum/bot_brain
	/// Until when somebody's about to open a locker with its suspect in: it stands there ready and leaves the door to them
	var/waiting_on_locker = 0

/// The door's open and there they are
/datum/bot_brain/proc/locker_opened_on(mob/living/carbon/human/C)
	waiting_on_locker = 0
	if(state == BOT_STATE_ARREST && arrest_suspect == C)
		addtimer(CALLBACK(src, PROC_REF(get_them_out), C), reaction_delay())

/datum/bot_brain/proc/get_them_out(mob/living/carbon/human/C)
	if(QDELETED(C) || QDELETED(owner) || owner.incapacitated() || state != BOT_STATE_ARREST || arrest_suspect != C || arrest_busy || C.handcuffed || !isturf(C.loc))
		return
	if(arrest_severity < BOT_CRIME_MAJOR && !arrest_resisted)
		return //cuffs first, for something small
	if(owner.Adjacent(C) && !is_subdued(C))
		melee_subdue(C)

/// The baton out and on before the door's opened. TRUE once it is, or there isn't one to get out.
/datum/bot_brain/proc/baton_ready()
	var/obj/item/melee/baton/B = find_usable_baton()
	if(!B || (arrest_severity < BOT_CRIME_MAJOR && !arrest_resisted))
		return TRUE
	if(owner.get_active_held_item() != B && !ready_in_hand(B))
		return TRUE
	if(!B.status)
		toggle_in_hand(B)
		return FALSE
	return TRUE

/// A good hold on L: a pull, and a beat later another click on grab intent. Sleeps for the beat. TRUE once it has one.
/datum/bot_brain/proc/get_a_grip(mob/living/L)
	if(has_a_grip_on(L))
		return TRUE
	if(!owner.Adjacent(L) || owner.incapacitated() || owner.next_move > world.time)
		return FALSE
	owner.face_atom(L)
	if(owner.pulling != L)
		owner.start_pulling(L)
		hand_beat()
		if(QDELETED(L) || owner.pulling != L || owner.incapacitated())
			return FALSE
	free_hand_for(null) //bot_items.dm
	var/old_intent = owner.a_intent
	owner.a_intent = INTENT_GRAB
	telemetry_clicked(L)
	owner.UnarmedAttack(L, TRUE)
	owner.a_intent = old_intent
	if(!has_a_grip_on(L))
		return FALSE
	bot_log(src, "got a good hold of [L]")
	bot_tally("grabbed somebody hard")
	return TRUE

/// The nearest locker it could shut C in and keep shut, or null
/datum/bot_brain/proc/locker_for_holding(mob/living/carbon/human/C)
	for(var/obj/structure/closet/L in view(BOT_CELL_REACH, owner))
		if((. && get_dist(L, C) >= get_dist(., C)) || !locker_would_hold(L, C))
			continue
		. = L

/datum/bot_brain/proc/locker_would_hold(obj/structure/closet/L, mob/living/carbon/human/C)
	if(L.horizontal || L.dense_when_open || L.welded || !isturf(L.loc) || istype(L, /obj/structure/closet/body_bag) || istype(L, /obj/structure/closet/cardboard))
		return FALSE
	if(L.locked && !L.allowed(owner))
		return FALSE
	for(var/mob/living/M in L)
		return FALSE
	if(L.secure && !L.broken && L.allowed(owner))
		return TRUE
	var/obj/item/weldingtool/W = L.can_weld_shut && find_carried_tool(/obj/item/weldingtool)
	return W && W.get_fuel() >= BOT_CELL_FUEL
