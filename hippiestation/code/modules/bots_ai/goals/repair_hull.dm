// Holes in the hull (overnight 2026-11-07: action gaps). Engineers put smashed windows back (goals/repair_damage.dm), but a
// floor blown out to space - a meteor, a bomb, a saboteur's superboom - stayed open for the rest of the round, and the room
// round it with no air.
//
// The player's way: suited up if the air's gone, rods and a floor tile in the bag, stood on the floor beside the hole, a rod
// on the space tile for a lattice and a floor tile on the lattice for plating. Each one is noted as it happens (ChangeTurf
// to space, in the station's rooms, beside a floor), and whoever's free takes the nearest. The air comes back from the
// vents once it's shut.
//
// Entry points: /datum/bot_duty/patch_hull (Station Engineers, the Chief Engineer, Atmospheric Technicians, and helpers, every 30-90 s)
// takes the nearest breach in GLOB.bot_hull_breaches, which ChangeTurf() fills the moment a station tile becomes space
// (bot_note_breach()). It suits up if the air's gone, gets metal for rods and tiles, and lays a lattice rod and a tile from the floor beside.

/// How far off a hole is still gone for.
#define BOT_HULL_REACH 80
/// How long a hole it couldn't get at, or had nothing to patch with, is let be.
#define BOT_HULL_REST (5 MINUTES)

GLOBAL_LIST_EMPTY(bot_hull_breaches)
/// Hole -> when it opened: how long holes stay open, for tools/bot_gym/repair_report.py (the "BREACH:" lines in game.log)
GLOBAL_LIST_EMPTY(bot_breach_opened)

/// Every tile change: a station tile that turns to space is a breach (bot_note_breach()), one that's patched is noted as shut for the re-air (bot_note_hole_shut(), atmos_reair.dm).
/turf/ChangeTurf(path, list/new_baseturfs, flags)
	. = ..()
	// What it became, not what was asked for: a floor scraped away asks for /turf/baseturf_bottom, made space in there.
	if(length(GLOB.bot_brains) && istype(., /turf/open/space))
		bot_note_breach(.)
		bot_breach_alarm(.) //bot_hazards.dm: a bot stood by gets back from it now, not at its next look round
	else if(length(GLOB.bot_breach_opened) && GLOB.bot_breach_opened[.])
		var/turf/now = .
		var/opened = GLOB.bot_breach_opened[now]
		GLOB.bot_breach_opened -= now
		log_game("BREACH: shut after [round((world.time - opened) / 10)] s at [AREACOORD(now)] ([path])")
		bot_note_hole_shut(now) //goals/atmos_reair.dm: the room may want air

/// A tile of the station that's just become space, with floor beside it: a hole in the hull.
/proc/bot_note_breach(turf/T)
	if(!istype(T, /turf/open/space) || istype(T, /turf/open/space/transit))
		return
	var/area/A = get_area(T)
	if(!A || istype(A, /area/space) || istype(A, /area/shuttle) || istype(A, /area/solar) || istype(A, /area/science/test_area))
		return //out in space by design, or the toxins range: blown up on purpose
	if(!bot_hull_standing_spot(T))
		return
	GLOB.bot_hull_breaches |= T
	if(!GLOB.bot_breach_opened[T])
		GLOB.bot_breach_opened[T] = world.time
		log_game("BREACH: opened at [AREACOORD(T)]")
	bot_crew_noticed_breach(T) //bot_talk_more.dm: whoever's nearest says so

/// Floor beside the hole to work from: open, not space, not blocked.
/proc/bot_hull_standing_spot(turf/T)
	for(var/dir in GLOB.cardinals)
		var/turf/open/floor/F = get_step(T, dir)
		if(istype(F) && !is_blocked_turf(F, TRUE))
			return F
	return null

/datum/bot_brain
	var/hull_patched = 0
	/// Breach -> when it's worth another look.
	var/list/breaches_blocked
	/// No suit or no metal to be had: no hole is worth trying before this. Blocking only the hole it gave up on sent a Chief
	/// Engineer straight to the next of a bombed station's holes, to find no metal again, 12 times in 17 minutes (2026-11-10).
	var/hull_work_blocked_until = 0

/// The nearest hole this bot can get to and nobody else is seeing to.
/datum/bot_brain/proc/pick_breach()
	repair_door_plan = null
	var/list/holes = list() //hole -> how far off
	for(var/turf/T as anything in GLOB.bot_hull_breaches.Copy())
		if(!istype(T, /turf/open/space))
			GLOB.bot_hull_breaches -= T //patched
			continue
		if(T.z != owner.z || LAZYACCESS(breaches_blocked, T) > world.time || (gym_run && get_area(T) != get_area(owner)))
			continue
		if(taken_by_another(T) || get_dist(owner, T) > BOT_HULL_REACH)
			continue
		holes[T] = get_dist(owner, T)
	var/tries = 0
	while(length(holes) && tries++ < 3)
		var/turf/nearest
		for(var/turf/T as anything in holes)
			if(!nearest || holes[T] < holes[nearest])
				nearest = T
		holes -= nearest
		var/turf/spot = bot_hull_standing_spot(nearest)
		if(spot)
			if(can_walk_lawfully_to(spot))
				return nearest
			// In a room its ID doesn't open (Hippie's Teleporter Room, bombed): the AI asked for the door (goals/repair_damage.dm). Without
			// this the walk there found no path, every time: 25 tries given up in 6 bombed shifts (wallsboom, 2026-11-13).
			repair_door_plan = repair_doorstep(spot)
			if(repair_door_plan)
				return nearest
		LAZYSET(breaches_blocked, nearest, world.time + BOT_HULL_REST)
	return null

/// The duty: whoever's free takes the nearest hole it can get to.
/datum/bot_duty/patch_hull
	name = "patching the hull"
	jobs = list("Station Engineer", "Chief Engineer", "Atmospheric Technician")
	interval_min = 300
	interval_max = 900

/datum/bot_duty/patch_hull/try_start(datum/bot_brain/bot)
	if(!length(GLOB.bot_hull_breaches) || world.time < bot.hull_work_blocked_until)
		return FALSE
	var/turf/hole = bot.pick_breach()
	return hole ? bot.assign_goal(new /datum/bot_goal/patch_hull(hole, bot.repair_door_plan)) : FALSE

/// The goal: patch one hole from the floor beside it.
/datum/bot_goal/patch_hull
	lawful = TRUE
	exclusive = TRUE
	braves_bad_air = TRUE //the room round a hole has usually lost its air: it suits up first (ensure_suit_for_hull)
	doing = "patching a hole in the hull"
	/// The floor beside the hole it works from.
	var/turf/standing_spot

/datum/bot_goal/patch_hull/New(turf/hole, list/door_plan)
	. = ..()
	target = hole
	set_door_plan(door_plan) //goals/repair_damage.dm

/datum/bot_goal/patch_hull/door_reason()
	return "patch a hole in the hull"

/datum/bot_goal/patch_hull/resolve_target(datum/bot_brain/bot)
	if(!istype(target, /turf/open/space))
		target = null
		return
	standing_spot = bot_hull_standing_spot(target)
	if(!standing_spot)
		target = null

/datum/bot_goal/patch_hull/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/patch_hull/S = new
	var/datum/bot_step/move_to/to_spot = new
	to_spot.step_target = standing_spot
	S.steps = list(new /datum/bot_step/ensure_suit_for_hull(), new /datum/bot_step/get_hull_materials()) + steps_in() + list(to_spot, new /datum/bot_step/paced/patch_hull())
	return list(S)

/datum/bot_goal/patch_hull/on_give_up(datum/bot_brain/bot)
	if(target)
		LAZYSET(bot.breaches_blocked, target, world.time + BOT_HULL_REST)

/datum/bot_goal/patch_hull/on_success(datum/bot_brain/bot)
	GLOB.bot_hull_breaches -= target
	bot.hull_patched++
	bot_tally("hull breaches patched")
	bot_log(bot, "patched the hull at [bot_coord(target)]")

/datum/bot_strategy/patch_hull/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/// Into a suit first if the air by the hole has gone, as for any work in vacuum (goals/gear_up_eva.dm). One try.
/datum/bot_step/ensure_suit_for_hull
	/// Whether a suit has been tried for yet: one try, then the hole is left for five minutes.
	var/tried = FALSE

/datum/bot_step/ensure_suit_for_hull/execute(datum/bot_brain/bot)
	var/datum/bot_goal/patch_hull/G = bot.current_goal
	if(bot.is_eva_ready() || (istype(G) && G.standing_spot && bot.turf_air_is_breathable(G.standing_spot)))
		return GOAL_STEP_SUCCESS
	if(tried)
		bot_log(bot, "no suit to be had for the hole at [bot_coord(G?.target)] - leaving it")
		bot.hull_work_blocked_until = world.time + BOT_HULL_REST
		return GOAL_STEP_FAIL
	tried = TRUE
	if(bot.suspend_goal_for(new /datum/bot_goal/gear_up_for_eva()))
		return GOAL_STEP_PENDING
	// No suit could be set going for (none to be had, or it has given up on one a few times running: gear_up_eva.dm rests that): the same as
	// no suit, for every hole, not only this one. Only this hole was let be before, and each next one of a bombed station's holes was tried
	// the same way a moment later: five give-ups in 80 s, an assistant helper on fin1205c run10 (Jo Sandoval, 14 minutes in all).
	bot_log(bot, "no suit to be had for the hole at [bot_coord(G?.target)] - leaving it")
	bot.hull_work_blocked_until = world.time + BOT_HULL_REST
	return GOAL_STEP_FAIL

/// A rod and a floor tile (or more). As an engineer does: made from metal sheets with the sheet's own menu, a couple of
/// sheets fetched if it has none; ready-made rods and tiles only if there's no metal to be had. Ready-made ones are rare
/// on a station: looking only for those, 109 of 133 tries in two meteor shifts found none and gave up.
/datum/bot_step/get_hull_materials
	/// Whether metal, rods and tiles have each been fetched: one trip each.
	var/tried_metal = FALSE
	var/tried_rods = FALSE
	var/tried_tiles = FALSE

/datum/bot_step/get_hull_materials/execute(datum/bot_brain/bot)
	var/turf/T = bot.current_goal?.target
	var/need_rods = !(locate(/obj/structure/lattice) in T) && !bot.carried_stack(/obj/item/stack/rods, 1)
	if(need_rods && bot.carried_stack(/obj/item/stack/sheet/metal, 1))
		need_rods = !bot.make_from_metal(/obj/item/stack/rods)
	var/need_tiles = !bot.carried_stack(/obj/item/stack/tile/plasteel, 1)
	if(need_tiles && bot.carried_stack(/obj/item/stack/sheet/metal, 1))
		need_tiles = !bot.make_from_metal(/obj/item/stack/tile/plasteel)
	if(!need_rods && !need_tiles)
		return GOAL_STEP_SUCCESS
	// Nothing found for one is no reason not to look for the next.
	if(!tried_metal)
		tried_metal = TRUE
		if(fetch(bot, /obj/item/stack/sheet/metal))
			return GOAL_STEP_PENDING
	if(need_rods && !tried_rods)
		tried_rods = TRUE
		if(fetch(bot, /obj/item/stack/rods))
			return GOAL_STEP_PENDING
	if(need_tiles && !tried_tiles)
		tried_tiles = TRUE
		if(fetch(bot, /obj/item/stack/tile/plasteel))
			return GOAL_STEP_PENDING
	bot_log(bot, "nothing to patch the hull with: no metal, rods or floor tiles to be had")
	bot.hull_work_blocked_until = world.time + BOT_HULL_REST
	return GOAL_STEP_FAIL

/// One lot of `result_type` (rods, floor tiles) from a metal sheet in hand, through the stack's own menu (stack/Topic
/// "make"), and picked up off the floor where it lands.
/datum/bot_brain/proc/make_from_metal(result_type)
	return make_from_stack(/obj/item/stack/sheet/metal, result_type) //goals/crafting.dm

/// One fetch for the materials: TRUE if the goal waits for it.
/datum/bot_step/get_hull_materials/proc/fetch(datum/bot_brain/bot, stack_type)
	var/datum/bot_goal/acquire_item_type/get = new
	get.item_type = stack_type
	get.lawful = TRUE
	get.doing = "getting what it takes to patch the hull"
	return bot.suspend_goal_for(get)

/// From beside it: a rod for the lattice, then a tile on the lattice.
/datum/bot_step/paced/patch_hull
	max_clicks = 6

/datum/bot_step/paced/patch_hull/do_click(datum/bot_brain/bot)
	var/turf/T = bot.current_goal?.target
	var/mob/living/carbon/human/H = bot.owner
	if(!istype(T, /turf/open/space) || H.incapacitated() || !H.Adjacent(T))
		return FALSE
	H.face_atom(T)
	if(!(locate(/obj/structure/lattice) in T))
		var/obj/item/stack/rods/rods = bot.carried_stack(/obj/item/stack/rods, 1)
		if(!rods || !bot.ready_in_hand(rods))
			return FALSE
		bot.use_tool_on(rods, T) //space/attackby(): a lattice
		wait_for = 8
		return TRUE
	var/obj/item/stack/tile/plasteel/tile = bot.carried_stack(/obj/item/stack/tile/plasteel, 1)
	if(!tile || !bot.ready_in_hand(tile))
		return FALSE
	bot.use_tool_on(tile, T) //on the lattice: plating
	wait_for = 8
	return TRUE

/datum/bot_step/paced/patch_hull/finish(datum/bot_brain/bot)
	var/turf/T = bot.current_goal?.target
	return (T && !istype(T, /turf/open/space)) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL
#undef BOT_HULL_REACH
#undef BOT_HULL_REST
