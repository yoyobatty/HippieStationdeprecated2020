// Lavaland dump: what the round's generator really made on Lavaland, written out for tools/lavaland_gen/render.py.
// Not part of the game: built only into tools/lavaland_gen/run.sh's own copy (lavadump.mdme).
//
// World params:
//   lavaland-dump=<tag>   wait for the lobby build, write data/lavaland_gen/<tag>/ and end the world
//   lavaland-seed=<n>     rand_seed(n) before anything else runs, so a seed gives the same rolls on the same code
//   lavaland-dmm=1        also write lavaland.dmm (turf, area, mobs and structures by type) for a sprite render (dmm-tools)
//
// Files: grid.txt (one character per tile, top row first; legend in render.py), things.txt (kind, type, x, y),
// info.txt (build time and stages, ruin log lines).

/world/New()
	var/list/p = world.params
	if(p["lavaland-seed"])
		rand_seed(text2num(p["lavaland-seed"]))
	return ..()

/datum/controller/master/Initialize(delay, init_sss, tgs_prime)
	if("lavaland-dump" in world.params)
		sleep_offline_after_initializations = FALSE
		INVOKE_ASYNC(GLOBAL_PROC, GLOBAL_PROC_REF(lavaland_dump_run))
	return ..()

/proc/lavaland_dump_char(turf/T)
	var/area/A = T.loc
	if(istype(A, /area/mine))
		return "B"
	if(istype(A, /area/ruin))
		return "R"
	if(istype(T, /turf/closed/mineral))
		var/turf/closed/mineral/M = T
		if(istype(M, /turf/closed/mineral/gibtonite))
			return "x"
		if(!M.mineralType)
			return "#"
		var/static/list/ore_chars = list(
			/obj/item/stack/ore/iron = "i", /obj/item/stack/ore/gold = "g", /obj/item/stack/ore/silver = "s",
			/obj/item/stack/ore/plasma = "p", /obj/item/stack/ore/uranium = "u", /obj/item/stack/ore/titanium = "t",
			/obj/item/stack/ore/diamond = "d", /obj/item/stack/ore/bluespace_crystal = "b", /obj/item/stack/ore/bananium = "n")
		return ore_chars[M.mineralType] || "o"
	if(istype(T, /turf/closed))
		return "W"
	if(istype(T, /turf/open/lava))
		return "~"
	if(istype(T, /turf/open/chasm))
		return "c"
	if(istype(T, /turf/open/water))
		return "w"
	if(istype(T, /turf/open/floor/plating/ashplanet))
		return ","
	return "."

/proc/lavaland_dump_run()
	var/began = REALTIMEOFDAY
	UNTIL(Master.current_runlevel || REALTIMEOFDAY > began + 1200)
	var/build_wait_start = REALTIMEOFDAY
	UNTIL(!SSmapping.lobby_build_busy || REALTIMEOFDAY > build_wait_start + 1800)
	sleep(2 SECONDS)
	var/list/p = world.params
	var/tag = p["lavaland-dump"]
	var/dir = "data/lavaland_gen/[tag]/"
	fdel(dir)
	var/list/levels = SSmapping.levels_by_trait(ZTRAIT_MINING)
	if(!length(levels))
		text2file("no mining level", "[dir]info.txt")
		del(world)
		return
	var/z = levels[1]

	var/list/info = list()
	info += "seed [p["lavaland-seed"] || "none"]"
	info += "z [z] size [world.maxx]x[world.maxy]"
	info += "lobby build [SSmapping.lobby_build_status]"
	for(var/stage in SSmapping.lobby_build_stages)
		info += "stage [stage] [SSmapping.lobby_build_stages[stage]]"
	var/list/report = ("lavaland_gen_report" in GLOB.vars) ? GLOB.vars["lavaland_gen_report"] : null // by name: builds without the generator compile too
	for(var/V in report)
		info += "gen [V]"
	text2file(jointext(info, "\n"), "[dir]info.txt")

	var/list/rows = list()
	var/list/things = list()
	for(var/y in world.maxy to 1 step -1)
		var/list/row = list()
		for(var/x in 1 to world.maxx)
			var/turf/T = locate(x, y, z)
			row += lavaland_dump_char(T)
			for(var/atom/movable/AM as anything in T)
				if(ismegafauna(AM))
					things += "M [AM.type] [x] [y]"
				else if(isliving(AM))
					things += "m [AM.type] [x] [y]"
				else if(istype(AM, /obj/structure/spawner))
					things += "T [AM.type] [x] [y]"
				else if(istype(AM, /obj/structure/flora))
					things += "f [AM.type] [x] [y]"
				else if(istype(AM, /obj/structure/geyser))
					things += "g [AM.type] [x] [y]"
				else if(istype(AM, /obj/effect/landmark/ruin))
					var/obj/effect/landmark/ruin/L = AM
					things += "R [replacetext(L.ruin_template?.name || "?", " ", "_")] [x] [y]"
				else if(istype(AM, /obj/docking_port/stationary))
					var/obj/docking_port/stationary/D = AM
					things += "D [D.id] [x] [y]"
		rows += jointext(row, "")
		CHECK_TICK
	text2file(jointext(rows, "\n"), "[dir]grid.txt")
	text2file(jointext(things, "\n"), "[dir]things.txt")
	if(p["lavaland-dmm"])
		lavaland_dump_dmm(z, "[dir]lavaland.dmm")
	text2file("done", "[dir]done.txt")
	sleep(1)
	del(world)

/// A .dmm of the level as it is now: each tile's turf, area, and its mobs and structures by type (no vars), for dmm-tools.
/proc/lavaland_dump_dmm(z, path)
	var/list/key_of = list()
	var/list/key_lines = list()
	var/static/letters = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"
	var/list/columns = list()
	for(var/x in 1 to world.maxx)
		var/list/col = list()
		for(var/y in world.maxy to 1 step -1)
			var/turf/T = locate(x, y, z)
			var/list/parts = list()
			for(var/atom/movable/AM as anything in T)
				if(isliving(AM) || istype(AM, /obj/structure) || istype(AM, /obj/machinery))
					parts += "[AM.type]"
			parts += "[T.type]"
			parts += "[T.loc.type]"
			var/combo = jointext(parts, ",")
			var/key = key_of[combo]
			if(!key)
				var/n = length(key_of)
				key = "[letters[(round(n / 2704) % 52) + 1]][letters[(round(n / 52) % 52) + 1]][letters[(n % 52) + 1]]" // most significant first, as dmm-tools reads keys
				key_of[combo] = key
				key_lines += "\"[key]\" = ([combo])"
			col += key
		columns += "([x],1,1) = {\"\n[jointext(col, "\n")]\n\"}"
		CHECK_TICK
	text2file("[jointext(key_lines, "\n")]\n\n[jointext(columns, "\n")]", path)
