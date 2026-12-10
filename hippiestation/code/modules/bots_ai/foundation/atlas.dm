// The atlas (bm8_runs/atlas_plan.md, stage 1, 2026-12-05): the station as somebody who works there knows it, worked out once a level from
// the map, for every bot to ask instead of guessing. Built on the tactical map (tactical_map.dm, one datum a level), at round start for the
// station and the mining level, for anything else the first time it's asked for, and for each gym arena once it's set up.
//
// What it holds:
//  - spaces: the floor between walls, windows and doors. A brig cell is a space, the corridor outside it is another, the tile between the two
//    doors of an airlock is a third. Rooms (areas) are what the map's maker called a stretch of floor; spaces are what you can walk round
//    without opening a door. Firelocks don't divide spaces (they stand open), tables and machines do (you can't walk through a counter).
//  - doorways: each door, and the two spaces it joins (or the space outside the station). A windoor (a brig cell's front, a desk's) joins
//    the tile it's on and the one it faces.
//  - cycling airlocks: two airlocks with a few tiles between them and nothing else, and the doors a cycling console works.
//  - use tiles (atlas_use_tiles()): where somebody stands to use a machine, from what's round it: floor of a space, not through a window
//    or a windoor, not round a corner.
//  - hints from the map (/obj/effect/mapping_helpers/bot_hint, below): where the shape alone says the wrong thing.
//
// It's the station as mapped, which everybody on the crew knows (bot_knowledge.dm's common knowledge). A wall blown out since isn't in it;
// what a bot has seen change is its own business (stage 2).
//
// Entry points: atlas(z), atlas_space_at(T), atlas_doorway_of(door), atlas_use_tiles(A), atlas_cell_tiles(brigdoor), atlas_survey_block().

#define ATLAS_SOLID 0
#define ATLAS_FLOOR 1
#define ATLAS_DOOR 2
#define ATLAS_VOID 3
/// A table or a rack: no floor to stand on, but a hand reaches across its corner (ClickCross() lets LETPASSTHROW by)
#define ATLAS_COUNTER 4
/// The far side of a doorway that opens on to space or the edge of the map
#define ATLAS_OUTSIDE -1
/// The most tiles a brig cell can have: a space behind a cell door bigger than this is a way round, not a cell
#define ATLAS_CELL_MAX 40
/// The most tiles between the two doors of a cycling airlock
#define ATLAS_VESTIBULE_MAX 8
/// The flat index of a tile on its level
#define ATLAS_INDEX(T) (((T).y - 1) * world.maxx + (T).x)

/// turf -> dir: stand here to use the fixture in that direction (a use_from hint)
GLOBAL_LIST_EMPTY(atlas_hint_use_from)
/// turf -> what the space it's in is for (a room_role hint)
GLOBAL_LIST_EMPTY(atlas_hint_role)
/// turf -> TRUE: the door or gap on this tile isn't a way anywhere (a not_a_way hint)
GLOBAL_LIST_EMPTY(atlas_hint_not_a_way)
/// turf -> why: keep off this tile (a danger hint)
GLOBAL_LIST_EMPTY(atlas_hint_danger)

/datum/tactical_map
	/// Spaces and doorways are worked out (atlas_build())
	var/atlas_built = FALSE
	var/atlas_building = FALSE
	/// Flat lists over the level, by ATLAS_INDEX(): ATLAS_SOLID/FLOOR/DOOR/VOID/COUNTER, the directions a window or windoor on the tile shuts off,
	/// the number of the space it's in (0 for none), and its area
	var/list/tile_kind
	var/list/tile_edges
	var/list/space_of
	var/list/tile_area
	/// Space number -> /datum/atlas_space (null where one has been surveyed again and gone)
	var/list/spaces = list()
	/// door -> /datum/atlas_doorway
	var/list/doorways = list()
	/// How long the survey took, ms of CPU (without the waits)
	var/atlas_cpu_ms = 0
	/// Surveys finished on this level, to tell whether another finished while a buffered one waited (atlas_survey())
	var/surveys_done = 0

/// A stretch of floor you can walk round without opening a door
/datum/atlas_space
	var/id
	var/z
	/// The tiles, by flat index
	var/list/tiles = list()
	/// area -> how many of its tiles
	var/list/areas = list()
	/// The area most of it's in
	var/area/main_area
	var/list/datum/atlas_doorway/doorways = list()
	/// Firelocks standing in it (they don't divide it; down on an alarm, they can)
	var/list/firelocks
	/// Tiles of it next to space
	var/exposed = 0
	/// The few tiles between the two doors of a cycling airlock
	var/vestibule = FALSE
	/// What it's for, when a hint says (stage 4 works it out from what's in it)
	var/role

/datum/atlas_space/proc/turfs()
	. = list()
	var/maxx = world.maxx
	for(var/i in tiles)
		. += locate(((i - 1) % maxx) + 1, round((i - 1) / maxx) + 1, z)

/datum/atlas_space/proc/has_turf(turf/T)
	if(!T || T.z != z)
		return FALSE
	var/datum/tactical_map/M = GLOB.tactical_maps["[z]"]
	return M?.space_of && M.space_of[ATLAS_INDEX(T)] == id

/// A door, and the spaces either side of it
/datum/atlas_doorway
	var/obj/machinery/door/door
	/// The tile it's on (flat index)
	var/index
	/// A windoor: the side it shuts (the tile it faces is the far side). 0 for a door that fills its tile.
	var/edge_dir = 0
	/// The spaces it joins: `a` and `b`, each with a tile to stand on (flat index); `b` null with `outside` set when it opens on to space
	var/datum/atlas_space/a
	var/datum/atlas_space/b
	var/a_tile
	var/b_tile
	var/outside = FALSE
	/// The console that cycles it, if one does (Xenobiology's, Virology's)
	var/obj/machinery/doorButtons/airlock_controller/cycled_by
	/// The other door of the cycling airlock it's one of, if it is
	var/obj/machinery/door/airlock/pair
	/// A hint says it's no way anywhere
	var/not_a_way = FALSE

/// The space on the other side of this doorway from S
/datum/atlas_doorway/proc/other_side(datum/atlas_space/S)
	return S == a ? b : a

/// The tile to stand on, on S's side of this doorway
/datum/atlas_doorway/proc/stand_on(datum/atlas_space/S)
	var/i = S == b ? b_tile : a_tile
	if(!i || !door)
		return null
	var/maxx = world.maxx
	return locate(((i - 1) % maxx) + 1, round((i - 1) / maxx) + 1, door.z)

// ---------------------------------------------------------------------------------------------
// Asking it
// ---------------------------------------------------------------------------------------------

/// Level z's atlas if it's built; null if not, and then it's started in the background (no caller waits on it)
/proc/atlas(z)
	if(!z)
		return null
	var/datum/tactical_map/M = GLOB.tactical_maps["[z]"]
	if(M?.atlas_built)
		return M
	if(world.params["bot-atlas"] == "off")
		return null
	if(!M)
		M = new(z)
		GLOB.tactical_maps["[z]"] = M
	if(!M.atlas_building && SSticker.HasRoundStarted())
		INVOKE_ASYNC(M, TYPE_PROC_REF(/datum/tactical_map, atlas_build))
	return null

/// The atlas's lists for level z, even before it's all built: a gym level is surveyed an arena at a time (atlas_survey_block())
/proc/atlas_any(z)
	var/datum/tactical_map/M = GLOB.tactical_maps["[z]"]
	return M?.space_of ? M : null

/// The space T is in, or null (a wall, a doorway, space, or a level not surveyed yet)
/proc/atlas_space_at(turf/T)
	if(!T)
		return null
	var/datum/tactical_map/M = atlas_any(T.z) || atlas(T.z)
	if(!M)
		return null
	var/n = M.space_of[ATLAS_INDEX(T)]
	return n ? M.spaces[n] : null

/// The doorway a door makes, or null
/proc/atlas_doorway_of(obj/machinery/door/D)
	if(!D)
		return null
	var/datum/tactical_map/M = atlas_any(D.z) || atlas(D.z)
	return M?.doorways[D]

/// What the atlas has a tile down as (ATLAS_SOLID...), or null with no atlas there
/proc/atlas_kind_at(turf/T)
	var/datum/tactical_map/M = T && atlas_any(T.z)
	return M ? M.tile_kind[ATLAS_INDEX(T)] : null

/// Whether a window or windoor stands between T and the tile beside it in direction d
/proc/atlas_edge_shut(turf/T, d)
	var/datum/tactical_map/M = T && atlas_any(T.z)
	if(!M)
		return FALSE
	var/turf/N = get_step(T, d)
	if(!N)
		return TRUE
	return (M.tile_edges[ATLAS_INDEX(T)] & d) || (M.tile_edges[ATLAS_INDEX(N)] & REVERSE_DIR(d))

/// The tiles inside a brig cell, from its door (the space the windoor faces), or null if that's no cell: more than ATLAS_CELL_MAX tiles,
/// or open to space. The old guess (bot_floor_behind_brigdoor()) filled 30 tiles at most, 4 from the door.
/proc/atlas_cell_tiles(obj/machinery/door/window/D)
	var/datum/atlas_doorway/W = atlas_doorway_of(D)
	if(!W || !W.edge_dir)
		return null
	var/datum/atlas_space/inside = W.b
	if(!inside || inside.exposed || length(inside.tiles) > ATLAS_CELL_MAX)
		return null
	return inside.turfs()

/// Where somebody stands to use A: floor next to it, diagonals too as Adjacent() allows (not round a corner), not across a window or windoor,
/// not in a doorway. A use_from hint next to it wins over the shape. Nearest to `near` first, when given.
/proc/atlas_use_tiles(atom/A, atom/near)
	. = list()
	var/turf/at = get_turf(A)
	if(!at)
		return
	var/datum/tactical_map/M = atlas_any(at.z)
	if(!M)
		return
	for(var/d in GLOB.alldirs)
		var/turf/T = get_step(at, d)
		if(T && GLOB.atlas_hint_use_from[T] && get_step(T, GLOB.atlas_hint_use_from[T]) == at)
			. += T
	if(length(.))
		return
	var/here = ATLAS_INDEX(at)
	if(M.tile_kind[here] == ATLAS_FLOOR && M.space_of[here] && !A.density)
		. += at //a button, a sink, a shower: stood at
	for(var/d in GLOB.alldirs)
		var/turf/T = get_step(at, d)
		if(!T)
			continue
		var/i = ATLAS_INDEX(T)
		if(M.tile_kind[i] != ATLAS_FLOOR || !M.space_of[i])
			continue
		if(d in GLOB.cardinals)
			if(M.tile_edges[i] & REVERSE_DIR(d))
				continue
			if(M.tile_edges[here] & d)
				// Its own windoor, a display case's (the AI upload consoles): opened, and used through it. Not a window.
				var/obj/machinery/door/window/case_door = locate() in at
				if(!case_door || case_door.dir != d)
					continue
		else
			// Adjacent() across a corner: one of the two tiles round it must be open, and the edges on that way round too
			var/ok = FALSE
			for(var/half in list(d & (NORTH|SOUTH), d & (EAST|WEST)))
				var/turf/C = get_step(at, half)
				if(!C)
					continue
				var/c = ATLAS_INDEX(C)
				if(M.tile_kind[c] == ATLAS_SOLID || M.tile_kind[c] == ATLAS_VOID)
					continue
				if((M.tile_edges[here] & half) || (M.tile_edges[c] & REVERSE_DIR(half)) || (M.tile_edges[c] & (d & ~half)) || (M.tile_edges[i] & REVERSE_DIR(d & ~half)))
					continue
				ok = TRUE
				break
			if(!ok)
				continue
		. += T
	if(near && length(.) > 1)
		var/list/sorted = list()
		for(var/turf/T as anything in .)
			sorted[T] = get_dist(near, T)
		sortTim(sorted, GLOBAL_PROC_REF(cmp_numeric_asc), TRUE)
		. = sorted.Copy()

/// The doorways of the spaces that make up room A (an area): each with the space inside and the one out, where the other side's in
/// another area. `outward_only`: not the doors between two spaces both in A.
/proc/atlas_room_doorways(area/A, outward_only = TRUE)
	. = list()
	var/turf/any = locate(/turf) in A
	var/datum/tactical_map/M = any && atlas_any(any.z)
	if(!M)
		return
	for(var/datum/atlas_space/S as anything in M.spaces)
		if(!S || !S.areas[A])
			continue
		for(var/datum/atlas_doorway/W as anything in S.doorways)
			var/datum/atlas_space/other = W.other_side(S)
			if(outward_only && other && other.areas[A])
				continue
			if(!(W in .))
				. += W

// ---------------------------------------------------------------------------------------------
// Building it
// ---------------------------------------------------------------------------------------------

/// The whole level, in the background (CHECK_TICK)
/datum/tactical_map/proc/atlas_build()
	if(atlas_built || atlas_building)
		return
	atlas_building = TRUE
	var/started = REALTIMEOFDAY
	atlas_survey(1, 1, world.maxx, world.maxy, TRUE)
	atlas_built = TRUE
	atlas_building = FALSE
	var/vestibules = 0
	var/n_spaces = 0
	for(var/datum/atlas_space/S as anything in spaces)
		if(S)
			n_spaces++
			if(S.vestibule)
				vestibules++
	log_game("ATLAS: level [z]: [n_spaces] spaces, [length(doorways)] doorways, [vestibules] cycling airlocks, [round(atlas_cpu_ms)] ms CPU, [(REALTIMEOFDAY - started) * 100] ms with the waits")

/// A gym arena (or any block) once it's set up: surveyed at once, no waits, so a scenario can ask straight after
/proc/atlas_survey_block(x1, y1, x2, y2, z)
	var/datum/tactical_map/M = GLOB.tactical_maps["[z]"]
	if(!M)
		M = new(z)
		GLOB.tactical_maps["[z]"] = M
	M.atlas_survey(max(1, x1 - 1), max(1, y1 - 1), min(world.maxx, x2 + 1), min(world.maxy, y2 + 1), FALSE)

/// Reads the tiles of a block, then works out its spaces and doorways afresh (a space reaching into the block from outside is redone whole)
/datum/tactical_map/proc/atlas_survey(x1, y1, x2, y2, waits, buffered = FALSE)
	var/cpu_started = TICK_USAGE_REAL
	var/cpu = 0
	var/size = world.maxx * world.maxy
	if(!tile_kind)
		tile_kind = new /list(size)
		tile_edges = new /list(size)
		space_of = new /list(size)
		tile_area = new /list(size)
	// A resurvey of a built level is worked out in a copy and swapped in once the floods are done. Mid-survey the live one had the block's
	// tiles at 0 and the spaces gone from it nulled, for the seconds a Lavaland resurvey takes (the mining shuttle docking): any bot that
	// looked then saw no room there. Not the first build: a gym arena surveyed meanwhile would be lost at the swap.
	var/list/sp = buffered ? space_of.Copy() : space_of
	var/done_before = surveys_done
	var/maxx = world.maxx
	var/list/edge_doors = list()
	var/list/full_doors = list()
	var/list/firelocks = list()
	var/list/redo = list() //tile indexes to flood from
	var/list/gone = list() //spaces surveyed again
	var/list/made = list() //spaces worked out here
	// 1: what each tile is
	for(var/y in y1 to y2)
		for(var/x in x1 to x2)
			var/turf/T = locate(x, y, z)
			var/i = (y - 1) * maxx + x
			var/kind = ATLAS_FLOOR
			var/edges = 0
			if(isspaceturf(T))
				kind = ATLAS_VOID
			else if(T.density)
				kind = ATLAS_SOLID
			else
				var/obj/machinery/door/door
				var/solid = FALSE
				var/counter = FALSE
				for(var/obj/O in T)
					if(istype(O, /obj/machinery/door))
						if(istype(O, /obj/machinery/door/window))
							edges |= O.dir
							edge_doors += O
						else if(istype(O, /obj/machinery/door/firedoor))
							if(!(O.flags_1 & ON_BORDER_1))
								firelocks += O
						else
							door = O
					else if(istype(O, /obj/structure/window))
						var/obj/structure/window/W = O
						if(W.fulltile || W.dir == FULLTILE_WINDOW_DIR)
							solid = TRUE
						else
							edges |= W.dir
					else if(O.density && O.anchored && !istype(O, /obj/structure/closet)) //a locker opens: the floor's there (a cell's own)
						if(O.pass_flags & LETPASSTHROW)
							counter = TRUE
						else
							solid = TRUE
				if(solid)
					kind = ATLAS_SOLID
				else if(counter)
					kind = ATLAS_COUNTER
				else if(door)
					kind = ATLAS_DOOR
					full_doors += door
			tile_kind[i] = kind
			tile_edges[i] = edges
			tile_area[i] = T.loc
			var/old = sp[i]
			if(old)
				gone |= old //a list of space numbers: gone[old] indexed a plain list by number, out of bounds on any block surveyed twice
			sp[i] = 0
			if(kind == ATLAS_FLOOR)
				redo += i
		if(waits)
			cpu += TICK_USAGE_REAL - cpu_started
			CHECK_TICK
			cpu_started = TICK_USAGE_REAL
	// A space that reached into the block is gone; its tiles outside the block are flooded again
	for(var/n in gone)
		var/datum/atlas_space/S = spaces[n]
		if(!S)
			continue
		for(var/i in S.tiles)
			if(sp[i] == n)
				sp[i] = 0
				redo += i
	// 2: the spaces, by floods over the numbers
	var/list/step_of = list(maxx, -maxx, 1, -1) //NORTH, SOUTH, EAST, WEST
	var/list/dirs = list(NORTH, SOUTH, EAST, WEST)
	var/maxy = world.maxy
	for(var/start in redo)
		if(sp[start] || tile_kind[start] != ATLAS_FLOOR)
			continue
		var/datum/atlas_space/S = new
		S.z = z
		spaces += S
		S.id = length(spaces)
		made += S
		sp[start] = S.id
		var/list/queue = S.tiles
		queue += start
		var/at = 1
		while(at <= length(queue))
			var/i = queue[at++]
			var/x = ((i - 1) % maxx) + 1
			var/y = round((i - 1) / maxx) + 1
			var/area/A = tile_area[i]
			S.areas[A] = (S.areas[A] || 0) + 1
			var/near_space = FALSE
			for(var/k in 1 to 4)
				var/d = dirs[k]
				if((d == NORTH && y >= maxy) || (d == SOUTH && y <= 1) || (d == EAST && x >= maxx) || (d == WEST && x <= 1))
					continue
				var/j = i + step_of[k]
				var/kind = tile_kind[j]
				if(kind == ATLAS_VOID)
					near_space = TRUE
					continue
				if(kind != ATLAS_FLOOR || sp[j])
					continue
				if((tile_edges[i] & d) || (tile_edges[j] & REVERSE_DIR(d)))
					continue
				sp[j] = S.id
				queue += j
			if(near_space)
				S.exposed++
			if(waits && !(at % 500))
				cpu += TICK_USAGE_REAL - cpu_started
				CHECK_TICK
				cpu_started = TICK_USAGE_REAL
		var/best = 0
		for(var/area/A as anything in S.areas)
			if(S.areas[A] > best)
				best = S.areas[A]
				S.main_area = A
	if(sp != space_of)
		if(surveys_done == done_before)
			space_of = sp
		else
			// Another survey finished while this one waited (a Bot Gym arena, atlas_survey_block()). Swapped in whole, this copy would undo
			// that one's work. Only the tiles this survey worked out go back.
			var/list/live = space_of
			for(var/y in y1 to y2)
				for(var/x in x1 to x2)
					var/i = (y - 1) * maxx + x
					live[i] = sp[i]
			for(var/i in redo)
				live[i] = sp[i]
			for(var/datum/atlas_space/S as anything in made)
				for(var/i in S.tiles)
					live[i] = sp[i]
	surveys_done++
	// The spaces gone, retired now the new ones are in: nothing below waits
	for(var/n in gone)
		var/datum/atlas_space/S = spaces[n]
		if(!S)
			continue
		for(var/datum/atlas_doorway/W as anything in S.doorways)
			if(!QDELETED(W.door) && W.door.z == z && !(W.door in full_doors) && !(W.door in edge_doors)) //not one gone off with its shuttle: its tile here is somewhere else now
				if(W.edge_dir)
					edge_doors += W.door
				else
					full_doors += W.door
			var/datum/atlas_space/other = W.other_side(S)
			other?.doorways -= W
			doorways -= W.door
			// Retired whole. A space and its doorways point at each other, and BYOND never frees a loop like that: every space gone
			// stayed, its doorways with it, each holding its door. Every dock of the mining shuttle redoes Lavaland's outdoors, so a
			// door out on to it gained a dead doorway each time; when swarmers ate the Free Golem Ship, 17 of its airlocks couldn't be
			// freed (forced deletes, batch atl_after2 run5; tools/atlas/run.sh with gc_hunt found 6 dead doorways on one of them).
			W.a = null
			W.b = null
			W.door = null
			W.pair = null
			W.cycled_by = null
			W.not_a_way = TRUE
		S.doorways.Cut()
		spaces[n] = null
	for(var/obj/machinery/door/firedoor/F as anything in firelocks)
		var/datum/atlas_space/S = atlas_space_index(ATLAS_INDEX(F))
		if(S)
			LAZYADD(S.firelocks, F)
	// 3: the doorways
	for(var/obj/machinery/door/D as anything in full_doors + edge_doors)
		var/datum/atlas_doorway/old = doorways[D]
		if(old)
			old.a?.doorways -= old
			old.b?.doorways -= old
			doorways -= D
	for(var/obj/machinery/door/D as anything in full_doors)
		if(QDELETED(D) || D.z != z)
			continue
		var/i = ATLAS_INDEX(D)
		var/datum/atlas_doorway/W = new
		W.door = D
		W.index = i
		// Across each way through it, the first floor past it (past a second door, for two in a row with no gap)
		for(var/axis in list(list(NORTH, SOUTH), list(EAST, WEST)))
			var/list/found = list()
			for(var/d in axis)
				var/k = dirs.Find(d)
				var/j = i
				var/hit = null
				for(var/hops in 1 to 3)
					var/x = ((j - 1) % maxx) + 1
					var/y = round((j - 1) / maxx) + 1
					if((d == NORTH && y >= maxy) || (d == SOUTH && y <= 1) || (d == EAST && x >= maxx) || (d == WEST && x <= 1))
						hit = ATLAS_OUTSIDE
						break
					j += step_of[k]
					var/kind = tile_kind[j]
					if(kind == ATLAS_DOOR)
						continue
					if(kind == ATLAS_VOID)
						hit = ATLAS_OUTSIDE
					else if(kind == ATLAS_FLOOR && space_of[j])
						hit = j
					break
				found += hit
			if(found[1] && found[2])
				atlas_doorway_sides(W, found[1], found[2])
				break
		if(!W.a)
			continue
		doorways[D] = W
	for(var/obj/machinery/door/window/D as anything in edge_doors)
		if(QDELETED(D) || D.z != z)
			continue
		var/i = ATLAS_INDEX(D)
		var/turf/beyond = get_step(D, D.dir)
		if(!beyond)
			continue
		var/j = ATLAS_INDEX(beyond)
		var/datum/atlas_doorway/W = new
		W.door = D
		W.index = i
		W.edge_dir = D.dir
		var/near = (tile_kind[i] == ATLAS_FLOOR && space_of[i]) ? i : null
		var/far = (tile_kind[j] == ATLAS_FLOOR && space_of[j]) ? j : (tile_kind[j] == ATLAS_VOID ? ATLAS_OUTSIDE : null)
		if(!near || !far)
			continue
		atlas_doorway_sides(W, near, far)
		doorways[D] = W
	// 4: cycling airlocks: a few tiles with two airlocks and no other way out; and the doors the consoles work
	for(var/datum/atlas_space/S as anything in spaces)
		if(!S || S.vestibule || length(S.tiles) > ATLAS_VESTIBULE_MAX || length(S.doorways) != 2)
			continue
		var/datum/atlas_doorway/one = S.doorways[1]
		var/datum/atlas_doorway/two = S.doorways[2]
		if(!istype(one.door, /obj/machinery/door/airlock) || !istype(two.door, /obj/machinery/door/airlock) || one.edge_dir || two.edge_dir)
			continue
		S.vestibule = TRUE
		one.pair = two.door
		two.pair = one.door
	for(var/obj/machinery/doorButtons/airlock_controller/C as anything in bot_instances_of(/obj/machinery/doorButtons/airlock_controller))
		if(QDELETED(C) || C.z != z)
			continue
		for(var/obj/machinery/door/airlock/A in list(C.interiorAirlock, C.exteriorAirlock))
			var/datum/atlas_doorway/W = doorways[A]
			if(W)
				W.cycled_by = C
	// 5: the map's hints
	for(var/turf/T as anything in GLOB.atlas_hint_not_a_way)
		if(T.z != z)
			continue
		for(var/obj/machinery/door/D in T)
			var/datum/atlas_doorway/W = doorways[D]
			if(W)
				W.not_a_way = TRUE
	for(var/turf/T as anything in GLOB.atlas_hint_role)
		if(T.z != z)
			continue
		var/datum/atlas_space/S = atlas_space_index(ATLAS_INDEX(T))
		if(S)
			S.role = GLOB.atlas_hint_role[T]
	cpu += TICK_USAGE_REAL - cpu_started
	atlas_cpu_ms += TICK_DELTA_TO_MS(cpu)

/datum/tactical_map/proc/atlas_space_index(i)
	var/n = space_of[i]
	return n ? spaces[n] : null

/// Fills in a doorway's two sides: flat indexes of floor, or ATLAS_OUTSIDE
/datum/tactical_map/proc/atlas_doorway_sides(datum/atlas_doorway/W, one, two)
	if(one == ATLAS_OUTSIDE)
		var/swap = one
		one = two
		two = swap
	if(one == ATLAS_OUTSIDE)
		return
	W.a = spaces[space_of[one]]
	W.a_tile = one
	if(two == ATLAS_OUTSIDE)
		W.outside = TRUE
	else
		W.b = spaces[space_of[two]]
		W.b_tile = two
		if(W.b == W.a) //a door in the middle of one space (round it another way): a doorway all the same, but to nowhere new
			W.b = null
	W.a.doorways |= W
	W.b?.doorways |= W

// ---------------------------------------------------------------------------------------------
// The map's hints
// ---------------------------------------------------------------------------------------------
// Invisible, read as the map loads and gone after (like tg's own mapping helpers). Placed only where the shape guesses wrong:
// tools/atlas/place_hint.py puts them into the map files.

/obj/effect/mapping_helpers/bot_hint
	name = "bot hint"
	icon_state = "airlock_cyclelink_helper"
	color = "#40c0ff"

/obj/effect/mapping_helpers/bot_hint/Initialize(mapload)
	. = ..()
	var/turf/T = get_turf(src)
	if(T)
		take(T)

/obj/effect/mapping_helpers/bot_hint/proc/take(turf/T)
	return

/// Stand here to use the machine this faces (set its dir)
/obj/effect/mapping_helpers/bot_hint/use_from
	name = "bot hint: use from here"

/obj/effect/mapping_helpers/bot_hint/use_from/take(turf/T)
	GLOB.atlas_hint_use_from[T] = dir

/// The space this is in is for `role` ("kitchen", "brig cell", ...), whatever the area's called
/obj/effect/mapping_helpers/bot_hint/room_role
	name = "bot hint: room role"
	var/role

/obj/effect/mapping_helpers/bot_hint/room_role/take(turf/T)
	if(role)
		GLOB.atlas_hint_role[T] = role

/// The door on this tile goes nowhere a bot should go (a maintenance hatch into a wall cavity, a display door)
/obj/effect/mapping_helpers/bot_hint/not_a_way
	name = "bot hint: not a way"

/obj/effect/mapping_helpers/bot_hint/not_a_way/take(turf/T)
	GLOB.atlas_hint_not_a_way[T] = TRUE

/// Keep off this tile
/obj/effect/mapping_helpers/bot_hint/danger
	name = "bot hint: danger"
	var/why = "danger"

/obj/effect/mapping_helpers/bot_hint/danger/take(turf/T)
	GLOB.atlas_hint_danger[T] = why

// ---------------------------------------------------------------------------------------------
// Departments
// ---------------------------------------------------------------------------------------------

/// Rooms of a department's that anybody walks into: the Courtroom is Security's, and its doors on to the corridor are no front door of
/// Security's (MetaStation's were taken for two, atlas self-check 2026-12-05).
GLOBAL_LIST_INIT(atlas_public_rooms, typecacheof(list(/area/security/courtroom)))

/// Whether a space belongs to `department` (bot_department_of() of the area most of it's in), or to rooms of `area_type` when given
/proc/atlas_space_in(datum/atlas_space/S, department, area_type)
	if(!S?.main_area)
		return FALSE
	if(area_type)
		return istype(S.main_area, area_type)
	return !GLOB.atlas_public_rooms[S.main_area.type] && bot_department_of(S.main_area) == department

/// Somewhere anybody may stand: not a department's, not maintenance (a corridor, a lobby, a public room)
/proc/atlas_space_public(datum/atlas_space/S)
	if(!S?.main_area || istype(S.main_area, /area/maintenance) || istype(S.main_area, /area/space) || istype(S.main_area, /area/shuttle))
		return FALSE
	return GLOB.atlas_public_rooms[S.main_area.type] || !bot_department_of(S.main_area)

/// The airlocks into a department from somewhere public, on level z: each a doorway with the department's space on one side and a public one
/// on the other (atlas_doorstep() for the tile outside). The old guess wanted a hallway tile beside the airlock (/area/hallway): a department
/// whose door opens on to a lobby, a public room or a stretch of corridor the map calls something else had no front door.
/proc/atlas_department_doorways(department, z, area_type)
	. = list()
	var/datum/tactical_map/M = atlas_any(z) || atlas(z)
	if(!M)
		return
	for(var/obj/machinery/door/D as anything in M.doorways)
		var/datum/atlas_doorway/W = M.doorways[D]
		if(!W || W.outside || !W.b || W.not_a_way || W.edge_dir || !istype(D, /obj/machinery/door/airlock) || istype(D, /obj/machinery/door/airlock/external))
			continue
		var/in_a = atlas_space_in(W.a, department, area_type)
		var/in_b = atlas_space_in(W.b, department, area_type)
		if(in_a == in_b)
			continue
		if(atlas_space_public(in_a ? W.b : W.a))
			. += W
	if(length(.) < 2)
		return
	// Only the doors into the department's main block of rooms: the spaces of the department joined by its own doors, the biggest of them.
	// A room of the department's that opens only on to the corridor (MetaStation's Courtroom and Law Office are Security's, the Vault is
	// another) isn't its front door.
	var/list/block_of = list() //space -> the tiles of the block it's in (a list shared by the block)
	var/best = 0
	for(var/datum/atlas_doorway/W as anything in .)
		var/datum/atlas_space/start = atlas_space_in(W.a, department, area_type) ? W.a : W.b
		if(block_of[start])
			continue
		var/list/size = list(0)
		var/list/queue = list(start)
		block_of[start] = size
		var/at = 1
		while(at <= length(queue))
			var/datum/atlas_space/S = queue[at++]
			size[1] += length(S.tiles)
			for(var/datum/atlas_doorway/inner as anything in S.doorways)
				var/datum/atlas_space/next = inner.other_side(S)
				if(next && !block_of[next] && atlas_space_in(next, department, area_type))
					block_of[next] = size
					queue += next
		best = max(best, size[1])
	for(var/datum/atlas_doorway/W as anything in .)
		var/datum/atlas_space/inside = atlas_space_in(W.a, department, area_type) ? W.a : W.b
		var/list/size = block_of[inside]
		if(size[1] < best)
			. -= W

/// The tile outside a department's doorway (the public side), a step back from the door when there's room
/proc/atlas_doorstep(datum/atlas_doorway/W, department, area_type)
	var/datum/atlas_space/out = atlas_space_in(W.a, department, area_type) ? W.b : W.a
	var/turf/T = W.stand_on(out)
	if(!T)
		return null
	var/turf/beside = get_step(T, get_dir(W.door, T))
	if(beside && out.has_turf(beside) && !is_blocked_turf(beside, TRUE))
		return beside
	return is_blocked_turf(T, TRUE) ? null : T
