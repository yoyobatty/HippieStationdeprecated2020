// Order in the cells, and the wall flashers (the user, watching a round, 2026-11-30: "bots in cells being rowdy or damaging the cell
// should be stunned and recuffed + buckled to the bed, the bots should also be using the wall mounted flashers").
//
//  - Somebody serving time who goes for the cell (its window or its door) or for somebody in it is down as rowdy, for a minute.
//  - An officer, the Warden or the HoS who's free goes to that cell: the cell timer's Flash first (door_timer ui_act "flash", the cell's
//    own wall flasher), then in, the baton if they're still up, cuffs back on, and onto the cell's bed and buckled to it.
//  - In any fight, an officer within reach of a wall flasher's button with the one it's after inside the flasher's range presses it.
//
// Entry points: bot_note_rowdy() (the witness hook, security_patrol.dm), the cell_order duty and goal, and try_wall_flasher() (in
//   a fight).

/// Prisoner (weakref) -> when they last went for the cell or somebody in it
GLOBAL_LIST_EMPTY(bot_rowdy_prisoners)

/// The running cell timer whose cell A is in, if any (the brain's active_cell_of(), for procs with no brain to hand).
/proc/bot_running_cell_of(atom/A)
	var/turf/here = get_turf(A)
	if(!here)
		return null
	for(var/obj/machinery/door_timer/T as anything in bot_instances_of(/obj/machinery/door_timer))
		if(T.timing && T.z == here.z && (here in bot_get_cell_interior(T)))
			return T
	return null

/// From bot_security_witness_combat() (every log_combat()): somebody in a running cell hitting something or somebody.
/proc/bot_note_rowdy(atom/user, atom/target, what_done)
	if(!ishuman(user) || !length(GLOB.bot_security_brains))
		return
	if(isobj(target) ? what_done != "attacked" : !bot_is_violent_verb(what_done))
		return
	var/mob/living/carbon/human/H = user
	var/obj/machinery/door_timer/T = bot_running_cell_of(H)
	if(!T || !bot_cell_inmate(T, H))
		return
	GLOB.bot_rowdy_prisoners[WEAKREF(H)] = world.time

/// Whether H is in this cell as somebody serving in it: Security and the heads are only if the brig has them down as its prisoner. An
/// officer in the cell subduing the prisoner was noted as rowdy itself, and a colleague cuffed it (Bot Shift batch w3a, 2026-11-30).
/proc/bot_cell_inmate(obj/machinery/door_timer/T, mob/living/carbon/human/H)
	var/role = H.mind?.assigned_role
	if((role in GLOB.security_positions) || (role in GLOB.command_positions))
		return bot_cell_prisoner(T, H)
	return TRUE

/// A rowdy prisoner (noted in the last minute), still in their cell and not already cuffed and buckled. list(prisoner, timer) or null.
/datum/bot_brain/proc/rowdy_prisoner()
	for(var/datum/weakref/ref as anything in GLOB.bot_rowdy_prisoners)
		var/mob/living/carbon/human/P = ref.resolve()
		if(!P || P.stat == DEAD || world.time > GLOB.bot_rowdy_prisoners[ref] + 1 MINUTES)
			GLOB.bot_rowdy_prisoners -= ref
			continue
		if(P == owner || P.z != owner.z || (P.handcuffed && P.buckled))
			continue
		var/obj/machinery/door_timer/T = bot_running_cell_of(P)
		if(!T || !bot_cell_inmate(T, P) || get_dist(owner, T) > 40 || taken_by_another(P))
			continue
		return list(P, T)
	return null

/datum/bot_duty/cell_order
	name = "settling a prisoner"
	jobs = list("Security Officer", "Warden", "Head of Security")
	tier = BOT_DUTY_URGENT
	priority = 55
	interval_min = 20
	interval_max = 40

/// The duty "settling a prisoner" (bot_duties.dm): asked while the bot is idle, every 2 s to 4 s. Starts the goal when there is
/// something to do and returns TRUE if it did.
/datum/bot_duty/cell_order/try_start(datum/bot_brain/bot)
	if(bot.state != BOT_STATE_WANDER || bot.is_bot_traitor() || bot.owner.incapacitated() || bot.my_cell_timer())
		return FALSE
	var/list/found = bot.rowdy_prisoner()
	if(!found)
		return FALSE
	if(!bot.find_restraints())
		return FALSE
	return bot.assign_goal(new /datum/bot_goal/cell_order(found[1], found[2]))

/datum/bot_goal/cell_order
	lawful = TRUE
	exclusive = TRUE //one officer to a prisoner: three settled the same one at once (batch w3a)
	doing = "seeing to a prisoner"
	var/mob/living/carbon/human/prisoner
	var/obj/machinery/door_timer/timer
	var/flashed = FALSE

/datum/bot_goal/cell_order/New(mob/living/carbon/human/P, obj/machinery/door_timer/T)
	. = ..()
	prisoner = P
	timer = T
	target = P

/// The ways of going about "seeing to a prisoner", tried in order (bot_goals.dm); built from: staged.
/datum/bot_goal/cell_order/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/// Runs when "seeing to a prisoner" is given up on, to clean up after it.
/datum/bot_goal/cell_order/on_give_up(datum/bot_brain/bot)
	bot.owner.stop_pulling()

/// The work of "seeing to a prisoner", a stage (step.stage) a call - start, in, cuff, bed: returns step.again() to come back in a
/// moment, GOAL_STEP_SUCCESS or GOAL_STEP_FAIL.
/datum/bot_goal/cell_order/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	if(QDELETED(prisoner) || prisoner.stat == DEAD || QDELETED(timer))
		return GOAL_STEP_FAIL
	switch(step.stage)
		if("start")
			// The cell's flasher from its timer, before going in
			if(!flashed && (locate(/obj/machinery/flasher) in timer.targets))
				if(!H.Adjacent(timer))
					return step.go_to(bot, timer)
				bot.human_pause(timer)
				bot.press(timer, "flash")
				flashed = TRUE
				bot_log(bot, "CELLS: flashed [prisoner] in [timer]")
				bot_tally("cell flashes")
			step.tries = 0
			step.stage = "in"
			return step.again(bot, 5)
		if("in")
			if(!H.Adjacent(prisoner))
				if(++step.tries > 8)
					return GOAL_STEP_FAIL
				bot.pursue(prisoner, "follow", force = TRUE)
				return step.again(bot, 1 SECONDS)
			bot.stop_pursuit()
			if(!bot.is_subdued(prisoner))
				if(++step.actions > 40)
					return GOAL_STEP_FAIL
				bot.melee_subdue(prisoner) //the baton, on help intent
				return step.again(bot, CLICK_CD_MELEE)
			step.stage = "cuff"
			return step.again(bot, 2)
		if("cuff")
			if(!prisoner.handcuffed)
				var/obj/item/restraints/handcuffs/cuffs = bot.find_restraints()
				if(!cuffs || !bot.ready_in_hand(cuffs) || !H.Adjacent(prisoner))
					return GOAL_STEP_FAIL
				H.a_intent = INTENT_HELP
				INVOKE_ASYNC(cuffs, TYPE_PROC_REF(/obj/item, attack), prisoner, H) //handcuffs attack(): a few seconds' work
				if(++step.tries > 3)
					return GOAL_STEP_FAIL
				return step.again(bot, 4 SECONDS)
			step.tries = 0
			step.stage = "bed"
			return step.again(bot, 2)
		if("bed")
			var/obj/structure/bed/bed
			for(var/turf/T in bot_get_cell_interior(timer))
				bed = locate() in T
				if(bed)
					break
			if(!bed || prisoner.buckled)
				return finish(bot)
			if(get_turf(prisoner) != get_turf(bed))
				// Onto the bed's tile: pulled, and moved there as a player drags the one they're pulling (Move_Pulled())
				if(++step.tries > 10)
					return finish(bot)
				if(H.pulling != prisoner)
					if(!H.Adjacent(prisoner))
						bot.pursue(prisoner, "follow", force = TRUE)
						return step.again(bot, 5)
					H.start_pulling(prisoner)
				if(!H.Adjacent(bed))
					bot.pursue(bed, "follow", force = TRUE)
					return step.again(bot, 5)
				bot.stop_pursuit()
				H.Move_Pulled(get_turf(bed))
				return step.again(bot, 5)
			H.stop_pulling()
			bed.MouseDrop_T(prisoner, H) //buckled to it
			return finish(bot)
	return GOAL_STEP_FAIL

/// The end of settling a prisoner: the officer lets go, the rowdy mark is cleared and the result is logged (cuffed and buckled,
/// or not). SUCCESS only if they're cuffed.
/datum/bot_goal/cell_order/proc/finish(datum/bot_brain/bot)
	bot.owner.stop_pulling()
	GLOB.bot_rowdy_prisoners -= WEAKREF(prisoner)
	bot_log(bot, "CELLS: [prisoner] settled: [prisoner.handcuffed ? "cuffed" : "not cuffed"], [prisoner.buckled ? "buckled to [prisoner.buckled]" : "not buckled"]")
	bot_tally("prisoners settled")
	if(prob(50))
		bot_say(bot.owner, pick("Settle down.", "Stay put.", "Keep it up and it's more time."))
	return prisoner.handcuffed ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

// ---------------------------------------------------------------------------------------------
// Wall flashers in a fight
// ---------------------------------------------------------------------------------------------

/// A wall flasher with the one it's after in its range and its button within reach of this officer: pressed. TRUE if it did.
/datum/bot_brain/proc/try_wall_flasher(mob/living/target)
	if(world.time < next_wall_flash || !is_security_job() || !isliving(target))
		return FALSE
	next_wall_flash = world.time + 2 SECONDS //a look round for a button now and then, not every swing
	for(var/obj/machinery/button/flasher/B in range(1, owner))
		var/obj/item/assembly/control/flasher/C = B.device
		if(!istype(C))
			continue
		for(var/obj/machinery/flasher/F in GLOB.machines)
			if(F.id != C.id || F.z != owner.z || get_dist(F, target) > F.range || get_dist(F, owner) <= F.range && !owner.get_eye_protection())
				continue
			next_wall_flash = world.time + 10 SECONDS //the flasher's own recharge is about that
			human_pause(B)
			use_atom(B) //the button: every flasher on its id goes off
			bot_log(src, "CELLS: pressed [B] for [target]")
			bot_tally("wall flasher presses")
			return TRUE
	return FALSE

/datum/bot_brain
	var/next_wall_flash = 0
