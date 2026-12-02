// The Warden's armory round (jobs scope wave 2 task 22). A Warden spent most of a shift between jobs, and the armory was never looked
// at: a traitor could walk off with the riot shotguns and nobody knew till they were wanted. What a Warden does on a quiet shift:
//
//  - walks the armory and counts what's on the racks: the first count of the shift is the one to check against
//  - anything short since then is called in to Security ("Armory's two energy guns short")
//  - an energy gun on the rack that's run down goes in a recharger, and back on its rack once it's full
//
// Only what's in sight on the racks and tables: the lockers stay shut.
//
// Also here: the armory as a place to stroll to. The Warden's routine keeps its shutters shut (panel_opinion(), bot_departments.dm), so
// with them down, and neither red alert nor an order having the armory open for Security, no stroll picks a tile in it
// (bot_in_locked_armory()): a way in is a purpose, like the round above.
//
// Entry points: the armory_round duty, and bot_in_locked_armory() (the stroll guard, is_wanderable_turf() in bot_brain.dm).

/// Armory area (or the gym's) -> list(gun type -> count) of the shift's first count
GLOBAL_LIST_EMPTY(bot_armory_counts)

/// The guns in sight in an area, by type.
/proc/bot_armory_tally(area/A)
	. = list()
	for(var/turf/T in A)
		for(var/obj/item/gun/G in T)
			.[G.type] = (.[G.type] || 0) + 1

/// The station's armory, or the gym arena it's tested in.
/datum/bot_brain/proc/my_armory()
	if(gym_run)
		return get_area(owner)
	for(var/area/ai_monitored/security/armory/A in GLOB.sortedAreas)
		if(A.z == my_z())
			return A
	return null

/// An energy gun lying in the armory that wants charging.
/proc/bot_armory_low_gun(area/A)
	for(var/turf/T in A)
		for(var/obj/item/gun/energy/G in T)
			if(G.can_charge && G.cell && G.cell.charge < G.cell.maxcharge * 0.6)
				return G
	return null

/// A gym arena that stands for the armory (the real one's an /area/ai_monitored/security/armory, which an arena can't be)
/area/var/bot_armory_stand_in = FALSE

/proc/bot_is_armory_area(area/A)
	return istype(A, /area/ai_monitored/security/armory) || A?.bot_armory_stand_in

/// Whether T is in the armory while it's locked down: the Warden's routine shuts its shutters (bot_departments.dm panel_opinion()),
/// so a stroll into it is a trip to open them again, and a Warden and an officer did that every 90 s of their first ten minutes,
/// shut, open, shut, open (bm5_ev1 runs 3, 5, 7, 9, 11: "work_panel on Door Shutters" 5-6 times in 9 minutes). Open for red alert or
/// an order, or with its shutters up, it's an ordinary room again. The armory round (below) opens them for a reason of its own.
/proc/bot_in_locked_armory(turf/T)
	var/area/A = get_area(T)
	if(!bot_is_armory_area(A) || bot_armory_authorised() || bot_armory_open_for_security())
		return FALSE
	for(var/obj/machinery/door/poddoor/D as anything in bot_instances_of(/obj/machinery/door/poddoor))
		if(!QDELETED(D) && D.density && get_area(D) == A)
			return TRUE
	return FALSE

/datum/bot_duty/armory_round
	name = "checking the armory"
	jobs = list("Warden")
	tier = BOT_DUTY_WORK
	priority = 15
	interval_min = 2400
	interval_max = 4800

/// The duty "checking the armory" (bot_duties.dm): asked while the bot is idle, every 4 min to 8 min. Starts the goal when there
/// is something to do and returns TRUE if it did.
/datum/bot_duty/armory_round/try_start(datum/bot_brain/bot)
	if(bot.state != BOT_STATE_WANDER || bot.dangerous_suspect_in_sight())
		return FALSE
	var/area/A = bot.my_armory()
	if(!A)
		return FALSE
	var/turf/inside
	for(var/turf/open/T in A)
		if(!T.density && !(locate(/obj/structure/rack) in T) && !(locate(/obj/structure/table) in T) && bot.can_walk_lawfully_to(T))
			inside = T
			break
	if(!inside)
		return FALSE
	return bot.assign_goal(new /datum/bot_goal/armory_round(A, inside))

/datum/bot_goal/armory_round
	lawful = TRUE
	doing = "checking the armory"
	holds_for_calls = TRUE
	var/area/armory
	var/turf/inside
	var/obj/item/gun/energy/charging
	var/turf/charging_from

/datum/bot_goal/armory_round/New(area/A, turf/T)
	. = ..()
	armory = A
	inside = T
	target = T

/// The ways of going about "checking the armory", tried in order (bot_goals.dm); built from: staged.
/datum/bot_goal/armory_round/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/// Runs when "checking the armory" is given up on, to clean up after it.
/datum/bot_goal/armory_round/on_give_up(datum/bot_brain/bot)
	if(!QDELETED(charging) && charging.loc == bot.owner)
		bot.set_down(charging) //picked up again by go_back_for_set_down(), not carried off for good

/// The work of "checking the armory", a stage (step.stage) a call - start, count, take, charge, back: returns step.again() to
/// come back in a moment, GOAL_STEP_SUCCESS or GOAL_STEP_FAIL.
/datum/bot_goal/armory_round/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	switch(step.stage)
		if("start")
			if(get_area(H) != armory)
				return step.go_to(bot, inside)
			step.tries = 0
			step.stage = "count"
			bot.human_pause(inside)
			return step.again(bot, 2 SECONDS)
		if("count")
			var/list/now = bot_armory_tally(armory)
			var/key = REF(armory)
			var/list/first = GLOB.bot_armory_counts[key]
			if(!first)
				GLOB.bot_armory_counts[key] = now.Copy()
				bot_log(bot, "ARMORY: first count, [bot_armory_summary(now)]")
			else
				// What Security's own drew from it (red alert, arm_up(): goals/security_tactics.dm) isn't gone: in the w1e batch the Warden
				// called in "1 laser gun short" eight times, each one an officer's laser
				var/list/out_with_security = list()
				for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
					if(QDELETED(B.owner) || !B.is_security_job() || B.is_bot_traitor())
						continue
					for(var/obj/item/gun/G in B.owner.GetAllContents())
						out_with_security[G.type] = (out_with_security[G.type] || 0) + 1
				var/list/short = list()
				for(var/path in first)
					var/missing = first[path] - (now[path] || 0) - (out_with_security[path] || 0)
					if(missing > 0)
						var/obj/item/gun/G = path
						short += "[missing] [initial(G.name)][missing > 1 ? "s" : ""]"
				if(length(short))
					var/line = english_list(short)
					bot_say(H, ";[pick("Armory check: we're [line] short.", "Heads up, the armory's [line] short.", "Somebody's been in the armory: [line] gone.")]")
					bot_log(bot, "ARMORY: short [line]")
					bot.telemetry_event("armory_short", list("short" = line))
					bot_tally("armory shortfalls called in")
					GLOB.bot_armory_counts[key] = now.Copy() //called in once, not every round
				else
					bot_log(bot, "ARMORY: all there, [bot_armory_summary(now)]")
			bot_tally("armory rounds")
			var/obj/item/gun/energy/low = bot_armory_low_gun(armory)
			if(!low || !bot.nearest_free_recharger())
				return GOAL_STEP_SUCCESS
			charging = low
			charging_from = get_turf(low)
			step.tries = 0
			step.stage = "take"
			return step.again(bot, 1 SECONDS)
		if("take")
			if(QDELETED(charging))
				return GOAL_STEP_FAIL
			if(charging.loc != H)
				return step.fetch(bot, charging)
			var/obj/machinery/recharger/R = bot.nearest_free_recharger()
			if(!R)
				return GOAL_STEP_FAIL
			step.tries = 0
			step.stage = "charge"
			target = R
			return step.again(bot, 5)
		if("charge")
			var/obj/machinery/recharger/R = target
			if(QDELETED(charging) || !istype(R) || QDELETED(R))
				return GOAL_STEP_FAIL
			if(charging.loc == R)
				if(charging.cell.charge < charging.cell.maxcharge && ++step.actions < 100)
					return step.again(bot, 3 SECONDS)
				if(!H.Adjacent(R))
					return step.go_to(bot, R)
				bot.use_atom(R) //out into a hand
				if(charging.loc != H)
					return GOAL_STEP_FAIL
				step.tries = 0
				step.stage = "back"
				return step.again(bot, 5)
			if(charging.loc != H)
				return GOAL_STEP_FAIL
			if(!H.Adjacent(R))
				return step.go_to(bot, R)
			if(R.charging)
				return ++step.tries > 20 ? GOAL_STEP_FAIL : step.again(bot, 3 SECONDS)
			bot.use_item_on(charging, R)
			if(R.charging != charging)
				return GOAL_STEP_FAIL
			bot_log(bot, "ARMORY: charging [charging] at [R]")
			return step.again(bot, 3 SECONDS)
		if("back")
			if(QDELETED(charging) || charging.loc != H)
				return GOAL_STEP_FAIL
			var/obj/structure/rack/rack = locate() in charging_from
			var/obj/structure/table/table = locate() in charging_from
			if(rack || table)
				if(!H.Adjacent(charging_from))
					return step.go_to(bot, charging_from)
				bot.use_item_on(charging, rack || table) //on the rack, as a player clicks it there
			else
				if(get_turf(H) != charging_from) //on the floor where it lay: stood there and dropped
					if(++step.tries > 6)
						return GOAL_STEP_FAIL
					return bot.suspend_goal_for(new /datum/bot_goal/walk_up_to(charging_from)) ? GOAL_STEP_PENDING : GOAL_STEP_FAIL
				H.dropItemToGround(charging)
			if(charging.loc != charging_from)
				return GOAL_STEP_FAIL
			bot_log(bot, "ARMORY: [charging] charged and back on the rack")
			bot_tally("armory guns charged")
			return GOAL_STEP_SUCCESS
	return GOAL_STEP_FAIL

/// The armory's count of guns as a sentence ("3 laser guns and 2 riot shotguns"), for the log and the round's first count.
/proc/bot_armory_summary(list/tally)
	var/list/parts = list()
	for(var/path in tally)
		var/obj/item/gun/G = path
		parts += "[tally[path]] [initial(G.name)]"
	return length(parts) ? english_list(parts) : "nothing on the racks"
