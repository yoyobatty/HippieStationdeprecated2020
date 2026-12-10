// The AI satellite's turrets and the crew with business there. An AI turret (/obj/machinery/porta_turret/ai) shoots anybody in sight who
// isn't a silicon, access or no (portable_turret.dm assess_perp()), out through an open door as well.
//  - The AI turns a satellite room's turrets off for somebody coming in whose ID opens the room's doors (MiniSat access, or a door's own:
//    MetaStation's Antechamber opens for engineers, on their way to telecomms), and back on once they've been gone a while, as a player
//    AI does (watch_turret_visitors()). The core's and the upload's stay on.
//  - A bot whose walk goes into a room with AI turrets on holds short of its door for the AI, asking once on the radio. With no AI to turn
//    them off, it gives the walk up rather than walk into them (turret_hold()).
// Bot Watch batch watch6 run10 (2026-12-03, MetaStation, no AI that round): the Chief Engineer's walk to the telecommunications hub went
// through the AI Satellite Antechamber, and its turrets fired electrodes at him 0.3 s after he opened its door. Batch mule1 (the same day,
// an AI aboard): MetaStation's engineers held short of the Antechamber on their telecomms rounds and gave them up, 14 times in six shifts,
// as the AI let in only MiniSat access, not the construction access its door opens for.

#define BOT_AI_TURRET_PANEL_REFRESH (2 MINUTES)
/// How near one of a room's turrets somebody counts as coming in (a turret's scan_range)
#define BOT_AI_TURRET_NEAR 7
/// How long after the last visitor has gone the turrets go back on
#define BOT_AI_TURRET_BACK_ON (30 SECONDS)
/// Between "turrets are off" to one person
#define BOT_AI_TURRET_SAY_GAP (3 MINUTES)
/// How long a bot waits short of the door for the turrets to go off, and how long its wait counts as asking the AI
#define BOT_TURRET_HOLD (15 SECONDS)
/// Before it asks on the radio: an AI that's watching has seen it by then
#define BOT_TURRET_ASK_AFTER (3 SECONDS)
/// How long a door into a room it gave a walk up at is no way through for it (handle_blocker_failure()'s 3-6 minutes for a door it
/// couldn't get past)
#define BOT_TURRET_DOOR_REST_MIN (3 MINUTES)
#define BOT_TURRET_DOOR_REST_MAX (6 MINUTES)
/// Choking this much (oxygen loss) is real danger, whatever the air where it stands says: a room flooded with nitrogen is at full pressure
#define BOT_TURRET_CHOKING 20

GLOBAL_LIST_EMPTY(bot_ai_turret_panels)
GLOBAL_VAR_INIT(bot_ai_turret_panels_at, -10000)
/// Each panel's room -> weakrefs to the airlocks in it, looked up with the panels
GLOBAL_LIST_EMPTY(bot_ai_turret_room_doors)
/// Bots waiting short of a room with its turrets on: weakref to the bot's body -> list(the room, when it last waited). The AI reads it as the
/// radio ask.
GLOBAL_LIST_EMPTY(bot_turret_waiters)

/// The satellite's turret panels: those for rooms of AI turrets, not the core's or the upload's
/proc/bot_ai_turret_panels()
	if(world.time >= GLOB.bot_ai_turret_panels_at + BOT_AI_TURRET_PANEL_REFRESH)
		GLOB.bot_ai_turret_panels_at = world.time
		var/list/panels = list()
		var/list/doors = list()
		for(var/obj/machinery/turretid/P in GLOB.machines)
			var/area/A = P.control_area
			if(!bot_ai_turret_room(A))
				continue
			panels += WEAKREF(P)
			if(!doors[A])
				var/list/room_doors = list()
				for(var/obj/machinery/door/airlock/D in A)
					room_doors += WEAKREF(D)
				doors[A] = room_doors
		GLOB.bot_ai_turret_panels = panels
		GLOB.bot_ai_turret_room_doors = doors
	. = list()
	for(var/datum/weakref/ref as anything in GLOB.bot_ai_turret_panels)
		var/obj/machinery/turretid/P = ref.resolve()
		if(P)
			. += P

/// A room the AI turns the turrets off in for visitors: a satellite room, not its core or the upload
/proc/bot_ai_turret_room(area/A)
	return istype(A, /area/ai_monitored/turret_protected) && !istype(A, /area/ai_monitored/turret_protected/ai) && !istype(A, /area/ai_monitored/turret_protected/ai_upload)

/// AI turrets on in a room: on, powered and whole
/proc/bot_live_ai_turrets(area/A)
	// Once a tick a room: every bot walking past the satellite asks before each step, and the look goes through all of the room's
	// contents (batch mule2: turret_hold() 0.21 ms a game second)
	var/static/list/known = list() //area -> list(when, the answer)
	var/list/seen = known[A]
	if(seen && seen[1] == world.time)
		return seen[2]
	. = FALSE
	for(var/obj/machinery/porta_turret/ai/T in A)
		if(T.on && !(T.stat & (BROKEN|NOPOWER)))
			. = TRUE
			break
	known[A] = list(world.time, .)

/// Business in a satellite room: MiniSat access on its ID, the panel's own, or the access one of the room's doors opens for (an engineer's
/// construction access opens MetaStation's Antechamber, on the way to telecomms)
/proc/bot_turret_business(mob/living/carbon/human/H, obj/machinery/turretid/P)
	var/obj/item/card/id/I = H.get_idcard(TRUE)
	if(!I)
		return FALSE
	if((ACCESS_MINISAT in I.GetAccess()) || P.check_access(I))
		return TRUE
	bot_ai_turret_panels() //the rooms' doors looked up, if it's time
	for(var/datum/weakref/ref as anything in GLOB.bot_ai_turret_room_doors[P.control_area])
		var/obj/machinery/door/airlock/D = ref.resolve()
		if(D && D.check_access(I))
			return TRUE
	return FALSE

/datum/bot_silicon/ai
	/// Panel weakref -> when somebody it turned that room's turrets off for was last there
	var/list/turrets_off_for
	/// Weakref -> when it can next tell this person the turrets are off
	var/list/told_turrets_off

/// Each look (think()): a satellite room's turrets off for a visitor with business there, back on once they've been gone a while. Only
/// the rooms it turned off itself go back on: one a person turned off at the panel is theirs.
/datum/bot_silicon/ai/proc/watch_turret_visitors()
	for(var/obj/machinery/turretid/P as anything in bot_ai_turret_panels())
		if((P.stat & (BROKEN|NOPOWER)) || P.ailock || (P.obj_flags & EMAGGED))
			continue
		var/area/A = P.control_area
		var/datum/weakref/key = WEAKREF(P)
		var/mob/living/carbon/human/visitor = turret_visitor(P)
		if(visitor)
			if(P.enabled)
				P.toggle_on(owner)
				LAZYSET(turrets_off_for, key, world.time)
				note("turned the turrets in [A] off for [visitor]")
				var/datum/weakref/who = WEAKREF(visitor)
				if(world.time >= LAZYACCESS(told_turrets_off, who))
					LAZYSET(told_turrets_off, who, world.time + BOT_AI_TURRET_SAY_GAP)
					say_it(";[visitor.first_name()], the turrets in [A.name] are off. Come on through.")
			else if(LAZYACCESS(turrets_off_for, key))
				turrets_off_for[key] = world.time
			continue
		var/off_since = LAZYACCESS(turrets_off_for, key)
		if(off_since && world.time >= off_since + BOT_AI_TURRET_BACK_ON)
			LAZYREMOVE(turrets_off_for, key)
			if(!P.enabled)
				P.toggle_on(owner)
				note("turned the turrets in [A] back on")

/// Somebody with business in the panel's room coming in: crew whose ID opens the room near one of its turrets, or waiting short of its door
/// (turret_hold()), and not wanted for anything serious.
/datum/bot_silicon/ai/proc/turret_visitor(obj/machinery/turretid/P)
	var/area/A = P.control_area
	for(var/datum/weakref/ref as anything in GLOB.bot_turret_waiters.Copy())
		var/list/wait = GLOB.bot_turret_waiters[ref]
		var/mob/living/carbon/human/H = ref.resolve()
		if(!H || H.stat == DEAD || world.time > wait[2] + 2 SECONDS) //it moves on, or gives up: its wait's renewed every half second
			GLOB.bot_turret_waiters -= ref
			continue
		if(wait[1] == A && turret_welcome(H, P))
			return H
	for(var/mob/living/carbon/human/H in GLOB.carbon_list)
		if(H.stat == DEAD || H.z != P.z || !H.mind)
			continue
		var/near = get_area(H) == A
		if(!near)
			for(var/obj/machinery/porta_turret/T in P.turrets)
				if(T.z == H.z && get_dist(T, H) <= BOT_AI_TURRET_NEAR)
					near = TRUE
					break
		if(near && turret_welcome(H, P))
			return H
	return null

/// Business there, and not somebody the turrets are for
/datum/bot_silicon/ai/proc/turret_welcome(mob/living/carbon/human/H, obj/machinery/turretid/P)
	if(!bot_turret_business(H, P))
		return FALSE
	var/datum/bot_wanted/W = bot_get_wanted_entry(H)
	return !W || W.severity < BOT_CRIME_MAJOR

/datum/bot_brain
	/// The room with its turrets on it's waiting short of, since when, and whether it's asked the AI
	var/area/turret_hold_area
	var/turret_hold_since = 0
	var/turret_asked = FALSE
	/// The room it last walked on into with the turrets on, in danger where it stood (for the log line once)
	var/area/turret_braved

/// Before each step (do_step_next_node()): the walk's next tile or the one after it in a room whose AI turrets are on, from outside it.
/// It holds there (short of the door: they shoot through an open one) for the AI to turn them off, asking once; with no AI, or none
/// that does, it gives the walk up. TRUE if the step's taken up with it.
/datum/bot_brain/proc/turret_hold()
	var/area/ahead = turret_room_ahead()
	if(!ahead)
		turret_hold_area = null
		return FALSE
	// In real danger where it stands (bad air, fire, choking): on through, stunned rather than dead. Batch mule1 run12 (2026-12-03): two
	// engineers shut in MetaStation's telecomms with its air going held at the Antechamber's turrets, their way out, till they suffocated.
	if(get_urgency() >= BOT_URGENCY_EMERGENCY || owner.getOxyLoss() >= BOT_TURRET_CHOKING)
		if(turret_braved != ahead)
			turret_braved = ahead
			bot_log(src, "the turrets in [ahead] are on, but there's no waiting here - going on through")
			bot_tally("went through the AI's turrets in danger")
		turret_hold_area = null
		return FALSE
	turret_braved = null
	if(turret_hold_area != ahead)
		turret_hold_area = ahead
		turret_hold_since = world.time
		turret_asked = FALSE
		bot_log(src, "the turrets in [ahead] are on - waiting short of the door for the AI to turn them off")
		bot_tally("held short of the AI's turrets")
	var/ai = bot_ai_can_open_doors() //goals/repair_damage.dm: an AI up and working
	if(ai && !turret_asked && world.time >= turret_hold_since + BOT_TURRET_ASK_AFTER && radio_works())
		turret_asked = TRUE
		say_after_typing(pick(";AI, turrets off in [ahead.name] please, I need to get through.", ";AI, could you turn the [ahead.name] turrets off? I'm coming in.", ";AI, turrets in [ahead.name], please."))
	if(ai && world.time < turret_hold_since + BOT_TURRET_HOLD)
		GLOB.bot_turret_waiters[WEAKREF(owner)] = list(ahead, world.time) //only while there's an AI to read it: nothing else clears it
		schedule_step(5)
		return TRUE
	bot_log(src, "giving up - the turrets in [ahead] are on [ai ? "and the AI hasn't turned them off" : "and there's no AI to turn them off"]")
	bot_tally("gave a walk up at the AI's turrets")
	last_path_fail_reason = "the turrets in [ahead] are on"
	turret_hold_area = null
	// The door into the room is no way through for a few minutes, as one it couldn't get past is: the next errand's route went through it
	// again, and on MetaStation an engineer stood 134 s at the Antechamber's door, giving up one errand after another (batch mule1 run4)
	var/turf/here = get_turf(owner)
	var/at = current_path.Find(here)
	for(var/i in (at + 1) to min(at + 3, current_path.len))
		var/obj/machinery/door/airlock/D = locate() in current_path[i]
		if(D)
			LAZYSET(failed_blockers, D, world.time + rand(BOT_TURRET_DOOR_REST_MIN, BOT_TURRET_DOOR_REST_MAX))
			break
	finish_pursuit(FALSE)
	return TRUE

/// The first room on `path` whose AI turrets are on with no AI to turn them off, not counting the room it's in. turret_hold() gives a walk
/// through one up at its door. With the satellite's turrets on and no AI, engineers still set off for APCs, tools and telecomms past the
/// Antechamber and gave each up at its door in turn: five in eleven minutes for one (Bot Shift night5 run1, Sam Delacroix), and a crowbar
/// six times for another (night4).
/datum/bot_brain/proc/turrets_shut_path(list/path)
	if(!length(path) || bot_ai_can_open_doors())
		return null
	var/area/in_room = get_area(owner)
	var/area/last
	for(var/turf/T as anything in path)
		var/area/A = T.loc
		if(A == last)
			continue
		last = A
		if(A != in_room && istype(A, /area/ai_monitored/turret_protected) && bot_live_ai_turrets(A))
			return A
	return null

/// The room with AI turrets on that the next tile or the one after it is in, if it isn't the room it's in
/datum/bot_brain/proc/turret_room_ahead()
	if(!current_path || !current_path.len)
		return null
	var/turf/here = get_turf(owner)
	var/area/in_room = get_area(owner)
	var/at = current_path.Find(here)
	for(var/i in (at + 1) to min(at + 2, current_path.len))
		var/turf/T = current_path[i]
		var/area/A = T.loc
		if(A != in_room && istype(A, /area/ai_monitored/turret_protected) && bot_live_ai_turrets(A))
			return A
	return null

#undef BOT_AI_TURRET_PANEL_REFRESH
#undef BOT_AI_TURRET_NEAR
#undef BOT_AI_TURRET_BACK_ON
#undef BOT_AI_TURRET_SAY_GAP
#undef BOT_TURRET_HOLD
#undef BOT_TURRET_ASK_AFTER
#undef BOT_TURRET_DOOR_REST_MIN
#undef BOT_TURRET_DOOR_REST_MAX
#undef BOT_TURRET_CHOKING
