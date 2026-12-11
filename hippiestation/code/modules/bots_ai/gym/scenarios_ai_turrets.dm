// The AI satellite's turrets (goals/silicon_ai_turrets.dm): a bot with business there holds short of a room whose AI turrets are on, and
// the AI turns them off for it. Bot Watch batch watch6 run10 (2026-12-03): the Chief Engineer's walk to telecomms went through the AI
// Satellite Antechamber, and its turrets fired electrodes at him 0.3 s after he opened its door.

/// An arena room that's a satellite room, its own power and gravity
/area/ai_monitored/turret_protected/aisat/bot_gym_room
	name = "Gym Satellite Room"
	requires_power = FALSE
	has_gravity = STANDARD_GRAVITY
	dynamic_lighting = DYNAMIC_LIGHTING_DISABLED

/// q the room, u its AI turret, p its turret panel, G where the bot's going (in the room)
/datum/bot_scenario/ai_turrets
	name = "turrets: AI turrets on in a room, no AI aboard: held short of the door and the walk given up, not walked into"
	desc = "A satellite room with an AI turret on, the bot's errand inside it, MiniSat access on its ID and no AI aboard. It stops short of the door and gives the walk up; it isn't shot."
	job = "Station Engineer"
	time_limit = 20 SECONDS
	layout = list(
		"#############",
		"#B......Dqqu#",
		"#.......#qpG#",
		"#############")
	var/area/ai_monitored/turret_protected/aisat/bot_gym_room/room
	var/obj/machinery/porta_turret/ai/turret
	var/obj/machinery/turretid/panel
	var/hurt = FALSE
	/// What its ID opens
	var/list/id_access = list(ACCESS_MINISAT, ACCESS_ENGINE)

/datum/bot_scenario/ai_turrets/setup()
	room = new
	var/list/room_turfs = markers["q"] + markers["u"] + markers["p"] + markers["G"]
	for(var/turf/T as anything in room_turfs)
		var/area/old_area = T.loc
		old_area.contents -= T
		room.contents += T
		T.change_area(old_area, room)
	turret = new(first_marker("u"))
	panel = new(first_marker("p"))
	panel.control_area = room
	panel.turrets = list(turret)
	turret.cp = panel
	panel.enabled = TRUE
	turret.setState(TRUE, FALSE)
	if("bot_ai_turret_panels_at" in GLOB.vars)
		GLOB.vars["bot_ai_turret_panels_at"] = -10000 //the AI's list of panels looked up again, this one on it

/datum/bot_scenario/ai_turrets/post_spawn()
	var/obj/item/card/id/C = new(bot)
	C.access = id_access.Copy()
	C.registered_name = bot.real_name
	bot.equip_to_slot_or_del(C, ITEM_SLOT_ID)

/datum/bot_scenario/ai_turrets/make_goal()
	return new /datum/bot_goal/walk_up_to(first_marker("G"))

/// Shot: hurt, worn down or knocked flat
/datum/bot_scenario/ai_turrets/proc/shot()
	if(bot.getStaminaLoss() > 0 || bot.getFireLoss() > 0 || bot.getBruteLoss() > 0 || bot.IsParalyzed() || bot.IsKnockdown())
		hurt = TRUE
	return hurt

/datum/bot_scenario/ai_turrets/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(shot())
		fail_reason = "the turrets shot it (at [bot_coord(get_turf(bot))])"
		return BOT_GYM_FAIL
	if(get_area(bot) == room)
		fail_reason = "walked into the room with its turrets on"
		return BOT_GYM_FAIL
	if(findtext(brain.last_path_fail_reason, "turrets"))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/ai_turrets/on_timeout()
	fail_reason = "never gave the walk up ([brain.last_path_fail_reason || "nothing given up"])"
	return BOT_GYM_FAIL

/datum/bot_scenario/ai_turrets/release_run()
	if(!QDELETED(panel))
		qdel(panel)
	if(!QDELETED(turret))
		qdel(turret)

/// Bot Shift night7 run8, Dana Petrov: a round of stops with one of them past the turrets, and the room with two doors. Each walk was given up
/// at a door and the next went by the other one. o another stop, outside.
/datum/bot_scenario/ai_turrets/round_stop
	name = "turrets: a round of stops with one in a room whose turrets are on and no AI aboard, it gives that stop up after one try"
	desc = "Two stops, one inside a satellite room with its turret on and two doors into it, no AI aboard. The walk to it is given up at the first door, and the round goes on to the other stop rather than trying the second door."
	layout = list(
		"#############",
		"#B......Dqqu#",
		"#.......#qpG#",
		"#o......Dqqq#",
		"#############")
	var/obj/machinery/computer/station_alert/inside
	var/obj/machinery/computer/station_alert/outside

/datum/bot_scenario/ai_turrets/round_stop/setup()
	..()
	inside = new(first_marker("G"))
	outside = new(first_marker("o"))

/datum/bot_scenario/ai_turrets/round_stop/make_goal()
	return new /datum/bot_goal/job_round(list(inside, outside))

/datum/bot_scenario/ai_turrets/round_stop/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(shot())
		fail_reason = "the turrets shot it (at [bot_coord(get_turf(bot))])"
		return BOT_GYM_FAIL
	var/turned_back = 0
	for(var/line in transcript)
		if(findtext(line, "giving up - the turrets in"))
			turned_back++
	if(turned_back > 1)
		fail_reason = "set off for the stop past the turrets [turned_back] times"
		return BOT_GYM_FAIL
	return bot_transcript_said("goal /datum/bot_goal/job_round succeeded") ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/ai_turrets/round_stop/release_run()
	for(var/obj/machinery/M in list(inside, outside))
		if(!QDELETED(M))
			qdel(M)
	return ..()

/// Choking, no AI aboard: on through the turrets, stunned rather than suffocated. Batch mule1 run12 (2026-12-03): two engineers shut in
/// MetaStation's telecomms with its air going held at the Antechamber's turrets, their way out, till they suffocated.
/datum/bot_scenario/ai_turrets/choking
	name = "turrets: choking, with no AI aboard, it goes on through a room with its turrets on rather than wait short of it"
	desc = "The same room, no AI aboard, the bot short of breath (oxygen loss 40). It goes on in, turrets or not, rather than hold short of the door and give the walk up."

/datum/bot_scenario/ai_turrets/choking/post_spawn()
	..()
	bot.adjustOxyLoss(40)

/datum/bot_scenario/ai_turrets/choking/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(findtext(brain.last_path_fail_reason, "turrets"))
		fail_reason = "held short of the turrets choking, and gave the walk up"
		return BOT_GYM_FAIL
	if(get_area(bot) == room)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/ai_turrets/choking/on_timeout()
	fail_reason = "never went in ([brain.last_path_fail_reason || "no give-up"])"
	return BOT_GYM_FAIL

/// Bot Shift night5 run1 (Sam Delacroix) and night6 run12 (Remy Thackeray): the satellite's turrets on and no AI, and engineers still set off
/// for APCs past the Antechamber, giving each up at its door in turn.
/datum/bot_scenario/ai_turrets/not_planned
	name = "turrets: with a room's turrets on and no AI aboard, an errand in it counts as out of reach"
	desc = "The same room, no AI aboard. The spot inside it isn't somewhere the bot can walk to (can_walk_lawfully_to()) while its turret is on, so no errand is planned there. With the turret off it is."
	time_limit = 10 SECONDS
	/// When the turret was turned off, after the first look
	var/off_at = 0

/datum/bot_scenario/ai_turrets/not_planned/make_goal()
	return null

/datum/bot_scenario/ai_turrets/not_planned/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!off_at)
		if(brain.can_walk_lawfully_to(first_marker("G")))
			fail_reason = "counts the spot in the room as somewhere to walk to, with its turret on and no AI aboard"
			return BOT_GYM_FAIL
		turret.setState(FALSE, FALSE)
		off_at = world.time
		return BOT_GYM_PENDING
	if(world.time <= off_at) //the turret answer is kept for the tick (bot_live_ai_turrets())
		return BOT_GYM_PENDING
	if(!brain.can_walk_lawfully_to(first_marker("G")))
		fail_reason = "SETUP: no way to the spot in the room with its turret off either"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// The AI aboard: it turns the room's turrets off for the bot, and back on once it's gone. A bot AI made for the run: station-wide, never
/// with the rest, as an AI answers every arena.
/datum/bot_scenario/ai_turrets/with_ai
	name = "turrets: the AI turns a satellite room's turrets off for an engineer with business there, and back on after"
	desc = "The same room, an AI aboard. The engineer stops short of the door, the AI turns the turrets off, it walks in unhurt to its spot, and once it's gone (moved off) the AI turns them back on within a minute."
	station_wide = TRUE
	time_limit = 70 SECONDS
	var/mob/living/silicon/ai/ai
	/// When the bot was taken away, once it had got there
	var/gone_at = 0

/datum/bot_scenario/ai_turrets/with_ai/post_spawn()
	..()
	ai = bot_make_silicon("AI") //goals/silicon.dm: as a round makes one, at the station's AI landmark
	if(!ai)
		log_line("no AI could be made")
		return
	new /datum/bot_silicon/ai(ai)

/datum/bot_scenario/ai_turrets/with_ai/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!ai)
		fail_reason = "no AI could be made"
		return BOT_GYM_FAIL
	if(gone_at)
		if(panel.enabled && turret.on)
			log_line("turrets back on [round((world.time - gone_at) / 10)] s after it left")
			return BOT_GYM_PASS
		return BOT_GYM_PENDING
	if(shot())
		fail_reason = "the turrets shot it (at [bot_coord(get_turf(bot))], turrets [panel.enabled ? "on" : "off"])"
		return BOT_GYM_FAIL
	// The turret looks every two seconds, and a gym bot crosses the room in one: in the room with them on is the failure, shot or not
	if(get_area(bot) == room && panel.enabled && turret.on)
		fail_reason = "walked into the room with its turrets on"
		return BOT_GYM_FAIL
	if(findtext(brain.last_path_fail_reason, "turrets"))
		fail_reason = "gave the walk up at the turrets with the AI aboard"
		return BOT_GYM_FAIL
	if(get_dist(bot, first_marker("G")) <= 1)
		log_line("there, unhurt; turrets [panel.enabled ? "on" : "off"]")
		gone_at = world.time
		brain.drop_goals("left the room")
		bot.forceMove(first_marker("B")) //off out of the room, ten tiles from the turret: the AI's turn to put them back on
		return BOT_GYM_PENDING
	return BOT_GYM_PENDING

/// Once it's been and gone, no more errands there: the gym gave the walk again, and it went straight back in
/datum/bot_scenario/ai_turrets/with_ai/make_goal()
	return gone_at ? null : ..()

/datum/bot_scenario/ai_turrets/with_ai/on_timeout()
	if(gone_at)
		fail_reason = "the AI never turned the turrets back on after it left"
	else
		fail_reason = "never got to its spot ([brain.last_path_fail_reason || "no give-up"]; turrets [panel.enabled ? "on" : "off"])"
	return BOT_GYM_FAIL

/datum/bot_scenario/ai_turrets/with_ai/release_run()
	if(!QDELETED(ai))
		qdel(ai)
	return ..()

/// MetaStation's Antechamber: its door opens for construction access, and engineers go through it to telecomms with no MiniSat access.
/// Batch mule1 (2026-12-03): the AI let in only MiniSat access, and they gave their telecomms rounds up at its door, 14 times in six shifts.
/// Station-wide, by name alone: "the AI lets an engineer".
/datum/bot_scenario/ai_turrets/with_ai/door_access
	name = "turrets: the AI lets an engineer through a room whose door opens for it, with no MiniSat access"
	desc = "The same room with its door in it, opening for construction access, and an engineer with only that. The AI turns the turrets off for it, as its ID opens the room, and back on after."
	id_access = list(ACCESS_CONSTRUCTION)

/datum/bot_scenario/ai_turrets/with_ai/door_access/setup()
	..()
	var/turf/T = first_marker("D")
	var/area/old_area = T.loc
	old_area.contents -= T
	room.contents += T
	T.change_area(old_area, room)
	var/obj/machinery/door/airlock/door = locate() in T
	door.req_one_access = list(ACCESS_CONSTRUCTION, ACCESS_HEADS) //as MetaStation's "MiniSat Antechamber"
