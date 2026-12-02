// Re-airing a room after a breach (jobs scope 2026-11-29, wave 3 task 44). An atmos technician spent 52% of a shift between jobs. A
// hole that's been shut (goals/repair_hull.dm: "BREACH: shut") leaves the room thin: the vents bring it back in their own time, and a
// technician who's about doesn't wait. The player's way: an air canister out of Atmospherics (unwrenched from its port if it's on one),
// dragged to the room, its release pressure set to one atmosphere on its window (canister ui_act "pressure"), the valve opened ("valve"),
// a wait while the room fills, and the valve shut again when it's up, the canister left there.
//
// Entry points: /datum/bot_duty/reair_room (an Atmospheric Technician or the Chief Engineer, every 20-50 s while nobody's on a goal) takes
// the newest shut hole still thin on air from GLOB.bot_shut_holes, which repair_hull.dm fills when a breach is patched
// (bot_note_hole_shut()). The goal then carries a canister to the room (reair_room, a staged case_work goal).

/// A hole shut this recently is worth a look at its room's air.
#define BOT_REAIR_WINDOW (10 MINUTES)
/// Below this the room wants air.
#define BOT_REAIR_BELOW 80
/// Filled to this.
#define BOT_REAIR_UP_TO 95
/// The least a canister holds, in kPa, to be worth carrying to a room.
#define BOT_REAIR_CANISTER_MIN 1000
/// How far off a canister is still looked at.
#define BOT_REAIR_CANISTER_REACH 80
/// How often it looks at the room's pressure while it fills.
#define BOT_REAIR_POLL (3 SECONDS)
/// A canister under this many kPa has nothing left to give.
#define BOT_REAIR_CANISTER_EMPTY 100
/// The most looks it makes at a filling room (two minutes), before it shuts the valve whatever the pressure.
#define BOT_REAIR_POLLS_MAX 40

/// Hole (turf) -> when it was shut, for the re-airing (goals/repair_hull.dm notes it)
GLOBAL_LIST_EMPTY(bot_shut_holes)

/// Writes down that the hole at T was just shut, so a technician looks at the room's air.
/proc/bot_note_hole_shut(turf/T)
	GLOB.bot_shut_holes[T] = world.time

/// The air pressure on a turf, in kPa; 0 when there's none.
/proc/bot_turf_pressure(turf/T)
	var/datum/gas_mixture/G = T?.return_air()
	return G ? G.return_pressure() : 0

/// A room's open hole, if it still has one: no point airing it.
/proc/bot_area_still_open(area/A)
	for(var/turf/T as anything in GLOB.bot_hull_breaches)
		if(istype(T, /turf/open/space) && get_area(T) == A)
			return TRUE
	return FALSE

/// A full air canister it can get to, not in use, the nearest.
/datum/bot_brain/proc/find_air_canister()
	var/obj/machinery/portable_atmospherics/canister/best
	var/best_dist
	for(var/obj/machinery/portable_atmospherics/canister/air/C as anything in bot_instances_of(/obj/machinery/portable_atmospherics/canister/air))
		if(QDELETED(C) || C.z != my_z() || C.valve_open || (C.stat & BROKEN) || C.holding || C.air_contents.return_pressure() < BOT_REAIR_CANISTER_MIN)
			continue
		if(gym_run && get_area(C) != get_area(owner))
			continue
		var/dist = get_dist(owner, C)
		if(dist > BOT_REAIR_CANISTER_REACH || (best && dist >= best_dist))
			continue
		best = C
		best_dist = dist
	return best && can_walk_lawfully_to(best) ? best : null

/// The duty: one technician takes a shut hole whose room is still thin, and fetches a canister for it.
/datum/bot_duty/reair_room
	name = "airing a room after a breach"
	jobs = list("Atmospheric Technician", "Chief Engineer")
	interval_min = 200
	interval_max = 500

/datum/bot_duty/reair_room/try_start(datum/bot_brain/bot)
	if(bot.state == BOT_STATE_GOAL && bot.current_goal)
		return FALSE
	for(var/turf/T as anything in GLOB.bot_shut_holes.Copy()) //a copy: holes are taken off the list inside the loop
		if(world.time > GLOB.bot_shut_holes[T] + BOT_REAIR_WINDOW || QDELETED(T))
			GLOB.bot_shut_holes -= T
			continue
		if(T.z != bot.my_z() || (bot.gym_run && get_area(T) != get_area(bot.owner)))
			continue
		if(bot_turf_pressure(T) >= BOT_REAIR_BELOW || bot_area_still_open(get_area(T)) || bot.taken_by_another(T))
			continue
		var/obj/machinery/portable_atmospherics/canister/C = bot.find_air_canister()
		if(!C)
			return FALSE
		GLOB.bot_shut_holes -= T //one technician's
		return bot.assign_goal(new /datum/bot_goal/reair_room(C, T))
	return FALSE

/// The goal: unwrench the canister, drag it to the room, open it at one atmosphere, wait until the room's up to BOT_REAIR_UP_TO, shut it.
/datum/bot_goal/reair_room
	lawful = TRUE
	braves_bad_air = TRUE //thin, not gone: the hole's shut
	doing = "airing a room"
	var/obj/machinery/portable_atmospherics/canister/canister
	/// The shut hole whose room it's airing: where the canister is taken to and the pressure read.
	var/turf/spot

/datum/bot_goal/reair_room/New(obj/machinery/portable_atmospherics/canister/C, turf/T)
	. = ..()
	canister = C
	spot = T
	target = C

/datum/bot_goal/reair_room/resolve_target(datum/bot_brain/bot)
	if(QDELETED(canister) || !spot)
		target = null

/datum/bot_goal/reair_room/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	var/datum/bot_step/move_to/to_spot = new
	to_spot.step_target = spot
	S.steps = list()
	if(canister.connected_port)
		S.steps += new /datum/bot_step/ensure_wrench()
	S.steps += list(new /datum/bot_step/move_to(), new /datum/bot_step/free_portable(canister), new /datum/bot_step/grab_portable(canister), to_spot, new /datum/bot_step/staged())
	return list(S)

/datum/bot_goal/reair_room/on_give_up(datum/bot_brain/bot)
	bot.owner.stop_pulling()
	if(!QDELETED(canister) && canister.valve_open && bot.owner.Adjacent(canister))
		bot.press(canister, "valve") //never left open on the way out

/datum/bot_goal/reair_room/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	var/obj/machinery/portable_atmospherics/canister/C = canister
	if(QDELETED(C))
		return GOAL_STEP_FAIL
	if(H.pulling == C)
		H.stop_pulling()
	if(!H.Adjacent(C))
		return step.go_to(bot, C)
	switch(step.stage)
		if("start")
			bot.human_pause(C)
			bot.press(C, "pressure", list("pressure" = ONE_ATMOSPHERE)) //its window: release at one atmosphere
			bot.press(C, "valve")
			bot_log(bot, "AIR: opened [C] in [get_area_name(spot, TRUE)] at [round(bot_turf_pressure(spot))] kPa")
			step.stage = "filling"
			return step.again(bot, BOT_REAIR_POLL)
		if("filling")
			var/kpa = bot_turf_pressure(spot)
			if(kpa < BOT_REAIR_UP_TO && C.air_contents.return_pressure() > BOT_REAIR_CANISTER_EMPTY && ++step.tries < BOT_REAIR_POLLS_MAX)
				return step.again(bot, BOT_REAIR_POLL)
			if(C.valve_open)
				bot.press(C, "valve")
			bot_log(bot, "AIR: [get_area_name(spot, TRUE)] back up to [round(kpa)] kPa - [C] shut")
			bot.telemetry_event("reair", list("area" = get_area_name(spot, TRUE), "kpa" = round(kpa)))
			bot_tally("rooms re-aired")
			return GOAL_STEP_SUCCESS
	return GOAL_STEP_FAIL

#undef BOT_REAIR_WINDOW
#undef BOT_REAIR_BELOW
#undef BOT_REAIR_UP_TO
#undef BOT_REAIR_CANISTER_MIN
#undef BOT_REAIR_CANISTER_REACH
#undef BOT_REAIR_POLL
#undef BOT_REAIR_CANISTER_EMPTY
#undef BOT_REAIR_POLLS_MAX
