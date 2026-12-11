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

// Shutting a leaking canister. A saboteur opened a plasma canister by Chemistry in Bot Shift night9 run3 and nobody shut it for the rest of the
// shift. Bots got out of its air (notice_open_canister(), foundation/threat_read.dm) and turned down work in it 295 times. A player on the
// engineering team sees the room's air alarm go, puts their mask on, walks up and shuts the valve.
//
// Entry point: /datum/bot_duty/shut_canister (Engineering, every 10-30 s) takes the nearest open plasma or tritium canister that has fouled the
// air round it. The goal gets a space suit first if the air wants one (as for a hull breach), puts the mask on and opens the tank, and shuts
// the valve.

/datum/bot_brain
	/// No suit to be had for a canister's air when it last tried: leaking canisters are let be till then
	var/canister_work_blocked_until = 0

/datum/bot_duty/shut_canister
	name = "shutting a leaking canister"
	jobs = list("Atmospheric Technician", "Station Engineer", "Chief Engineer")
	interval_min = 100
	interval_max = 300

/datum/bot_duty/shut_canister/try_start(datum/bot_brain/bot)
	if((bot.state == BOT_STATE_GOAL && bot.current_goal) || world.time < bot.canister_work_blocked_until)
		return FALSE
	// Not the saboteur who opened it, nor a traitor glad of it
	if(bot.saboteur || bot.owner.mind?.special_role)
		return FALSE
	var/obj/machinery/portable_atmospherics/canister/best
	for(var/obj/machinery/portable_atmospherics/canister/C as anything in bot_instances_of(/obj/machinery/portable_atmospherics/canister))
		if(QDELETED(C) || !C.valve_open || C.holding || C.z != bot.my_z() || !bot_movable_volatile(C))
			continue
		if(bot.gym_run && get_area(C) != get_area(bot.owner))
			continue
		// Only once its gas has fouled the room: that's the air alarm going off. A burning one is the fire's to deal with first.
		var/turf/open/T = get_turf(C)
		if(!istype(T) || T.active_hotspot || !bot.in_bad_air(C) || bot.taken_by_another(C))
			continue
		if(!best || get_dist(bot.owner, C) < get_dist(bot.owner, best))
			best = C
	if(!best || !bot.can_walk_lawfully_to(best))
		return FALSE
	if(!bot.assign_goal(new /datum/bot_goal/shut_canister(best)))
		return FALSE
	bot_log(bot, "AIR: [best] is leaking into [get_area_name(best, TRUE)] - off to shut it")
	return TRUE

/// Whether this bot shuts C itself, seen pouring out, rather than get out of its gas (notice_open_canister()): Engineering, not the one who
/// opened it, with a mask and a tank to put on.
/datum/bot_brain/proc/shuts_canister(obj/machinery/portable_atmospherics/canister/C)
	var/datum/bot_duty/D = bot_duty_of(/datum/bot_duty/shut_canister)
	if(!D || !D.applies_to(src) || saboteur || owner.mind?.special_role || world.time < canister_work_blocked_until)
		return FALSE
	var/turf/open/T = get_turf(C)
	if(!istype(T) || T.active_hotspot || taken_by_another(C))
		return FALSE
	if(!is_eva_ready() && !(internals_mask() && internals_tank()))
		return FALSE
	return can_walk_lawfully_to(C)

/// The goal: dressed for the air at the canister, then up to it and the valve shut.
/datum/bot_goal/shut_canister
	lawful = TRUE
	exclusive = TRUE
	braves_bad_air = TRUE //its own steps dress it for the air first (ensure_suit_for_canister, kit_up_for_air)
	on_internals = TRUE
	doing = "shutting a leaking canister"
	var/obj/machinery/portable_atmospherics/canister/canister

/datum/bot_goal/shut_canister/New(obj/machinery/portable_atmospherics/canister/C)
	. = ..()
	canister = C
	target = C

/datum/bot_goal/shut_canister/resolve_target(datum/bot_brain/bot)
	if(QDELETED(canister) || !canister.valve_open)
		target = null

/datum/bot_goal/shut_canister/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/ensure_suit_for_canister(), new /datum/bot_step/kit_up_for_air(), new /datum/bot_step/move_to(), new /datum/bot_step/staged())
	return list(S)

/datum/bot_goal/shut_canister/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/obj/machinery/portable_atmospherics/canister/C = canister
	if(QDELETED(C))
		return GOAL_STEP_FAIL
	if(!C.valve_open)
		return GOAL_STEP_SUCCESS //somebody got there first
	if(!bot.owner.Adjacent(C))
		return step.go_to(bot, C)
	bot.human_pause(C)
	bot.press(C, "valve")
	if(C.valve_open)
		return GOAL_STEP_FAIL
	bot_log(bot, "AIR: shut [C] in [get_area_name(C, TRUE)]")
	bot.telemetry_event("canister_shut", list("area" = get_area_name(C, TRUE)))
	bot_tally("leaking canisters shut")
	return GOAL_STEP_SUCCESS

/// Into a space suit first if the air round the canister wants one: it was let out at ten atmospheres in night9. One try, as for a hull breach.
/datum/bot_step/ensure_suit_for_canister
	var/tried = FALSE

/datum/bot_step/ensure_suit_for_canister/execute(datum/bot_brain/bot)
	var/atom/A = bot.current_goal?.target
	if(!A || bot.is_eva_ready() || bot.air_kit_for(A) != "suit")
		return GOAL_STEP_SUCCESS
	if(!tried)
		tried = TRUE
		if(bot.suspend_goal_for(new /datum/bot_goal/gear_up_for_eva()))
			return GOAL_STEP_PENDING
	bot_log(bot, "no suit to be had for the air round [A] - leaving it")
	bot.canister_work_blocked_until = world.time + 5 MINUTES
	return GOAL_STEP_FAIL

#undef BOT_REAIR_WINDOW
#undef BOT_REAIR_BELOW
#undef BOT_REAIR_UP_TO
#undef BOT_REAIR_CANISTER_MIN
#undef BOT_REAIR_CANISTER_REACH
#undef BOT_REAIR_POLL
#undef BOT_REAIR_CANISTER_EMPTY
#undef BOT_REAIR_POLLS_MAX
