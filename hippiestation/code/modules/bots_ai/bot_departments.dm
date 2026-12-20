// Departments: whose room it is, who's let in, and what the staff do about it.
//
//  - Every department knows its own blast doors and shutters (bot_panels()): what each button works, and what that's for. Doors onto
//    space are kept shut as a matter of good practice, in Engineering and the heads' offices. With a threat about, the staff drop their
//    department's lockdown and shutters, and lift them once it's over. The Bridge shuts when the round's gone bad anywhere. Security
//    keeps the armory shut as a matter of routine. An intruder who won't leave can be shut in until Security gets there. Xenobiology
//    seals up when a slime gets out. How keen a bot is on any of it is its strictness, or being paranoid.
//  - Engineering gets broken into for its gloves, by greytiders and powergamers, and role-hoppers who've got a use for them
//    (/datum/bot_goal/tide/raid). Hacking a door leaves it bolted open. Breaking in isn't valid: the staff order them out and call it
//    in, and only Security lays a hand on them. Nobody but the engineers goes near the engine, and they take it very badly when
//    somebody does: one call and they go and stand over it.
//  - A department with a door bolted open is an open department. That's the raiders' doing, or the staff's: the easygoing ones in Science
//    and Medical do it themselves. The crew wander in to use the place. The strict ones put the door right and throw everybody out.

#define BOT_PANEL_SPACE "space"
#define BOT_PANEL_LOCKDOWN "lockdown"
#define BOT_PANEL_SHUTTERS "shutters"
#define BOT_PANEL_CONTAINMENT "containment"
/// How old a sighting of somebody dangerous can be and still be a reason to keep the doors shut.
#define BOT_THREAT_MEMORY (2 MINUTES)
/// How long doors that were shut for somebody dangerous stay shut after the last sighting of them, before anybody opens them again. Longer
/// than the memory above, which is what decides whether to shut: a wanted person lost to sight for two minutes and seen again a few seconds
/// after the doors went up had the Council Chamber's blast doors going up and down for the whole shift (panel_opinion()).
#define BOT_PANEL_CALM (4 MINUTES)
/// The longest anybody's kept shut in for Security.
#define BOT_TRAP_LENGTH (3 MINUTES)
/// The least time between one working of a set of doors and the next. A captain flapped their office shutters for a quarter of an hour
/// as one suspect after another came and went on the records.
#define BOT_PANEL_REST (90 SECONDS)
/// The least time between one routine shut of the armory's shutters and the next, when nothing's the matter (panel_wanting_attention()).
#define BOT_ARMORY_ROUTINE_REST (10 MINUTES)
/// How long engineers stay stood over the engine.
#define BOT_ENGINE_WATCH (45 SECONDS)
/// How long into the round before anybody starts breaking in.
#define BOT_RAID_SETTLE_IN (6 MINUTES)
/// Between one look at which departments are open and the next.
#define BOT_OPEN_DEPT_REFRESH (30 SECONDS)
/// Strictness below which a department's staff don't mind who's in it, and at which they'd rather it was locked.
#define BOT_EASYGOING 0.3
#define BOT_STRICT 0.6

/// Who a room belongs to, past whether it's staff-only (bot_staff_of(), bot_witness.dm). Checked with istype, so the first match.
GLOBAL_LIST_INIT(bot_department_areas, list(
	/area/engine = "engineering",
	/area/storage/tech = "engineering",
	/area/medical = "medical",
	/area/science = "science",
	/area/ai_monitored/security = "security",
	/area/security = "security",
	/area/bridge = "command",
	/area/crew_quarters/heads = "command",
	/area/quartermaster = "supply",
))

/// Words in a button's name that mean it's nothing to do with this: the buttons that vent, launch, load, or are there for the machinery.
GLOBAL_LIST_INIT(bot_panel_leave_alone, list("vent", "loading", "conveyor", "disposal", "mech bay", "experimentor", "justice", "transfer",
	"execution", "storage", "cell ", "test chamber", "cargo", "gateway", "commissary", "teleport", "ai ", "construction", "auxiliary",
	"labor", "nanite", "custodial", "blast door control a", "blast door control b", "blast door control c", "radiation", "chamber shutters"))

/// Rooms a trespasser would really have to answer for.
GLOBAL_LIST_INIT(bot_high_security_areas, typecacheof(list(/area/bridge, /area/crew_quarters/heads, /area/ai_monitored, /area/security)))
GLOBAL_LIST_INIT(bot_dangerous_areas, typecacheof(list(/area/engine, /area/science/mixing, /area/science/xenobiology)))

/// What's bolted open: department -> one of the doors.
GLOBAL_LIST_EMPTY(bot_open_departments)
GLOBAL_VAR_INIT(bot_open_departments_at, 0)

/mob/living/carbon/human
	/// When they last forced a door, for what the charge is (bot_trespass_charge()).
	var/bot_broke_in_at = 0

/datum/bot_brain
	/// When the engine was last reported in danger, and whether it's been looked at.
	var/engine_alarm_at = 0
	/// When it'll next think about propping a door open or putting one right.
	var/next_door_work = 0

/proc/bot_department_of(area/A)
	var/area/bot_gym/arena = A
	if(istype(arena))
		return arena.department
	for(var/area_type in GLOB.bot_department_areas)
		if(istype(A, area_type))
			return GLOB.bot_department_areas[area_type]
	return null

/proc/bot_positions_of(department)
	switch(department)
		if("engineering")
			return GLOB.engineering_positions
		if("medical")
			return GLOB.medical_positions
		if("science")
			return GLOB.science_positions
		if("security")
			return GLOB.security_positions
		if("command")
			return GLOB.command_positions
		if("supply")
			return GLOB.supply_positions
	return list()

/// The department a bot works for. A head's is their own, the Bridge being everybody's.
/datum/bot_brain/proc/my_departments()
	. = list()
	var/role = work_role()
	for(var/department in list("engineering", "medical", "science", "security", "command", "supply"))
		if(role in bot_positions_of(department))
			. += department

/// What being here without leave comes to, for somebody who's forced their way in or hasn't.
/proc/bot_trespass_charge(area/A, broke_in)
	if(is_type_in_typecache(A, GLOB.bot_high_security_areas))
		return broke_in ? "Breaking into a High Security Area" : "Trespassing in a High Security Area"
	if(is_type_in_typecache(A, GLOB.bot_dangerous_areas))
		return broke_in ? "Breaking into a Dangerous Area" : "Trespassing in a Dangerous Area"
	return broke_in ? "Breaking and Entering" : "Trespassing"

// ---------------------------------------------------------------------------------------------
// Blast doors and shutters
// ---------------------------------------------------------------------------------------------

/// One set of doors on one id, and the buttons that work them.
/datum/bot_panel
	var/id
	var/name
	var/kind
	var/department
	var/list/buttons = list()
	var/list/doors = list()
	/// Whether they stand open in the normal way of things.
	var/open_normally = FALSE
	/// Shut because of something that's going on, and so to be opened again.
	var/shut_for_threat = FALSE
	/// Somebody shut in by this, as a weakref, and when.
	var/datum/weakref/holding
	var/holding_since = 0
	/// When these doors last moved.
	var/last_worked = -BOT_PANEL_REST
	/// Whether any of them is in a doorway people walk through (bot_panels()), not over a window. Shutting one of those shuts whoever's inside in.
	var/walkway = FALSE

/// Whether any of its doors stands in a doorway, with no window or grille on the turf (a window spawner's have been made by round start).
/// The Bridge's "Bridge Blast Door Control" works the shutters over its windows onto space and the shutters at the corridor ends too.
/datum/bot_panel/proc/has_doorway()
	for(var/obj/machinery/door/poddoor/D as anything in doors)
		if(!QDELETED(D) && !(locate(/obj/structure/window) in D.loc) && !(locate(/obj/structure/grille) in D.loc))
			return TRUE
	return FALSE

/// Whether it's worked the way a lockdown is: for a threat, and lifted after. A blast door control by its name, or a space panel with a doorway
/// among its doors, which shuts people in whatever it was put down for.
/datum/bot_panel/proc/lockdown_like()
	return kind == BOT_PANEL_LOCKDOWN || (kind == BOT_PANEL_SPACE && walkway)

/datum/bot_panel/proc/is_shut()
	for(var/obj/machinery/door/poddoor/D as anything in doors)
		if(!QDELETED(D))
			return D.density
	return FALSE

/datum/bot_panel/proc/moving()
	for(var/obj/machinery/door/poddoor/D as anything in doors)
		if(!QDELETED(D) && D.operating)
			return TRUE
	return FALSE

/// A working button of this set that this bot's ID works. One in the room the doors close off is the last choice, unless it's in that
/// room already: Hippie's armory has one inside and one in the Warden's office, and the Warden shut the shutters from the inner one
/// 5-6 times in the first ten minutes (bm5_ev1 runs 3, 5, 7, 9, 11), standing in the armory behind them, and pressed it again to get out.
/datum/bot_panel/proc/button_for(datum/bot_brain/bot)
	var/area/closed_off = length(doors) ? get_area(doors[1]) : null
	var/obj/machinery/button/door/inside
	for(var/obj/machinery/button/door/B as anything in buttons)
		if(!QDELETED(B) && B.z == bot.owner.z && !B.panel_open && !(B.stat & (NOPOWER|BROKEN)) && B.allowed(bot.owner) && !bot.taken_by_another(B))
			if(closed_off && get_area(B) == closed_off && get_area(bot.owner) != closed_off)
				inside ||= B
				continue
			return B
	return inside

/proc/bot_panel_kind(name, faces_space)
	var/lower = lowertext(name)
	for(var/word in GLOB.bot_panel_leave_alone)
		if(findtext(lower, word))
			return null
	if(findtext(lower, "containment"))
		return BOT_PANEL_CONTAINMENT
	if(faces_space)
		return BOT_PANEL_SPACE
	if(findtext(lower, "lockdown") || findtext(lower, "biohazard") || findtext(lower, "blast"))
		return BOT_PANEL_LOCKDOWN
	if(findtext(lower, "shutter") || findtext(lower, "privacy"))
		return BOT_PANEL_SHUTTERS
	return null

/// id -> panel. What one remembers has to outlast a button being added. A global, not a static in bot_panels(), so a door or a button
/// that's destroyed can take itself off (below): a panel only lists its parts again when the count of buttons changes, so a blown-up
/// blast door stayed on its panel, out of sight of the hunt for what held it (statics aren't anywhere it looks), and was a hard delete.
GLOBAL_LIST_EMPTY(bot_panels_known)

/proc/bot_forget_door_part(obj/machinery/part)
	for(var/id in GLOB.bot_panels_known)
		var/datum/bot_panel/P = GLOB.bot_panels_known[id]
		P.doors -= part
		P.buttons -= part
	for(var/id in GLOB.bot_door_button_cache) //bot_doors.dm
		var/list/buttons = GLOB.bot_door_button_cache[id]
		buttons -= part

/obj/machinery/door/poddoor/Destroy()
	bot_forget_door_part(src)
	return ..()

/obj/machinery/button/door/Destroy()
	bot_forget_door_part(src)
	return ..()

/// Every set of doors that's anybody's business, worked out once.
/proc/bot_panels()
	var/static/list/panels
	var/static/buttons_seen = 0
	var/list/known = GLOB.bot_panels_known
	var/list/all_buttons = bot_instances_of(/obj/machinery/button/door)
	if(panels && buttons_seen == length(all_buttons) && !GLOB.bot_gym_running)
		return panels
	buttons_seen = length(all_buttons)
	panels = list()
	var/list/by_id = list()
	for(var/obj/machinery/button/door/B as anything in all_buttons)
		if(QDELETED(B) || B.normaldoorcontrol || !B.id)
			continue
		var/datum/bot_panel/P = by_id["[B.id]"]
		if(!P)
			P = known["[B.id]"]
			if(!P)
				P = new
				P.id = B.id
				P.name = B.name
				known["[B.id]"] = P
			P.buttons = list()
			P.doors = list()
			by_id["[B.id]"] = P
		P.buttons += B
	for(var/obj/machinery/door/poddoor/D as anything in bot_instances_of(/obj/machinery/door/poddoor))
		var/datum/bot_panel/P = by_id["[D.id]"]
		if(P && !QDELETED(D))
			P.doors += D
	for(var/id in by_id)
		var/datum/bot_panel/P = by_id[id]
		if(!length(P.doors))
			continue
		var/faces_space = FALSE
		for(var/obj/machinery/door/poddoor/D as anything in P.doors)
			P.open_normally = P.open_normally || !D.density
			P.department = P.department || bot_department_of(get_area(D))
			for(var/direction in GLOB.cardinals)
				faces_space = faces_space || isspaceturf(get_step(D, direction))
		P.kind = bot_panel_kind(P.name, faces_space)
		P.walkway = P.has_doorway()
		// Engineering's plain shutters are part of the engine, there to take a beam or a blast. Nobody drops those for a visitor.
		if(P.kind == BOT_PANEL_SHUTTERS && P.department == "engineering")
			P.kind = null
		if(P.kind && P.department)
			panels += P
	return panels

/// The panels of the departments this bot works in.
/datum/bot_brain/proc/my_panels()
	. = list()
	var/list/mine = my_departments()
	if(!length(mine))
		return
	for(var/datum/bot_panel/P as anything in bot_panels())
		if(P.department in mine)
			. += P

/// Somebody dangerous, seen lately in one of these departments, or anywhere at all for a null list. Null if there's nobody.
/datum/bot_brain/proc/threat_in(list/departments, memory = BOT_THREAT_MEMORY)
	for(var/datum/weakref/ref as anything in GLOB.bot_security_wanted)
		var/mob/living/carbon/human/H = ref.resolve()
		var/datum/bot_wanted/W = GLOB.bot_security_wanted[ref]
		if(!H || H.stat == DEAD || H.handcuffed || W.severity < BOT_CRIME_MAJOR || !W.last_seen || world.time > W.last_seen_at + memory)
			continue
		if(gym_run && get_area(W.last_seen) != get_area(owner))
			continue //somebody else's arena
		if(!departments || (bot_department_of(get_area(W.last_seen)) in departments))
			return H
	return null

/// A slime outside the pens, where this bot can see it.
/datum/bot_brain/proc/sees_loose_slime()
	for(var/mob/living/simple_animal/slime/S in view(BOT_SIGHT_RANGE, owner))
		if(S.stat != DEAD && !GLOB.bot_hazard_turfs[get_turf(S)])
			return TRUE
	return FALSE

/// What this bot thinks of these doors: TRUE shut, FALSE open, null nothing either way.
/datum/bot_brain/proc/panel_opinion(datum/bot_panel/P, mob/living/threat)
	var/keen = strictness >= 0.5 || is_paranoid()
	switch(P.kind)
		if(BOT_PANEL_SPACE)
			// Good practice for the shutters over windows onto space. Not for a panel with a doorway among its doors: the Bridge's "Bridge Blast
			// Door Control" is one, a keen bot shut it with the rest of the Bridge's staff inside and its own button inside as well, and
			// that was most of the 473 "can somebody let me out" calls in batch bm5_ev1 (81 closes of the Bridge's doors in 12 shifts, the first
			// within two minutes of the start). Those go the way a lockdown does, for a threat, below.
			if(!P.walkway)
				return keen ? TRUE : null
		if(BOT_PANEL_CONTAINMENT)
			if(sees_loose_slime())
				return TRUE
			return P.shut_for_threat ? FALSE : null
	if(!P.open_normally)
		return null
	var/datum/weakref/ref = P.holding
	if(ref)
		var/mob/living/carbon/human/H = ref.resolve()
		if(H && !H.handcuffed && H.stat != DEAD && world.time < P.holding_since + BOT_TRAP_LENGTH && !officer_in_sight())
			return TRUE
		P.holding = null
		return FALSE
	if(threat)
		// A suit at large: the heads and the Warden drop them whatever their nature.
		if(bot_in_nanosuit(threat) && ((work_role() in GLOB.command_positions) || work_role() == "Warden"))
			return TRUE
		return keen ? TRUE : null
	// The armory's a matter of routine, and that's the Warden's.
	if(P.department == "security" && work_role() == "Warden" && length(P.doors) && bot_is_armory_area(get_area(P.doors[1]))) //length(): doors blown out
		return TRUE
	// Shut for a threat, they stay shut until it's gone: arrested, dead, or not heard of for BOT_PANEL_CALM. The bots that work a panel each
	// had their own mind about it: one shut the Council Chamber's blast doors for a wanted person, the next, seeing the sighting two minutes
	// old, opened them, and the sighting after that shut them again, five seconds apart (bm5_ev1 runs 2, 6, 8, 10 and 12).
	if(P.shut_for_threat && !threat_in(P.department == "command" ? null : my_departments(), BOT_PANEL_CALM))
		return FALSE
	return null

/// Whether it can see an officer: one who'll take over from it, so a trespasser shut in for Security needn't be held any longer.
/datum/bot_brain/proc/officer_in_sight()
	for(var/mob/living/carbon/human/H in view(BOT_SIGHT_RANGE, owner))
		if(H != owner && H.stat == CONSCIOUS && bot_is_officer(H))
			return TRUE
	return FALSE

/// The first of its doors that isn't how it thinks it should be, and that it can do something about.
/datum/bot_brain/proc/panel_wanting_attention()
	var/list/panels = my_panels()
	if(!length(panels))
		return null
	var/list/mine = my_departments()
	var/mob/living/here = threat_in(mine)
	// The Bridge shuts for trouble anywhere, and the Brig and the armory for somebody in a nanosuit anywhere (the user's ruling, 2026-11-04).
	var/mob/living/anywhere = (("command" in mine) || ("security" in mine)) ? threat_in(null) : null
	for(var/datum/bot_panel/P as anything in panels)
		if(world.time < P.last_worked + BOT_PANEL_REST)
			continue
		// The armory's routine shut isn't a thing to do over again every few minutes: its only button is inside, so each one was a trip in,
		// the shutters down behind the Warden, and a trip back out by the same button (armory_round, opened to leave): batch bm5_ev1 had 77
		// shuts and 43 opens of "Door Shutters" in 12 shifts, run3's Ollie Strand every 100 s for ten minutes.
		if(P.last_worked >= 0 && world.time < P.last_worked + BOT_ARMORY_ROUTINE_REST && P.department == "security" && length(P.doors) && istype(get_area(P.doors[1]), /area/ai_monitored/security/armory) && !(here || anywhere))
			continue
		var/mob/living/threat = here
		if(P.lockdown_like() && (P.department == "command" || (P.department == "security" && bot_in_nanosuit(anywhere))))
			threat = anywhere
		if(threat && bot_armory_authorised() && P.department == "security" && length(P.doors) && bot_is_armory_area(get_area(P.doors[1]))) //length(): a panel whose doors have all been blown out
			threat = null //red alert: the armory opens for the officers to arm up (goals/security_tactics.dm)
		var/shut = panel_opinion(P, threat)
		if(isnull(shut) || shut == P.is_shut() || P.moving())
			continue
		var/obj/machinery/button/door/B = P.button_for(src)
		if(B && can_walk_lawfully_to(B))
			return P
	return null

/datum/bot_duty/blast_doors
	name = "seeing to the blast doors"
	tier = BOT_DUTY_URGENT
	priority = 18
	interval_min = 150
	interval_max = 300

/datum/bot_duty/blast_doors/try_start(datum/bot_brain/bot)
	var/datum/bot_panel/P = bot.panel_wanting_attention()
	return P ? bot.assign_goal(new /datum/bot_goal/work_panel(P)) : FALSE

/datum/bot_goal/work_panel
	lawful = TRUE
	exclusive = TRUE
	doing = "seeing to the blast doors"
	var/datum/bot_panel/panel

/datum/bot_goal/work_panel/New(datum/bot_panel/P)
	. = ..()
	panel = P

/datum/bot_goal/work_panel/resolve_target(datum/bot_brain/bot)
	target = panel.button_for(bot)

/datum/bot_goal/work_panel/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/work_panel(panel))
	return list(S)

/datum/bot_step/paced/work_panel
	max_clicks = 3
	var/datum/bot_panel/panel
	var/shutting = FALSE

/datum/bot_step/paced/work_panel/New(datum/bot_panel/P)
	. = ..()
	panel = P

/datum/bot_step/paced/work_panel/start(datum/bot_brain/bot)
	shutting = !panel.is_shut()
	return bot.owner.Adjacent(bot.current_goal?.target)

/datum/bot_step/paced/work_panel/do_click(datum/bot_brain/bot)
	var/obj/machinery/button/door/B = bot.current_goal?.target
	if(QDELETED(B) || !bot.owner.Adjacent(B) || panel.is_shut() == shutting)
		return FALSE
	if(panel.moving())
		wait_for = 5
		return TRUE
	bot.press_door_button(B)
	wait_for = 12
	clicks++
	return TRUE

/datum/bot_step/paced/work_panel/finish(datum/bot_brain/bot)
	if(panel.is_shut() != shutting)
		return GOAL_STEP_FAIL
	panel.shut_for_threat = shutting && (panel.kind != BOT_PANEL_SPACE || panel.walkway)
	panel.last_worked = world.time
	// Shut in by its own hand, with the button beside it: it knows, and its routes go out through those doors by the button (bot_doors.dm).
	// The quick look for being shut in stops at 60 tiles and the Bridge is bigger, so it waited on the once-a-minute wide one: in the user's
	// Captain round (round-20.37.50) the HoS dropped the Bridge's blast doors from inside and every errand came back "no path" for a minute
	// and a half, the fight in Chemistry with the Captain one of them.
	var/lockdown_like = panel.lockdown_like()
	if(shutting && lockdown_like)
		bot.is_shut_in(TRUE)
	bot_log(bot, "[shutting ? "shut" : "opened"] [panel.name]")
	bot_tally(shutting ? "doors shut" : "doors opened")
	if(lockdown_like)
		// What a person says pressing it, not the machine's label read out ("Atmospherics Lockdown: going down.", seven times in a shift)
		var/dept = replacetext(replacetext(panel.name, " Lockdown", ""), " Blast Door Control", "")
		bot_say(bot.owner, ";[shutting ? bot_fresh_pick(bot, list("[dept] lockdown, going down.", "Locking down [dept].", "[dept]'s shutters are coming down.", "Lockdown on [dept], stay clear.")) : bot_fresh_pick(bot, list("[dept] lockdown's lifted.", "Opening [dept] back up.", "[dept]'s shutters are up."))]")
	return GOAL_STEP_SUCCESS

/// Somebody who won't leave, and shutters within reach: they can wait for Security in here.
/datum/bot_brain/proc/shut_them_in(mob/living/carbon/human/H)
	if(strictness < 0.5 && !is_paranoid())
		return FALSE
	var/area/there = get_area(H)
	for(var/datum/bot_panel/P as anything in my_panels())
		if(!length(P.doors) || P.is_shut() || P.moving() || !P.open_normally || (!P.lockdown_like() && P.kind != BOT_PANEL_SHUTTERS))
			continue
		var/obj/machinery/door/poddoor/D = P.doors[1]
		if(get_area(D) != there && get_dist(D, H) > 6)
			continue
		var/obj/machinery/button/door/B = P.button_for(src)
		if(!B || get_dist(owner, B) > 10 || !can_walk_lawfully_to(B))
			continue
		P.holding = WEAKREF(H)
		P.holding_since = world.time
		if(assign_goal(new /datum/bot_goal/work_panel(P)))
			bot_tally("shut somebody in")
			return TRUE
		P.holding = null
	return FALSE

// ---------------------------------------------------------------------------------------------
// The engine
// ---------------------------------------------------------------------------------------------

/// Whether somebody being here is somebody near the engine. Engineers aren't having it.
/proc/bot_near_the_engine(atom/A)
	var/area/where = get_area(A)
	return istype(where, /area/engine) && !istype(where, /area/engine/break_room) && !istype(where, /area/engine/atmos)

/// Word goes round the engineers: the first thing any of them does is go and look at the engine.
/proc/bot_sound_engine_alarm()
	var/list/engineers = list()
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(B.work_role() in GLOB.engineering_positions)
			B.engine_alarm_at = world.time
			engineers += B
	// The word went round the engineers, and whoever's near the engine knows
	bot_news("somebody's been messing about near the engine", null, GLOB.main_supermatter_engine, 20, engineers)

/datum/bot_duty/check_the_engine
	name = "checking on the engine"
	tier = BOT_DUTY_URGENT
	priority = 22
	interval_min = 30
	interval_max = 80

/datum/bot_duty/check_the_engine/applies_to(datum/bot_brain/bot)
	return bot.work_role() in GLOB.engineering_positions

/// When an engineer next goes and has a look at the running tesla, on its rounds.
GLOBAL_VAR_INIT(bot_next_engine_look, 0)

/datum/bot_duty/check_the_engine/try_start(datum/bot_brain/bot)
	var/turf/tesla = bot_caged_tesla_site() //goals/setup_tesla_engine.dm
	// A lit supermatter's looked in on as well, at its cooling loop: a saboteur switching the pumps off one by one is caught at it by
	// an engineer who's there (bot_witness_sabotage()), and nothing else saves the crystal (the user's ruling, 2026-11-07).
	var/obj/machinery/power/supermatter_crystal/crystal = tesla ? null : bot.station_crystal() //goals/setup_supermatter.dm
	if(crystal && crystal.power < 100)
		crystal = null
	var/on_rounds = FALSE
	if(!bot.engine_alarm_at || world.time > bot.engine_alarm_at + 2 MINUTES)
		// Now and then one goes and looks at a running tesla anyway: an emitter somebody's switched off is seen, not known
		// (bot_emitter_trouble()), and in a Bot Shift nobody went near one in the five minutes a saboteur's field took to fail.
		if((!tesla && !crystal) || bot.saboteur || world.time < GLOB.bot_next_engine_look || !prob(25))
			return FALSE
		on_rounds = TRUE
	bot.engine_alarm_at = 0
	if(crystal)
		var/obj/machinery/atmospherics/components/binary/pump/loop_pump
		for(var/obj/machinery/atmospherics/components/binary/pump/P as anything in bot_instances_of(/obj/machinery/atmospherics/components/binary/pump))
			if(P.z != crystal.z || get_dist(crystal, P) > 22 || !bot.sm_loop_pump(P) || bot_in_crystal_rads(P))
				continue
			if(!loop_pump || get_dist(bot.owner, P) < get_dist(bot.owner, loop_pump))
				loop_pump = P
		if(!loop_pump || !bot.can_walk_lawfully_to(loop_pump) || !bot.assign_goal(new /datum/bot_goal/stand_over_engine(loop_pump)))
			if(on_rounds)
				GLOB.bot_next_engine_look = world.time + 30 SECONDS
			return FALSE
		if(on_rounds)
			GLOB.bot_next_engine_look = world.time + rand(3 MINUTES, 6 MINUTES)
		bot_tally("engine checked")
		return TRUE
	var/obj/machinery/power/emitter/nearest
	for(var/obj/machinery/power/emitter/E as anything in bot_instances_of(/obj/machinery/power/emitter))
		// The engine's own, welded down by it: the nearest was as often as not a spare in Secure Storage behind a sealed door, the walk
		// there failed, and with the next look put off each time no engineer looked in on a running tesla in three shifts.
		if(tesla && (E.z != tesla.z || get_dist(E, tesla) > 40 || !istype(E, /obj/machinery/power/emitter/anchored) || E.state != 2)) //BOT_ENGINE_LOCAL_REACH; EMITTER_WELDED
			continue
		if(E.z == bot.owner.z && (!nearest || get_dist(bot.owner, E) < get_dist(bot.owner, nearest)))
			nearest = E
	if(!nearest || !bot.can_walk_lawfully_to(nearest) || !bot.assign_goal(new /datum/bot_goal/stand_over_engine(nearest)))
		if(on_rounds)
			GLOB.bot_next_engine_look = world.time + 30 SECONDS //somebody else, shortly
		return FALSE
	if(on_rounds)
		GLOB.bot_next_engine_look = world.time + rand(3 MINUTES, 6 MINUTES)
	bot_tally("engine checked")
	return TRUE

/// Over there, and it stays until it's happy.
/datum/bot_goal/stand_over_engine
	lawful = TRUE
	doing = "keeping an eye on the engine"
	/// For an emitter: the tile beside it (not in front of its muzzle) it watches from.
	var/turf/watch_spot

/datum/bot_goal/stand_over_engine/New(atom/A)
	. = ..()
	target = A

/datum/bot_goal/stand_over_engine/resolve_target(datum/bot_brain/bot)
	if(QDELETED(target))
		target = null
		return
	// An emitter is looked at from a side of it (goals/setup_tesla_engine.dm), never from in front of its muzzle: nearest to the engineer was
	// often the muzzle tile, and it stood there for the whole watch (fin1205c run9, Alexis Byrne: five beams in six seconds, dead). With no side
	// to be had there's nothing to look at it from.
	var/obj/machinery/power/emitter/E = target
	if(istype(E))
		watch_spot = bot.emitter_side_to_stand(E, get_step(E, E.dir), lawful)
		if(!watch_spot)
			target = null

/datum/bot_goal/stand_over_engine/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	var/datum/bot_step/move_to/walk = new
	walk.step_target = watch_spot //null for anything but an emitter: the nearest tile
	S.steps = list(walk, new /datum/bot_step/paced/watch_engine())
	return list(S)

/datum/bot_step/paced/watch_engine
	var/ends_at = 0

/datum/bot_step/paced/watch_engine/start(datum/bot_brain/bot)
	ends_at = world.time + BOT_ENGINE_WATCH
	return TRUE

/datum/bot_step/paced/watch_engine/do_click(datum/bot_brain/bot)
	if(world.time > ends_at)
		return FALSE
	if(bot.try_step_out_of_beam()) //a beam that's come on under it while it watches: out of the line, as it does between goals (bot_hazards.dm)
		wait_for = 10
		return TRUE
	bot.idle_fidget()
	wait_for = 20
	return TRUE

/datum/bot_step/paced/watch_engine/finish(datum/bot_brain/bot)
	bot_say(bot.owner, pick(":e Engine's fine. Nobody's touched it.", ":e All good at the engine. Keep people out of here.", ":e Nothing's been touched down here."))
	return GOAL_STEP_SUCCESS

// ---------------------------------------------------------------------------------------------
// Break-ins
// ---------------------------------------------------------------------------------------------

/// What's worth breaking in for. Gloves come first: with those a bot can get in anywhere else.
GLOBAL_LIST_INIT(bot_raid_wishlist, list(
	/obj/item/clothing/gloves/color/yellow,
	/obj/item/storage/belt/utility,
	/obj/item/clothing/mask/gas,
))

/datum/bot_goal/tide/raid
	doing = "on an errand"
	var/item_type

/datum/bot_brain
	/// Where a raid found no way to what it was after -> until when it isn't tried again. A greytider set off for the electrical
	/// toolbox on the AI satellite, out in space, 44 times in a batch, and gave up at the end of the route search each time.
	var/list/raid_unreachable
	/// Until when there's no screwdriver and multitool it can get (ensure_raid_tools found none on the way): till then a raid picks only
	/// what it can get to without hacking a door. Four greytiders in one shift picked gloves behind Engineering's doors over and over, as if
	/// they'd fetch the tools on the way, found none to fetch, and gave up at the route search each time (Bot Shift ev1204 run3, Val
	/// Castillo: 10 give-ups in 25 minutes).
	var/raid_kit_out_of_reach_until = 0
	/// Raids that gave up since the last one that got something. The memory above and raid_unreachable lasts ten minutes the first time, twenty
	/// the second, forty after (raid_memory_lasts()): at ten each time, it had run out just as the bot got round to it again, and it picked the
	/// same gloves behind the same door, found nothing to get in with, and gave up in 35 ms, four times in a shift (Bot Shift fin1205c run1,
	/// Robin Castellanos, the Bartender: 08:46:55, 08:47:41, 08:48:31, 08:48:54; 14 give-ups in the run, 12 in the batch as a whole).
	var/raid_gave_up = 0

/// How long what a raid found out (no way to the gloves, no kit to be had) is kept: 10 minutes, then 20, then 40, for a bot whose last raids all
/// gave up. One that gets something starts again from ten (raid on_success()).
/datum/bot_brain/proc/raid_memory_lasts()
	return 10 MINUTES * (1 << min(raid_gave_up, 2))

/datum/bot_goal/tide/raid/New(wanted)
	. = ..()
	item_type = wanted

/// The nearest one of these that isn't on somebody: the thing itself, or the locker it's in.
/datum/bot_goal/tide/raid/resolve_target(datum/bot_brain/bot)
	bot.glance_at_items()
	var/list/found = list() //what it's in, or the thing itself -> how far off
	for(var/obj/item/I as anything in bot_instances_of(item_type))
		var/atom/movable/holder = bot_outermost_holder(I)
		if(QDELETED(I) || ismob(holder) || !isturf(holder.loc) || holder.z != bot.owner.z || !bot.knows_of(I)) //what it knows of (bot_knowledge.dm)
			continue
		if(bot.gym_run && get_area(holder) != get_area(bot.owner) && !istype(get_area(holder), /area/bot_gym))
			continue
		// A locked locker takes a fire axe, and no raider stops to go and get one. What's on the tables is what goes missing.
		var/obj/structure/closet/C = holder
		if(istype(C) && C.locked && !C.allowed(bot.owner))
			continue
		if(LAZYACCESS(bot.raid_unreachable, holder.loc) > world.time)
			continue
		var/dist = get_dist(bot.owner, holder)
		if(isnull(found[holder]) || dist < found[holder])
			found[holder] = dist
	// The nearest there's some way to, by its own doors or through ones it could hack. Gloves that came in a toolbox on the AI satellite, out
	// across space, were set off for by every raider on the station, each giving up at the end of the route search (11 times in one shift);
	// remembering it afterwards (raid_unreachable) only saved each of them the second trip.
	target = null
	var/list/no_way = list()
	var/tries = 0
	bot.begin_reach_scope() //the candidates share one flood cache (bot_path_to(), bot_pathing_permissive.dm)
	while(length(found) && tries++ < 6 && !QDELETED(bot.owner))
		var/atom/movable/nearest = null
		for(var/atom/movable/A as anything in found)
			if(!nearest || found[A] < found[nearest])
				nearest = A
		found -= nearest
		if(QDELETED(nearest) || !isturf(nearest.loc))
			continue
		if(bot.could_break_in_to(nearest))
			target = nearest
			break
		no_way += nearest.loc
	bot.end_reach_scope()
	// Remembered only when something else could be got to: then it's the place, not the bot. From inside the Brig there's no way to
	// anything, and what a prisoner couldn't reach from there is no harder to reach once it's out (three tries by one in a shift).
	if(target)
		for(var/turf/T as anything in no_way)
			LAZYSET(bot.raid_unreachable, T, world.time + 10 MINUTES)

/// Whether there's any way to A for somebody who'll force a door: by the doors its ID opens, or through ones it could hack or break
/// (bot_reachable_permissive(), what repath() falls back to off the books). Not across space, and not through what it has nothing to open with.
/datum/bot_brain/proc/could_break_in_to(atom/A)
	var/turf/T = get_turf(A)
	if(!T || QDELETED(owner))
		return FALSE
	if(get_turf(owner) == T || owner.Adjacent(A))
		return TRUE
	var/obj/item/card/id/id_card = route_card()
	var/simulated_only = !can_path_through_space()
	begin_reach_scope()
	. = FALSE
	// As it will be once it has a screwdriver and a multitool: those are fetched after this, on the way (ensure_raid_tools). Not when
	// there were none to fetch lately (raid_kit_out_of_reach_until).
	pathing_assume_hack_kit = world.time >= raid_kit_out_of_reach_until
	for(var/turf/D in (adjacent_turf_candidates(T) + T))
		if(length(bot_path_to(D, /turf/proc/bot_weighted_distance, /turf/proc/bot_reachable_permissive, id_card, simulated_only)))
			. = TRUE
			break
		if(QDELETED(owner))
			break
	pathing_assume_hack_kit = FALSE
	end_reach_scope()

/datum/bot_goal/tide/raid/get_strategies(datum/bot_brain/bot)
	if(istype(target, item_type))
		return list(new /datum/bot_strategy/raid_grab(item_type))
	return list(new /datum/bot_strategy/raid_locker(item_type))

/datum/bot_strategy/raid_grab/New()
	. = ..()
	steps = list(new /datum/bot_step/ensure_raid_tools(), new /datum/bot_step/move_to(), new /datum/bot_step/pickup_item())

/datum/bot_strategy/raid_grab/is_feasible(datum/bot_brain/bot)
	return TRUE

/datum/bot_strategy/raid_locker/New(item_type)
	. = ..()
	steps = list(new /datum/bot_step/ensure_raid_tools(), new /datum/bot_step/move_to(), new /datum/bot_step/interact(), new /datum/bot_step/pickup_from_target(item_type))

/datum/bot_strategy/raid_locker/is_feasible(datum/bot_brain/bot)
	return TRUE

/// A screwdriver and a multitool for the door, from wherever anybody can get them.
/datum/bot_step/ensure_raid_tools
	var/list/tried = list()
	/// The job is the door's wires and nothing else, so without both tools there's no going over. A raid goes on without: the door
	/// may open to its ID, or stand open already. A chemist with neither tool, and none it knew of to fetch, walked to Virology's
	/// airlock to bolt it open and stood there: 50 trips to a door in twelve shifts.
	var/must_have = FALSE

/datum/bot_step/ensure_raid_tools/New(needs_both = FALSE)
	. = ..()
	must_have = needs_both

/datum/bot_step/ensure_raid_tools/execute(datum/bot_brain/bot)
	for(var/needed in list(/obj/item/multitool, /obj/item/screwdriver)) //the harder one to come by first (worth_another_way(), foundation/another_way.dm)
		if(bot.find_carried_tool(needed) || (needed in tried))
			continue
		tried += needed
		var/datum/bot_goal/acquire_item_type/fetch = new()
		fetch.item_type = needed
		fetch.lawful = TRUE
		if(bot.suspend_goal_for(fetch))
			return GOAL_STEP_PENDING
	if(must_have && !(bot.find_carried_tool(/obj/item/multitool) && bot.find_or_transform_tool(/obj/item/screwdriver)))
		bot_log(bot, "no screwdriver and multitool to be had for [bot.current_goal?.target] - leaving the door alone")
		bot.next_door_work = world.time + 20 MINUTES //nothing to do it with: not thought of again for a good while (nine tries a shift at five minutes)
		return GOAL_STEP_FAIL
	// A raid picked what it's after as if it would have both (could_break_in_to()). Without them, and no way there by its own doors,
	// it's off: the place is left alone for a while, and so are other places only a hacked door leads to (raid_kit_out_of_reach_until).
	var/datum/bot_goal/tide/raid/R = bot.current_goal
	if(istype(R) && R.target && !(bot.can_eventually_provide_tool(/obj/item/screwdriver) && bot.find_carried_tool(/obj/item/multitool)))
		bot.raid_kit_out_of_reach_until = world.time + bot.raid_memory_lasts()
		if(!bot.could_break_in_to(R.target))
			bot_log(bot, "no screwdriver and multitool to be had, and no way to [R.target] without them - leaving it be")
			var/turf/T = get_turf(R.target)
			if(T)
				LAZYSET(bot.raid_unreachable, T, world.time + bot.raid_memory_lasts())
			return GOAL_STEP_FAIL
	return GOAL_STEP_SUCCESS

/datum/bot_goal/tide/raid/on_give_up(datum/bot_brain/bot)
	. = ..()
	var/turf/T = get_turf(target)
	if(T && get_dist(bot.owner, T) > 2) //never got near it: no way there, as far as it can tell
		LAZYSET(bot.raid_unreachable, T, world.time + bot.raid_memory_lasts())
	bot.raid_gave_up++ //after the memory above is set: the first give-up is remembered for ten minutes, the second for twenty

/datum/bot_goal/tide/raid/on_success(datum/bot_brain/bot)
	..()
	bot_log(bot, "got the [item_type] by breaking in")
	bot_tally("raids")
	bot.raid_gave_up = 0
	bot.things_looted++
	if(ispath(item_type, /obj/item/clothing/gloves/color/yellow))
		bot.equip_insulated_gloves()
	if(prob(40))
		bot_say(bot.owner, pick("Nobody was using these.", "Finders keepers.", "Don't mind me.", "Worth it."))

/datum/bot_duty/raid
	name = "helping itself"
	priority = 38
	interval_min = 900
	interval_max = 2400

/datum/bot_duty/raid/applies_to(datum/bot_brain/bot)
	// Never Security or the heads, whatever their playstyle: they have the access they need, and an officer or a Captain breaking into
	// Engineering for gloves is the same mistake as the miner on a greytide raid (the user, 2026-11-30). A powergamer pursuit picked
	// mid-shift (bot_pursuits.dm) makes anybody a powergamer for a while, so this is asked of the job, not only the roll.
	var/role = bot.work_role()
	if((role in GLOB.security_positions) || (role in GLOB.command_positions))
		return FALSE
	return bot.greytider || bot.playstyle == BOT_STYLE_POWERGAMER || bot.playstyle == BOT_STYLE_HOPPER

/datum/bot_duty/raid/try_start(datum/bot_brain/bot)
	if(!bot_mischief_allowed() || bot.owner.handcuffed || bot.is_in_active_cell(bot.owner))
		return FALSE
	if(!bot.gym_run && world.time < SSticker.round_start_time + BOT_RAID_SETTLE_IN)
		return FALSE
	var/list/wishlist = bot.playstyle == BOT_STYLE_HOPPER ? list(GLOB.bot_raid_wishlist[1]) : GLOB.bot_raid_wishlist
	for(var/item_type in wishlist)
		if(bot.find_carried_tool(item_type) || istype(bot.owner.gloves, item_type))
			continue
		return bot.assign_goal(new /datum/bot_goal/tide/raid(item_type))
	return FALSE

// ---------------------------------------------------------------------------------------------
// Open departments
// ---------------------------------------------------------------------------------------------

/// A look round for doors standing bolted open, which is what an open department comes to.
/proc/bot_refresh_open_departments()
	if(world.time < GLOB.bot_open_departments_at)
		return
	GLOB.bot_open_departments_at = world.time + BOT_OPEN_DEPT_REFRESH
	GLOB.bot_open_departments = list()
	for(var/obj/machinery/door/airlock/A as anything in bot_instances_of(/obj/machinery/door/airlock))
		if(QDELETED(A) || A.density || !A.locked || bot_cycled_airlock(A))
			continue
		var/department = bot_department_of(get_area(A))
		if(department && department != "security" && department != "command")
			GLOB.bot_open_departments[department] = A

/// One of the two doors a cycling airlock's console works (/obj/machinery/doorButtons/airlock_controller: Xenobiology, Virology). The
/// console bolts the door it opens, so it looked like a department bolted open, and a strict Research Director "put it right": bolts
/// up and shut, the console's cycle never finished, and it stood between the two doors 760 s (Bot Shift batch w3a, 2026-11-30).
///
/// Any console of that kind, not only one within four tiles: Hippie's Virology console is five tiles off its exterior door, which every strict
/// bot of the department then took for a door bolted open and put right (bolts up and shut) each time somebody pressed the access button
/// for it: 40 times in one shift, four bots, 25 seconds apart (Bot Shift fin1205c run5, Drew Halvorsen and the rest at "Virology Exterior
/// Airlock"; six of the twelve runs had it).
/proc/bot_cycled_airlock(obj/machinery/door/airlock/A)
	if(!A.id_tag)
		return FALSE
	// The atlas knows the doors the consoles work (foundation/atlas.dm): a look-up, not every console for every airlock
	var/datum/atlas_doorway/W = atlas_doorway_of(A)
	if(W?.cycled_by && !QDELETED(W.cycled_by))
		return TRUE
	if(W && !W.cycled_by)
		return FALSE
	for(var/obj/machinery/doorButtons/airlock_controller/C as anything in bot_instances_of(/obj/machinery/doorButtons/airlock_controller))
		if(!QDELETED(C) && (C.interiorAirlock == A || C.exteriorAirlock == A))
			return TRUE
	return FALSE

/// A way in from outside: an airlock of this department with somewhere that isn't the department on the other side of it.
/datum/bot_brain/proc/find_front_door(department)
	var/obj/machinery/door/airlock/best
	// The atlas's (foundation/atlas.dm): somewhere public on the other side, not only a hallway (department_doorstep(), bot_collabs.dm)
	for(var/datum/atlas_doorway/W as anything in atlas_department_doorways(department, owner.z))
		var/obj/machinery/door/airlock/A = W.door
		if(QDELETED(A) || !A.density || A.locked || A.welded || !A.hasPower() || A.security_level || !A.requiresID() || W.cycled_by || W.pair)
			continue
		if((!best || get_dist(owner, A) < get_dist(owner, best)) && A.allowed(owner))
			best = A
	if(best)
		return best
	for(var/obj/machinery/door/airlock/A as anything in bot_instances_of(/obj/machinery/door/airlock))
		if(QDELETED(A) || A.z != owner.z || !A.density || A.locked || A.welded || !A.hasPower() || A.security_level || !A.requiresID())
			continue
		if(istype(A, /obj/machinery/door/airlock/external) || bot_department_of(get_area(A)) != department || bot_cycled_airlock(A))
			continue
		var/outside = FALSE
		for(var/direction in GLOB.cardinals)
			var/turf/T = get_step(A, direction)
			if(!isopenturf(T))
				continue
			var/area/there = get_area(T)
			if(istype(there, /area/hallway))
				outside = TRUE
		if(outside && (!best || get_dist(owner, A) < get_dist(owner, best)) && A.allowed(owner))
			best = A
	return best

/// The easygoing staff of Science and Medical, now and then: the door bolted open, for anybody who wants to come in.
/datum/bot_duty/open_up
	name = "opening up the department"
	priority = 12
	interval_min = 1800
	interval_max = 4800

/datum/bot_duty/open_up/applies_to(datum/bot_brain/bot)
	var/job = bot.work_role()
	return bot.strictness < BOT_EASYGOING && ((job in GLOB.science_positions) || (job in GLOB.medical_positions)) && !(job in GLOB.command_positions)

/datum/bot_duty/open_up/try_start(datum/bot_brain/bot)
	if(!bot_mischief_allowed() || !prob(40) || world.time < bot.next_door_work)
		return FALSE
	bot_refresh_open_departments()
	var/department = (bot.work_role() in GLOB.science_positions) ? "science" : "medical"
	if(GLOB.bot_open_departments[department])
		return FALSE
	var/obj/machinery/door/airlock/A = bot.find_front_door(department)
	if(!A)
		return FALSE
	return bot.assign_goal(new /datum/bot_goal/set_door(A, TRUE))

/// The strict ones, when it's their department with its door stood open.
/datum/bot_duty/close_up
	name = "putting the door right"
	priority = 13
	interval_min = 200
	interval_max = 500

/datum/bot_duty/close_up/applies_to(datum/bot_brain/bot)
	return bot.strictness >= BOT_STRICT && !bot.is_security_job()

/datum/bot_duty/close_up/try_start(datum/bot_brain/bot)
	if(world.time < bot.next_door_work)
		return FALSE
	bot_refresh_open_departments()
	if(!length(GLOB.bot_open_departments))
		return FALSE
	for(var/department in bot.my_departments())
		var/obj/machinery/door/airlock/A = GLOB.bot_open_departments[department]
		if(!QDELETED(A) && A.locked && !A.density && bot.can_walk_lawfully_to(A))
			return bot.assign_goal(new /datum/bot_goal/set_door(A, FALSE))
	return FALSE

/// Tools from wherever, over to the door, and the wires: bolted open, or back to how it should be.
/datum/bot_goal/set_door
	lawful = TRUE
	exclusive = TRUE
	doing = "doing something to a door"
	var/opening = FALSE

/datum/bot_goal/set_door/New(obj/machinery/door/airlock/A, want_open)
	. = ..()
	target = A
	opening = want_open

/datum/bot_goal/set_door/resolve_target(datum/bot_brain/bot)
	if(QDELETED(target))
		target = null

/datum/bot_goal/set_door/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/ensure_raid_tools(TRUE), new /datum/bot_step/move_to(), new /datum/bot_step/paced/set_door(opening))
	return list(S)

/// No tools to be had, or the wires are live: that's the end of that idea for a while.
/datum/bot_goal/set_door/on_give_up(datum/bot_brain/bot)
	bot.next_door_work = max(bot.next_door_work, world.time + 5 MINUTES)

/datum/bot_step/paced/set_door
	max_clicks = 3
	var/opening = FALSE
	var/done = FALSE

/datum/bot_step/paced/set_door/New(want_open)
	. = ..()
	opening = want_open

/datum/bot_step/paced/set_door/start(datum/bot_brain/bot)
	done = FALSE
	return !!bot.find_carried_tool(/obj/item/multitool) && !!bot.find_or_transform_tool(/obj/item/screwdriver)

/datum/bot_step/paced/set_door/do_click(datum/bot_brain/bot)
	var/obj/machinery/door/airlock/A = bot.current_goal?.target
	if(QDELETED(A) || !bot.owner.Adjacent(A))
		return FALSE
	if(opening)
		done = bot.try_hack_door(A)
	else
		done = bot.put_door_right(A)
	if(done && A.panel_open)
		var/obj/item/screwdriver/driver = bot.find_or_transform_tool(/obj/item/screwdriver)
		if(driver)
			bot.use_item_on(driver, A)
	return FALSE

/datum/bot_step/paced/set_door/finish(datum/bot_brain/bot)
	if(!done)
		return GOAL_STEP_FAIL
	GLOB.bot_open_departments_at = 0
	bot_tally(opening ? "departments opened" : "departments shut")
	bot_log(bot, opening ? "bolted [bot.current_goal?.target] open" : "put [bot.current_goal?.target] right")
	if(opening)
		bot_say(bot.owner, pick(";Door's open, come and help yourselves.", ";We're open, anybody who wants anything.", ";Open department, come on in."))
	else
		bot_say(bot.owner, pick("There. Stay out.", "Who keeps doing this?", ";Department's closed. Everybody who doesn't work here, out."))
	return GOAL_STEP_SUCCESS

/// Bolts up, and the door shut: the same panel a hacker went in by.
/datum/bot_brain/proc/put_door_right(obj/machinery/door/airlock/A)
	var/obj/item/screwdriver/driver = find_or_transform_tool(/obj/item/screwdriver)
	var/obj/item/multitool/tool = find_carried_tool(/obj/item/multitool)
	if(!driver || !tool)
		return FALSE
	equip_insulated_gloves()
	if(!A.panel_open)
		use_item_on(driver, A)
	if(!A.panel_open)
		return FALSE
	if(!ready_in_hand(tool, TRUE)) //a beat after the screwdriver's put away, as try_hack_door() (bot_items.dm)
		return FALSE
	owner.visible_message("<span class='notice'>[owner] pulses [A]'s wires with [tool].</span>")
	if(!do_after(owner, 20, target = A))
		return FALSE
	if(A.locked)
		A.wires.pulse(WIRE_BOLTS, owner)
	A.close()
	stow_or_drop(tool)
	recover_set_down_items()
	return !A.locked

/// Crew with nothing better to do, and a department standing open.
/datum/bot_duty/visit_open_department
	name = "having a look round an open department"
	tier = BOT_DUTY_LEISURE
	pastime = TRUE
	interval_min = 1800
	interval_max = 4800

/datum/bot_duty/visit_open_department/try_start(datum/bot_brain/bot)
	bot_refresh_open_departments()
	var/list/open = GLOB.bot_open_departments - bot.my_departments()
	if(!length(open))
		return FALSE
	var/department = pick(open)
	var/obj/machinery/door/airlock/A = GLOB.bot_open_departments[department]
	if(QDELETED(A) || !bot.can_walk_lawfully_to(A))
		return FALSE
	return bot.assign_goal(new /datum/bot_goal/visit_department(A))

/// In by the open door, a look around, and anything worth having on the way past.
/datum/bot_goal/visit_department
	lawful = TRUE
	doing = "having a look around"

/datum/bot_goal/visit_department/New(atom/A)
	. = ..()
	target = A

/datum/bot_goal/visit_department/resolve_target(datum/bot_brain/bot)
	if(QDELETED(target))
		target = null

/datum/bot_goal/visit_department/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/look_around_department())
	return list(S)

/datum/bot_step/paced/look_around_department
	max_clicks = 4
	optional = TRUE

/datum/bot_step/paced/look_around_department/start(datum/bot_brain/bot)
	bot_tally("open department visits")
	return TRUE

/datum/bot_step/paced/look_around_department/do_click(datum/bot_brain/bot)
	var/obj/machinery/door/airlock/A = bot.current_goal?.target
	if(QDELETED(A))
		return FALSE
	var/turf/inside
	for(var/turf/open/T in view(5, A))
		if(bot_department_of(get_area(T)) == bot_department_of(get_area(A)) && !is_blocked_turf(T, TRUE))
			inside = T
			if(prob(25))
				break
	if(inside && !bot.pursuing_kind)
		bot.pursue(inside, "wander")
	bot.pocket_something()
	wait_for = 40
	clicks++
	return TRUE

#undef BOT_ARMORY_ROUTINE_REST
#undef BOT_PANEL_SPACE
#undef BOT_PANEL_LOCKDOWN
#undef BOT_PANEL_SHUTTERS
#undef BOT_PANEL_CONTAINMENT
#undef BOT_THREAT_MEMORY
#undef BOT_PANEL_CALM
#undef BOT_PANEL_REST
#undef BOT_TRAP_LENGTH
#undef BOT_ENGINE_WATCH
#undef BOT_RAID_SETTLE_IN
#undef BOT_OPEN_DEPT_REFRESH
#undef BOT_EASYGOING
#undef BOT_STRICT

// ---------------------------------------------------------------------------------------------
// The locker in a head's office, and the door remote out of it
// ---------------------------------------------------------------------------------------------

/// Each head's door remote, kept in the locker in its office (control_wand.dm, closets/secure/)
GLOBAL_LIST_INIT(bot_head_door_remotes, list(
	"Captain" = /obj/item/door_remote/captain,
	"Head of Personnel" = /obj/item/door_remote/civillian,
	"Head of Security" = /obj/item/door_remote/head_of_security,
	"Chief Engineer" = /obj/item/door_remote/chief_engineer,
	"Research Director" = /obj/item/door_remote/research_director,
	"Chief Medical Officer" = /obj/item/door_remote/chief_medical_officer,
	"Quartermaster" = /obj/item/door_remote/quartermaster,
))

/datum/bot_brain
	/// Been to the locker in its office this shift (the office_locker duty)
	var/office_locker_done = FALSE
	/// When it may next click a door open with its remote (remote_door_ahead())
	var/next_remote_click = 0

/// A head goes through the locker in its office at the start of the shift and takes the door remote, as the player does. Then the remote
/// opens its department's doors from a few tiles off (remote_door_ahead()). Once a shift.
/datum/bot_duty/office_locker
	name = "office locker"
	priority = 40
	interval_min = 50
	interval_max = 150

/datum/bot_duty/office_locker/applies_to(datum/bot_brain/bot)
	return !bot.office_locker_done && GLOB.bot_head_door_remotes[bot.work_role()]

/datum/bot_duty/office_locker/try_start(datum/bot_brain/bot)
	if(bot.office_locker_done) //applies_to() is asked once a shift (my_duties())
		return FALSE
	var/remote_type = GLOB.bot_head_door_remotes[bot.work_role()]
	bot.office_locker_done = TRUE
	if(!remote_type || bot.find_carried_tool(/obj/item/door_remote))
		return FALSE
	var/datum/bot_goal/acquire_item_type/goal = new()
	goal.item_type = remote_type
	goal.lawful = TRUE
	if(!bot.assign_goal(goal))
		return FALSE
	bot_log(bot, "off to my locker for the door remote")
	bot_tally("went to the office locker")
	return TRUE

/// Walking through a door its remote opens, a head clicks it open from a few tiles off. The player took its door remotes out about 70 times
/// in its rounds as Captain, CE and RD (player logs, 2026-11). From do_step_next_node(), bot_movement.dm.
/datum/bot_brain/proc/remote_door_ahead()
	if(world.time < next_remote_click || length(current_path) < 4 || !GLOB.bot_head_door_remotes[work_role()] || !walking_at_ease())
		return
	var/obj/item/door_remote/R = find_carried_tool(/obj/item/door_remote)
	if(!R || R.mode != "Open Door")
		return
	var/in_hand = (R in owner.held_items)
	// Out of the bag for a door a way off, and the click from four to eight tiles. It runs ten tiles a second and a beat is a third to half
	// of one: from nine tiles off, with the remote to get out first, it was at the door before the click.
	for(var/i in 4 to min(length(current_path), in_hand ? 9 : 16)) //[1] is the tile it's just stepped on to
		var/obj/machinery/door/airlock/A = locate() in current_path[i]
		if(!A)
			continue
		if(!A.density || A.operating || A.locked || A.welded || !A.hasPower() || !A.check_access_list(R.access_list))
			return
		if(!in_hand)
			next_remote_click = world.time + 5
			INVOKE_ASYNC(src, PROC_REF(take_remote_out), R)
		else if(i >= 5 && (A in view(world.view, owner)))
			next_remote_click = world.time + 3 SECONDS
			INVOKE_ASYNC(src, PROC_REF(click_door_remote), R, A)
		return

/// The remote out of the bag, for the door coming up.
/datum/bot_brain/proc/take_remote_out(obj/item/door_remote/R)
	if(owner.get_active_held_item() && owner.get_inactive_held_item())
		return
	hand_beat()
	if(!QDELETED(R) && !owner.incapacitated() && !(R in owner.held_items))
		ready_in_hand(R)

/// A beat, and the click on the door.
/datum/bot_brain/proc/click_door_remote(obj/item/door_remote/R, obj/machinery/door/airlock/A)
	if(owner.get_active_held_item() != R)
		owner.swap_hand()
	hand_beat()
	if(QDELETED(R) || QDELETED(A) || owner.incapacitated() || owner.get_active_held_item() != R)
		return
	// Not once it's at the door. It's bumped it open by then, and the remote's signal toggles: it would shut on it.
	if(!A.density || A.operating || get_dist(owner, A) < 2)
		return
	R.afterattack(A, owner, FALSE)
	bot_log(src, "opened [A] with [R]")
	bot_tally("opened a door with a remote")
