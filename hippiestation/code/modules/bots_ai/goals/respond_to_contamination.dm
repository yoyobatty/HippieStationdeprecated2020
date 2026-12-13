// Localized plasma flood response: an Atmospheric Technician/Station Engineer/Chief
// Engineer switches a contaminated room's air alarm to CONTAMINATED mode (fast, wide-net
// scrubbing that specifically targets plasma among every other hazardous trace gas -
// apply_mode(), airalarm.dm) rather than doing anything to the room's contents directly.
// This is the real in-game answer to "someone opened a plasma canister in a room" - no
// need to find or touch the canister itself, the room's own scrubbers (every device in
// the area's air_scrub_names, apply_mode() already handles the fan-out) do the actual
// cleanup once told to prioritize it.
//
// Detection uses the air alarm's OWN danger_level (airalarm.dm) rather than the bot
// reading gas mixtures itself - this is the exact real mechanic a player actually relies
// on (the same value that drives an alarm's own flashing light color, and what the
// atmospheric alert console's priority/minor alarm lists are built from, atmos_alert.dm):
// each alarm continuously checks pressure, temperature, AND every tracked gas's partial
// pressure against its own TLV thresholds (get_danger_level(), airalarm.dm) and keeps
// danger_level current on its own - 0 safe, 1 minor, 2 severe. Reusing it instead of a
// hand-rolled plasma-fraction scan means this reacts to ANY dangerous atmosphere (a CO2
// buildup, an overheated room, not just plasma specifically), for free, using thresholds
// that already match what a human player would see flashing on the alarm itself.
//
// AALARM_MODE_SCRUBBING/AALARM_MODE_CONTAMINATED are #define'd inside airalarm.dm and
// #undef'd at that file's own end, so - same situation as setup_tesla_engine.dm's
// PA_CONSTRUCTION_* constants - they're not referenceable by name from a file compiled
// after it. Their literal values (confirmed via source read, not assumed) are hardcoded
// below, each labelled with the macro name they correspond to.
//
// Reverts back to normal scrubbing once the room's danger_level has dropped to fully
// clear (not just below "severe") - left on contaminated mode forever it would keep
// hammering the room's air (widenet + every trace gas filtered) long after there's
// anything left to clean, which isn't what a real atmos tech does once a room reads clear.

/// How long an air alarm it couldn't get to, or couldn't unlock, is left alone (clean_contamination's on_give_up()).
#define BOT_ALARM_RETRY (5 MINUTES)

/// REF(air alarm) -> until when somebody has said on the radio that it's locked: said once for an alarm, whoever finds it so.
GLOBAL_LIST_EMPTY(bot_locked_alarm_calls)

/// The alarm's locked and its ID doesn't open it: Engineering is told, once. A player without the access asks whoever has it.
/datum/bot_brain/proc/report_locked_alarm(obj/machinery/airalarm/AA)
	var/key = REF(AA)
	if(GLOB.bot_locked_alarm_calls[key] > world.time)
		return
	GLOB.bot_locked_alarm_calls[key] = world.time + BOT_ALARM_RETRY
	call_for(/datum/bot_request_kind/engineer, "The air alarm in [get_area_name(AA, TRUE)] needs scrubbing, it's locked.", "air alarm")

/// Engineers and atmos techs, whose job a bad atmosphere is.
/datum/bot_brain/proc/is_atmos_response_job()
	var/role = work_role()
	return role == "Station Engineer" || role == "Chief Engineer" || role == "Atmospheric Technician"

// Every bot_brain registers itself here on creation (bot_brain.dm's New()/Destroy()),
// mirroring how the AI/drones/alert consoles/alarm-monitor tablets already get pushed
// atmosphere alarms - see /area/proc/atmosalert()'s dispatch block for those four
// (areas.dm), which this is a fifth entry in. Reacting to the push the instant a room
// actually goes severe, rather than only ever finding out on the next 5-15s poll
// (try_contamination_round(), below), is a closer match for "a real engineer hears the
// alarm" than pure polling - the poll stays too though, as a fallback for a bot that
// wasn't registered yet when an already-ongoing alarm first triggered (a bot spawning
// mid-round into an already-alarmed area gets no edge-triggered push at all, since
// atmosalert() only fires on a STATE CHANGE).
GLOBAL_LIST_EMPTY(atmos_alert_bots)

/// The station's atmosphere alarm pushed to it, as to the AI and the consoles (areas.dm atmosalert()): an atmos responder on the alarm's level goes to see.
/datum/bot_brain/proc/triggerAlarm(class, area/A, O, obj/alarmsource)
	if(class != "Atmosphere" || !is_atmos_response_job())
		return
	if(alarmsource && alarmsource.z != owner.z)
		return
	// Dead or out cold, it hears nothing and goes nowhere: a dead engineer "heading over" to five alarms (batch mule3 run12, 2026-12-03)
	if(owner.stat != CONSCIOUS)
		return
	// Nor from a cell. An atmos tech cuffed in the brig set off for every alarm on the station and gave each up on "no path", 21 times in
	// 13 minutes (Bot Shift night2 run12, Quinn Larsen).
	if(owner.handcuffed || owner.bot_life_sentence || my_cell_timer())
		return
	if(try_contamination_round())
		bot_log(src, "noticed an atmosphere alarm in [A.name] - heading over to check it")

// Deliberately a no-op - unlike the AI/drones/consoles (which show a running list of
// active alarms that need to visibly clear), this bot doesn't track "which alarms are
// currently ringing" as its own state at all. find_air_alarm_needing_revert() (below)
// already re-derives "is this room actually clear" fresh from the alarm's own
// danger_level every time it's asked, the same way every other finder in this file
// works - there's nothing here that a cancelAlarm push would need to update.
/datum/bot_brain/proc/cancelAlarm(class, area/A, obj/origin)
	return

// True the instant the bot can actually SEE trouble, not just "the network told me about
// it somewhere on the station" - checked every tick in handle_wander() (bot_brain.dm),
// ahead of and independent from both the radio push (triggerAlarm(), above) and the
// timer-gated poll (try_contamination_round(), below). Two separate things count:
//
// - A visibly rendered plasma cloud (turf.atmos_overlay_types, LINDA_turf_tile.dm's
//   update_visuals() - the same "is there enough gas here to actually be drawn" check
//   the game itself uses to decide whether to show the purple haze at all) - this can
//   catch a flood before it's even accumulated enough to cross the air alarm's own
//   TLV "severe" threshold (get_danger_level(), airalarm.dm), the same way a person
//   would notice the haze on sight well before an alarm necessarily trips.
// - An air alarm the bot can see that's ALREADY reading severe (danger_level == 2) -
//   same threshold find_contaminated_air_alarm() below uses, just scoped to what's
//   currently in view instead of the whole station, for the cases where the radio push
//   was missed (a bot that wasn't registered yet, see atmos_alert_bots' comment) but
//   the bot happens to be standing right there regardless.
/datum/bot_brain/proc/can_see_atmos_hazard()
	for(var/turf/open/T in view(7, owner))
		if(LAZYLEN(T.atmos_overlay_types) && !bot_air_meant_to_be_bad(T))
			return TRUE
	for(var/obj/machinery/airalarm/AA in view(7, owner))
		if(AA.danger_level >= 2 && AA.mode != 8 && !bot_air_meant_to_be_bad(AA)) //AALARM_MODE_CONTAMINATED - already handling this one
			return TRUE
	return FALSE

/// Rooms whose air is meant to read bad: the supermatter's chamber, the toxins burn chamber, the incinerator. "Cleaning" the crystal's
/// chamber took engineers in there again and again at 1440 power, fighting the engine setup over the alarm (it wants it siphoning, goals/
/// setup_supermatter.dm), and what they brought out on their suits irradiated Medbay: 7 of a crew died of it in one shift.
/proc/bot_air_meant_to_be_bad(atom/A)
	var/area/where = get_area(A)
	return istype(where, /area/engine/supermatter) || istype(where, /area/science/mixing/chamber) || istype(where, /area/maintenance/disposal/incinerator) || (GLOB.main_supermatter_engine && where == get_area(GLOB.main_supermatter_engine))

/// An air alarm reading severe on its temperature or pressure alone, no gas in it severe: scrubbing does nothing for warm or cold air, or
/// for air that's gone. The Kitchen Cold Room's alarm (kitchen_cold_room: severe above 0 C) read a warm tile of a generated cold room at
/// round start, and three engineers broke into the kitchen one after another to set it scrubbing; two were shut in there (Bot Shift
/// night28 crew 120). A hull breach had an atmos tech going round every room it had let the air out of, setting each one scrubbing and
/// giving up on the ones past the wreckage, eight times in six minutes (Bot Shift n1213a run8, Kit Brannigan).
/proc/bot_alarm_scrubbing_wont_help(obj/machinery/airalarm/AA)
	var/turf/T = get_turf(AA)
	var/datum/gas_mixture/env = T?.return_air()
	if(!env)
		return FALSE
	var/datum/tlv/tlv = AA.TLV["temperature"]
	var/bad_temperature = tlv && tlv.get_danger_level(env.temperature) >= 2
	tlv = AA.TLV["pressure"]
	var/bad_pressure = tlv && tlv.get_danger_level(env.return_pressure()) >= 2
	if(!bad_temperature && !bad_pressure)
		return FALSE
	// Too much of a gas is what scrubbing takes out. Too little oxygen is the breach again.
	var/partial_pressure = R_IDEAL_GAS_EQUATION * env.temperature / env.volume
	for(var/gas_id in env.moles)
		tlv = AA.TLV[gas_id]
		if(tlv && tlv.max2 != -1 && env.moles[gas_id] * partial_pressure >= tlv.max2)
			return FALSE
	return TRUE

// Nearest air alarm reading "severe" (danger_level == 2, the same threshold the atmos
// alert console treats as a priority alarm, atmos_alert.dm) that isn't already in
// contaminated mode.
/datum/bot_brain/proc/find_contaminated_air_alarm()
	var/turf/bot_turf = get_turf(owner)
	var/obj/machinery/airalarm/best
	var/best_dist
	for(var/obj/machinery/airalarm/AA as anything in bot_instances_of(/obj/machinery/airalarm))
		if(AA.z != owner.z)
			continue
		if(AA.mode == 8) //AALARM_MODE_CONTAMINATED - already handling this one
			continue
		if(AA.danger_level < 2 || bot_air_meant_to_be_bad(AA) || is_failed_atmos_part(AA))
			continue
		// Not a dead one: its reading is the last it took before the power went, and its mode runs nothing. A Chief Engineer in a fire pried
		// its way into the Captain's Office for one, twice, and couldn't so much as unlock it (fin1205b run5, Jean Kovac).
		if(AA.stat & (NOPOWER|BROKEN))
			continue
		if(bot_alarm_scrubbing_wont_help(AA))
			continue
		if(!bot_room_needs_scrubbing(AA, src))
			continue
		var/dist = get_dist(bot_turf, AA)
		if(!best || dist < best_dist)
			best = AA
			best_dist = dist
	return best

// The other half of the pair above - an alarm THIS SYSTEM put into contaminated mode
// whose room has actually cleared since (danger_level back to 0, not just below
// "severe" - see this file's header comment for why). Only reverts alarms in
// contaminated mode at all - one a player set for their own reasons (a chem spill, say)
// is left alone, not silently switched back by a bot that had no part in raising it.
/datum/bot_brain/proc/find_air_alarm_needing_revert()
	for(var/obj/machinery/airalarm/AA as anything in bot_instances_of(/obj/machinery/airalarm))
		if(AA.z != owner.z)
			continue
		if(AA.mode != 8) //AALARM_MODE_CONTAMINATED
			continue
		if(AA.danger_level > 0 || is_failed_atmos_part(AA) || (AA.stat & (NOPOWER|BROKEN)))
			continue
		if(!bot_room_reads_clear(AA, src))
			continue
		return AA
	return null

/// The air alarms in the same room as AA. Any one of them sets every scrubber in the room (apply_mode(), airalarm.dm).
/proc/bot_alarms_in_room(obj/machinery/airalarm/AA)
	. = list()
	var/area/room = get_area(AA)
	for(var/obj/machinery/airalarm/other as anything in bot_instances_of(/obj/machinery/airalarm))
		if(other.z == AA.z && get_area(other) == room)
			. += other

/// The room's scrubbers aren't on contaminant filtering yet and nobody's on the way to one of its alarms. Research has three alarms: two
/// engineers went to the same one together, then each did the other two as well, five switches for one room (Bot Shift n1213a run2).
/proc/bot_room_needs_scrubbing(obj/machinery/airalarm/AA, datum/bot_brain/asking)
	for(var/obj/machinery/airalarm/other as anything in bot_alarms_in_room(AA))
		if(other.mode == 8 && !(other.stat & (NOPOWER|BROKEN))) //AALARM_MODE_CONTAMINATED
			return FALSE
		if(asking.taken_by_another(other))
			return FALSE
	return TRUE

/// Every working alarm in the room reads clear, and nobody's already on the way to switch it back. One alarm clear with another still
/// severe put the room's scrubbers back to normal, and the severe one was set again straight after: Research went on and off four times.
/proc/bot_room_reads_clear(obj/machinery/airalarm/AA, datum/bot_brain/asking)
	for(var/obj/machinery/airalarm/other as anything in bot_alarms_in_room(AA))
		if(asking.taken_by_another(other))
			return FALSE
		if(other.stat & (NOPOWER|BROKEN))
			continue
		if(other.danger_level > 0)
			return FALSE
	return TRUE

/// Starts clean_contamination: the nearest alarm reading severe, or one of its own that's read clear since.
/datum/bot_brain/proc/try_contamination_round()
	if(!is_atmos_response_job())
		return FALSE
	return assign_goal(new /datum/bot_goal/clean_contamination())

// Same immediate-rechain idea as continue_atmos_round() (setup_atmospherics.dm) - finish
// one alarm, go straight to the next (another contaminated room, or one ready to revert)
// instead of waiting out the normal wander pace.
/datum/bot_brain/proc/continue_contamination_round()
	continue_goal_chain(CALLBACK(src, PROC_REF(try_contamination_round)))

/datum/bot_goal/clean_contamination
	exclusive = TRUE
	// TRUE = switching this alarm INTO contaminated mode, FALSE = reverting it back to
	// normal scrubbing - decided once in resolve_target() and carried through to the step
	// that actually applies it, so the step doesn't have to re-derive which direction
	// this particular trip was for.
	var/set_to_contaminated

/datum/bot_goal/clean_contamination/resolve_target(datum/bot_brain/bot)
	var/obj/machinery/airalarm/AA = bot.find_contaminated_air_alarm()
	if(AA)
		target = AA
		set_to_contaminated = TRUE
		return
	AA = bot.find_air_alarm_needing_revert()
	if(AA)
		target = AA
		set_to_contaminated = FALSE

/datum/bot_goal/clean_contamination/get_strategies(datum/bot_brain/bot)
	return list(new /datum/bot_strategy/clean_contamination(set_to_contaminated))

/datum/bot_goal/clean_contamination/on_success(datum/bot_brain/bot)
	bot.continue_contamination_round()

/// An alarm it couldn't get to (shut off behind a door it can't open, across a window, on a level it can't walk to) is put by for five minutes,
/// as the engine's parts are (failed_atmos_parts): it gave up on the same two alarms eighteen times in a few minutes, from the evacuation
/// shuttle, with the room's own air alarms in reach of nobody (bm5_ev1 run3, Ash Kowalski).
/datum/bot_goal/clean_contamination/on_give_up(datum/bot_brain/bot)
	if(target)
		LAZYSET(bot.failed_atmos_parts, target, world.time + BOT_ALARM_RETRY)

/datum/bot_strategy/clean_contamination
	var/set_to_contaminated

/datum/bot_strategy/clean_contamination/New(set_to_contaminated)
	. = ..()
	src.set_to_contaminated = set_to_contaminated
	steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/set_air_alarm_mode(set_to_contaminated))

/datum/bot_strategy/clean_contamination/is_feasible(datum/bot_brain/bot)
	return TRUE

/datum/bot_step/set_air_alarm_mode
	var/set_to_contaminated

/datum/bot_step/set_air_alarm_mode/New(set_to_contaminated)
	. = ..()
	src.set_to_contaminated = set_to_contaminated

/datum/bot_step/set_air_alarm_mode/execute(datum/bot_brain/bot)
	var/obj/machinery/airalarm/AA = bot.current_goal?.target
	if(!AA || QDELETED(AA))
		return GOAL_STEP_FAIL
	if(!bot.owner.Adjacent(AA))
		bot_log(bot, "not next to [AA] at [bot_coord(get_turf(AA))] - can't reach the panel")
		return GOAL_STEP_FAIL
	// What a player does: looks at it, and if the panel is locked, alt-clicks it with the ID (togglelock(): only an ID the alarm is set for). Without
	// that ID it can't touch the mode (a Station Engineer's card doesn't open Atmospherics' alarms): it says so once, to Engineering, and leaves the
	// alarm be, as the goal's give-up does for BOT_ALARM_RETRY. It set the mode through the lock before, with no pause and no card.
	bot.human_pause(AA)
	if(QDELETED(AA) || !bot.owner.Adjacent(AA))
		return GOAL_STEP_FAIL
	bot.owner.face_atom(AA)
	bot.telemetry_clicked(AA)
	var/was_locked = AA.locked
	if(was_locked)
		if(AA.stat & (NOPOWER|BROKEN))
			bot_log(bot, "[AA] is dead - nothing to unlock")
			return GOAL_STEP_FAIL
		AA.togglelock(bot.owner)
		if(AA.locked)
			bot_log(bot, "[AA] is locked and my ID doesn't open it")
			bot.report_locked_alarm(AA)
			return GOAL_STEP_FAIL
		bot_log(bot, "unlocked [AA] with my ID")
		bot.human_pause(AA)
		if(QDELETED(AA) || !bot.owner.Adjacent(AA))
			return GOAL_STEP_FAIL
	AA.mode = set_to_contaminated ? 8 : 1 //AALARM_MODE_CONTAMINATED / AALARM_MODE_SCRUBBING (airalarm.dm)
	AA.apply_mode(bot.owner)
	bot_log(bot, "[set_to_contaminated ? "switched [AA] to wide-net contaminant filtering" : "restored normal filtering on [AA] - room reads clear"]")
	if(was_locked) //locked again, as it was found: a panel left open is one anybody can set to Siphon
		bot.human_pause(AA)
		if(!QDELETED(AA) && bot.owner.Adjacent(AA) && !AA.locked)
			AA.togglelock(bot.owner)
	return GOAL_STEP_SUCCESS

#undef BOT_ALARM_RETRY
