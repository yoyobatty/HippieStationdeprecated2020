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
		M.atlas_survey(x1, y1, x2, y2, TRUE)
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
