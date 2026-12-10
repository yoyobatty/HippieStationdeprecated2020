// The atlas, stage 3 (bm8_runs/atlas_plan.md): the other levels, and the shuttles between them.
//
//  - Shuttles: a shuttle's floor goes with it when it moves. The atlas of the level it left still had its cabin where it stood (a door to
//    nowhere, a room on bare plating), and the level it came to had nothing there. So the ground under it is surveyed again, both ends,
//    whenever it docks: where each shuttle is, its cabin's rooms and doors, and when it's away, are what the atlas says.
//  - Levels: the station and the mining level are surveyed at round start (tactical_map.dm). Any other level (a space ruin, an away
//    level) is surveyed the first time a bot gets there.

/// The block a docking port covers at `coords` (return_coords()), and a tile round it: its doors' outsides are part of what changed.
/// Spread over ticks: the mining shuttle's dock on Lavaland touches the open ground, and that's 37,000 tiles to go over again (about
/// 140 ms in one go). One survey of a level at a time: a second shuttle docking meanwhile waits its turn.
/proc/atlas_resurvey_coords(list/coords, z)
	if(!coords || !z)
		return
	var/datum/tactical_map/M = GLOB.tactical_maps["[z]"]
	if(!M?.atlas_built)
		return
	if(M.atlas_building)
		addtimer(CALLBACK(GLOBAL_PROC, GLOBAL_PROC_REF(atlas_resurvey_coords), coords, z), 2 SECONDS)
		return
	var/x1 = max(1, min(coords[1], coords[3]) - 1)
	var/y1 = max(1, min(coords[2], coords[4]) - 1)
	var/x2 = min(world.maxx, max(coords[1], coords[3]) + 1)
	var/y2 = min(world.maxy, max(coords[2], coords[4]) + 1)
	var/cpu_before = M.atlas_cpu_ms
	M.atlas_building = TRUE
	try
		M.atlas_survey(x1, y1, x2, y2, TRUE, TRUE)
	catch(var/exception/e) //not left marked busy for good, every later survey put off for ever
		stack_trace("atlas survey of ([x1],[y1])-([x2],[y2]) on [z] failed: [e]")
	M.atlas_building = FALSE
	GLOB.atlas_resurveys++
	GLOB.atlas_resurvey_ms += M.atlas_cpu_ms - cpu_before

/// How many times a shuttle's move had the atlas look again, and what it cost (tools/atlas self-check)
GLOBAL_VAR_INIT(atlas_resurveys, 0)
GLOBAL_VAR_INIT(atlas_resurvey_ms, 0)

/obj/docking_port/mobile/initiate_docking(obj/docking_port/stationary/new_dock, movement_direction, force = FALSE)
	var/list/was = return_coords()
	var/was_z = z
	. = ..()
	if(. != DOCKING_SUCCESS || world.params["atlas-shuttles"] == "off") //off: for the self-check's before and after (tools/atlas/run.sh)
		return
	var/list/now = return_coords()
	if(z == was_z && now[1] == was[1] && now[2] == was[2] && now[3] == was[3] && now[4] == was[4])
		return //already there (initiate_docking() to the dock it's at)
	INVOKE_ASYNC(GLOBAL_PROC, GLOBAL_PROC_REF(atlas_shuttle_moved), was, was_z, now, z, id)

/// Both ends of a shuttle's move, surveyed again: where it was (now the dock's floor, or nothing) and where it is.
/proc/atlas_shuttle_moved(list/was, was_z, list/now, now_z, id)
	atlas_resurvey_coords(was, was_z)
	atlas_resurvey_coords(now, now_z)
	log_game("ATLAS: shuttle [id] moved from ([was[1]],[was[2]])-([was[3]],[was[4]]) on [was_z] to ([now[1]],[now[2]])-([now[3]],[now[4]]) on [now_z]")

/// A bot got to level z (onTransitZ(), goals/ghost_roles.dm): its atlas, if it hasn't one, is started in the background.
/datum/bot_brain/proc/atlas_for_arrival(z)
	if(z && !gym_run && !SSmapping.level_trait(z, ZTRAIT_RESERVED) && !SSmapping.level_trait(z, ZTRAIT_CENTCOM)) //not the shuttles' transit space
		atlas(z)

// ---------------------------------------------------------------------------------------------
// Doors that go
// ---------------------------------------------------------------------------------------------

/// A door destroyed (blown up, taken apart) comes out of the atlas. The atlas held on to it, so it couldn't be garbage collected: 95 hard
/// deletes costing 4.4 s in one shift (batch atl_after run4, qdel.log), and the doorway list was left with an empty key: "Cannot read
/// null.outside" in atlas_department_doorways(). Its tile is surveyed again a tick later, when it's gone: the rooms either side may be
/// one space now.
/obj/machinery/door/Destroy()
	atlas_forget_door(src)
	return ..()

/obj/machinery/doorButtons/airlock_controller/Destroy()
	atlas_forget_controller(src)
	return ..()

/proc/atlas_forget_door(obj/machinery/door/D)
	var/turf/T = get_turf(D)
	if(!T)
		return
	var/datum/tactical_map/M = GLOB.tactical_maps["[T.z]"]
	if(!M?.atlas_built)
		return
	var/datum/atlas_doorway/W = M.doorways[D]
	if(W)
		M.doorways -= D
		W.a?.doorways -= W
		W.b?.doorways -= W
		W.door = null
		W.not_a_way = TRUE //a plan that still has it (a bot's route, a department's doorways) finds no way through
		W.cycled_by = null
		if(W.pair)
			var/datum/atlas_doorway/P = M.doorways[W.pair]
			if(P?.pair == D)
				P.pair = null
			W.pair = null
	if(istype(D, /obj/machinery/door/firedoor))
		for(var/datum/atlas_space/S in M.spaces)
			if(S.firelocks)
				LAZYREMOVE(S.firelocks, D)
	if(W || istype(D, /obj/machinery/door/firedoor))
		addtimer(CALLBACK(GLOBAL_PROC, GLOBAL_PROC_REF(atlas_resurvey_coords), list(T.x, T.y, T.x, T.y), T.z), 1)

/proc/atlas_forget_controller(obj/machinery/doorButtons/airlock_controller/C)
	var/turf/T = get_turf(C)
	var/datum/tactical_map/M = T && GLOB.tactical_maps["[T.z]"]
	if(!M?.atlas_built)
		return
	for(var/D in M.doorways)
		var/datum/atlas_doorway/W = M.doorways[D]
		if(W?.cycled_by == C)
			W.cycled_by = null

// ---------------------------------------------------------------------------------------------
// The level router (2026-12-09): which way from one level to another
// ---------------------------------------------------------------------------------------------
// Each level's atlas is its own: a route search never leaves its level. Getting to another one was each errand's own business (the
// mining round rode the shuttle, a space trip flew to the edge, bot_edge_dir_to() in goals/space_ruins.dm). The router puts the ways
// between levels in one place: the mining shuttle (its two docks' levels), and the edges of the space levels (space_transition.dm),
// crossed only by somebody fit to cross space. atlas_level_route() is the hops, in order; travel_to below takes a bot along them, a
// hop at a time, by the errands that already know how (ride_mining_shuttle, a flight to the edge), and on the last level to the spot:
// across the ground by trek_to (ground_plan(), foundation/atlas_ground.dm) off the station, by the ordinary route on it.

/// A way from one level to another
/datum/atlas_link
	var/from_z
	var/to_z
	/// "shuttle" (the mining shuttle) or "edge" (a space level's edge, to its neighbour)
	var/kind
	/// For a shuttle: the dock it takes you to ("mining_home", "mining_away")
	var/dock
	/// For an edge: which edge of from_z
	var/edge_dir

/datum/atlas_link/New(from_z, to_z, kind, dock, edge_dir)
	src.from_z = from_z
	src.to_z = to_z
	src.kind = kind
	src.dock = dock
	src.edge_dir = edge_dir

/// The ways off level `z`: the mining shuttle to the level of its other dock, and (if `space_ok`) each edge to the level beyond it.
/proc/atlas_level_links(z, space_ok = FALSE)
	. = list()
	var/obj/docking_port/stationary/home = SSshuttle.getDock("mining_home")
	var/obj/docking_port/stationary/away = SSshuttle.getDock("mining_away")
	if(home && away && home.z != away.z)
		if(home.z == z)
			. += new /datum/atlas_link(z, away.z, "shuttle", "mining_away")
		else if(away.z == z)
			. += new /datum/atlas_link(z, home.z, "shuttle", "mining_home")
	if(!space_ok)
		return
	var/datum/space_level/L = z <= length(SSmapping.z_list) ? SSmapping.z_list[z] : null
	for(var/d in L?.neigbours)
		var/datum/space_level/N = L.neigbours[d]
		if(N && N != L)
			. += new /datum/atlas_link(z, N.z_value, "edge", null, text2num(d))

/// The hops from level `from_z` to level `to_z`, fewest first: a list of /datum/atlas_link, empty for the same level, null for no way.
/proc/atlas_level_route(from_z, to_z, space_ok = FALSE)
	if(from_z == to_z)
		return list()
	var/list/came_by = list() //level (text) -> the link that got there
	came_by["[from_z]"] = TRUE
	var/list/queue = list(from_z)
	var/at = 1
	while(at <= length(queue))
		var/z = queue[at++]
		for(var/datum/atlas_link/link as anything in atlas_level_links(z, space_ok))
			if(came_by["[link.to_z]"])
				continue
			came_by["[link.to_z]"] = link
			if(link.to_z == to_z)
				. = list()
				var/datum/atlas_link/back = link
				while(istype(back))
					. = list(back) + .
					back = came_by["[back.from_z]"]
				return
			queue += link.to_z
	return null

/// The hops from where this bot is to `T`'s level, the space edges only if it's fit to cross space now
/datum/bot_brain/proc/level_route_to(turf/T)
	var/turf/here = get_turf(owner)
	if(!here || !T)
		return null
	return atlas_level_route(here.z, T.z, can_path_through_space())

/// Somewhere on any level: along the router's hops, a hop at a time, then to the spot.
/datum/bot_goal/travel_to
	lawful = TRUE
	braves_bad_air = TRUE
	doing = "on my way"
	/// Hops taken (a ride, a flight to an edge) and walks to the spot: past a dozen, it's going round in circles
	var/legs = 0
	/// There once it's on the spot's level: what it went for takes over from the arrival (a hunt, back_down_after_megafauna())
	var/level_only = FALSE
	/// Looks spent waiting for a shuttle on its way
	var/waits = 0

/datum/bot_goal/travel_to/New(turf/T, doing_what)
	. = ..()
	target = T
	if(doing_what)
		doing = doing_what

/datum/bot_goal/travel_to/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged/travel())
	return list(S)

/// A look a second for the length of a trip: a walk across the station to the mining dock is a minute or two of them, past the hundred
/// and twenty an ordinary staged step stops at. The trip keeps its own count of legs (travel_to).
/datum/bot_step/staged/travel

/datum/bot_step/staged/travel/execute(datum/bot_brain/bot)
	if(!bot.current_goal)
		return GOAL_STEP_FAIL
	if(++actions > 600)
		bot_log(bot, "TRAVEL: ten minutes on the way, given up")
		return GOAL_STEP_FAIL
	return bot.current_goal.staged_work(bot, src)

/// One look: on the spot's level, to the spot (across the ground off the station, by the ordinary route on it); on another, the next hop.
/datum/bot_goal/travel_to/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/turf/dest = get_turf(target)
	var/turf/here = get_turf(bot.owner)
	if(!dest || !here || bot.owner.stat)
		return GOAL_STEP_FAIL
	if(here.z == dest.z && (level_only || get_dist(here, dest) <= 1))
		return GOAL_STEP_SUCCESS
	if(++legs > 12 && !bot.pursuing_kind)
		bot_log(bot, "TRAVEL: twelve legs and not at [bot_coord(dest)] - giving it up")
		return GOAL_STEP_FAIL
	if(here.z == dest.z)
		if(!is_station_level(here.z))
			return bot.suspend_goal_for(new /datum/bot_goal/trek_to(dest)) ? GOAL_STEP_PENDING : GOAL_STEP_FAIL
		if(bot.pursuing_kind)
			legs-- //still walking it
			return step.again(bot, 10)
		return bot.pursue(dest, "follow", force = TRUE) ? step.again(bot, 10) : GOAL_STEP_FAIL
	var/list/route = bot.level_route_to(dest)
	if(!route)
		bot_log(bot, "TRAVEL: no way from level [here.z] to level [dest.z][bot.can_path_through_space() ? "" : " without crossing space"]")
		return GOAL_STEP_FAIL
	var/datum/atlas_link/hop = route[1]
	if(legs == 1)
		bot_log(bot, "TRAVEL: to [bot_coord(dest)], [length(route)] hop\s: [hop.kind == "shuttle" ? "the mining shuttle" : "across space"] first")
	switch(hop.kind)
		if("shuttle")
			// Called and on its way here: waited for, not walked out to. Asked to ride the moment the call was made, it found no way aboard
			// the shuttle that wasn't in yet and gave the trip up (Bot Shift route4, Pat Holloway).
			var/obj/docking_port/mobile/M = bot_mining_shuttle()
			if(M && M.mode != SHUTTLE_IDLE)
				if(waits++ < 90)
					legs--
					return step.again(bot, 20)
			waits = 0
			return bot.suspend_goal_for(new /datum/bot_goal/ride_mining_shuttle(hop.dock)) ? GOAL_STEP_PENDING : GOAL_STEP_FAIL
		if("edge")
			if(bot.pursuing_kind)
				legs--
				return step.again(bot, 10)
			var/turf/leg = bot.space_leg_toward(dest)
			return (leg && bot.pursue(leg, "follow", force = TRUE)) ? step.again(bot, 10) : GOAL_STEP_FAIL
	return GOAL_STEP_FAIL

/// There: a miner carries on with its round, a hunter with its hunt (goals/megafauna.dm megafauna_errand()).
/datum/bot_goal/travel_to/on_success(datum/bot_brain/bot)
	bot_tally("trips to another level")
	bot_log(bot, "TRAVEL: at [bot_coord(get_turf(bot.owner))] for [doing], [legs] leg\s")
	if(bot.is_miner())
		addtimer(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, after_trip)), 1)

/// The trip's done: a hunter goes on to its hunt, any other miner to its round
/datum/bot_brain/proc/after_trip()
	if(state != BOT_STATE_WANDER || current_goal)
		return
	if(!megafauna_errand())
		continue_mining_round()
