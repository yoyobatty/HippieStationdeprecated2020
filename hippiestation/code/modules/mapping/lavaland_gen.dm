// Lavaland generation, Hippie's own (2026-11-29). tg's 2020 Lavaland is one block of solid rock with ~40 straight worm
// tunnels (cave turfs rolled by random rock, asteroid.dm) that mostly don't meet each other or the mining base. Here the
// rock is cut into regions, each a biome, and the caves are grown per biome with a cellular automaton, then joined up to
// the base by tunnels:
//   basalt wastes  open caverns; goliaths
//   ash fields     wide ash plains thick with mushrooms and cacti; legions
//   magma fields   caverns with lava pools; watchers; plasma and titanium seams
//   deep veins     narrow twisting burrows; rich seams (gold, diamond, uranium, bluespace), gibtonite; goldgrubs
// Ore comes in veins on the rock, many of them on a cave wall, rather than every rock rolling for ore. Fauna, tendrils and
// megafauna are placed against budgets and spacing (tendrils apart, megafauna well away from the base and each other).
// After the lava rivers, short crossings of a river get a basalt land bridge.
//
// It runs from seed_startup_ruins() (lobby_build.dm), after the ruins and before the rivers, while Lavaland's atoms
// haven't initialized yet. World param lavaland-gen=old keeps tg's generator (for A/B: tools/lavaland_gen/run.sh).
// Picture and numbers of what it makes: tools/lavaland_gen/run.sh + render.py.

#define LGEN_ROCK 0
#define LGEN_OPEN 1
/// Not ours to change: outside the unexplored areas, a ruin, or not rock to begin with
#define LGEN_FIXED_SOLID 2
#define LGEN_FIXED_OPEN 3
/// Ours, and lava now (a river ran over it)
#define LGEN_LAVA 4
/// Not ours to grow caves in, but a joining tunnel may cut it: rock or lava in Lavaland's other outdoor areas
#define LGEN_CUTTABLE 5

#define LGEN_WASTES "basalt wastes"
#define LGEN_ASH "ash fields"
#define LGEN_MAGMA "magma fields"
#define LGEN_DEEP "deep veins"

/// What the generator did, for the log and tools/lavaland_gen
GLOBAL_LIST_EMPTY(lavaland_gen_report)

/// Ash ground for the ash fields, with Lavaland's air and basalt under it
/turf/open/floor/plating/ashplanet/lavaland_ash
	baseturfs = /turf/open/floor/plating/asteroid/basalt/lava_land_surface

/datum/lavaland_biome
	var/name
	/// Chance a cell starts open before the automaton runs
	var/fill_open = 0.5
	/// Automaton passes: more passes, smoother and rounder caves
	var/passes = 5
	var/floor_type = /turf/open/floor/plating/asteroid/basalt/lava_land_surface
	/// Percent of open tiles that try for a plant
	var/flora_chance = 3
	var/list/fauna = list()
	var/tendril = /obj/structure/spawner/lavaland
	/// Ore veins per 1000 rock tiles, and how long a vein runs
	var/veins_per_k = 40
	var/vein_min = 3
	var/vein_max = 8
	var/list/ores = list(
		/turf/closed/mineral/iron/volcanic = 40, /turf/closed/mineral/plasma/volcanic = 20, /turf/closed/mineral/silver/volcanic = 12,
		/turf/closed/mineral/titanium/volcanic = 11, /turf/closed/mineral/gold/volcanic = 10, /turf/closed/mineral/uranium/volcanic = 5,
		/turf/closed/mineral/gibtonite/volcanic = 4, /turf/closed/mineral/diamond/volcanic = 1, /turf/closed/mineral/bscrystal/volcanic = 1)
	/// Lava pools per 1000 open tiles
	var/pools_per_k = 0

/datum/lavaland_biome/wastes
	name = LGEN_WASTES
	fauna = list(/mob/living/simple_animal/hostile/asteroid/goliath/beast/random = 60, /mob/living/simple_animal/hostile/asteroid/basilisk/watcher/random = 20,
		/mob/living/simple_animal/hostile/asteroid/hivelord/legion/random = 15, /mob/living/simple_animal/hostile/asteroid/goldgrub = 5)
	tendril = /obj/structure/spawner/lavaland/goliath

/datum/lavaland_biome/ash
	name = LGEN_ASH
	fill_open = 0.57
	floor_type = /turf/open/floor/plating/ashplanet/lavaland_ash
	flora_chance = 11
	fauna = list(/mob/living/simple_animal/hostile/asteroid/hivelord/legion/random = 60, /mob/living/simple_animal/hostile/asteroid/goliath/beast/random = 25,
		/mob/living/simple_animal/hostile/asteroid/goldgrub = 15)
	tendril = /obj/structure/spawner/lavaland/legion
	veins_per_k = 30

/datum/lavaland_biome/magma
	name = LGEN_MAGMA
	fill_open = 0.5
	flora_chance = 1
	fauna = list(/mob/living/simple_animal/hostile/asteroid/basilisk/watcher/random = 65, /mob/living/simple_animal/hostile/asteroid/goliath/beast/random = 25,
		/mob/living/simple_animal/hostile/asteroid/hivelord/legion/random = 10)
	tendril = /obj/structure/spawner/lavaland
	ores = list(
		/turf/closed/mineral/iron/volcanic = 25, /turf/closed/mineral/plasma/volcanic = 35, /turf/closed/mineral/titanium/volcanic = 20,
		/turf/closed/mineral/silver/volcanic = 8, /turf/closed/mineral/gold/volcanic = 6, /turf/closed/mineral/uranium/volcanic = 4,
		/turf/closed/mineral/gibtonite/volcanic = 2)
	pools_per_k = 4

/datum/lavaland_biome/deep
	name = LGEN_DEEP
	fill_open = 0.45
	passes = 3
	flora_chance = 2
	fauna = list(/mob/living/simple_animal/hostile/asteroid/goldgrub = 40, /mob/living/simple_animal/hostile/asteroid/basilisk/watcher/random = 30,
		/mob/living/simple_animal/hostile/asteroid/goliath/beast/random = 30)
	tendril = /obj/structure/spawner/lavaland
	veins_per_k = 60
	vein_max = 10
	ores = list(
		/turf/closed/mineral/iron/volcanic = 20, /turf/closed/mineral/gold/volcanic = 18, /turf/closed/mineral/silver/volcanic = 14,
		/turf/closed/mineral/uranium/volcanic = 12, /turf/closed/mineral/plasma/volcanic = 12, /turf/closed/mineral/titanium/volcanic = 10,
		/turf/closed/mineral/diamond/volcanic = 5, /turf/closed/mineral/bscrystal/volcanic = 4, /turf/closed/mineral/gibtonite/volcanic = 7)

/datum/lavaland_gen
	var/z
	var/w
	var/h
	/// Per cell (x + (y - 1) * w): LGEN_*
	var/list/cell
	/// Per cell: its biome, for cells we generate
	var/list/biome_of
	var/list/datum/lavaland_biome/biomes = list()
	var/turf/dock
	var/list/report = list()

/datum/lavaland_gen/New(z)
	src.z = z
	w = world.maxx
	h = world.maxy
	biomes[LGEN_WASTES] = new /datum/lavaland_biome/wastes
	biomes[LGEN_ASH] = new /datum/lavaland_biome/ash
	biomes[LGEN_MAGMA] = new /datum/lavaland_biome/magma
	biomes[LGEN_DEEP] = new /datum/lavaland_biome/deep

/datum/lavaland_gen/proc/T_at(i)
	return locate(((i - 1) % w) + 1, round((i - 1) / w) + 1, z)

/// Whether a turf is ground a miner walks on (open, not lava or a chasm)
/proc/lavaland_gen_walkable(turf/T)
	return isopenturf(T) && !istype(T, /turf/open/lava) && !istype(T, /turf/open/chasm)

/// Before the rivers: regions, caves grown, specks of cave filled in, the ground laid
/datum/lavaland_gen/proc/stage_one()
	var/began = REALTIMEOFDAY
	// the dock hasn't initialized yet (Lavaland's atoms wait for us), so it isn't in SSshuttle's list: look on the level
	for(var/turf/T as anything in block(locate(1, 1, z), locate(w, h, z)))
		for(var/obj/docking_port/stationary/D in T)
			if(D.id == "mining_away")
				dock = T
		if(dock)
			break
	if(!dock)
		dock = locate(54, 36, z)
	read_level()
	make_regions()
	grow_caves()
	fill_specks()
	lay_ground()
	report += "caves in [(REALTIMEOFDAY - began) / 10] s"

/// After the rivers: every cave joined to the base's ground (tunnels cut rock and bridge lava), ore, pools, life
/datum/lavaland_gen/proc/stage_two()
	var/began = REALTIMEOFDAY
	for(var/i in 1 to length(cell))
		if(!biome_of[i])
			continue
		var/turf/T = T_at(i)
		if(istype(T, /turf/open/lava))
			cell[i] = LGEN_LAVA
		else if(lavaland_gen_walkable(T))
			cell[i] = LGEN_OPEN
		else if(cell[i] == LGEN_OPEN)
			cell[i] = LGEN_ROCK
	join_caves()
	lay_pools()
	join_caves() // a pool can cut a cave off: the tunnel crosses it
	lay_ore()
	lay_life()
	report += "reached at the end: [reached()]"
	report += "the rest in [(REALTIMEOFDAY - began) / 10] s"

/// Which cells are ours: rock in the unexplored areas, not part of a ruin
/datum/lavaland_gen/proc/read_level()
	cell = new /list(w * h)
	biome_of = new /list(w * h)
	var/ours = 0
	for(var/y in 1 to h)
		for(var/x in 1 to w)
			var/turf/T = locate(x, y, z)
			var/i = x + (y - 1) * w
			if(istype(T, /turf/closed/mineral) && istype(T.loc, /area/lavaland/surface/outdoors/unexplored) && !(T.flags_1 & NO_RUINS_1))
				cell[i] = LGEN_ROCK
				ours++
			else if(lavaland_gen_walkable(T))
				cell[i] = LGEN_FIXED_OPEN
			else if((istype(T, /turf/closed/mineral) || istype(T, /turf/open/lava)) && istype(T.loc, /area/lavaland/surface/outdoors) && !(T.flags_1 & NO_RUINS_1))
				cell[i] = LGEN_CUTTABLE
			else
				cell[i] = LGEN_FIXED_SOLID
	report += "[ours] tiles of rock to work"

/// Voronoi regions, a biome each. The region nearest the base is always basalt wastes.
/datum/lavaland_gen/proc/make_regions()
	var/list/seeds = list()
	var/list/seed_biome = list()
	var/tries = 0
	while(length(seeds) < 16 && tries++ < 2000)
		var/sx = rand(10, w - 10)
		var/sy = rand(10, h - 30)
		if(cell[sx + (sy - 1) * w] != LGEN_ROCK)
			continue
		var/ok = TRUE
		for(var/list/S in seeds)
			if(max(abs(S[1] - sx), abs(S[2] - sy)) < 38)
				ok = FALSE
				break
		if(ok)
			seeds += list(list(sx, sy))
	var/static/list/weights = list(LGEN_WASTES = 3, LGEN_ASH = 2, LGEN_MAGMA = 2, LGEN_DEEP = 2)
	var/nearest_base
	var/nearest_d = INFINITY
	for(var/n in 1 to length(seeds))
		var/list/S = seeds[n]
		seed_biome += pickweight(weights)
		var/d = get_dist(locate(S[1], S[2], z), dock)
		if(d < nearest_d)
			nearest_d = d
			nearest_base = n
	if(nearest_base)
		seed_biome[nearest_base] = LGEN_WASTES
	var/list/counts = list()
	for(var/y in 1 to h)
		for(var/x in 1 to w)
			var/i = x + (y - 1) * w
			if(cell[i] != LGEN_ROCK)
				continue
			// a little wobble so the borders between regions aren't ruler-straight
			var/wx = x + rand(-3, 3)
			var/wy = y + rand(-3, 3)
			var/best = 1
			var/best_d = INFINITY
			for(var/n in 1 to length(seeds))
				var/list/S = seeds[n]
				var/d = (S[1] - wx) ** 2 + (S[2] - wy) ** 2
				if(d < best_d)
					best_d = d
					best = n
			var/b = length(seed_biome) ? seed_biome[best] : LGEN_WASTES
			biome_of[i] = biomes[b]
			counts[b] += 1
	for(var/b in counts)
		report += "[b]: [counts[b]] tiles"
	report += "[length(seeds)] regions"

/// Each rock cell starts open by its biome's odds; then rock with 5+ rock neighbours stays (or becomes) rock, else opens
/datum/lavaland_gen/proc/grow_caves()
	for(var/i in 1 to length(cell))
		if(cell[i] == LGEN_ROCK)
			var/datum/lavaland_biome/B = biome_of[i]
			if(rand() < B.fill_open)
				cell[i] = LGEN_OPEN
	for(var/pass in 1 to 5)
		var/list/next = cell.Copy()
		for(var/y in 2 to h - 1)
			for(var/x in 2 to w - 1)
				var/i = x + (y - 1) * w
				var/c = cell[i]
				if(c != LGEN_ROCK && c != LGEN_OPEN)
					continue
				var/datum/lavaland_biome/B = biome_of[i]
				if(pass > B.passes)
					continue
				var/solid = 0
				for(var/dy in -1 to 1)
					var/row = i + dy * w
					for(var/dx in -1 to 1)
						if(!dx && !dy)
							continue
						var/n = cell[row + dx]
						if(n == LGEN_ROCK || n == LGEN_FIXED_SOLID || n == LGEN_CUTTABLE)
							solid++
				// the 4-5 rule: rock stays rock with 4 rock round it, ground turns to rock with 5
				next[i] = (solid >= 5 || (c == LGEN_ROCK && solid >= 4)) ? LGEN_ROCK : LGEN_OPEN
		cell = next
		CHECK_TICK

/// Caves too small to matter fill back in
/datum/lavaland_gen/proc/fill_specks()
	var/list/comp = new /list(w * h)
	var/id = 0
	var/filled = 0
	for(var/i in 1 to length(cell))
		if(cell[i] == LGEN_OPEN && !comp[i])
			var/list/C = flood(i, comp, ++id)
			if(length(C) >= 24)
				continue
			for(var/j in C)
				if(cell[j] == LGEN_OPEN)
					cell[j] = LGEN_ROCK
					filled++
	report += "[filled] tiles of specks filled"

/// Every cave is joined to the ground the mining base stands on, biggest first so a small one can join a big one
/datum/lavaland_gen/proc/join_caves()
	var/list/comp = new /list(w * h)
	var/list/main = flood(dock.x + (dock.y - 1) * w, comp, 1)
	var/list/others = list()
	var/id = 1
	for(var/i in 1 to length(cell))
		if(cell[i] == LGEN_OPEN && !comp[i])
			others += list(flood(i, comp, ++id))
	sortTim(others, GLOBAL_PROC_REF(cmp_list_len_dsc))
	var/tunnels = 0
	var/failed = 0
	for(var/list/C in others)
		if(comp[C[1]] == 1)
			continue
		if(tunnel(pick(C), comp))
			tunnels++
			for(var/j in C)
				comp[j] = 1
		else
			failed++
		CHECK_TICK
	report += "[length(others)] caves apart from the base's [length(main)] tiles; [tunnels] tunnels, [failed] couldn't"

/// Walkable tiles joined to the base, read off the turfs themselves
/datum/lavaland_gen/proc/reached()
	var/list/seen = list()
	seen[dock] = TRUE
	var/list/queue = list(dock)
	var/at = 1
	while(at <= length(queue))
		var/turf/T = queue[at++]
		for(var/d in GLOB.cardinals)
			var/turf/N = get_step(T, d)
			if(N && !seen[N] && lavaland_gen_walkable(N))
				seen[N] = TRUE
				queue += N
	return length(queue)

/proc/cmp_list_len_dsc(list/a, list/b)
	return length(b) - length(a)

/// Open cells joined to cell `start` (ours or ground already there), marked `id` in comp
/datum/lavaland_gen/proc/flood(start, list/comp, id)
	. = list(start)
	comp[start] = id
	var/at = 1
	while(at <= length(.))
		var/i = .[at++]
		for(var/n in list(i - 1, i + 1, i - w, i + w))
			if(n < 1 || n > length(cell) || comp[n])
				continue
			var/c = cell[n]
			if(c == LGEN_OPEN || c == LGEN_FIXED_OPEN)
				comp[n] = id
				. += n

/// A wandering two-wide tunnel from `from` until it meets ground joined to the base (comp 1). Heads for the base's ground
/// nearest it, with drift, and only cuts rock that's ours.
/datum/lavaland_gen/proc/tunnel(from, list/comp)
	var/x = ((from - 1) % w) + 1
	var/y = round((from - 1) / w) + 1
	// the nearest joined cell, by a coarse look over the level
	var/tx = dock.x
	var/ty = dock.y
	var/best = INFINITY
	for(var/yy in 1 to h step 3)
		for(var/xx in 1 to w step 3)
			var/j = xx + (yy - 1) * w
			if(comp[j] == 1)
				var/d = (xx - x) ** 2 + (yy - y) ** 2
				if(d < best)
					best = d
					tx = xx
					ty = yy
	// one axis a step, so the tunnel is walkable (a diagonal step only touches corners)
	for(var/step in 1 to 600)
		var/dx = 0
		var/dy = 0
		var/along_x = prob(abs(tx - x) * 100 / max(abs(tx - x) + abs(ty - y), 1))
		if(prob(25)) // drift
			if(prob(50))
				dx = pick(-1, 1)
			else
				dy = pick(-1, 1)
		else if(along_x)
			dx = SIGN(tx - x) || pick(-1, 1)
		else
			dy = SIGN(ty - y) || pick(-1, 1)
		var/nx = clamp(x + dx, 2, w - 1)
		var/ny = clamp(y + dy, 2, h - 1)
		var/i = nx + (ny - 1) * w
		if(cell[i] == LGEN_FIXED_SOLID)
			continue // a ruin or the level's wall: the drift takes it round
		x = nx
		y = ny
		if(comp[i] == 1)
			return TRUE
		cut(i)
		var/side = i + (dx ? w : 1) // two wide
		if(side <= length(cell))
			if(comp[side] == 1)
				return TRUE
			cut(side)
	return FALSE

/// Rock or lava of ours made into the ground of its biome
/datum/lavaland_gen/proc/cut(i)
	var/c = cell[i]
	if(c != LGEN_ROCK && c != LGEN_LAVA && c != LGEN_CUTTABLE)
		return
	var/datum/lavaland_biome/B = biome_of[i]
	var/turf/T = T_at(i)
	T.ChangeTurf((c == LGEN_ROCK && B) ? B.floor_type : /turf/open/floor/plating/asteroid/basalt/lava_land_surface, null, CHANGETURF_IGNORE_AIR)
	cell[i] = B ? LGEN_OPEN : LGEN_FIXED_OPEN // ground outside our areas gets no plants or fauna

/datum/lavaland_gen/proc/lay_ground()
	var/opened = 0
	for(var/i in 1 to length(cell))
		if(cell[i] != LGEN_OPEN)
			continue
		var/datum/lavaland_biome/B = biome_of[i]
		var/turf/T = T_at(i)
		T.ChangeTurf(B?.floor_type || /turf/open/floor/plating/asteroid/basalt/lava_land_surface, null, CHANGETURF_IGNORE_AIR)
		opened++
		CHECK_TICK
	report += "[opened] tiles opened"

/// Rock left plain (no more rolling for ore or old cave tunnels), then veins of ore laid through it, a third of them
/// starting on a cave wall where a miner will see them
/datum/lavaland_gen/proc/lay_ore()
	var/list/rock_by_biome = list()
	var/list/wall_by_biome = list()
	for(var/i in 1 to length(cell))
		if(cell[i] != LGEN_ROCK || i <= w || i > length(cell) - w)
			continue
		var/turf/closed/mineral/random/R = T_at(i)
		if(istype(R))
			R.mineralChance = 0
		var/datum/lavaland_biome/B = biome_of[i]
		LAZYADD(rock_by_biome[B], i)
		if(cell[i - 1] == LGEN_OPEN || cell[i + 1] == LGEN_OPEN || cell[i - w] == LGEN_OPEN || cell[i + w] == LGEN_OPEN)
			LAZYADD(wall_by_biome[B], i)
	var/ore_tiles = 0
	for(var/datum/lavaland_biome/B in rock_by_biome)
		var/list/rock = rock_by_biome[B]
		var/list/wall = wall_by_biome[B]
		var/veins = round(length(rock) * B.veins_per_k / 1000)
		for(var/v in 1 to veins)
			var/at = (length(wall) && prob(35)) ? pick(wall) : pick(rock)
			var/ore = pickweight(B.ores)
			var/len = rand(B.vein_min, B.vein_max)
			for(var/n in 1 to len)
				if(cell[at] == LGEN_ROCK)
					var/turf/closed/mineral/M = T_at(at)
					if(!istype(M, /turf/closed/mineral/random) && !istype(M, /turf/closed/mineral/volcanic))
						break
					var/turf/closed/mineral/O = M.ChangeTurf(ore, null, CHANGETURF_IGNORE_AIR)
					if(istype(O))
						O.mineralAmt = rand(1, 5)
					cell[at] = LGEN_FIXED_SOLID
					ore_tiles++
				at += pick(1, -1, w, -w)
				if(at < 1 || at > length(cell) || (cell[at] != LGEN_ROCK && cell[at] != LGEN_FIXED_SOLID))
					break
			CHECK_TICK
	report += "[ore_tiles] ore tiles"

/// Lava pools in the magma fields, blobs grown out from a middle, kept off the base and off ruins
/datum/lavaland_gen/proc/lay_pools()
	var/pools = 0
	for(var/b in biomes)
		var/datum/lavaland_biome/B = biomes[b]
		if(!B.pools_per_k)
			continue
		var/list/open = list()
		for(var/i in 1 to length(cell))
			if(cell[i] == LGEN_OPEN && biome_of[i] == B)
				open += i
		var/count = round(length(open) * B.pools_per_k / 1000)
		for(var/n in 1 to count)
			var/turf/middle = T_at(pick(open))
			if(get_dist(middle, dock) < 40)
				continue
			var/radius = rand(2, 4)
			for(var/turf/T in circlerangeturfs(middle, radius))
				var/i = T.x + (T.y - 1) * w
				if(cell[i] != LGEN_OPEN || biome_of[i] != B)
					continue
				if(get_dist(T, middle) == radius && prob(50))
					continue
				T.ChangeTurf(/turf/open/lava/smooth/lava_land_surface, null, CHANGETURF_IGNORE_AIR)
				cell[i] = LGEN_LAVA
			pools++
	report += "[pools] lava pools"

/// Plants, fauna, tendrils and megafauna on the new ground
/datum/lavaland_gen/proc/lay_life()
	var/list/open = list()
	for(var/i in 1 to length(cell))
		if(cell[i] == LGEN_OPEN)
			open += i
	shuffle_inplace(open)
	var/static/list/flora = list(/obj/structure/flora/ash/leaf_shroom = 2, /obj/structure/flora/ash/cap_shroom = 2,
		/obj/structure/flora/ash/stem_shroom = 2, /obj/structure/flora/ash/cacti = 1, /obj/structure/flora/ash/tall_shroom = 2)
	var/plants = 0
	for(var/i in open)
		var/datum/lavaland_biome/B = biome_of[i]
		if(!prob(B.flora_chance))
			continue
		var/turf/T = T_at(i)
		var/kind = pickweight(flora)
		var/clash = FALSE
		for(var/obj/structure/flora/ash/F in range(4, T)) // patches of one kind, not a mix
			if(!istype(F, kind))
				clash = TRUE
				break
		if(!clash)
			new kind(T)
			plants++

	var/list/placed_mobs = list()
	var/list/placed_tendrils = list()
	var/list/placed_bosses = list()
	// megafauna: in the danger area, far from the base and each other, with room round them to fight
	var/list/bosses = list(/mob/living/simple_animal/hostile/megafauna/dragon = 4, /mob/living/simple_animal/hostile/megafauna/colossus = 2,
		/mob/living/simple_animal/hostile/megafauna/bubblegum = 3)
	var/boss_budget = rand(2, 3)
	for(var/i in open)
		if(length(placed_bosses) >= boss_budget)
			break
		var/turf/T = T_at(i)
		if(!istype(T.loc, /area/lavaland/surface/outdoors/unexplored/danger) || get_dist(T, dock) < 60)
			continue
		if(!far_from(T, placed_bosses, 45))
			continue
		var/room = 0
		for(var/turf/near in RANGE_TURFS(4, T))
			var/j = near.x + (near.y - 1) * w
			if(cell[j] == LGEN_OPEN)
				room++
		if(room < 45)
			continue
		var/boss = pickweight(bosses)
		if(ispath(boss, /mob/living/simple_animal/hostile/megafauna/bubblegum))
			bosses -= boss // only one
		new boss(T)
		placed_bosses += T
	// tendrils: kept apart (and out of each other's collapse) and off the base
	var/tendril_budget = rand(7, 11)
	for(var/i in open)
		if(length(placed_tendrils) >= tendril_budget)
			break
		var/turf/T = T_at(i)
		if(get_dist(T, dock) < 35 || !far_from(T, placed_tendrils, 22) || !far_from(T, placed_bosses, 12))
			continue
		var/datum/lavaland_biome/B = biome_of[i]
		new B.tendril(T)
		placed_tendrils += T
	// fauna: one in a stretch of 12 tiles, as tg's did
	var/fauna_budget = rand(60, 80)
	for(var/i in open)
		if(length(placed_mobs) >= fauna_budget)
			break
		var/turf/T = T_at(i)
		if(get_dist(T, dock) < 20 || !far_from(T, placed_mobs, 12) || !far_from(T, placed_bosses, 7))
			continue
		var/datum/lavaland_biome/B = biome_of[i]
		var/kind = pickweight(B.fauna)
		new kind(T)
		placed_mobs += T
	report += "[plants] plants, [length(placed_mobs)] fauna, [length(placed_tendrils)] tendrils, [length(placed_bosses)] megafauna"

/datum/lavaland_gen/proc/far_from(turf/T, list/others, distance)
	for(var/turf/O as anything in others)
		if(get_dist(T, O) < distance)
			return FALSE
	return TRUE

/// After the rivers: where a river is 1-4 tiles across with walkable ground on both sides, a basalt land bridge, at most
/// one in a stretch of 18 tiles
/proc/lavaland_gen_bridges(z)
	var/list/bridges = list()
	var/made = 0
	for(var/turf/open/lava/L in block(locate(2, 2, z), locate(world.maxx - 1, world.maxy - 1, z)))
		if(!istype(L.loc, /area/lavaland/surface/outdoors/unexplored) || (L.flags_1 & NO_LAVA_GEN_1))
			continue
		for(var/dir in list(EAST, NORTH))
			var/turf/before = get_step(L, turn(dir, 180))
			if(!lavaland_gen_walkable(before))
				continue
			var/list/span = list(L)
			var/turf/T = get_step(L, dir)
			while(T && istype(T, /turf/open/lava) && length(span) < 5)
				span += T
				T = get_step(T, dir)
			if(length(span) > 4 || !T || !lavaland_gen_walkable(T) || !istype(T.loc, /area/lavaland/surface/outdoors))
				continue
			var/ok = TRUE
			for(var/turf/B as anything in bridges)
				if(get_dist(B, L) < 18)
					ok = FALSE
					break
			if(!ok)
				continue
			for(var/turf/S as anything in span)
				S.ChangeTurf(/turf/open/floor/plating/asteroid/basalt/lava_land_surface, null, CHANGETURF_IGNORE_AIR)
			bridges += L
			made++
			break
	return made

/// Before the rivers (seed_startup_ruins()): returns the generator for lavaland_generate_finish(), or null for tg's own
/proc/lavaland_generate(z)
	if(world.params["lavaland-gen"] == "old")
		GLOB.lavaland_gen_report += "old generator (lavaland-gen=old)"
		return null
	var/datum/lavaland_gen/G = new(z)
	G.stage_one()
	return G

/// After the rivers
/proc/lavaland_generate_finish(datum/lavaland_gen/G)
	G.stage_two()
	G.report += "[lavaland_gen_bridges(G.z)] land bridges"
	GLOB.lavaland_gen_report += G.report
	log_world("Lavaland generator: [jointext(G.report, "; ")]")

#undef LGEN_ROCK
#undef LGEN_OPEN
#undef LGEN_FIXED_SOLID
#undef LGEN_FIXED_OPEN
#undef LGEN_LAVA
#undef LGEN_CUTTABLE
#undef LGEN_WASTES
#undef LGEN_ASH
#undef LGEN_MAGMA
#undef LGEN_DEEP
