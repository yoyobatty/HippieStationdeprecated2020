// The atlas self-check (tools/atlas/run.sh <map>): boots the station, waits for the atlas (foundation/atlas.dm), then writes
//  data/atlas/<map>_check.txt   the numbers, the old guesses next to the atlas's answers, and machines with nowhere to stand
//  data/atlas/<map>_z<z>.txt    the level, tile by tile, for render.py
// Not part of the game.

/datum/controller/master
	sleep_offline_after_initializations = FALSE

GLOBAL_VAR_INIT(atlas_check_out, "data/atlas/check.txt")

/proc/ac_log(text)
	text2file(text, GLOB.atlas_check_out)

/world/New()
	. = ..()
	spawn(0)
		atlas_check_run()

/proc/ac_where(atom/A)
	var/turf/T = get_turf(A)
	return T ? "([T.x],[T.y],[T.z]) [get_area_name(T, TRUE)]" : "(nowhere)"

/// What bots work at: each needs a tile to stand on
/proc/ac_fixture_types()
	return list(/obj/machinery/computer, /obj/machinery/vending, /obj/machinery/sleeper, /obj/machinery/dna_scannernew, /obj/machinery/chem_dispenser,
		/obj/machinery/chem_master, /obj/machinery/rnd/production, /obj/machinery/autolathe, /obj/machinery/power/apc, /obj/machinery/door_timer,
		/obj/machinery/smartfridge, /obj/machinery/microwave, /obj/machinery/clonepod, /obj/machinery/hydroponics/constructable,
		/obj/machinery/biogenerator, /obj/machinery/seed_extractor, /obj/machinery/mineral/ore_redemption, /obj/machinery/mecha_part_fabricator,
		/obj/machinery/gibber, /obj/machinery/processor, /obj/machinery/atmospherics/components/unary/cryo_cell, /obj/machinery/nuclearbomb/selfdestruct,
		/obj/machinery/power/supermatter_crystal, /obj/machinery/computer/rdconsole, /obj/machinery/chem_heater, /obj/machinery/disposal/bin,
		/obj/machinery/washing_machine, /obj/machinery/recharger, /obj/machinery/cell_charger, /obj/machinery/requests_console, /obj/machinery/firealarm,
		/obj/machinery/airalarm, /obj/machinery/button/door, /obj/structure/table/optable, /obj/structure/reagent_dispensers/watertank,
		/obj/structure/reagent_dispensers/fueltank, /obj/machinery/shower, /obj/structure/sink, /obj/machinery/deepfryer, /obj/machinery/grill)

/proc/atlas_check_run()
	world.sleep_offline = FALSE //headless: with nobody connected the world would pause
	UNTIL(SSticker.initialized)
	Master.sleep_offline_after_initializations = FALSE
	world.sleep_offline = FALSE
	GLOB.master_mode = "extended"
	CONFIG_SET(flag/allow_random_events, FALSE)
	SSticker.start_immediately = TRUE
	var/deadline = world.time + 5 MINUTES
	while(SSticker.current_state < GAME_STATE_PLAYING && world.time < deadline)
		sleep(1 SECONDS)
	var/map = lowertext(replacetext(SSmapping.config?.map_name || "unknown", " ", ""))
	GLOB.atlas_check_out = "data/atlas/[map]_check.txt"
	fdel(GLOB.atlas_check_out)
	var/list/levels = SSmapping.levels_by_trait(ZTRAIT_STATION) | SSmapping.levels_by_trait(ZTRAIT_MINING)
	deadline = world.time + 3 MINUTES
	while(world.time < deadline)
		var/all = TRUE
		for(var/z in levels)
			var/datum/tactical_map/M = GLOB.tactical_maps["[z]"]
			if(!M?.atlas_built)
				all = FALSE
		if(all)
			break
		sleep(1 SECONDS)
	ac_log("map: [SSmapping.config?.map_name]")
	for(var/z in levels)
		var/datum/tactical_map/M = GLOB.tactical_maps["[z]"]
		if(!M?.atlas_built)
			ac_log("level [z]: NOT BUILT")
			continue
		var/n = 0
		var/vest = 0
		var/biggest = 0
		for(var/datum/atlas_space/S as anything in M.spaces)
			if(S)
				n++
				vest += S.vestibule
				biggest = max(biggest, length(S.tiles))
		ac_log("level [z] ([SSmapping.z_list[z]?.name]): [n] spaces (biggest [biggest] tiles), [length(M.doorways)] doorways, [vest] cycling airlocks, [round(M.atlas_cpu_ms)] ms CPU")
		atlas_check_dump(M, "data/atlas/[map]_z[z].txt")
	var/station_z = SSmapping.levels_by_trait(ZTRAIT_STATION)
	// 1: brig cells, old flood (bot_floor_behind_brigdoor) against the atlas's space
	ac_log("\n== cells (door timer: old guess tiles / atlas tiles)")
	for(var/obj/machinery/door_timer/T as anything in bot_instances_of(/obj/machinery/door_timer))
		if(!(T.z in station_z))
			continue
		var/obj/machinery/door/window/brigdoor/door = locate() in T.targets
		if(!door)
			ac_log("[T.name] [ac_where(T)]: no cell door")
			continue
		var/list/old = bot_floor_behind_brigdoor(door)
		var/list/now = atlas_cell_tiles(door)
		var/list/missed = now ? (now - old) : list()
		var/list/extra = now ? (old - now) : list()
		ac_log("[T.name] [ac_where(T)]: [length(old)] / [now ? length(now) : "not a cell"][length(missed) ? " - old guess misses [length(missed)]: [ac_turfs(missed)]" : ""][length(extra) ? " - old guess takes in [length(extra)] not in it: [ac_turfs(extra)]" : ""]")
	for(var/obj/machinery/door/window/brigdoor/door as anything in bot_instances_of(/obj/machinery/door/window/brigdoor))
		if(!(door.z in station_z) || !findtext(door.name, "holding"))
			continue
		var/list/old = bot_floor_behind_brigdoor(door)
		var/list/now = atlas_cell_tiles(door)
		ac_log("holding [door.name] [ac_where(door)]: [length(old)] / [now ? length(now) : "not a cell"]")
	// 2: cycling airlocks: the console's doors (bot_cycled_airlock()) and the atlas's pairs
	ac_log("\n== cycling airlocks")
	var/consoles = 0
	var/pairs = 0
	for(var/obj/machinery/door/airlock/A as anything in bot_instances_of(/obj/machinery/door/airlock))
		if(!(A.z in station_z))
			continue
		var/datum/atlas_doorway/W = atlas_doorway_of(A)
		if(!W)
			continue
		if(bot_cycled_airlock(A) != !!W.cycled_by)
			ac_log("MISMATCH console [A.name] [ac_where(A)]: old [bot_cycled_airlock(A)] atlas [!!W.cycled_by]")
		consoles += !!W.cycled_by
		pairs += !!W.pair
	ac_log("console-cycled doors [consoles], doors in a cycling pair [pairs]")
	// 3: department doorsteps: the old one wants a hallway tile outside a department airlock; the atlas any space not the department's
	ac_log("\n== department doorsteps (old guess: tiles / atlas: doorways to a public space)")
	for(var/department in list("science", "medical", "engineering", "security", "supply", "command", "service"))
		var/old = 0
		var/list/old_doors = list()
		for(var/obj/machinery/door/airlock/A as anything in bot_instances_of(/obj/machinery/door/airlock))
			if(!(A.z in station_z) || istype(A, /obj/machinery/door/airlock/external) || bot_department_of(get_area(A)) != department)
				continue
			for(var/direction in GLOB.cardinals)
				var/turf/T = get_step(A, direction)
				if(isopenturf(T) && istype(get_area(T), /area/hallway) && !is_blocked_turf(T, TRUE))
					old++
					old_doors |= A
		var/list/now = list()
		for(var/z in station_z)
			now += atlas_department_doorways(department, z)
		var/list/missed = list()
		for(var/datum/atlas_doorway/W as anything in now)
			if(!(W.door in old_doors))
				missed += "[W.door.name] [ac_where(W.door)]"
		ac_log("[department]: old [length(old_doors)] doors ([old] tiles) / atlas [length(now)] doors[length(missed) ? " - old misses: [jointext(missed, "; ")]" : ""]")
	// 4: machines with nowhere to stand
	ac_log("\n== machines with no use tile")
	var/fixtures = 0
	var/list/none = list()
	var/list/wanted = typecacheof(ac_fixture_types())
	for(var/obj/O in world)
		if(!wanted[O.type] || !(O.z in station_z) || !isturf(O.loc))
			continue
		fixtures++
		if(!length(atlas_use_tiles(O)))
			none += "[O.name] ([O.type]) [ac_where(O)]"
		CHECK_TICK
	ac_log("[fixtures] machines looked at, [length(none)] with nowhere to stand:")
	for(var/line in none)
		ac_log("  [line]")
	// 5: shuttles (foundation/atlas_levels.dm): the mining shuttle sent down to Lavaland and back, the atlas looked at both ends each time
	ac_log("\n== shuttles (the mining shuttle to Lavaland and back[world.params["atlas-shuttles"] == "off" ? ", atlas-shuttles=off" : ""])")
	ac_shuttle_trip()
	// 6: what rooms are for (foundation/atlas_rooms.dm), next to the area types the jobs name
	ac_log("\n== rooms by what's in them, against the area type a job names")
	ac_rooms(station_z)
	// 7: doors that go (foundation/atlas_levels.dm): an airlock and a firelock destroyed, nothing of them left in the atlas, the rooms joined
	ac_log("\n== doors that go (an airlock and a firelock destroyed)")
	ac_doors_gone(station_z[1])
	ac_log("done")

/proc/ac_doors_gone(z)
	var/datum/tactical_map/M = atlas(z)
	var/obj/machinery/door/airlock/door
	var/datum/atlas_doorway/W
	for(var/obj/machinery/door/airlock/D in M.doorways) // a plain airlock between two small rooms
		var/datum/atlas_doorway/X = M.doorways[D]
		if(X?.a && X.b && !X.pair && !X.cycled_by && !X.outside && !istype(D, /obj/machinery/door/airlock/external) && length(X.a.tiles) < 150 && length(X.b.tiles) < 150)
			door = D
			W = X
			break
	var/obj/machinery/door/firedoor/firelock
	for(var/datum/atlas_space/S in M.spaces)
		if(length(S.firelocks))
			firelock = S.firelocks[1]
			break
	if(!door)
		ac_log("no plain airlock between two small rooms")
		return
	var/a_tile = W.a_tile
	var/b_tile = W.b_tile
	ac_log("[door.name] [ac_where(door)]: the spaces either side are [M.space_of[a_tile]] ([length(W.a.tiles)] tiles) and [M.space_of[b_tile]] ([length(W.b.tiles)] tiles); firelock [firelock ? "[firelock.name] [ac_where(firelock)]" : "none"]")
	qdel(door)
	door = null
	W = null
	if(firelock)
		qdel(firelock)
		firelock = null
	sleep(3 SECONDS) // the tile's survey is a tick after, spread over ticks
	var/left = 0
	for(var/D in M.doorways)
		var/datum/atlas_doorway/X = M.doorways[D]
		if(!D || !X || QDELETED(X.door) || (X.pair && QDELETED(X.pair)))
			left++
	for(var/datum/atlas_space/S in M.spaces)
		for(var/obj/machinery/door/firedoor/F as anything in S.firelocks)
			if(QDELETED(F))
				left++
	var/list/doorways = atlas_department_doorways("security", z)
	ac_log("after: [left] references to destroyed doors left in the atlas; the two sides are spaces [M.space_of[a_tile]] and [M.space_of[b_tile]] ([M.space_of[a_tile] == M.space_of[b_tile] ? "one space now" : "still two"]); Security's doorways read [length(doorways)]")

/proc/ac_rooms(list/station_z)
	var/started = TICK_USAGE_REAL
	atlas_rooms_build()
	ac_log("built in [round(TICK_DELTA_TO_MS(TICK_USAGE_REAL - started), 0.1)] ms CPU, [length(GLOB.atlas_area_roles)] rooms with a role")
	var/list/named = list("kitchen" = /area/crew_quarters/kitchen, "bar" = /area/crew_quarters/bar, "hydroponics" = /area/hydroponics, "medbay" = /area/medical,
		"chemistry" = /area/medical/chemistry, "lab" = /area/science, "robotics" = /area/science/robotics, "surgery" = /area/medical/surgery,
		"morgue" = /area/medical/morgue, "brig" = /area/security, "virology" = /area/medical/virology, "genetics" = /area/medical/genetics)
	for(var/role in named)
		var/list/rooms = list()
		for(var/z in station_z)
			rooms += atlas_rooms_for(role, z)
		var/list/not_named = list()
		var/list/names = list()
		for(var/area/A as anything in rooms)
			names += "[A.name] ([GLOB.atlas_area_roles[A][role]])"
			if(!istype(A, named[role]))
				not_named += "[A.name] [A.type]"
		var/list/named_empty = list()
		for(var/area/A in world)
			if(istype(A, named[role]) && !(A in rooms))
				var/turf/T = locate(/turf) in A
				if(T && (T.z in station_z))
					named_empty += A.name
		ac_log("[role]: [length(rooms)] rooms: [jointext(names, "; ")]")
		if(length(not_named))
			ac_log("  not a [named[role]]: [jointext(not_named, "; ")]")
		if(length(named_empty))
			ac_log("  a [named[role]] with none of the fixtures: [jointext(named_empty, "; ")]")
	// The jobs' fallback (atlas_area_is()): on a level with none of the area type they name, the room with the fixtures. No map here lacks
	// them, so an area type the station hasn't got (the gym's) stands in for one.
	for(var/role in list("kitchen", "bar", "hydroponics"))
		var/list/yes = list()
		var/list/no_type = list()
		for(var/area/A as anything in GLOB.sortedAreas)
			var/turf/T = locate(/turf) in A
			if(!T || !(T.z in station_z))
				continue
			if(atlas_area_is(A, role, named[role], T.z))
				yes += A.name
			if(atlas_area_is(A, role, /area/bot_gym, T.z))
				no_type += A.name
		ac_log("jobs' [role]: [jointext(yes, "; ")] / with no [named[role]] on the level: [jointext(no_type, "; ")]")

/proc/ac_shuttle_state(obj/machinery/computer/C, list/doors, turf/old_spot, label)
	var/datum/atlas_space/S = atlas_space_at(get_turf(C))
	var/known = 0
	for(var/obj/machinery/door/D as anything in doors)
		var/datum/atlas_doorway/W = atlas_doorway_of(D)
		if(W && W.a && (D.z == W.a.z))
			known++
	var/turf/cabin
	for(var/turf/open/T in get_area(C))
		if(!is_blocked_turf(T, TRUE))
			cabin = T
			break
	var/datum/atlas_space/inside = atlas_space_at(cabin)
	var/line = "[label]: console at [ac_where(C)] (kind [atlas_kind_at(get_turf(C))], dense [C.density]), its space [S ? "[length(S.tiles)] tiles" : "none"]; the cabin floor at ([cabin?.x],[cabin?.y],[cabin?.z]) kind [atlas_kind_at(cabin)] in [inside ? "a space of [length(inside.tiles)] tiles, mostly [inside.main_area]" : "no space"]; [known] of [length(doors)] shuttle doors in that level's atlas"
	if(old_spot)
		var/datum/atlas_space/stale = atlas_space_at(old_spot)
		line += "; where it was, ([old_spot.x],[old_spot.y],[old_spot.z]) is now [old_spot.type], the atlas has it as kind [atlas_kind_at(old_spot)] in [stale ? "a space of [length(stale.tiles)] tiles" : "no space"]"
	ac_log(line)

/proc/ac_shuttle_trip()
	var/obj/docking_port/mobile/M = SSshuttle.getShuttle("mining")
	var/obj/docking_port/stationary/away = SSshuttle.getDock("mining_away")
	var/obj/docking_port/stationary/home = SSshuttle.getDock("mining_home")
	var/obj/machinery/computer/C = bot_mining_shuttle_console()
	if(!M || !away || !home || !C)
		ac_log("no mining shuttle, dock or console: shuttle [M], away [away], home [home], console [C]")
		return
	var/list/doors = list()
	for(var/area/A as anything in M.shuttle_areas)
		for(var/obj/machinery/door/airlock/D in A)
			doors += D
	ac_shuttle_state(C, doors, null, "at the station")
	var/turf/was = get_turf(C)
	var/result = M.initiate_docking(away)
	sleep(2 SECONDS)
	ac_shuttle_state(C, doors, was, "sent to Lavaland (docking [result])")
	was = get_turf(C)
	result = M.initiate_docking(home)
	sleep(2 SECONDS)
	ac_shuttle_state(C, doors, was, "back at the station (docking [result])")
	ac_log("atlas surveys after a shuttle moved: [GLOB.atlas_resurveys], [round(GLOB.atlas_resurvey_ms, 0.1)] ms CPU in all")

/proc/ac_turfs(list/L)
	var/list/out = list()
	for(var/turf/T as anything in L)
		out += "([T.x],[T.y])"
		if(length(out) >= 8)
			out += "..."
			break
	return jointext(out, " ")

/// The level for render.py: a header, then each row from the top: the tile kinds as letters, then the space numbers
/proc/atlas_check_dump(datum/tactical_map/M, path)
	fdel(path)
	var/list/out = list("[world.maxx] [world.maxy] [M.z]")
	var/list/letters = list("#", ".", "D", " ", "t")
	for(var/y in world.maxy to 1 step -1)
		var/list/row = list()
		for(var/x in 1 to world.maxx)
			var/k = M.tile_kind[(y - 1) * world.maxx + x]
			row += isnull(k) ? "?" : letters[k + 1]
		out += jointext(row, "")
	for(var/y in world.maxy to 1 step -1)
		var/list/row = list()
		for(var/x in 1 to world.maxx)
			row += "[M.space_of[(y - 1) * world.maxx + x] || 0]"
		out += jointext(row, " ")
	for(var/obj/machinery/door/D as anything in M.doorways)
		var/datum/atlas_doorway/W = M.doorways[D]
		out += "door [D.x] [D.y] [W.edge_dir] [W.outside] [W.pair ? 1 : 0] [W.cycled_by ? 1 : 0] [W.b ? 1 : 0]"
	for(var/datum/atlas_space/S as anything in M.spaces)
		if(S?.vestibule)
			out += "vestibule [S.id]"
	text2file(jointext(out, "\n"), path)
	CHECK_TICK
