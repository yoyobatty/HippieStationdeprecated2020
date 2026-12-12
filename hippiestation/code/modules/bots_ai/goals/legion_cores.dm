// Regenerative cores: what a miner takes off the hivelords and legions it shoots, and keeps for when it's hurt and for the boss fights.
// code/modules/mining/equipment/regenerative_core.dm: smeared on, a core heals everything at once (Hippie took tg's nerf back out,
// revive(full_heal = 1)). It goes inert four minutes after the beast dies, unless stabilizing serum (the mining vendor, 400 points, one core
// each) goes into it first. What a player does:
//
//  - a fresh core on the floor in sight (it just shot the beast): over and picks it up, up to four
//  - the serum into one that isn't stabilized, if it has serum
//  - hurt badly (half its health or worse) on Lavaland: a core, before a medipen. A core that'll go inert soon goes on any real hurt rather
//    than to waste
//  - in a boss fight, the core first when it's going badly (goals/megafauna.dm fight())
//
// Before this no bot ever touched a core: hunters fought the colossus and bubblegum with two survival pens, and lost.

/// How many cores it carries at most
#define BOT_CORES_CARRIED 4
/// A core not stabilized goes inert this long after it's made (regenerative_core/Initialize(): 2400)
#define BOT_CORE_LIFE (4 MINUTES)
/// Its own health share a core goes on, out of a fight with a boss
#define BOT_CORE_HEAL_AT 0.5

/// world param bot-cores=off: bots leave cores alone, as before this file (the A/B for it)
GLOBAL_VAR_INIT(bot_cores_off, world.params["bot-cores"] == "off")

/datum/bot_brain
	var/next_core_look = 0
	var/next_core_use = 0
	/// Cores it picked up (weakref) -> when it first saw them, to know which go inert first
	var/list/cores_seen_at

/// A core that still heals, out of what it carries
/datum/bot_brain/proc/carried_cores()
	. = list()
	if(GLOB.bot_cores_off)
		return
	for(var/obj/item/organ/regenerative_core/C in owner.GetAllContents())
		if(!C.inert && !C.owner)
			. += C

/// The core to use first: the one that goes inert soonest, stabilized ones last
/datum/bot_brain/proc/core_to_use()
	var/obj/item/organ/regenerative_core/best
	var/best_left
	for(var/obj/item/organ/regenerative_core/C as anything in carried_cores())
		var/left = core_time_left(C)
		if(!best || left < best_left)
			best = C
			best_left = left
	return best

/// How long a core has before it goes inert: forever, stabilized; otherwise from when it was first seen (it was made a little before)
/datum/bot_brain/proc/core_time_left(obj/item/organ/regenerative_core/C)
	if(C.preserved)
		return INFINITY
	var/seen = LAZYACCESS(cores_seen_at, REF(C)) || world.time
	return seen + BOT_CORE_LIFE - world.time

/// Smears a core on itself. TRUE if it healed, "drawn" if it took the core out for the next look.
/datum/bot_brain/proc/use_core(obj/item/organ/regenerative_core/C, why)
	var/mob/living/carbon/human/H = owner
	if(!C || C.inert || world.time < next_core_use || H.incapacitated() || GLOB.bot_cores_off)
		return FALSE
	if(!(C in H.held_items))
		if(!ready_in_hand(C))
			bot_log(src, "CORES: couldn't get [C] out of [C.loc]")
			next_core_use = world.time + 2 SECONDS
			return FALSE
		// Out of the belt now, on to itself the next look. Taken out and smeared in the same instant, it was an instant_click tell 11 times
		// in one run of the capstone cases (gym, 2026-12-12).
		next_core_use = world.time + 2
		return "drawn"
	var/before = H.health
	next_core_use = world.time + 3 SECONDS
	H.face_atom(H)
	H.changeNext_move(CLICK_CD_MELEE)
	telemetry_clicked(H)
	C.afterattack(H, H, TRUE)
	if(!QDELETED(C))
		bot_log(src, "CORES: [C] didn't take ([C.inert ? "inert" : "still whole"], in [C.loc])")
		return FALSE
	LAZYREMOVE(cores_seen_at, REF(C))
	bot_log(src, "CORES: smeared a core on myself at [round(before)] health ([why]): now [round(H.health)]")
	bot_tally("regenerative cores used")
	telemetry_event("core", list("what" = "used", "why" = why, "health" = round(before)))
	return TRUE

/// The look round for cores and what to do with them, from mind_fauna() on Lavaland: hurt badly, one goes on; a core that'll be gone soon
/// goes on any real hurt; serum into one that isn't stabilized; a fresh one on the floor in sight, picked up. TRUE if it did something.
/datum/bot_brain/proc/mind_cores()
	if(world.time < next_core_look || !(is_miner() || pursuit == BOT_PURSUIT_EXPLORE) || GLOB.bot_cores_off)
		return FALSE
	next_core_look = world.time + 1 SECONDS
	var/mob/living/carbon/human/H = owner
	if(H.incapacitated())
		return FALSE
	var/list/cores = carried_cores()
	// A boss fight uses its own (megafauna_hunt/fight()): not here, mid-dodge
	var/fighting_boss = istype(current_goal, /datum/bot_goal/megafauna_hunt) && state == BOT_STATE_GOAL
	if(length(cores) && !fighting_boss)
		var/obj/item/organ/regenerative_core/C = core_to_use()
		if(H.health < H.maxHealth * BOT_CORE_HEAL_AT)
			return use_core(C, "hurt")
		if(H.health < H.maxHealth * 0.8 && core_time_left(C) < 40 SECONDS)
			return use_core(C, "before it goes inert")
	// Serum into one that isn't stabilized yet
	if(length(cores) && !fighting_boss)
		var/obj/item/hivelordstabilizer/S = find_carried_tool(/obj/item/hivelordstabilizer)
		if(S)
			for(var/obj/item/organ/regenerative_core/C as anything in cores)
				if(C.preserved)
					continue
				if(ready_in_hand(S))
					S.afterattack(C, H, TRUE)
					if(C.preserved)
						bot_log(src, "CORES: stabilizing serum into [C]: it keeps now")
						bot_tally("regenerative cores stabilized")
						return TRUE
				break
	// A fresh one on the floor in sight: picked up, as a miner does once the beast is down
	if(length(cores) >= BOT_CORES_CARRIED || fighting_boss || state == BOT_STATE_COMBAT || in_mech())
		return FALSE
	for(var/obj/item/organ/regenerative_core/C in view(5, H))
		if(C.inert || !isturf(C.loc) || bot_turf_is_deadly(get_turf(C)) || boss_near(C, 9))
			continue
		if(!LAZYACCESS(cores_seen_at, REF(C)))
			LAZYSET(cores_seen_at, REF(C), world.time)
		if(H.Adjacent(C))
			if(try_pickup_target(C, TRUE))
				stow_item(C)
				bot_log(src, "CORES: picked up [C] ([length(cores) + 1] now)")
				bot_tally("regenerative cores picked up")
				return TRUE
			continue
		if(suspend_goal_for(new /datum/bot_goal/take_item/exact(C)))
			bot_log(src, "CORES: going for [C] on the floor at [bot_coord(get_turf(C))]")
			return TRUE
	return FALSE
