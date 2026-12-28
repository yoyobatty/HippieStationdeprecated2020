// Putting the station back: what's been smashed gets fixed, and what's been going on gets taken seriously.
//
//  - Engineers rebuild the windows. Every full window destroyed goes on a list, and whoever's free takes the nearest:
//    the player's way, rods for the grille if that went too (stood on the tile, from the stack's own menu), then glass
//    clicked on the grille. Rods and glass come out of whatever locker or crate has them.
//  - A head of staff who hears the place is going to pieces goes to a communications console and puts the station on
//    blue alert.
//
// Entry points: /datum/bot_duty/repair_windows and rebuild_walls (Station Engineers, the Chief Engineer, and helpers, every 30-90 s) take the nearest
// window or wall in GLOB.bot_wrecks / bot_lost_walls (written down by obj_destruction() and ChangeTurf()) that they can get to, and reinforce a wall put
// back plain. repair_doorstep() / ask_ai_for_door is the way into a room the ID doesn't open (shared by the other repairs), /datum/bot_duty/raise_alert
// is the heads' blue alert, and /datum/bot_duty/gravity (urgent, interrupts) is the generator going off.

/// Major crimes going unanswered before somebody in command raises the alert.
#define BOT_ALERT_MAJOR_CRIMES 2
/// How long a window, wall or hole it couldn't get at, or had no materials for, is let be.
#define BOT_REPAIR_REST (5 MINUTES)
/// How far window_side() looks round each side of a window. A side with this much floor to walk isn't somewhere to be shut in.
#define BOT_WINDOW_SIDE_TILES 60
/// How long a wall that wouldn't take reinforcing is let be.
#define BOT_REINFORCE_REST (10 MINUTES)
/// How far round a lost wall a hole in the hull still holds the wall back (the bomb's crater is across the way to it).
#define BOT_WALL_BREACH_RANGE 2
/// How far off a lost wall is still gone for.
#define BOT_WALL_REACH 80
/// How far from a repair a door into its room is looked for.
#define BOT_DOORSTEP_REACH 30
/// Asking to be let in: how long altogether, how long on the radio before somebody with access is called as well, how long that call is
/// waited on, how long after the first radio ask the door's own request is pressed, between two radio asks, and how long the door that opens
/// is its way in.
#define BOT_DOOR_ASK_PATIENCE (70 SECONDS)
#define BOT_DOOR_AI_WAIT (35 SECONDS)
#define BOT_DOOR_CALL_PATIENCE (90 SECONDS)
#define BOT_DOOR_PRESS_AFTER (12 SECONDS)
#define BOT_DOOR_ASK_GAP (30 SECONDS)
#define BOT_DOOR_LET_IN_TIME (20 SECONDS)
/// How long the gravity generator is let be after a try came to nothing.
#define BOT_GRAVITY_REST (4 MINUTES)

/// Something smashed that hasn't been put back.
/datum/bot_wreck
	var/turf/where
	var/smashed_at = 0

GLOBAL_LIST_EMPTY(bot_wrecks)

/// A full window destroyed: from obj_destruction(). Anything else that breaks is left for somebody to notice.
/proc/bot_note_wreckage(obj/O)
	var/obj/structure/window/W = O
	if(!istype(W) || !W.fulltile || !length(GLOB.bot_brains))
		return
	var/turf/T = get_turf(W)
	if(!T)
		return
	for(var/datum/bot_wreck/known as anything in GLOB.bot_wrecks)
		if(known.where == T)
			return
	var/datum/bot_wreck/wreck = new
	wreck.where = T
	wreck.smashed_at = world.time
	GLOB.bot_wrecks += wreck

/datum/bot_brain
	var/windows_rebuilt = 0
	/// Wreck -> when it's worth another look.
	var/list/wrecks_blocked

/// The nearest smashed window this bot can walk to and nobody else has in hand.
/datum/bot_brain/proc/pick_wreck()
	var/list/wrecks = list() //wreck -> how far off
	for(var/datum/bot_wreck/wreck as anything in GLOB.bot_wrecks.Copy())
		var/turf/T = wreck.where
		var/obj/structure/window/W = locate() in T
		if(W?.anchored)
			GLOB.bot_wrecks -= wreck //somebody got to it
			continue
		if(T.z != owner.z || LAZYACCESS(wrecks_blocked, wreck) > world.time || (gym_run && get_area(T) != get_area(owner)))
			continue
		var/obj/structure/grille/G = locate() in T
		if(taken_by_another(G || T))
			continue
		wrecks[wreck] = get_dist(owner, T)
	var/tries = 0
	while(length(wrecks) && tries++ < 3)
		var/datum/bot_wreck/nearest
		for(var/datum/bot_wreck/wreck as anything in wrecks)
			if(!nearest || wrecks[wreck] < wrecks[nearest])
				nearest = wreck
		wrecks -= nearest
		var/turf/side = window_side(nearest.where)
		if(side && can_walk_lawfully_to(side))
			return nearest
		LAZYSET(wrecks_blocked, nearest, world.time + BOT_REPAIR_REST)
	return null

/// The duty: the nearest smashed window it can get to.
/datum/bot_duty/repair_windows
	name = "fixing the windows"
	jobs = list("Station Engineer", "Chief Engineer")
	interval_min = 300
	interval_max = 900

/datum/bot_duty/repair_windows/try_start(datum/bot_brain/bot)
	if(!length(GLOB.bot_wrecks))
		return FALSE
	var/datum/bot_wreck/wreck = bot.pick_wreck()
	return wreck ? bot.assign_goal(new /datum/bot_goal/repair_window(wreck)) : FALSE

/// The goal: rods for the grille if that went too, then glass on the grille, from beside it.
/datum/bot_goal/repair_window
	lawful = TRUE
	exclusive = TRUE
	doing = "fixing a window somebody put in"
	var/datum/bot_wreck/wreck
	/// The side it's put in from (window_side()), settled as the bot sets off
	var/turf/side

/datum/bot_goal/repair_window/New(datum/bot_wreck/W)
	. = ..()
	wreck = W

/datum/bot_goal/repair_window/resolve_target(datum/bot_brain/bot)
	var/obj/structure/grille/G = locate() in wreck.where
	target = G || wreck.where

/datum/bot_goal/repair_window/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/repair_window/S = new
	S.steps = list(new /datum/bot_step/get_window_materials(), new /datum/bot_step/move_to/window_spot(), new /datum/bot_step/paced/rebuild_window())
	return list(S)

/datum/bot_goal/repair_window/on_give_up(datum/bot_brain/bot)
	LAZYSET(bot.wrecks_blocked, wreck, world.time + BOT_REPAIR_REST)

/datum/bot_goal/repair_window/on_success(datum/bot_brain/bot)
	GLOB.bot_wrecks -= wreck
	bot.windows_rebuilt++
	bot_log(bot, "rebuilt the window at [bot_coord(wreck.where)]")

/datum/bot_strategy/repair_window/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/// A stack this bot has on it with at least `amount` left.
/datum/bot_brain/proc/carried_stack(stack_type, amount)
	var/obj/item/stack/S = find_carried_tool(stack_type)
	if(S && S.get_amount() >= amount)
		return S
	// Not only the first one found: a sheet left over from the last job came first, and the full stack just fetched wasn't looked at
	for(var/obj/item/stack/other in owner.GetAllContents())
		if(other != S && istype(other, stack_type) && other.get_amount() >= amount && is_carried(other))
			return other
	return null

/// Rods if it'll need them, and glass. One trip each at most, and if there's none to be had that's the end of it.
/datum/bot_step/get_window_materials
	/// Whether rods have been fetched: one trip.
	var/tried_rods = FALSE
	/// Whether glass has been fetched: one trip.
	var/tried_glass = FALSE
	/// Whether a screwdriver has been fetched: one trip.
	var/tried_screwdriver = FALSE

/datum/bot_step/get_window_materials/execute(datum/bot_brain/bot)
	var/datum/bot_goal/repair_window/G = bot.current_goal
	var/obj/structure/grille/grille = locate() in G.wreck.where
	if((!grille || grille.broken) && !bot.carried_stack(/obj/item/stack/rods, 2))
		if(tried_rods)
			return GOAL_STEP_FAIL
		tried_rods = TRUE
		return fetch(bot, /obj/item/stack/rods)
	if(!bot.carried_stack(/obj/item/stack/sheet/glass, 2))
		if(tried_glass)
			return GOAL_STEP_FAIL
		tried_glass = TRUE
		return fetch(bot, /obj/item/stack/sheet/glass)
	if(!bot.find_carried_tool(/obj/item/screwdriver))
		if(tried_screwdriver)
			return GOAL_STEP_FAIL
		tried_screwdriver = TRUE
		return fetch(bot, /obj/item/screwdriver)
	return GOAL_STEP_SUCCESS

/// One fetch for the stack: TRUE if the goal waits for it.
/datum/bot_step/get_window_materials/proc/fetch(datum/bot_brain/bot, stack_type)
	var/datum/bot_goal/acquire_item_type/get = new
	get.item_type = stack_type
	get.min_amount = 2 //what a window takes of either (only counted for a stack)
	get.lawful = TRUE
	get.doing = "getting supplies for a repair"
	return bot.suspend_goal_for(get) ? GOAL_STEP_PENDING : GOAL_STEP_FAIL

/// The clicks: rods for the grille, glass on it, from beside it (not stood on the tile).
/datum/bot_step/paced/rebuild_window
	max_clicks = 8

/datum/bot_step/paced/rebuild_window/do_click(datum/bot_brain/bot)
	var/datum/bot_goal/repair_window/G = bot.current_goal
	var/turf/T = G?.wreck?.where
	var/mob/living/carbon/human/H = bot.owner
	if(!T || H.incapacitated())
		return FALSE
	// Glass on a grille goes in loose. Loose, it lets the air through and the draught blew it off out to space (gym, duty/repair/from_outside).
	var/obj/structure/window/put_in = locate() in T
	if(put_in)
		if(put_in.anchored)
			return FALSE
		var/obj/item/screwdriver/driver = bot.find_carried_tool(/obj/item/screwdriver)
		if(!driver || get_dist(H, T) > 1)
			return FALSE
		bot.use_tool_on(driver, put_in)
		return TRUE
	var/obj/structure/grille/grille = locate() in T
	// Glazed from the space side, the window shuts it out there. An engineer went out through the gap for a rod lying in space, put the
	// window back from outside and ran his tank dry against it (Bot Shift n1214b run4, Sam Delacroix).
	var/turf/here = get_turf(H)
	var/turf/inside = G.side
	if(here != T && isspaceturf(here) && inside)
		if(grille && !grille.broken)
			bot_log(bot, "I'd shut myself out on this side of [T] - leaving it")
			return FALSE
		// A click that only waits isn't counted against max_clicks. A step that didn't go was tried every half second for three minutes
		// (Bot Shift n1214d run12, Skyler Voss).
		if(!step_to(H, T))
			bot_log(bot, "can't get onto [T] from out here - leaving it")
			return FALSE
		wait_for = 5
		return TRUE
	if(!grille)
		var/obj/item/stack/rods/rods = bot.carried_stack(/obj/item/stack/rods, 2)
		if(!rods)
			return FALSE
		if(here != T) //the rods are made up into a grille underfoot
			if(!step_to(H, T))
				return FALSE
			wait_for = 5
			return TRUE
		if(!bot.ready_in_hand(rods))
			return FALSE
		bot.human_pause(rods)
		usr = H //the stack's menu goes by whoever clicked it
		rods.Topic(null, list("make" = "1", "multiplier" = "1"))
		wait_for = 5
		return TRUE
	if(grille.broken)
		var/obj/item/stack/rods/rods = bot.carried_stack(/obj/item/stack/rods, 1)
		if(!rods)
			return FALSE
		bot.use_tool_on(rods, grille)
		wait_for = 5
		return TRUE
	// The window comes down on the tile: not with the bot stood on it. Off it to the station side.
	if(get_turf(H) == T)
		var/stepped = FALSE
		if(inside && !is_blocked_turf(inside, TRUE))
			stepped = step_to(H, inside)
		if(!stepped)
			for(var/turf/open/next_to in get_adjacent_open_turfs(T))
				if(!is_blocked_turf(next_to, TRUE) && step_to(H, next_to))
					stepped = TRUE
					break
		if(!stepped)
			bot_log(bot, "nowhere to step off [T] to put the glass in - leaving it")
			return FALSE
		wait_for = 5
		return TRUE
	var/obj/item/stack/sheet/glass/glass = bot.carried_stack(/obj/item/stack/sheet/glass, 2)
	if(!glass)
		return FALSE
	bot.use_tool_on(glass, grille) //grille/attackby(): a 2 second do_after
	return TRUE

/// The side to put a window in from: a floor beside it that isn't space, the one with the most air. Not one the window would shut the bot up
/// in: a Chief Engineer spacewalked to a gap in the Chapel, stepped in by it, and glazed it from a single tile behind a door their card doesn't
/// open. Their tank ran out there (Bot Shift night_after run2, Micah Pemberton). Null when there's no such side, and the window's left.
/datum/bot_brain/proc/window_side(turf/T)
	var/list/here = tiles_without(get_turf(owner), T)
	var/turf/open/best
	for(var/turf/open/next_to in get_adjacent_open_turfs(T))
		if(isspaceturf(next_to) || (best && next_to.air?.return_pressure() <= best.air?.return_pressure()))
			continue
		if(!here[next_to])
			var/list/there = tiles_without(next_to, T)
			if(length(there) < BOT_WINDOW_SIDE_TILES && length(there) < length(here))
				continue
		best = next_to
	return best

/// The tiles this bot can get to from `start` with `shut` closed to it, up to BOT_WINDOW_SIDE_TILES of them.
/datum/bot_brain/proc/tiles_without(turf/start, turf/shut)
	var/list/seen = list()
	seen[start] = TRUE
	var/list/queue = list(start)
	var/obj/item/card/id/id_card = route_card()
	var/simulated_only = !can_path_through_space()
	var/was = pathing_no_tailgating
	var/was_measuring = measuring_shut_in
	pathing_no_tailgating = TRUE
	measuring_shut_in = TRUE
	var/at = 1
	while(at <= length(queue) && length(queue) < BOT_WINDOW_SIDE_TILES)
		var/turf/from = queue[at++]
		for(var/d in GLOB.cardinals)
			var/turf/next = get_step(from, d)
			if(!next || next == shut || seen[next] || !from.bot_reachable_strict(owner, next, id_card, simulated_only))
				continue
			seen[next] = TRUE
			queue += next
	pathing_no_tailgating = was
	measuring_shut_in = was_measuring
	return seen

/// To the side it's put in from, not to the window. That was walked to by the nearest way: 13 of 16 repairs in a batch went out through External
/// Access to the space side of a whole grille, where glazing it would shut the bot out, and were given up there (Bot Shift night_base). With the
/// grille gone the walk went through the gap, to whichever tile beside it came first.
/datum/bot_step/move_to/window_spot/execute(datum/bot_brain/bot)
	var/datum/bot_goal/repair_window/G = bot.current_goal
	var/turf/T = G?.wreck?.where
	if(!T)
		return GOAL_STEP_FAIL
	if(!G.side)
		G.side = bot.window_side(T)
	if(!G.side)
		bot_log(bot, "no side of [T] to put the glass in from without shutting myself in - leaving it")
		return GOAL_STEP_FAIL
	step_target = G.side
	return ..()

/datum/bot_step/paced/rebuild_window/finish(datum/bot_brain/bot)
	var/datum/bot_goal/repair_window/G = bot.current_goal
	var/obj/structure/window/W = locate() in G?.wreck?.where
	return W?.anchored ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

// ---------------------------------------------------------------------------------------------
// Walls
// ---------------------------------------------------------------------------------------------
// The user's ruling (2026-11-13, after the wiki guides review): engineers put back what's been destroyed "back to the map". A wall that's
// gone (blown out, smashed, burnt through, taken apart) goes on a list the moment its tile stops being a wall, and whoever's free takes
// the nearest. The player's way (girders.dm): a girder from two metal sheets with the stack's own menu ("wall girders"), stood on the
// tile; then from beside it two more metal sheets on the girder for a wall, or a plasteel sheet to reinforce the girder and a second to
// finish a reinforced wall. A girder the wall left behind is built on as it is. It's put back as it was, plain or reinforced. A wall
// open to space has usually taken the room's air with it, so it suits up first, as for a hole in the hull; a tile that's gone to space
// itself gets its floor back first (repair_hull.dm).

/// A wall that's been destroyed and not put back.
/datum/bot_lost_wall
	var/turf/where
	/// What it's put back as: /turf/closed/wall or /turf/closed/wall/r_wall
	var/wall_type
	var/lost_at = 0

GLOBAL_LIST_EMPTY(bot_lost_walls)

/// Every tile change: a wall that's gone is written down (bot_note_lost_wall()).
/turf/ChangeTurf(path, list/new_baseturfs, flags)
	var/was = istype(src, /turf/closed/wall) ? type : null
	. = ..()
	if(was && length(GLOB.bot_brains) && !istype(., /turf/closed/wall))
		bot_note_lost_wall(., was)

/// What a bot puts back for a wall of this type: plain or reinforced (rusted ones too). Null for anything else (mineral, cult, a
/// shuttle's): nothing a station engineer builds.
/proc/bot_rebuilt_wall_type(path)
	if(ispath(path, /turf/closed/wall/r_wall))
		return path == /turf/closed/wall/r_wall || ispath(path, /turf/closed/wall/r_wall/rust) ? /turf/closed/wall/r_wall : null
	return path == /turf/closed/wall || ispath(path, /turf/closed/wall/rust) ? /turf/closed/wall : null

/// A wall gone from this tile: from ChangeTurf(), the tile as it is now and what it was.
/proc/bot_note_lost_wall(turf/T, was)
	if(T in GLOB.bot_reinforcing)
		return //taken down to its girder to be reinforced (reinforce_wall): not lost
	var/wall_type = bot_rebuilt_wall_type(was)
	if(!wall_type || !T)
		return
	if(T in GLOB.bot_walls_to_reinforce) //put back plain for want of plasteel, and gone again: it was a reinforced wall
		GLOB.bot_walls_to_reinforce -= T
		wall_type = /turf/closed/wall/r_wall
	var/area/A = get_area(T)
	if(!A || istype(A, /area/space) || istype(A, /area/shuttle) || istype(A, /area/science/test_area) || istype(T, /turf/open/space/transit))
		return //out in space, a shuttle, or the toxins range: blown up on purpose
	for(var/datum/bot_lost_wall/known as anything in GLOB.bot_lost_walls)
		if(known.where == T)
			return
	var/datum/bot_lost_wall/W = new
	W.where = T
	W.wall_type = wall_type
	W.lost_at = world.time
	GLOB.bot_lost_walls += W
	bot_tally("walls lost")

/// Holes in the hull round it that nobody's patched: the floor first, as a player does, and the wall after. The bomb that takes a wall
/// leaves a crater beside it, and the way to the wall is across it: Hippie's Teleporter Room, the AI let the Chief Engineer in four times
/// and there was no way to the wall till the holes were patched (wallsboom3, 2026-11-13). Two tiles round, not just beside it: with the
/// hole beside the wall patched, the two beyond it still cut the wall off from the door (wallsboom4).
/proc/bot_beside_breach(turf/T)
	for(var/turf/open/space/S in range(BOT_WALL_BREACH_RANGE, T))
		if(S in GLOB.bot_hull_breaches)
			return TRUE
	return FALSE

/datum/bot_brain
	var/walls_rebuilt = 0
	/// Lost wall -> when it's worth another look.
	var/list/lost_walls_blocked
	/// No metal, plasteel or suit to be had: no wall is worth trying before this (as for the hull, repair_hull.dm).
	var/wall_work_blocked_until = 0

/// The nearest lost wall this bot can get to and nobody else has in hand. A tile that's gone to space waits for its floor. One in a room
/// its ID doesn't open is taken with a door to ask the AI for (repair_door_plan).
/datum/bot_brain/proc/pick_lost_wall()
	repair_door_plan = null
	var/list/walls = list() //lost wall -> how far off
	for(var/datum/bot_lost_wall/W as anything in GLOB.bot_lost_walls.Copy())
		var/turf/T = W.where
		if(istype(T, /turf/closed/wall))
			GLOB.bot_lost_walls -= W //somebody put it back
			continue
		if(!isfloorturf(T) || T.z != owner.z || LAZYACCESS(lost_walls_blocked, W) > world.time || (gym_run && !gym_run.in_arena(T))) //its own arena, rooms and all
			continue
		if(taken_by_another(T) || get_dist(owner, T) > BOT_WALL_REACH || bot_beside_breach(T))
			continue
		walls[W] = get_dist(owner, T)
	var/tries = 0
	while(length(walls) && tries++ < 3)
		var/datum/bot_lost_wall/nearest
		for(var/datum/bot_lost_wall/W as anything in walls)
			if(!nearest || walls[W] < walls[nearest])
				nearest = W
		walls -= nearest
		if(can_walk_lawfully_to(nearest.where))
			return nearest
		repair_door_plan = repair_doorstep(nearest.where)
		if(repair_door_plan)
			return nearest
		LAZYSET(lost_walls_blocked, nearest, world.time + BOT_REPAIR_REST)
	return null

/// The duty: the nearest lost wall, or a wall put back plain that now wants reinforcing.
/datum/bot_duty/rebuild_walls
	name = "rebuilding the walls"
	jobs = list("Station Engineer", "Chief Engineer")
	interval_min = 300
	interval_max = 900

/datum/bot_duty/rebuild_walls/applies_to(datum/bot_brain/bot)
	return ..() || bot_is_helper(bot) //goals/team_repairs.dm

/datum/bot_duty/rebuild_walls/try_start(datum/bot_brain/bot)
	if(length(GLOB.bot_lost_walls) && world.time >= bot.wall_work_blocked_until)
		var/datum/bot_lost_wall/W = bot.pick_lost_wall()
		if(W)
			return bot.assign_goal(new /datum/bot_goal/rebuild_wall(W, bot.repair_door_plan))
	if(length(GLOB.bot_walls_to_reinforce) && world.time >= bot.reinforce_blocked_until)
		var/turf/T = bot.pick_wall_to_reinforce()
		if(T)
			return bot.assign_goal(new /datum/bot_goal/reinforce_wall(T))
	return FALSE

/// The goal: a girder from metal, stood on the tile, then sheets on the girder from beside it.
/datum/bot_goal/rebuild_wall
	lawful = TRUE
	exclusive = TRUE
	braves_bad_air = TRUE //a wall out to space took the room's air: it suits up first (ensure_suit_for_wall)
	doing = "putting a wall back"
	var/datum/bot_lost_wall/lost
	/// No plasteel to be had for a reinforced wall: a plain one for now, to seal it, reinforced later (the user's ruling, 2026-11-13)
	var/make_do = FALSE

/// What it's putting up: the wall that was there, or a plain one for now
/datum/bot_goal/rebuild_wall/proc/wanted_type()
	return make_do ? /turf/closed/wall : lost.wall_type

/datum/bot_goal/rebuild_wall/New(datum/bot_lost_wall/W, list/door_plan)
	. = ..()
	lost = W
	set_door_plan(door_plan)

/datum/bot_goal/rebuild_wall/resolve_target(datum/bot_brain/bot)
	target = isfloorturf(lost?.where) ? lost.where : null

/datum/bot_goal/rebuild_wall/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/rebuild_wall/S = new
	S.steps = list(new /datum/bot_step/ensure_suit_for_wall(), new /datum/bot_step/get_wall_materials()) + steps_in() + list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/rebuild_wall())
	return list(S)

/datum/bot_goal/rebuild_wall/door_reason()
	return "put a wall back"

/datum/bot_goal/rebuild_wall/on_give_up(datum/bot_brain/bot)
	LAZYSET(bot.lost_walls_blocked, lost, world.time + BOT_REPAIR_REST)

/datum/bot_goal/rebuild_wall/on_success(datum/bot_brain/bot)
	GLOB.bot_lost_walls -= lost
	bot.walls_rebuilt++
	bot_tally("walls rebuilt")
	if(make_do)
		GLOB.bot_walls_to_reinforce |= lost.where
		bot_tally("walls put back plain for want of plasteel")
		bot_log(bot, "rebuilt the wall at [bot_coord(lost.where)] plain, for want of plasteel: to be reinforced")
		return
	bot_log(bot, "rebuilt the [lost.wall_type == /turf/closed/wall/r_wall ? "reinforced " : ""]wall at [bot_coord(lost.where)]")

/// The sheet the girder takes next, and how many: two metal for a plain wall; plasteel to reinforce it, and plasteel to finish.
/// Null for a girder that's been knocked loose or isn't a station girder: nothing an engineer builds on as it is.
/datum/bot_goal/rebuild_wall/proc/next_sheet(obj/structure/girder/G)
	if(!G)
		return /obj/item/stack/sheet/metal //the girder first
	if(G.type != /obj/structure/girder && G.type != /obj/structure/girder/reinforced)
		return null
	switch(G.state)
		if(GIRDER_REINF, GIRDER_REINF_STRUTS)
			return make_do ? /obj/item/stack/sheet/metal : /obj/item/stack/sheet/plasteel //metal on any girder makes a plain wall (girders.dm)
		if(GIRDER_NORMAL)
			return wanted_type() == /turf/closed/wall/r_wall ? /obj/item/stack/sheet/plasteel : /obj/item/stack/sheet/metal
	return null

/// What it has to have on it before it sets off: list(sheet type = how many), from what's on the tile now.
/datum/bot_goal/rebuild_wall/proc/sheets_needed()
	var/reinforced = wanted_type() == /turf/closed/wall/r_wall
	var/obj/structure/girder/G = locate() in lost.where
	if(!G)
		return reinforced ? list(/obj/item/stack/sheet/metal = 2, /obj/item/stack/sheet/plasteel = 2) : list(/obj/item/stack/sheet/metal = 4)
	var/sheet = next_sheet(G)
	if(!sheet)
		return null
	if(sheet == /obj/item/stack/sheet/metal)
		return list(/obj/item/stack/sheet/metal = 2)
	return list(/obj/item/stack/sheet/plasteel = G.state == GIRDER_REINF ? 1 : 2)

/datum/bot_strategy/rebuild_wall/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/// Into a suit first if the air at the tile's gone, as for any work in vacuum (goals/gear_up_eva.dm). One try.
/datum/bot_step/ensure_suit_for_wall
	/// Whether a suit has been tried for: one try.
	var/tried = FALSE

/datum/bot_step/ensure_suit_for_wall/execute(datum/bot_brain/bot)
	var/turf/open/T = bot.current_goal?.target
	if(bot.is_eva_ready() || (istype(T) && bot.turf_air_is_breathable(T)))
		return GOAL_STEP_SUCCESS
	if(tried)
		bot_log(bot, "no suit to be had for the wall at [bot_coord(T)] - leaving it")
		bot.wall_work_blocked_until = world.time + BOT_REPAIR_REST
		return GOAL_STEP_FAIL
	tried = TRUE
	if(bot.suspend_goal_for(new /datum/bot_goal/gear_up_for_eva()))
		return GOAL_STEP_PENDING
	bot_log(bot, "no suit to be had for the wall at [bot_coord(T)] - leaving it") //as for a hole (goals/repair_hull.dm): for every wall, not only this one
	bot.wall_work_blocked_until = world.time + BOT_REPAIR_REST
	return GOAL_STEP_FAIL

/// The sheets it takes, fetched once each: metal, and plasteel for a reinforced wall. None to be had is the end of it for a while.
/datum/bot_step/get_wall_materials
	/// The sheet types it has gone for already: once each.
	var/list/tried

/datum/bot_step/get_wall_materials/execute(datum/bot_brain/bot)
	var/datum/bot_goal/rebuild_wall/G = bot.current_goal
	var/list/needed = istype(G) && G.sheets_needed()
	if(!needed)
		bot_log(bot, "can't build on what's left of the wall at [bot_coord(G?.lost?.where)]")
		return GOAL_STEP_FAIL
	for(var/sheet_type in needed)
		if(bot.carried_stack(sheet_type, needed[sheet_type]))
			continue
		if(LAZYFIND(tried, sheet_type))
			if(sheet_type == /obj/item/stack/sheet/plasteel && !G.make_do)
				G.make_do = TRUE
				bot_log(bot, "no plasteel to be had for the reinforced wall at [bot_coord(G.lost.where)]: a plain one for now, to seal it")
				return execute(bot) //what a plain wall takes
			var/obj/item/stack/sheet/S = sheet_type
			bot_log(bot, "not enough [initial(S.name)] to be had for the wall at [bot_coord(G.lost.where)]")
			bot.wall_work_blocked_until = world.time + BOT_REPAIR_REST
			return GOAL_STEP_FAIL
		LAZYADD(tried, sheet_type)
		var/datum/bot_goal/acquire_item_type/get = new
		get.item_type = sheet_type
		get.lawful = TRUE
		get.doing = "getting what it takes to put a wall back"
		if(bot.suspend_goal_for(get))
			return GOAL_STEP_PENDING
		return execute(bot) //none it can get to ("no way into where the plasteel is", MetaStation): tried, and on from there
	return GOAL_STEP_SUCCESS

/// Stood on the tile for the girder, then from beside it a sheet at a time on the girder.
/datum/bot_step/paced/rebuild_wall
	max_clicks = 8

/datum/bot_step/paced/rebuild_wall/do_click(datum/bot_brain/bot)
	var/datum/bot_goal/rebuild_wall/G = bot.current_goal
	var/turf/T = G?.lost?.where
	var/mob/living/carbon/human/H = bot.owner
	if(!T || !isfloorturf(T) || H.incapacitated())
		return FALSE
	var/obj/structure/girder/girder = locate() in T
	if(!girder)
		if(get_turf(H) != T)
			if(!H.Adjacent(T) || is_blocked_turf(T, TRUE))
				return FALSE
			step_to(H, T)
			wait_for = 5
			return TRUE
		var/obj/item/stack/sheet/metal/metal = bot.carried_stack(/obj/item/stack/sheet/metal, 2)
		if(!metal || !bot.ready_in_hand(metal))
			return FALSE
		var/index = 0
		for(var/i in 1 to length(metal.recipes))
			var/datum/stack_recipe/R = metal.recipes[i]
			if(istype(R) && R.result_type == /obj/structure/girder)
				index = i
				break
		if(!index)
			return FALSE
		bot.human_pause(metal)
		if(QDELETED(metal) || H.get_active_held_item() != metal || get_turf(H) != T)
			return FALSE
		usr = H //the menu goes by whoever clicked it
		metal.Topic(null, list("make" = "[index]", "multiplier" = "1")) //"wall girders": four seconds, on the tile it's stood on
		wait_for = 5
		return TRUE
	// The wall comes up on the tile: not with the bot stood on it.
	if(get_turf(H) == T)
		for(var/turf/open/next_to in get_adjacent_open_turfs(T))
			if(!is_blocked_turf(next_to, TRUE))
				step_to(H, next_to)
				break
		wait_for = 5
		return TRUE
	if(!H.Adjacent(girder))
		return FALSE
	if(locate(/mob/living) in T)
		wait_for = 10 //somebody in the way of it
		return TRUE
	var/sheet_type = G.next_sheet(girder)
	var/obj/item/stack/sheet/S = sheet_type && bot.carried_stack(sheet_type, sheet_type == /obj/item/stack/sheet/metal ? 2 : 1)
	if(!S || !bot.ready_in_hand(S))
		return FALSE
	H.face_atom(girder)
	bot.use_tool_on(S, girder) //girder/attackby(): four to six seconds
	return TRUE

/datum/bot_step/paced/rebuild_wall/finish(datum/bot_brain/bot)
	var/datum/bot_goal/rebuild_wall/G = bot.current_goal
	return istype(G?.lost?.where, /turf/closed/wall) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

// ---------------------------------------------------------------------------------------------
// Reinforcing a wall put back plain
// ---------------------------------------------------------------------------------------------
// A reinforced wall put back plain for want of plasteel (the user's ruling, 2026-11-13: "plain wall for now") is reinforced once there's
// plasteel to be had, as a player does it: the plating sliced off with a lit welder, which brings the wall down to its girder, then a
// plasteel sheet to reinforce the girder and a second to finish. Not on the hull: a girder doesn't hold air, and the room would go out
// through it for the half minute it takes. A wall on the hull stays plain.

GLOBAL_LIST_EMPTY(bot_walls_to_reinforce)
/// Walls a bot has taken down to the girder to reinforce: not lost (bot_note_lost_wall())
GLOBAL_LIST_EMPTY(bot_reinforcing)

/datum/bot_brain
	/// No plasteel or welder to be had: no wall is worth reinforcing before this
	var/reinforce_blocked_until = 0
	/// Wall -> when it's worth another look
	var/list/reinforce_blocked

/// Space beside it: a wall on the hull.
/proc/bot_wall_on_hull(turf/T)
	for(var/direction in GLOB.cardinals)
		if(istype(get_step(T, direction), /turf/open/space))
			return TRUE
	return FALSE

/// The nearest wall put back plain that it can get to and nobody else is at.
/datum/bot_brain/proc/pick_wall_to_reinforce()
	if(QDELETED(owner))
		return null //its body's gone
	var/turf/best
	for(var/turf/T as anything in GLOB.bot_walls_to_reinforce.Copy())
		if(!istype(T, /turf/closed/wall) || istype(T, /turf/closed/wall/r_wall))
			GLOB.bot_walls_to_reinforce -= T //reinforced, or gone again (a lost wall again: bot_note_lost_wall())
			continue
		if(T.z != owner.z || (gym_run && !gym_run.in_arena(T)) || LAZYACCESS(reinforce_blocked, T) > world.time || taken_by_another(T) || bot_wall_on_hull(T) || get_dist(owner, T) > BOT_WALL_REACH)
			continue
		if(!best || get_dist(owner, T) < get_dist(owner, best))
			best = T
	if(best && !can_walk_lawfully_to(best))
		LAZYSET(reinforce_blocked, best, world.time + BOT_REPAIR_REST)
		return null
	return best

/// The goal: a plain wall put back for want of plasteel, cut down to its girder and reinforced.
/datum/bot_goal/reinforce_wall
	lawful = TRUE
	exclusive = TRUE
	doing = "reinforcing a wall"

/datum/bot_goal/reinforce_wall/New(turf/T)
	. = ..()
	target = T

/datum/bot_goal/reinforce_wall/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/rebuild_wall/S = new
	S.steps = list(new /datum/bot_step/get_reinforce_materials(), new /datum/bot_step/move_to(), new /datum/bot_step/paced/reinforce_wall())
	return list(S)

/datum/bot_goal/reinforce_wall/on_give_up(datum/bot_brain/bot)
	var/turf/T = target
	if(!T)
		return
	GLOB.bot_reinforcing -= T
	if(!istype(T, /turf/closed/wall))
		bot_note_lost_wall(T, /turf/closed/wall/r_wall) //left at its girder: a reinforced wall lost, for whoever's next
	else
		LAZYSET(bot.reinforce_blocked, T, world.time + BOT_REINFORCE_REST)

/datum/bot_goal/reinforce_wall/on_success(datum/bot_brain/bot)
	GLOB.bot_reinforcing -= target
	GLOB.bot_walls_to_reinforce -= target
	bot_tally("walls reinforced")
	bot_log(bot, "reinforced the wall at [bot_coord(target)]")

/// Two plasteel sheets and a welder, fetched once each. None to be had is the end of reinforcing for a while.
/datum/bot_step/get_reinforce_materials
	/// Plasteel and the welder: fetched once each.
	var/list/tried

/datum/bot_step/get_reinforce_materials/execute(datum/bot_brain/bot)
	var/list/needed = list(/obj/item/stack/sheet/plasteel = 2, /obj/item/weldingtool = 1)
	for(var/thing in needed)
		if(ispath(thing, /obj/item/stack) ? bot.carried_stack(thing, needed[thing]) : bot.find_carried_tool(thing))
			continue
		if(LAZYFIND(tried, thing))
			bot_log(bot, "nothing to reinforce the wall at [bot_coord(bot.current_goal?.target)] with: no [thing == /obj/item/weldingtool ? "welder" : "plasteel"] to be had")
			bot.reinforce_blocked_until = world.time + BOT_REINFORCE_REST
			return GOAL_STEP_FAIL
		LAZYADD(tried, thing)
		var/datum/bot_goal/acquire_item_type/get = new
		get.item_type = thing
		get.lawful = TRUE
		get.doing = "getting what it takes to reinforce a wall"
		if(bot.suspend_goal_for(get))
			return GOAL_STEP_PENDING
		return execute(bot)
	return GOAL_STEP_SUCCESS

/// The wall cut down to its girder with the welder, from beside it; then the plasteel on the girder, a sheet at a time.
/datum/bot_step/paced/reinforce_wall
	max_clicks = 6

/datum/bot_step/paced/reinforce_wall/do_click(datum/bot_brain/bot)
	var/turf/T = bot.current_goal?.target
	var/mob/living/carbon/human/H = bot.owner
	if(!T || istype(T, /turf/closed/wall/r_wall) || H.incapacitated())
		return FALSE
	if(istype(T, /turf/closed/wall))
		if(!H.Adjacent(T) || bot_wall_on_hull(T))
			return FALSE
		var/obj/item/weldingtool/W = bot.find_carried_tool(/obj/item/weldingtool)
		if(!W || !bot.ready_in_hand(W))
			return FALSE
		bot.equip_welding_eye_protection()
		if(!W.isOn())
			bot.toggle_in_hand(W)
		if(!W.isOn())
			return FALSE
		GLOB.bot_reinforcing |= T
		H.face_atom(T)
		bot.use_tool_on(W, T) //wall/try_decon(): ten seconds slicing the plating off, down to its girder
		if(!QDELETED(W) && W.isOn() && H.is_holding(W))
			bot.toggle_in_hand(W) //off again before it goes in the bag
		return TRUE
	var/obj/structure/girder/G = locate() in T
	if(!G || !H.Adjacent(G))
		return FALSE
	var/obj/item/stack/sheet/plasteel/P = bot.carried_stack(/obj/item/stack/sheet/plasteel, 1)
	if(!P || !bot.ready_in_hand(P))
		return FALSE
	H.face_atom(G)
	bot.use_tool_on(P, G) //girder/attackby(): reinforced (six seconds), then finished (five)
	return TRUE

/datum/bot_step/paced/reinforce_wall/finish(datum/bot_brain/bot)
	return istype(bot.current_goal?.target, /turf/closed/wall/r_wall) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

// ---------------------------------------------------------------------------------------------
// A repair behind a door its ID doesn't open
// ---------------------------------------------------------------------------------------------
// The user's ruling (2026-11-13): an engineer who has to get into a room its ID doesn't open for a repair asks the AI over the radio to
// open up, as a player does ("AI, open this door please, I need to put a wall back in the Teleporter Room"), and waits at the door. The AI
// keeps the heads' rooms, the teleporter, the vault and the like shut to all but command (bot_ai_restricted_area(), goals/silicon.dm), so
// a repair in one of those is left for the Chief Engineer. Walls here, holes in the hull (repair_hull.dm) the same way.

/datum/bot_goal
	/// Where it asks the AI for a door from, for a repair in a room its ID doesn't open; null when it can walk there
	var/turf/ask_door_step
	/// The door it's to be let in by, as a weakref.
	var/datum/weakref/ask_door_ref

/datum/bot_brain
	/// What the last pick of a repair (pick_lost_wall(), pick_breach()) found for getting in: list(floor outside, door), or null
	var/list/repair_door_plan

/// Takes a way in found by repair_doorstep(): the door's its way through once it's open.
/datum/bot_goal/proc/set_door_plan(list/door_plan)
	if(!length(door_plan))
		return
	ask_door_step = door_plan[1]
	ask_door_ref = WEAKREF(door_plan[2])
	let_in_on_errand = TRUE //bot_doors.dm

/// The steps that get it in: to the door, and asking for it. None when it can walk there.
/datum/bot_goal/proc/steps_in()
	if(!ask_door_step)
		return list()
	var/datum/bot_step/move_to/to_door = new
	to_door.step_target = ask_door_step
	return list(to_door, new /datum/bot_step/paced/ask_ai_for_door())

/// What it tells the AI the door's for: "I need to [this] in [the room]".
/datum/bot_goal/proc/door_reason()
	return let_in_for ? let_in_reason() : "fix something" //foundation/another_way.dm

/// Who it says is at the door: "[this] here, at the door to [the room]".
/datum/bot_goal/proc/door_asker()
	return let_in_as || "Engineering"

/// An AI up and able to work the doors.
/proc/bot_ai_can_open_doors()
	for(var/mob/living/silicon/ai/AI as anything in GLOB.ai_list)
		if(AI.stat != DEAD && !AI.control_disabled)
			return TRUE
	return FALSE

/// For a repair in a room this bot's ID doesn't open: list(the floor outside, the door) to ask to be let in from, or null. The nearest
/// door into the room from outside it, six tried at most. Whether it's the AI it asks or somebody with access is for the asking.
/datum/bot_brain/proc/repair_doorstep(turf/site)
	if(!site)
		return null
	var/area/room = get_area(site)
	var/list/spots = list() //floor outside -> list(door, how far it is from the repair)
	for(var/obj/machinery/door/airlock/D as anything in bot_instances_of(/obj/machinery/door/airlock))
		if(QDELETED(D) || D.z != site.z || get_dist(D, site) > BOT_DOORSTEP_REACH || istype(D, /obj/machinery/door/airlock/external) || D.welded || !D.hasPower())
			continue
		for(var/direction in GLOB.cardinals)
			var/turf/inside = get_step(D, direction)
			var/turf/outside = get_step(D, turn(direction, 180))
			if(get_area(inside) != room || !isopenturf(outside) || get_area(outside) == room || is_blocked_turf(outside, TRUE))
				continue
			spots[outside] = list(D, get_dist(D, site))
	var/tries = 0
	while(length(spots) && tries++ < 6)
		var/turf/nearest
		for(var/turf/T as anything in spots)
			if(!nearest || spots[T][2] < spots[nearest][2])
				nearest = T
		var/obj/machinery/door/airlock/D = spots[nearest][1]
		spots -= nearest
		if(can_walk_lawfully_to(nearest))
			return list(nearest, D)
	return null

/// At the door: asks the AI over the radio, with what it's for, and waits for the door to open. Twice at most, a little apart, then it
/// gives the job up for now. Nothing opening a while after the first (or no radio to ask on), it presses the door's request as well, which
/// reaches the AI by the door's own wiring (press_door_request(), bot_radio.dm): a strict AI asks what for, and the second ask on the radio
/// is the answer. Once it opens, that door is its way in on this errand (let_in_door_now(), bot_doors.dm).
/// Then somebody with access (the user's ruling, 2026-11-13: "call a head to let in"): for a room the AI keeps to command, or with no AI
/// about, straight away; otherwise once the AI's had its chance. It's the call to be let in (let_out, bot_requests.dm), and whoever's ID
/// opens the door comes over and opens it.
/datum/bot_step/paced/ask_ai_for_door
	max_clicks = 4
	/// When it gives up waiting for the door.
	var/until = 0
	var/started = 0
	/// When it last asked on the radio.
	var/asked_at = -INFINITY
	/// How many times it has asked on the radio (two at the most).
	var/asks = 0
	var/pressed = FALSE
	/// Whether it has called for somebody with access instead.
	var/called = FALSE

/datum/bot_step/paced/ask_ai_for_door/start(datum/bot_brain/bot)
	until = world.time + BOT_DOOR_ASK_PATIENCE
	started = world.time
	asked_at = -INFINITY
	asks = 0
	pressed = FALSE
	called = FALSE
	return TRUE

/datum/bot_step/paced/ask_ai_for_door/do_click(datum/bot_brain/bot)
	var/obj/machinery/door/airlock/D = bot.current_goal?.ask_door_ref?.resolve()
	if(world.time > until || !D || QDELETED(D) || !D.density)
		return FALSE
	if(bot.current_goal.let_in_for && !bot.current_goal.still_wanted(bot)) //somebody's seen to it meanwhile
		return FALSE
	var/area/room = bot.current_goal.ask_door_room || get_area(bot.current_goal.target)
	var/what = bot.current_goal.door_reason()
	var/ai_will = bot_ai_can_open_doors() && (!bot_ai_restricted_area(room) || (bot.owner.mind?.assigned_role in GLOB.command_positions))
	if(!called && (!ai_will || world.time > started + BOT_DOOR_AI_WAIT))
		called = TRUE
		// The call may not go out (call_for(): its last let-in call was under two minutes ago, no radio, nobody of the trade about): the wait
		// for somebody walking over from wherever they are is only for a call that was made. Fin1205c run5, Sam Delacroix: 1m26s at a
		// second door, two minutes short of its first let-in call, on a call it had never made. With no AI to ask either, nothing's left to wait for.
		if(bot.call_for(/datum/bot_request_kind/let_out, pick(
			"Can somebody with access let me into [room?.name || "here"]? I need to [what] in there.",
			"Anyone with access to [room?.name || "this room"]? Could you let me into it, I need to [what] in there.",
			"[bot.current_goal.door_asker()] here, at the door to [room?.name || "this room"]. Can someone let me into it? I need to [what]."), list(D)))
			until = max(until, world.time + BOT_DOOR_CALL_PATIENCE) //somebody walking over from wherever they are
		else if(!ai_will)
			return FALSE
		wait_for = 10
		return TRUE
	if(!ai_will)
		wait_for = 10
		return TRUE
	var/radio = bot.radio_works()
	if(!pressed && (asks || !radio) && world.time > asked_at + BOT_DOOR_PRESS_AFTER)
		pressed = TRUE
		bot.press_door_request()
		wait_for = 10
		return TRUE
	if(radio && asks < 2 && world.time > asked_at + BOT_DOOR_ASK_GAP)
		asked_at = world.time
		asks++
		bot.say_after_typing(pick(
			";AI, open this door please, I need to [what] in [room?.name || "there"].",
			";AI, door please. [bot.current_goal.door_asker()], here to [what] in [room?.name || "there"].",
			";AI, could you open up for me? I need to [what] in [room?.name || "there"]."))
	wait_for = 10
	return TRUE

/datum/bot_step/paced/ask_ai_for_door/finish(datum/bot_brain/bot)
	var/obj/machinery/door/airlock/D = bot.current_goal?.ask_door_ref?.resolve()
	if(D && !QDELETED(D) && !D.density)
		bot.let_in_door = REF(D)
		bot.let_in_until = world.time + BOT_DOOR_LET_IN_TIME
		bot_log(bot, "[D] opened for it: in to [bot.current_goal?.target]")
		bot.can_call_again() //there may be another door past this one (foundation/another_way.dm)
		return GOAL_STEP_SUCCESS
	bot_log(bot, "asked to be let in at [D || "the door"] for [bot.current_goal?.target] and nobody did")
	return GOAL_STEP_FAIL

// ---------------------------------------------------------------------------------------------
// The alert
// ---------------------------------------------------------------------------------------------

/// Major crimes on the books whose culprit is still walking about.
/proc/bot_crimes_at_large()
	. = 0
	for(var/datum/weakref/ref as anything in GLOB.bot_security_wanted)
		var/datum/bot_wanted/W = GLOB.bot_security_wanted[ref]
		var/mob/living/M = ref.resolve()
		if(M && M.stat != DEAD && W.severity >= BOT_CRIME_MAJOR)
			.++

/// The duty: the heads blue the alert when major crimes go unanswered.
/datum/bot_duty/raise_alert
	name = "raising the alert"
	jobs = list("Captain", "Head of Security", "Head of Personnel")
	tier = BOT_DUTY_URGENT
	interval_min = 300
	interval_max = 600

/datum/bot_duty/raise_alert/try_start(datum/bot_brain/bot)
	if(GLOB.security_level != SEC_LEVEL_GREEN || bot_crimes_at_large() < BOT_ALERT_MAJOR_CRIMES)
		return FALSE
	return bot.find_comms_console() ? bot.assign_goal(new /datum/bot_goal/raise_alert()) : FALSE

/// The goal: to a communications console, and the alert level.
/datum/bot_goal/raise_alert
	lawful = TRUE
	doing = "on my way to put us on alert"

/datum/bot_goal/raise_alert/resolve_target(datum/bot_brain/bot)
	target = bot.find_comms_console()

/datum/bot_goal/raise_alert/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/raise_alert/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/raise_alert())
	return list(S)

/datum/bot_strategy/raise_alert/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/// At the console, the alert level buttons, with the ID that lets it.
/datum/bot_step/raise_alert/execute(datum/bot_brain/bot)
	var/obj/machinery/computer/communications/C = bot.current_goal?.target
	if(!istype(C) || QDELETED(C) || !bot.owner.Adjacent(C))
		return GOAL_STEP_FAIL
	bot.human_pause(C)
	if(QDELETED(C) || !bot.owner.Adjacent(C) || (C.stat & (BROKEN|NOPOWER)) || GLOB.security_level != SEC_LEVEL_GREEN)
		return GOAL_STEP_FAIL
	bot.owner.face_atom(C)
	bot.telemetry_ui_action(C, "set alert level")
	set_security_level(SEC_LEVEL_BLUE)
	bot_log(bot, "put the station on blue alert: [bot_crimes_at_large()] major crimes at large")
	bot_say(bot.owner, ";Blue alert. All crew report anything suspicious to security.")
	return GOAL_STEP_SUCCESS

#undef BOT_WINDOW_SIDE_TILES
#undef BOT_ALERT_MAJOR_CRIMES

// ---------------------------------------------------------------------------------------------
// The gravity generator (code/modules/power/gravitygenerator.dm)
// ---------------------------------------------------------------------------------------------
// With the generator off the whole station floats, and for the rest of the round: jobs analysis (2026-11-21) found nobody ever went to it.
// Brought down by an explosion, a blob or a power failure, or switched off at its breaker, it wants the same things a player gives it:
//   broken       screwdriver, welder, ten plasteel and wrench, in that order (its own framework steps), and then the breaker on
//   breaker off  the breaker on
//   idle, off    the breaker off and on again (it's been set off with its breaker still on, and nothing makes it charge)
// With no power in its room it's the power that wants seeing to, and it comes back charging by itself when it does.

/// The station's gravity generator, if it's off and nothing is bringing it back: one on this bot's level, or on the station's when it's on the station too.
/proc/bot_gravity_generator_in_trouble(datum/bot_brain/bot)
	for(var/obj/machinery/gravity_generator/main/G as anything in bot_instances_of(/obj/machinery/gravity_generator/main))
		if(QDELETED(G) || (G.z != bot.owner.z && !(is_station_level(G.z) && is_station_level(bot.owner.z))))
			continue
		if(bot.gym_run && get_area(G) != get_area(bot.owner))
			continue //another arena's
		if(bot_gravity_fault(G))
			return G
	return null

/// What's wrong with this generator that an engineer can put right: "broken", "breaker" or "stuck", or null.
/proc/bot_gravity_fault(obj/machinery/gravity_generator/main/G)
	if(G.stat & BROKEN)
		return "broken"
	if(G.stat & NOPOWER)
		return null //its room's power, and it charges up again on its own once that's back
	if(!G.breaker)
		return "breaker"
	if(!G.on && !G.charging_state)
		return "stuck"
	return null

/datum/bot_brain
	/// A look at the gravity generator that came to nothing: not again before this
	var/gravity_blocked_until = 0

/// The duty: the gravity generator's off or broken.
/datum/bot_duty/gravity
	name = "the gravity's off"
	jobs = list("Station Engineer", "Chief Engineer")
	tier = BOT_DUTY_URGENT
	priority = 30
	interval_min = 60
	interval_max = 150
	interrupts = TRUE

/// The whole station floating is worth dropping a chain of jobs for, as a player drops them (a lone engineer spent seven minutes on the
/// particle accelerator's parts in a live test and never got to it): not what can't wait either (staying alive: a fire, bad air, a fight),
/// nor the repair itself or the fetch for it.
/datum/bot_duty/gravity/should_interrupt(datum/bot_brain/bot)
	var/datum/bot_goal/goal = bot.current_goal
	if(!goal || goal.never_rests || goal.braves_bad_air || istype(goal, /datum/bot_goal/restore_gravity) || istype(bot.suspended_goal, /datum/bot_goal/restore_gravity))
		return FALSE
	if(world.time < bot.gravity_blocked_until)
		return FALSE
	var/obj/machinery/gravity_generator/main/G = bot_gravity_generator_in_trouble(bot)
	return G && !bot.taken_by_another(G)

/datum/bot_duty/gravity/try_start(datum/bot_brain/bot)
	if(world.time < bot.gravity_blocked_until)
		return FALSE
	var/obj/machinery/gravity_generator/main/G = bot_gravity_generator_in_trouble(bot)
	if(!G || bot.taken_by_another(G))
		return FALSE
	return bot.assign_goal(new /datum/bot_goal/restore_gravity(G))

/// The goal: the generator's framework and breaker, a click at a time.
/datum/bot_goal/restore_gravity
	lawful = TRUE
	exclusive = TRUE
	doing = "getting the gravity back on"

/datum/bot_goal/restore_gravity/New(obj/machinery/gravity_generator/main/G)
	. = ..()
	target = G

/datum/bot_goal/restore_gravity/resolve_target(datum/bot_brain/bot)
	var/obj/machinery/gravity_generator/main/G = target
	if(QDELETED(G) || !bot_gravity_fault(G))
		target = null //somebody's been before it

/datum/bot_goal/restore_gravity/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/restore_gravity/S = new
	S.steps = list(new /datum/bot_step/get_gravity_tools(), new /datum/bot_step/move_to(), new /datum/bot_step/paced/restore_gravity())
	return list(S)

/datum/bot_goal/restore_gravity/on_give_up(datum/bot_brain/bot)
	bot.gravity_blocked_until = world.time + BOT_GRAVITY_REST

/datum/bot_goal/restore_gravity/on_success(datum/bot_brain/bot)
	bot_tally("gravity generators brought back")
	bot_log(bot, "got the gravity generator going again")
	if(prob(70))
		bot_say(bot.owner, pick("Gravity's coming back.", ";Gravity generator's charging again.", "Got the gravity generator going, give it a minute."))

/datum/bot_strategy/restore_gravity/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/// For a generator that's broken: a screwdriver, a welder, ten plasteel and a wrench, fetched once each. A bot with none to be had leaves it
/// for a few minutes. Nothing for the breaker.
/datum/bot_step/get_gravity_tools
	/// The tools and plasteel it has gone for already: once each.
	var/list/tried

/datum/bot_step/get_gravity_tools/execute(datum/bot_brain/bot)
	var/obj/machinery/gravity_generator/main/G = bot.current_goal?.target
	if(!istype(G) || QDELETED(G))
		return GOAL_STEP_FAIL
	if(bot_gravity_fault(G) != "broken")
		return GOAL_STEP_SUCCESS
	var/list/needed = list(/obj/item/screwdriver = 1, /obj/item/weldingtool = 1, /obj/item/stack/sheet/plasteel = 10, /obj/item/wrench = 1)
	for(var/thing in needed)
		if(ispath(thing, /obj/item/stack) ? bot.carried_stack(thing, needed[thing]) : bot.find_carried_tool(thing))
			continue
		if(LAZYFIND(tried, thing))
			var/obj/item/missing = thing
			bot_log(bot, "no [initial(missing.name)] to be had for the gravity generator at [bot_coord(get_turf(G))]")
			return GOAL_STEP_FAIL
		LAZYADD(tried, thing)
		var/datum/bot_goal/acquire_item_type/get = new
		get.item_type = thing
		get.lawful = TRUE
		get.doing = "getting what it takes to mend the gravity generator"
		if(bot.suspend_goal_for(get))
			return GOAL_STEP_PENDING
		return execute(bot)
	return GOAL_STEP_SUCCESS

/// The framework's four steps in the order the generator wants them (gravitygenerator.dm attackby(), broken_state 0 to 3), each with the
/// tool it takes; then, mended or not broken, the breaker.
/datum/bot_step/paced/restore_gravity
	max_clicks = 14
	/// The breaker has been off and on again (the "stuck" case)
	var/cycled = FALSE

/datum/bot_step/paced/restore_gravity/do_click(datum/bot_brain/bot)
	var/obj/machinery/gravity_generator/main/G = bot.current_goal?.target
	var/mob/living/carbon/human/H = bot.owner
	if(!istype(G) || QDELETED(G) || H.incapacitated() || !H.Adjacent(G))
		return FALSE
	if(G.stat & BROKEN)
		var/obj/item/tool
		switch(G.broken_state)
			if(0)
				tool = bot.find_carried_tool(/obj/item/screwdriver)
			if(1)
				tool = bot.find_carried_tool(/obj/item/weldingtool)
			if(2)
				tool = bot.carried_stack(/obj/item/stack/sheet/plasteel, 10)
			if(3)
				tool = bot.find_carried_tool(/obj/item/wrench)
		if(!tool || !bot.ready_in_hand(tool))
			return FALSE
		H.face_atom(G)
		if(G.broken_state == 1)
			var/obj/item/weldingtool/W = tool
			bot.equip_welding_eye_protection()
			if(!W.isOn())
				bot.toggle_in_hand(W)
			if(!W.isOn())
				return FALSE
			bot.use_tool_on(W, G)
			if(!QDELETED(W) && W.isOn() && H.is_holding(W))
				bot.toggle_in_hand(W) //off again before it goes in the bag
			return TRUE
		bot.use_tool_on(tool, G)
		return TRUE
	// Mended or never broken: the breaker, the generator's own switch (gravitygenerator.dm ui_act() "gentoggle")
	var/fault = bot_gravity_fault(G)
	if(!fault)
		return FALSE
	if(fault == "stuck" && !cycled)
		cycled = TRUE
		toggle_breaker(bot, G) //off first, so that the next one is on
	toggle_breaker(bot, G)
	return TRUE

/// The breaker: a look, a click, and the generator's own log.
/datum/bot_step/paced/restore_gravity/proc/toggle_breaker(datum/bot_brain/bot, obj/machinery/gravity_generator/main/G)
	bot.human_pause(G)
	if(QDELETED(G) || !bot.owner.Adjacent(G))
		return
	bot.owner.face_atom(G)
	bot.telemetry_ui_action(G, "gentoggle")
	G.breaker = !G.breaker
	G.investigate_log("was toggled [G.breaker ? "<font color='green'>ON</font>" : "<font color='red'>OFF</font>"] by [key_name(bot.owner)].", INVESTIGATE_GRAVITY)
	G.set_power()
	bot_log(bot, "switched the gravity generator's breaker [G.breaker ? "on" : "off"]")

/datum/bot_step/paced/restore_gravity/finish(datum/bot_brain/bot)
	var/obj/machinery/gravity_generator/main/G = bot.current_goal?.target
	if(!istype(G) || QDELETED(G) || (G.stat & BROKEN) || !G.breaker)
		return GOAL_STEP_FAIL
	return (G.on || G.charging_state) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL
#undef BOT_REPAIR_REST
#undef BOT_REINFORCE_REST
#undef BOT_WALL_BREACH_RANGE
#undef BOT_WALL_REACH
#undef BOT_DOORSTEP_REACH
#undef BOT_DOOR_ASK_PATIENCE
#undef BOT_DOOR_AI_WAIT
#undef BOT_DOOR_CALL_PATIENCE
#undef BOT_DOOR_PRESS_AFTER
#undef BOT_DOOR_ASK_GAP
#undef BOT_DOOR_LET_IN_TIME
#undef BOT_GRAVITY_REST
