// Bot Watch: bots who probably should be doing something, flagged as it happens.
//
// The other scanners (tools/bot_gym: idle_scan, stuck_walks, giveup_loops, hollow_goals, oddities) read what bots did. This reads what's
// going on round them as well, live, and flags a situation that calls for a bot to act while none does: hurt with nobody seeing to it,
// breathing air it can't with no tank on, a walk that goes nowhere, a worker with nothing to do for minutes, shut in, cuffed and left,
// somebody down in crit that nobody's treating, a call on the radio nobody's taken.
//
// Every BOT_WATCH_INTERVAL each rule (a /datum/bot_watch_rule) lists what matches it now. Something has to match for the rule's
// `threshold` (game time) before it's a flag, since a moment of any of these is ordinary. A flag writes to game.log:
//   BOT WATCH: <rule> start: #<n> <who> at (x,y,z) (<area>) - <detail> [t=<game seconds>]
//   BOT WATCH: <rule> end: #<n> <who> after <N> s flagged (<M> s in all) - <what it was doing by then>
// and a "watch" event to the bot's telemetry, and counts in the round's tallies ("watch: <rule>"). Read a batch's with
// tools/bot_gym/watch_report.py. The Debug verb Bot Watch lists what's flagged right now. World param bot-watch=off turns it off.

#define BOT_WATCH_INTERVAL (10 SECONDS)

GLOBAL_DATUM_INIT(bot_watch, /datum/bot_watch, new)

/datum/bot_watch
	var/running = FALSE
	/// The rules, one of each /datum/bot_watch_rule subtype
	var/list/datum/bot_watch_rule/rules
	/// What's matched a rule lately: "rule|key" -> /datum/bot_watch_case
	var/list/cases = list()
	/// Thresholds are multiplied by this: a Bot Gym scenario about the watch makes it quick
	var/threshold_scale = 1
	/// Flags raised this round, by rule name
	var/list/raised = list()
	/// Flags raised this round, all rules: each flag's number (#n in its lines), which pairs its start with its end
	var/flag_count = 0

/datum/bot_watch/New()
	rules = list()
	for(var/path in subtypesof(/datum/bot_watch_rule))
		rules += new path

/// Started by the first bot brain (bot_telemetry.dm New()), and ticks for the rest of the round.
/datum/bot_watch/proc/start()
	if(running || world.params["bot-watch"] == "off")
		return
	running = TRUE
	addtimer(CALLBACK(src, PROC_REF(tick)), BOT_WATCH_INTERVAL)

/datum/bot_watch/proc/tick()
	addtimer(CALLBACK(src, PROC_REF(tick)), BOT_WATCH_INTERVAL)
	try
		look()
	catch(var/exception/e)
		log_game("BOT WATCH: error [e] at [e.file]:[e.line]")

/// One look: what matches each rule now, against what matched last time.
/datum/bot_watch/proc/look()
	var/list/seen = list()
	for(var/datum/bot_watch_rule/R as anything in rules)
		var/list/found = list()
		R.find(found)
		for(var/key in found)
			var/list/hit = found[key]
			var/case_key = "[R.name]|[key]"
			seen[case_key] = TRUE
			var/datum/bot_watch_case/C = cases[case_key]
			if(!C)
				C = new
				C.rule = R
				C.since = world.time
				C.key = key
				cases[case_key] = C
			C.subject = WEAKREF(hit[1])
			C.brain = hit[2] ? WEAKREF(hit[2]) : null
			C.detail = hit[3]
			if(!C.flagged && world.time - C.since >= R.threshold * threshold_scale)
				raise(C)
	for(var/case_key in cases.Copy())
		if(seen[case_key])
			continue
		var/datum/bot_watch_case/C = cases[case_key]
		if(C.flagged)
			clear(C)
		cases -= case_key

/datum/bot_watch/proc/raise(datum/bot_watch_case/C)
	C.flagged = TRUE
	C.flagged_at = world.time
	C.id = ++flag_count
	raised[C.rule.name] = (raised[C.rule.name] || 0) + 1
	var/atom/movable/who = C.subject?.resolve()
	C.name = who ? who.name : "something gone"
	var/extra = C.rule.at_flag(C) //what costs too much to work out every look
	if(extra)
		C.detail = "[C.detail][extra]"
	var/turf/T = get_turf(who)
	log_game("BOT WATCH: [C.rule.name] start: #[C.id] [C.name] at [T ? "([T.x],[T.y],[T.z]) ([get_area_name(T, TRUE)])" : "nowhere"] - [C.detail] \[t=[round(world.time / 10)]\]")
	bot_tally("watch: [C.rule.name]")
	var/datum/bot_brain/B = C.brain?.resolve()
	// Not the bot doing anything: as activity it started the idle clock again, and the stretch the watch flagged was cut short (gym "idle
	// record...", 4 of the night's 27 full gyms, night 2026-12-06)
	B?.telemetry_event("watch", list("rule" = C.rule.name, "on" = TRUE, "detail" = C.detail), touch = FALSE)

/datum/bot_watch/proc/clear(datum/bot_watch_case/C)
	var/atom/movable/who = C.subject?.resolve()
	var/datum/bot_brain/B = C.brain?.resolve()
	var/now = "gone"
	if(B && !QDELETED(B.owner))
		now = B.owner.stat == DEAD ? "dead" : (B.current_goal ? "[B.current_goal.type]" : "[B.state]")
	else if(isliving(who))
		var/mob/living/L = who
		now = L.stat == DEAD ? "dead" : "up"
	log_game("BOT WATCH: [C.rule.name] end: #[C.id] [who ? who.name : C.name] after [round((world.time - C.flagged_at) / 10)] s flagged ([round((world.time - C.since) / 10)] s in all) - [now]")
	B?.telemetry_event("watch", list("rule" = C.rule.name, "on" = FALSE), touch = FALSE)

/// Something matching a rule: since when, and whether it's been flagged yet.
/datum/bot_watch_case
	var/datum/bot_watch_rule/rule
	var/datum/weakref/subject
	var/datum/weakref/brain
	var/detail
	/// The rule's key for what it's about (find()'s `found` key: a REF)
	var/key
	var/since = 0
	var/flagged = FALSE
	var/flagged_at = 0
	/// Its number once flagged (/datum/bot_watch flag_count)
	var/id = 0
	/// Who it was about when flagged: the end line's name if they've been deleted since (a body taken away after death, said "something gone")
	var/name

// ---------------------------------------------------------------------------------------------
// The rules
// ---------------------------------------------------------------------------------------------

/// A situation that calls for a bot to act. find() fills `found`: key -> list(subject, its bot brain or null, a word on it).
/datum/bot_watch_rule
	var/name = "rule"
	/// How long something must match before it's a flag (game time)
	var/threshold = 1 MINUTES

/datum/bot_watch_rule/proc/find(list/found)
	return

/// More for the flag's line, worked out once as it's raised: what would cost too much at every look. Text to add to the detail, or null.
/datum/bot_watch_rule/proc/at_flag(datum/bot_watch_case/C)
	return null

/// The bots the watch looks at: alive, in the round, not frozen by a gym arena.
/proc/bot_watch_brains()
	. = list()
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(QDELETED(B) || QDELETED(B.owner) || B.owner.stat == DEAD || B.logged_off || B.gym_frozen)
			continue
		. += B

/// What it's doing, for a flag's detail
/proc/bot_watch_doing(datum/bot_brain/B)
	if(B.current_goal)
		return replacetext("[B.current_goal.type]", "/datum/bot_goal/", "")
	return "[B.state][B.pursuing_kind ? " ([B.pursuing_kind])" : ""]"

/// A goal of somebody seeing to their own hurts
/proc/bot_watch_heals_self(datum/bot_goal/G)
	return istype(G, /datum/bot_goal/self_heal) || istype(G, /datum/bot_goal/seek_medbay_healing) || istype(G, /datum/bot_goal/see_a_doctor) || istype(G, /datum/bot_goal/take_mutadone)

/// A goal of a medic seeing to somebody
/proc/bot_watch_treats(datum/bot_goal/G)
	return istype(G, /datum/bot_goal/treat_patient) || istype(G, /datum/bot_goal/revive_patient) || istype(G, /datum/bot_goal/stabilise) || istype(G, /datum/bot_goal/escort_to_sleeper)

/// Somebody a bot medic is on its way to or working on
/proc/bot_watch_being_treated(mob/living/carbon/human/H)
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(!QDELETED(B) && bot_watch_treats(B.current_goal) && B.current_goal.target == H)
			return TRUE
	return FALSE

/// In a sleeper, cryo tube, a bed or on an operating table: somewhere a body's seen to
/proc/bot_watch_in_care(mob/living/carbon/human/H)
	return !isturf(H.loc) || istype(H.buckled, /obj/structure/bed) || (locate(/obj/structure/table/optable) in get_turf(H))

/// Hurt past half, awake and able, not fighting, and nothing being done about it: no heal of its own, no medic on it, not in a bed.
/datum/bot_watch_rule/hurt_untreated
	name = "hurt_untreated"
	threshold = 2 MINUTES

/datum/bot_watch_rule/hurt_untreated/find(list/found)
	for(var/datum/bot_brain/B as anything in bot_watch_brains())
		var/mob/living/carbon/human/H = B.owner
		if(H.stat != CONSCIOUS || H.health >= H.maxHealth * 0.5 || H.handcuffed || B.state == BOT_STATE_COMBAT || B.cell_timer_at(get_turf(H)))
			continue
		// By the bot's own measure (treat_patient.dm), not a healing pill already at work in it, and not lying up in care
		if(!B.patient_needs_treatment(H) || bot_healing_in_blood(H) || B.convalescing())
			continue
		if(bot_watch_heals_self(B.current_goal) || bot_watch_being_treated(H) || bot_watch_in_care(H))
			continue
		found[REF(B)] = list(H, B, "[round(100 * H.health / H.maxHealth)]% health ([B.work_role()]), doing [bot_watch_doing(B)]")

/// In air it can't breathe with no tank open, awake and able to see to it.
/datum/bot_watch_rule/bad_air_no_tank
	name = "bad_air_no_tank"
	threshold = 20 SECONDS

/datum/bot_watch_rule/bad_air_no_tank/find(list/found)
	for(var/datum/bot_brain/B as anything in bot_watch_brains())
		var/mob/living/carbon/human/H = B.owner
		if(H.stat != CONSCIOUS || H.incapacitated() || H.internal || B.air_is_breathable())
			continue
		var/obj/mecha/M = B.in_mech()
		if(M?.use_internal_tank)
			continue
		found[REF(B)] = list(H, B, "[B.work_role()], doing [bot_watch_doing(B)], [H.getOxyLoss()] oxygen damage")

/// On a walk with a route, on the same tile look after look. The key has the tile in it, so a step starts it over.
/datum/bot_watch_rule/stuck_walk
	name = "stuck_walk"
	threshold = 45 SECONDS

/datum/bot_watch_rule/stuck_walk/find(list/found)
	for(var/datum/bot_brain/B as anything in bot_watch_brains())
		var/mob/living/carbon/human/H = B.owner
		if(!B.pursuing_kind || !length(B.current_path) || H.incapacitated() || H.buckled || H.pulledby)
			continue
		var/turf/T = get_turf(H)
		found["[REF(B)]|[T.x],[T.y],[T.z]"] = list(H, B, "[B.pursuing_kind] walk to [B.pursue_target] ([length(B.current_path)] steps left), doing [bot_watch_doing(B)]")

/// A bot with a job, between jobs (no goal, or a break) for minutes on end: its job has run out of things for it to do. Not assistants,
/// whose job is the strolling, and not a gym arena's bots, which wait on their scenario.
/datum/bot_watch_rule/idle_worker
	name = "idle_worker"
	threshold = 8 MINUTES

/datum/bot_watch_rule/idle_worker/find(list/found)
	for(var/datum/bot_brain/B as anything in bot_watch_brains())
		var/mob/living/carbon/human/H = B.owner
		var/role = B.work_role()
		if(B.gym_scripted || !role || role == "Assistant" || H.stat != CONSCIOUS || H.handcuffed || B.state != BOT_STATE_WANDER)
			continue
		// A prisoner serving its time (a cell, the Prison Wing), or everybody waiting on the shuttle out at the end: nothing to work at
		if(H.bot_life_sentence || B.cell_timer_at(get_turf(H)) || istype(get_area(H), /area/security/prison) || EMERGENCY_AT_LEAST_DOCKED)
			continue
		if(B.current_goal && !B.current_goal.off_duty)
			continue
		found[REF(B)] = list(H, B, "[role], doing [bot_watch_doing(B)]")

/// Shut in somewhere it can't walk out of by its own doors (is_shut_in(), bot_doors.dm), awake and not cuffed or in a cell.
/datum/bot_watch_rule/shut_in
	name = "shut_in"
	threshold = 3 MINUTES

/datum/bot_watch_rule/shut_in/find(list/found)
	for(var/datum/bot_brain/B as anything in bot_watch_brains())
		var/mob/living/carbon/human/H = B.owner
		if(!B.shut_in_result || !B.shut_in_region || !B.shut_in_region[get_turf(H)] || H.stat != CONSCIOUS || H.handcuffed || B.is_in_active_cell(H))
			continue
		found[REF(B)] = list(H, B, "[B.work_role()], shut in [get_area_name(H, TRUE)] ([length(B.shut_in_region)] tiles), doing [bot_watch_doing(B)]")

/// Cuffed and left: out of a cell, nobody walking it anywhere, nobody pulling it. A prisoner an officer dropped on the way to the Brig.
/datum/bot_watch_rule/cuffed_left
	name = "cuffed_left"
	threshold = 3 MINUTES

/datum/bot_watch_rule/cuffed_left/find(list/found)
	for(var/datum/bot_brain/B as anything in bot_watch_brains())
		var/mob/living/carbon/human/H = B.owner
		if(!H.handcuffed || H.pulledby || B.cell_timer_at(get_turf(H))) //in a cell, its sentence running or not
			continue
		var/escorted = FALSE
		for(var/datum/bot_brain/other as anything in GLOB.bot_brains)
			if(!QDELETED(other) && other.current_goal && other.current_goal.target == H)
				escorted = TRUE
				break
		if(escorted)
			continue
		found[REF(B)] = list(H, B, "[B.work_role()], cuffed in [get_area_name(H, TRUE)], doing [bot_watch_doing(B)]")

/// Somebody, bot or player, down in crit on the station (or in a Bot Gym arena) and alive, not in care, with no medic on them.
/datum/bot_watch_rule/crit_untreated
	name = "crit_untreated"
	threshold = 90 SECONDS

/datum/bot_watch_rule/crit_untreated/find(list/found)
	for(var/mob/living/carbon/human/H in GLOB.carbon_list)
		if(QDELETED(H) || H.stat == DEAD || H.health > 0 || !H.mind)
			continue
		var/turf/T = get_turf(H)
		if(!T || !(is_station_level(T.z) || istype(T.loc, /area/bot_gym)))
			continue
		if(bot_watch_being_treated(H) || bot_watch_in_care(H))
			continue
		var/idle_medics = 0
		for(var/datum/bot_brain/B as anything in bot_watch_brains())
			if(istype(T.loc, /area/bot_gym) && get_area(B.owner) != T.loc)
				continue //Bot Gym arenas share a level: only the patient's own arena
			if(B.is_medical_job() && B.owner.z == T.z && B.state == BOT_STATE_WANDER && (!B.current_goal || B.current_goal.off_duty))
				idle_medics++
		found[REF(H)] = list(H, H.bot_brain, "[H.bot_brain ? "bot" : "player"] [bot_job_of(H) || "no job"] at [round(H.health)] health, [idle_medics] medic\s idle on the level")

/// A call on the radio still open (nobody's taken it) long after it was made, with bots who could take it free.
/datum/bot_watch_rule/call_unanswered
	name = "call_unanswered"
	threshold = 2 MINUTES

/datum/bot_watch_rule/call_unanswered/find(list/found)
	for(var/datum/bot_request/R as anything in GLOB.bot_requests)
		if(QDELETED(R) || !R.still_open())
			continue
		var/mob/living/asker = R.caller_ref?.resolve()
		var/mob/living/carbon/human/asker_human = asker
		var/free = 0
		for(var/datum/bot_brain/B as anything in bot_watch_brains())
			if(B.owner == asker || B.state != BOT_STATE_WANDER || (B.current_goal && !B.current_goal.off_duty))
				continue
			if(!length(R.kind.jobs) || (B.work_role() in R.kind.jobs))
				free++
		found[REF(R)] = list(asker || R, istype(asker_human) ? asker_human.bot_brain : null, "[R.kind.name] from [asker ? asker.name : "nobody"] in [get_area_name(R.place || asker, TRUE)], [free] bot\s free who could take it")

/// Of the bots free, how many could take it now (can_take_call(): for a let out, an ID that opens one of the doors and a way to walk up to it).
/// A call for anybody counted every idle bot as one who could: "19 bots free" for a Medbay let out that no ID among them opened. A route
/// search each, so once, as it's flagged. None able is a gap in the crew; some able and nobody taking it is the call going astray.
/datum/bot_watch_rule/call_unanswered/at_flag(datum/bot_watch_case/C)
	var/datum/bot_request/R = locate(C.key)
	if(!istype(R) || QDELETED(R))
		return null
	var/mob/living/asker = R.caller_ref?.resolve()
	var/able = 0
	for(var/datum/bot_brain/B as anything in bot_watch_brains())
		if(B.owner != asker && B.state == BOT_STATE_WANDER && (!B.current_goal || B.current_goal.off_duty) && B.can_take_call(R))
			able++
	return ", [able] of them able to"

/// A suit's own hood or helmet down where it's wanted, or a suit worn without the hood or helmet that goes with it. The user saw miners on
/// Lavaland with the explorer hood down in the filmed hunts (2026-12-12): nothing put it up but the start of a boss hunt.
/datum/bot_watch_rule/bare_head
	name = "bare_head"
	threshold = 30 SECONDS

/datum/bot_watch_rule/bare_head/find(list/found)
	for(var/datum/bot_brain/B as anything in bot_watch_brains())
		var/mob/living/carbon/human/H = B.owner
		if(H.stat != CONSCIOUS || B.in_mech())
			continue
		var/why = bot_head_cover_missing(H)
		if(why)
			found[REF(B)] = list(H, B, "[why], [B.work_role()], doing [bot_watch_doing(B)]")

/// What's missing from its head for the suit it has on and where it is, or null. Its own hood or helmet down with nothing on its head:
/// on Lavaland out in the open, in thin air, or in the cold. A suit that comes with a separate hood or helmet worn without one, anywhere.
/proc/bot_head_cover_missing(mob/living/carbon/human/H)
	var/obj/item/clothing/suit/S = H.wear_suit
	if(!S)
		return null
	var/turf/T = get_turf(H)
	if(!T)
		return null
	var/datum/gas_mixture/air = T.return_air()
	var/thin = !air || air.return_pressure() < HAZARD_LOW_PRESSURE
	var/cold = air && air.return_temperature() < T0C - 10
	var/area/A = get_area(T)
	var/lavaland_out = is_mining_level(T.z) && A?.outdoors
	if(istype(S, /obj/item/clothing/suit/hooded))
		var/obj/item/clothing/suit/hooded/hooded = S
		if(!hooded.suittoggled && !H.head && hooded.hoodtype && (lavaland_out || thin || cold))
			return "[S] on, hood down[lavaland_out ? " on Lavaland" : (thin ? " in thin air" : " in the cold")]"
		return null
	if(istype(S, /obj/item/clothing/suit/space/hardsuit))
		var/obj/item/clothing/suit/space/hardsuit/HS = S
		if(!HS.suittoggled && !H.head && HS.helmettype && (thin || lavaland_out))
			return "[S] on, helmet down[thin ? " in thin air" : " on Lavaland"]"
		return null
	var/static/list/pairs = list(/obj/item/clothing/suit/bio_suit = /obj/item/clothing/head/bio_hood, /obj/item/clothing/suit/radiation = /obj/item/clothing/head/radiation,
		/obj/item/clothing/suit/bomb_suit = /obj/item/clothing/head/bomb_hood, /obj/item/clothing/suit/space = /obj/item/clothing/head/helmet/space)
	for(var/suit_type in pairs)
		if(istype(S, suit_type))
			return istype(H.head, pairs[suit_type]) ? null : "[S] on with [H.head || "nothing"] on its head"
	if(istype(S, /obj/item/clothing/suit/fire) && !H.head)
		return "[S] on with nothing on its head"
	return null

// ---------------------------------------------------------------------------------------------
// What's flagged now, for an admin
// ---------------------------------------------------------------------------------------------

/client/proc/bot_watch_panel()
	set category = "Debug"
	set name = "Bot Watch"
	set desc = "Bots who probably should be doing something, flagged right now (bot_watch.dm)."
	if(!holder)
		return
	var/datum/bot_watch/W = GLOB.bot_watch
	var/list/lines = list()
	for(var/case_key in W.cases)
		var/datum/bot_watch_case/C = W.cases[case_key]
		if(!C.flagged)
			continue
		var/atom/movable/who = C.subject?.resolve()
		var/turf/T = get_turf(who)
		lines += "<b>[C.rule.name]</b> [who ? who.name : "?"] for [round((world.time - C.since) / 10)] s [T ? ADMIN_JMP(T) : ""] - [C.detail]"
	var/list/counts = list()
	for(var/rule in W.raised)
		counts += "[rule] [W.raised[rule]]"
	to_chat(usr, "<span class='notice'><b>Bot Watch</b> ([W.running ? "running" : "off"]): [length(lines)] flagged now; this round: [length(counts) ? jointext(counts, ", ") : "none"]</span>")
	for(var/line in lines)
		to_chat(usr, "<span class='notice'>[line]</span>")

#undef BOT_WATCH_INTERVAL
