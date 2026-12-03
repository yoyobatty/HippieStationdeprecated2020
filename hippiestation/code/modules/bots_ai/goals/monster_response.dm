// Monsters on the station (the gaps list of 2026-11-29: antagonists the crew had no response to). Bots fought a giant spider, a carp, a
// xenomorph or a slaughter demon only once it had hit them; nobody called one in, Security never came, and the rest of the crew walked on
// past it. What a player does on seeing one:
//
//  - calls it in on the radio ("There's a giant spider in Medbay!"), once between all of them, and Security is sent (bot_dispatch_security())
//  - Security, and anybody brave enough with something to hit it with, goes for it (on_attacked(): the ordinary fight)
//  - everybody else gets clear of it
//
// Lavaland's fauna stay the miners' (bot_fighting.dm fight_fauna()); pets, mice and the like aren't monsters.
//
// Entry points: notice_monsters() (the brain's tick, every two seconds) and bot_refresh_monsters().

/// What counts: the station's hostile mobs, not the asteroid's.
GLOBAL_LIST_INIT(bot_monster_types, typecacheof(list(
	/mob/living/simple_animal/hostile,
	/mob/living/carbon/alien,
	/mob/living/simple_animal/slaughter,
	/mob/living/simple_animal/revenant,
)))
GLOBAL_LIST_INIT(bot_not_monster_types, typecacheof(list(
	/mob/living/simple_animal/hostile/asteroid,
	/mob/living/simple_animal/hostile/retaliate,
	/mob/living/simple_animal/hostile/mimic/crate,
	/mob/living/simple_animal/hostile/megafauna,
	/mob/living/simple_animal/hostile/blob,
)))

/// The monsters alive on the station's levels, looked up every few seconds for everybody (GLOB.mob_living_list is a few hundred).
GLOBAL_LIST_EMPTY(bot_monsters)
GLOBAL_VAR_INIT(bot_monsters_at, -INFINITY)
/// Monster (REF) -> when it was last called in, by anybody
GLOBAL_LIST_EMPTY(bot_monster_called)

/// Whether this is a monster the crew call in and keep away from: a hostile station mob that can hurt (not Lavaland's fauna, pets
/// or summons, an unrevealed revenant, or a coded-hostile one that's harmless).
/proc/bot_is_monster(mob/living/M)
	if(M.stat == DEAD || !is_type_in_typecache(M, GLOB.bot_monster_types) || is_type_in_typecache(M, GLOB.bot_not_monster_types))
		return FALSE
	if(istype(M, /mob/living/simple_animal/revenant))
		var/mob/living/simple_animal/revenant/R = M
		return R.revealed //an unrevealed one can't be seen
	if(("neutral" in M.faction) || ("station" in M.faction))
		return FALSE //somebody's pet, a friendly golem's summons
	// Coded hostile but harmless: the janitor's lizard hunts cockroaches (MetaStation's Wags-His-Tail, 2 damage at most), and a dozen of
	// the crew went for it in the dt1 batch
	var/mob/living/simple_animal/hostile/S = M
	if(istype(S) && S.melee_damage_upper < 5 && !S.ranged)
		return FALSE
	return TRUE

/// The monsters alive on the station's levels, looked up at most once every 5 seconds for everybody (GLOB.mob_living_list is a
/// few hundred). The list holds the mobs themselves: it's cut and filled again each look.
/proc/bot_refresh_monsters()
	if(world.time < GLOB.bot_monsters_at + 5 SECONDS)
		return GLOB.bot_monsters
	GLOB.bot_monsters_at = world.time
	GLOB.bot_monsters.Cut()
	for(var/mob/living/M as anything in GLOB.mob_living_list)
		if(bot_is_monster(M) && (is_station_level(M.z) || istype(get_area(M), /area/bot_gym)))
			GLOB.bot_monsters += M
	return GLOB.bot_monsters

/datum/bot_brain
	var/next_monster_look = 0

/// A look for monsters in sight, every couple of seconds. TRUE if it's done something about one (the caller's tick ends there).
/datum/bot_brain/proc/notice_monsters()
	if(world.time < next_monster_look)
		return FALSE
	next_monster_look = world.time + 2 SECONDS
	var/list/monsters = bot_refresh_monsters()
	if(!length(monsters) || state == BOT_STATE_COMBAT || gone_loud())
		return FALSE
	var/mob/living/nearest
	var/nearest_dist
	for(var/mob/living/M as anything in monsters)
		if(QDELETED(M) || M.z != owner.z)
			continue
		var/dist = get_dist(owner, M)
		if(dist > 7 || (nearest && dist >= nearest_dist))
			continue
		if(gym_run && get_area(M) != get_area(owner))
			continue
		if(!(M in view(7, owner)) || bot_monster_contained(M, owner))
			continue
		nearest = M
		nearest_dist = dist
	if(!nearest)
		return FALSE
	var/where = get_area_name(nearest, TRUE)
	// Called in: once a minute between everybody, for each one
	if(world.time > GLOB.bot_monster_called[REF(nearest)] && has_headset() && !gym_scripted)
		GLOB.bot_monster_called[REF(nearest)] = world.time + 1 MINUTES
		bot_say(owner, ";[pick("There's \a [nearest.name] in [where]!", "[capitalize(nearest.name)] in [where]! Security!", "Help, \a [nearest.name], [where]!")]")
		bot_log(src, "MONSTER: called in \a [nearest] in [where]")
		bot_tally("monsters called in")
		bot_dispatch_security(get_turf(nearest), nearest.name, owner) //goals/security_tactics.dm
	// Security, and somebody brave with something to hit it with, goes for it; anybody else gets clear
	if(takes_on_monster())
		bot_log(src, "MONSTER: going for \a [nearest] in [where]")
		on_attacked(nearest, "stepped in", null)
		return TRUE
	if(nearest_dist <= 5 && !istype(current_goal, /datum/bot_goal/run_from))
		return run_from(nearest, "\a [nearest.name]'s about") //only TRUE if it's off: a way out it couldn't find froze it where it stood, the tick ended here every two seconds
	return FALSE

/// Whether it goes for a monster rather than getting clear of it: Security, a hunter, or somebody brave with something to hit it with.
/datum/bot_brain/proc/takes_on_monster()
	var/obj/item/weapon = owner.get_active_held_item()
	var/armed = (weapon && weapon.force >= 10) || find_usable_gun()
	return is_security_job() || (armed && nerve >= 0.6) || playstyle == BOT_STYLE_HUNTER

/// Wakes a creature nobody's playing whose AI is parked (AI_Z_OFF: no player's client on its level; AI_IDLE), as a player walking up to it
/// would have: one that's off on purpose (AI_OFF: a gym's, an admin's) stays off. TRUE if it woke.
/proc/bot_wake_creature(mob/living/simple_animal/S)
	if(!istype(S) || S.ckey || S.stat == DEAD || !S.can_have_ai || (S.AIStatus != AI_Z_OFF && S.AIStatus != AI_IDLE))
		return FALSE
	S.toggle_ai(AI_ON)
	return S.AIStatus == AI_ON

/// Behind glass or a wall from this bot: a slime pen's gold-core monsters, a carp outside the window. It can see them, they can't get to it.
/// In the w1b batch a Chief Engineer and a chemist stood frozen three minutes in Xenobiology, a monster in a pen in sight and no way to run
/// from it.
/proc/bot_monster_contained(mob/living/M, mob/living/watcher)
	for(var/turf/T in getline(watcher, M))
		if(T == get_turf(watcher) || T == get_turf(M))
			continue
		if(T.density)
			return TRUE
		for(var/obj/O in T)
			if(O.density && (istype(O, /obj/structure/window) || istype(O, /obj/structure/grille) || istype(O, /obj/machinery/door)))
				return TRUE
	return FALSE
