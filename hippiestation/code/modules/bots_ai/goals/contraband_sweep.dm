// Contraband sweeps (jobs scope wave 2 task 28). Officers took a traitor's kit they saw on the floor (pocket_loose_contraband(),
// bot_playstyles.dm), but never looked where a traitor stashes it: the lockers in maintenance. And what they took stayed in their bags
// all shift. What an officer does on a quiet patrol:
//
//  - goes through a few of the lockers and crates in maintenance, opening each, a look inside, and shut again
//  - takes anything that's nobody's business (GLOB.bot_contraband), and says where it turned up
//  - brings what it's found to the evidence locker (or a locker in the Warden's office, the Hippie map has no evidence locker) and puts
//    it in
//
// Entry points: the contraband_sweep duty and goal.

/// A locker or crate was gone through this recently: left be by the next sweep.
#define BOT_SWEEP_LOCKER_REST (15 MINUTES)
/// Lockers looked in on one sweep, at most.
#define BOT_SWEEP_LOCKERS 3

/// closet (REF) -> when it was last swept
GLOBAL_LIST_EMPTY(bot_swept_lockers)

/// Lockers and crates worth a look, in maintenance (or the gym arena): shut, not locked, not somebody's, close by, the nearest first.
/datum/bot_brain/proc/lockers_to_sweep()
	var/list/found = list()
	for(var/obj/structure/closet/C in range(30, owner))
		if(C.opened || C.locked || C.welded || istype(C, /obj/structure/closet/secure_closet))
			continue
		if(istype(C, /obj/structure/closet/body_bag) || istype(C, /obj/structure/closet/crate/necropolis))
			continue
		var/area/A = get_area(C)
		if(gym_run ? A != get_area(owner) : !istype(A, /area/maintenance))
			continue
		if(GLOB.bot_swept_lockers[REF(C)] > world.time)
			continue
		if(!can_walk_lawfully_to(C))
			continue
		found[C] = get_dist(owner, C)
	sortTim(found, cmp = GLOBAL_PROC_REF(cmp_numeric_asc), associative = TRUE)
	. = list()
	for(var/obj/structure/closet/C in found)
		. += C
		if(length(.) >= BOT_SWEEP_LOCKERS)
			break

/// Where what's been found goes: the evidence locker, or failing that a locker in the Warden's office.
/datum/bot_brain/proc/find_evidence_locker()
	var/obj/structure/closet/best
	var/best_dist
	for(var/obj/structure/closet/secure_closet/C as anything in bot_instances_of(/obj/structure/closet/secure_closet))
		if(QDELETED(C) || C.z != my_z() || C.welded)
			continue
		var/area/A = get_area(C)
		var/fits = istype(C, /obj/structure/closet/secure_closet/evidence) || istype(A, /area/security/warden) && !istype(C, /obj/structure/closet/secure_closet/brig)
		if(gym_run)
			fits = istype(C, /obj/structure/closet/secure_closet/evidence) && A == get_area(owner)
		if(!fits)
			continue
		var/dist = get_dist(owner, C)
		if(best && dist >= best_dist)
			continue
		best = C
		best_dist = dist
	return best && can_walk_lawfully_to(best) ? best : null

/// What it's carrying that it found and that's evidence, not its own kit.
/datum/bot_brain/proc/found_contraband_on_me()
	for(var/obj/item/I in owner.GetAllContents())
		if(is_type_in_typecache(I, GLOB.bot_contraband))
			return I
	return null

/datum/bot_duty/contraband_sweep
	name = "a contraband sweep"
	jobs = list("Security Officer", "Detective")
	tier = BOT_DUTY_WORK
	priority = 10
	interval_min = 3000
	interval_max = 6000

/// The duty "a contraband sweep" (bot_duties.dm): asked while the bot is idle, every 5 min to 10 min. Starts the goal when there
/// is something to do and returns TRUE if it did.
/datum/bot_duty/contraband_sweep/try_start(datum/bot_brain/bot)
	if(bot.state != BOT_STATE_WANDER || bot.dangerous_suspect_in_sight() || bot.is_bot_traitor())
		return FALSE
	var/list/lockers = bot.lockers_to_sweep()
	if(!length(lockers) && !bot.found_contraband_on_me())
		return FALSE
	for(var/obj/structure/closet/C in lockers)
		GLOB.bot_swept_lockers[REF(C)] = world.time + BOT_SWEEP_LOCKER_REST //one officer's
	return bot.assign_goal(new /datum/bot_goal/contraband_sweep(lockers))

/datum/bot_goal/contraband_sweep
	lawful = TRUE
	doing = "on a sweep"
	holds_for_calls = TRUE
	var/list/lockers
	var/obj/structure/closet/current
	var/list/finds = list()

/datum/bot_goal/contraband_sweep/New(list/L)
	. = ..()
	lockers = L.Copy()
	target = length(lockers) ? lockers[1] : null

/// Works out what "on a sweep" is going to, each time it starts or is tried again; a goal left with no target is refused.
/datum/bot_goal/contraband_sweep/resolve_target(datum/bot_brain/bot)
	if(!target)
		target = bot.owner //only the evidence run left

/// The ways of going about "on a sweep", tried in order (bot_goals.dm); built from: staged.
/datum/bot_goal/contraband_sweep/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/// The work of "on a sweep", a stage (step.stage) a call - start, look, evidence: returns step.again() to come back in a moment,
/// GOAL_STEP_SUCCESS or GOAL_STEP_FAIL.
/datum/bot_goal/contraband_sweep/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	switch(step.stage)
		if("start")
			// The next locker: walked to, opened, looked in
			while(length(lockers))
				var/obj/structure/closet/next = lockers[1]
				if(!QDELETED(next) && !next.opened)
					break
				lockers.Cut(1, 2)
			if(!length(lockers))
				step.stage = "evidence"
				step.tries = 0
				return step.again(bot, 5)
			current = lockers[1]
			if(!H.Adjacent(current))
				return step.go_to(bot, current)
			bot.use_atom(current) //open, and what's in it is seen (closet open() hook, bot_knowledge.dm)
			if(!current.opened)
				lockers.Cut(1, 2)
				return step.again(bot, 5)
			bot.human_pause(current)
			step.stage = "look"
			return step.again(bot, 1 SECONDS)
		if("look")
			if(QDELETED(current))
				step.stage = "start"
				return step.again(bot, 5)
			for(var/obj/item/I in get_turf(current))
				if(is_type_in_typecache(I, GLOB.bot_contraband) && !I.anchored)
					if(++step.tries > 4)
						break
					if(!bot.make_hand_free() && H.get_active_held_item() && H.get_inactive_held_item())
						break
					bot.ready_in_hand(I) //off the floor where the open locker spilled it
					if(I.loc != H && !(I in H.GetAllContents()))
						break
					finds += I
					var/where = get_area_name(current, TRUE)
					bot_log(bot, "SWEEP: found [I] in [current] in [where]")
					bot_say(H, ";[pick("Found \a [I.name] stashed in a locker in [where].", "Somebody's stashed \a [I.name] in [where]. Taking it in.")]")
					bot.telemetry_event("sweep_find", list("item" = "[I.type]", "area" = where))
					bot_tally("contraband found on sweeps")
					bot.stash_stolen(I)
					return step.again(bot, 5)
			if(current.opened && H.Adjacent(current))
				bot.use_atom(current) //shut again
			bot_tally("lockers swept")
			lockers -= current
			current = null
			step.tries = 0
			step.stage = "start"
			return step.again(bot, 1 SECONDS)
		if("evidence")
			var/obj/item/I = bot.found_contraband_on_me()
			if(!I)
				return GOAL_STEP_SUCCESS
			var/obj/structure/closet/E = bot.find_evidence_locker()
			if(!E)
				return GOAL_STEP_SUCCESS //kept till there's somewhere to put it
			if(!H.Adjacent(E))
				return step.go_to(bot, E)
			if(!E.opened)
				bot.use_atom(E)
				if(!E.opened)
					return GOAL_STEP_FAIL //locked to it
				bot.human_pause(E)
			if(!bot.ready_in_hand(I))
				return GOAL_STEP_FAIL
			bot.use_item_on(I, E) //into the open locker (closet attackby())
			if(I.loc == H || (I in H.GetAllContents()))
				return GOAL_STEP_FAIL
			bot_log(bot, "SWEEP: [I] into [E] as evidence")
			bot_tally("contraband put in evidence")
			if(++step.actions < 40 && bot.found_contraband_on_me())
				return step.again(bot, 5)
			if(E.opened)
				bot.use_atom(E)
			return GOAL_STEP_SUCCESS
	return GOAL_STEP_FAIL

#undef BOT_SWEEP_LOCKER_REST
#undef BOT_SWEEP_LOCKERS
