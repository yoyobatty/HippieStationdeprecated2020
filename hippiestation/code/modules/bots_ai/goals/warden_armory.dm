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
		// The gym's: the arena itself, or the stand-in room a scenario has made for it when the armory is behind shutters and the Warden
		// in the corridor outside (a Warden in the room's area is "in the armory" and would count it from where it stands)
		return gym_run.armory_room || get_area(owner)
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

/// The room a gym scenario has built to be the armory, apart from the area the Warden starts in (my_armory())
/datum/bot_scenario/var/area/armory_room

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

/// The shutters' panel for an armory: the buttons and doors on one id, the doors standing in that area.
/proc/bot_armory_panel(area/A)
	for(var/datum/bot_panel/P as anything in bot_panels())
		if(length(P.doors) && get_area(P.doors[1]) == A)
			return P
	return null

/datum/bot_duty/armory_round/try_start(datum/bot_brain/bot)
	if(bot.state != BOT_STATE_WANDER || bot.dangerous_suspect_in_sight())
		return FALSE
	var/area/A = bot.my_armory()
	if(!A)
		return FALSE
	// The shutters down with the Warden outside them (the Warden's own routine keeps them so, panel_opinion() in bot_departments.dm): they are
	// a wall to the way in, and the round starts at their button, as a person's would. A button that can't be got to is no round today.
	var/datum/bot_panel/P = bot_armory_panel(A)
	var/shut = P && P.is_shut() && get_area(bot.owner) != A
	if(shut)
		var/obj/machinery/button/door/B = P.button_for(bot)
		if(!B || P.moving() || !bot.can_walk_lawfully_to(B))
			return FALSE
	// A floor tile to count from: not the doorway, where the shutters and the armory's airlock stand. In fin1205c (Hippie Station) the first
	// tile the Warden could get beside was the doorway (115,177), 15 of 65 rounds ended "no way to the floor - leaving it" at it with the
	// shutters down, run1 Charlie Vasquez three times in two game minutes, and none of them pressed the button.
	// The nearest tile, not the armory's first. On MetaStation the first was boxed in by the portable flashers, the route search took
	// them for things it could push out of the way, and the Warden radioed "Stuck in Armory" (Bot Shift night2 run5, Vic Sorrento).
	var/turf/inside = bot.armory_spot_with_a_way(A, shut) //with the shutters down nothing in there can be walked to yet
	if(!inside)
		return FALSE
	return bot.assign_goal(new /datum/bot_goal/armory_round(A, inside))

/// A tile of the armory to stand on and count from: not under a rack or a table, nor in a doorway.
/proc/bot_armory_count_spot(turf/T)
	return !T.density && !(locate(/obj/structure/rack) in T) && !(locate(/obj/structure/table) in T) && !(locate(/obj/machinery/door) in T)

/// The nearest tile of the armory to count from that there's a way to, of the closest few. Null if none of them. `any_way` takes the
/// nearest whether there's a way to it or not.
/datum/bot_brain/proc/armory_spot_with_a_way(area/A, any_way = FALSE)
	var/list/spots = list()
	for(var/turf/open/T in A)
		if(bot_armory_count_spot(T))
			spots[T] = get_dist(owner, T)
	sortTim(spots, GLOBAL_PROC_REF(cmp_numeric_asc), TRUE)
	var/tries = 0
	for(var/turf/T in spots)
		if(any_way || can_walk_lawfully_onto(T))
			return T
		if(++tries >= 4)
			break
	return null

/datum/bot_goal/armory_round
	lawful = TRUE
	doing = "checking the armory"
	holds_for_calls = TRUE
	var/area/armory
	var/turf/inside
	var/obj/item/gun/energy/charging
	var/turf/charging_from
	/// Times it has pressed the shutters' button this round
	var/presses = 0
	/// Whether `inside` has been looked at again with the shutters up
	var/spot_checked = FALSE

/datum/bot_goal/armory_round/New(area/A, turf/T)
	. = ..()
	armory = A
	inside = T
	target = T

/datum/bot_goal/armory_round/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/datum/bot_goal/armory_round/on_give_up(datum/bot_brain/bot)
	if(!QDELETED(charging) && charging.loc == bot.owner)
		bot.set_down(charging) //picked up again by go_back_for_set_down(), not carried off for good

/datum/bot_goal/armory_round/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	switch(step.stage)
		if("start")
			if(get_area(H) != armory)
				var/datum/bot_panel/P = bot_armory_panel(armory)
				if(P?.is_shut())
					step.tries = 0
					step.stage = "open"
					return step.again(bot, 5)
				// The tile was picked with the shutters down, when nothing in there could be walked to. On Hippie Station it was the corner
				// behind the portable flashers, and the Warden radioed "Stuck in Armory" on most of its rounds (Bot Shift night2, 16 give-ups).
				if(!spot_checked)
					spot_checked = TRUE
					if(!bot.can_walk_lawfully_onto(inside))
						var/turf/T = bot.armory_spot_with_a_way(armory)
						bot_log(bot, "ARMORY: no way onto [inside] [COORD(inside)] - [T ? "counting from [COORD(T)]" : "nowhere in there with a way to it"]")
						if(T)
							inside = T
							target = T
				return step.go_to(bot, inside)
			step.tries = 0
			step.stage = "count"
			bot.human_pause(inside)
			return step.again(bot, 2 SECONDS)
		if("open")
			// The shutters are down: to their button (the one outside, button_for()), press it, wait for them to go up, then in. Nobody else's
			// opening it is what it waits for as well. Left up behind it: the Warden's routine shuts them again in its time (a press here
			// counts as the panel's last work, so not at once, bot_departments.dm panel_wanting_attention()).
			var/datum/bot_panel/P = bot_armory_panel(armory)
			if(!P)
				return GOAL_STEP_FAIL
			if(P.moving())
				return ++step.tries > 20 ? GOAL_STEP_FAIL : step.again(bot, 1 SECONDS)
			if(!P.is_shut())
				if(presses)
					P.last_worked = world.time
					bot_tally("armory opened for a round")
				step.tries = 0
				step.stage = "start"
				return step.again(bot, 5)
			var/obj/machinery/button/door/B = P.button_for(bot)
			if(!B || presses >= 3)
				return GOAL_STEP_FAIL
			if(!H.Adjacent(B))
				return step.go_to(bot, B)
			bot.human_pause(B)
			if(QDELETED(B) || !H.Adjacent(B))
				return step.again(bot, 5)
			bot_log(bot, "ARMORY: shutters are down - pressing [B] to go in and count")
			bot.press_door_button(B)
			presses++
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
					// In the gym, this run's Security only: another arena's officers had energy guns, and the gun gone from this armory was taken
					// for one of theirs (7 of the night's 14 full gyms, night 2026-12-05)
					if(bot.gym_run && B.gym_run != bot.gym_run)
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
