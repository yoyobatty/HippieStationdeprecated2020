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
	ac_log("done")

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
