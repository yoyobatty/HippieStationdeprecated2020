// The ground planner (2026-12-09, the user's "build it, I want to see bots getting some end game gear with it"): the way across a level
// with no station on it (Lavaland, a ruin's level), worked out over the whole level the way a miner reads it off the GPS and the rock face:
// round lava, chasms and walls, through rock where digging is the shorter way. The ordinary route search stops at 250 steps and won't dig,
// so a walk across Lavaland was made a tile at a time straight at the target (head_for_ruin, goals/exploring.dm), and every lava river or
// wall of indestructible rock it met ended it "no way on": none of 11 drake hunts ever got to its drake, 85 to 210 tiles off (mf1-mf3,
// 2026-11-29), and explorers kept to ruins within 110 tiles of the dock and ran out of them ("0 left in reach", 6 times in gait1209).
//
// A plan is an A* over the level's tiles, four ways, a walked tile costing 1 and a tile of rock the dig's cost on top. What each tile is gets
// kept a level at a time and looked at again once it's a few minutes old (a tunnel dug since, a lava pool cooled). The walk along it is
// head_for_ruin's (follow_plan()): the ordinary route along the open stretches, the pick or the accelerator at the rock, a new plan when the
// ground ahead isn't what it was.
//
// Entry points: ground_plan(start, dest, dig_cost, near), ground_kind_now(T), bot_brain.ground_dig_cost().

// GROUND_OPEN, GROUND_ROCK, GROUND_BLOCKED: code/__DEFINES/~hippie_defines/bots_ai.dm
/// A tile of rock against a tile walked, with a pick (the dig, then the step into it)
#define GROUND_DIG_COST_PICK 6
/// ...and with only the accelerator (a bolt, its recharge, then the step)
#define GROUND_DIG_COST_KA 9
/// The most tiles a plan opens before it calls it no way. Lavaland is 255 by 255; a plan right across it opens 10,000-20,000.
#define GROUND_PLAN_MAX_OPEN 45000
/// How far round a tendril what comes out of it is met, and what a step there costs on top of the step: a walk goes round it unless that's
/// a long way round. A hunter's walk to a boss went a tile from a watcher tendril, three watchers came out at once and it died where it
/// stood (Bot Shift mfdeath1 run2, Emery Haldane, 2026-12-09).
#define GROUND_TENDRIL_REACH 5
#define GROUND_TENDRIL_COST 4
/// How long what a tile was is trusted before it's looked at again
#define GROUND_STALE (3 MINUTES)

/// z (text) -> GROUND_* of each tile as last read, by ATLAS_INDEX()
GLOBAL_LIST_EMPTY(ground_kinds)
/// z (text) -> when each tile was read, by ATLAS_INDEX()
GLOBAL_LIST_EMPTY(ground_read_at)
/// Plans worked out this round, for the shift check and the log: how many, how many found a way, tiles opened, real ms
GLOBAL_LIST_INIT(ground_plan_stats, list("plans" = 0, "found" = 0, "opened" = 0, "ms" = 0))
/// The last plan's search, for the log line that follows it: how many tiles it looked at, how long it took, and why it stopped
GLOBAL_VAR_INIT(ground_plan_last, "")

/// What a tile is to somebody crossing it on foot with a pick: open ground, rock to dig, or no way (lava, a chasm, space, a wall no pick
/// breaks, a dense fixture). A door is open ground: it's opened on the way or the walk finds another.
/proc/ground_kind_now(turf/T)
	if(!T || isspaceturf(T) || bot_turf_is_deadly(T))
		return GROUND_BLOCKED
	if(ismineralturf(T))
		return istype(T, /turf/closed/mineral/gibtonite) ? GROUND_BLOCKED : GROUND_ROCK
	if(T.density)
		return GROUND_BLOCKED
	for(var/obj/O in T)
		if(O.density && O.anchored && !istype(O, /obj/machinery/door) && !istype(O, /obj/structure/plasticflaps))
			return GROUND_BLOCKED
	return GROUND_OPEN

/// What a tile of rock costs this bot against a tile walked: 0 when it has nothing to dig with
/datum/bot_brain/proc/ground_dig_cost()
	if(find_carried_tool(/obj/item/pickaxe))
		return GROUND_DIG_COST_PICK
	if(find_carried_tool(/obj/item/gun/energy/kinetic_accelerator))
		return GROUND_DIG_COST_KA
	return 0

/// How many tiles of a plan one walk by the ordinary route takes in at a time: short near a tendril the plan goes round, or the ordinary
/// route between the two ends cuts back in past it (gym: a plan round one at six tiles walked by at two).
/proc/ground_leg_cap(turf/here, turf/spot)
	for(var/atom/tendril as anything in GLOB.tendrils)
		if(!QDELETED(tendril) && tendril.z == here.z && get_dist(tendril, here) <= GROUND_TENDRIL_REACH + 10 && get_dist(tendril, spot) > GROUND_TENDRIL_REACH + 2)
			return 5
	return 20

/// The way from `start` to `dest` on their level: a list of turfs, `start` first, one step apart (four ways), ending at `dest` or, when
/// there's no way to it, at the nearest tile to it within `near` tiles that there is a way to. Rock is crossed when `dig_cost` (a tile of
/// rock against a tile walked) isn't 0. null when there's no way. Sleeps (CHECK_TICK): call it async.
/proc/ground_plan(turf/start, turf/dest, dig_cost = 0, near = 0, max_open = GROUND_PLAN_MAX_OPEN)
	if(!start || !dest || start.z != dest.z)
		return null
	var/started = REALTIMEOFDAY
	var/z = start.z
	var/maxx = world.maxx
	var/maxy = world.maxy
	var/size = maxx * maxy
	var/list/kinds = GLOB.ground_kinds["[z]"]
	var/list/read_at = GLOB.ground_read_at["[z]"]
	if(length(kinds) != size)
		kinds = new /list(size)
		read_at = new /list(size)
		GLOB.ground_kinds["[z]"] = kinds
		GLOB.ground_read_at["[z]"] = read_at
	var/stale_before = world.time - GROUND_STALE
	var/s = ATLAS_INDEX(start)
	var/d = ATLAS_INDEX(dest)
	var/dx = dest.x
	var/dy = dest.y
	var/list/g = new /list(size)
	var/list/came = new /list(size)
	// Round the tendrils on the way, unless it's one of them that's being walked to (a raid)
	var/list/danger
	for(var/atom/tendril as anything in GLOB.tendrils)
		if(QDELETED(tendril) || tendril.z != z || get_dist(tendril, dest) <= GROUND_TENDRIL_REACH + 2)
			continue
		if(!danger)
			danger = new /list(size)
		for(var/turf/U as anything in RANGE_TURFS(GROUND_TENDRIL_REACH, tendril))
			danger[ATLAS_INDEX(U)] = TRUE
	var/list/closed = new /list(size)
	// The open tiles, a binary heap on f (cost so far plus the distance left), the tile's index beside each
	var/list/heap_i = list(s)
	var/list/heap_f = list(abs(start.x - dx) + abs(start.y - dy))
	g[s] = 0
	var/opened = 0
	var/end = 0
	var/best = s
	var/best_h = abs(start.x - dx) + abs(start.y - dy)
	while(length(heap_i))
		var/cur = heap_i[1]
		var/n = length(heap_i)
		heap_i[1] = heap_i[n]
		heap_f[1] = heap_f[n]
		heap_i.len--
		heap_f.len--
		n--
		if(n > 1)
			var/pos = 1
			var/item_i = heap_i[1]
			var/item_f = heap_f[1]
			while(TRUE)
				var/child = pos * 2
				if(child > n)
					break
				if(child < n && heap_f[child + 1] < heap_f[child])
					child++
				if(heap_f[child] >= item_f)
					break
				heap_i[pos] = heap_i[child]
				heap_f[pos] = heap_f[child]
				pos = child
			heap_i[pos] = item_i
			heap_f[pos] = item_f
		if(closed[cur])
			continue
		closed[cur] = TRUE
		if(cur == d)
			end = d
			break
		if(++opened > max_open)
			break
		var/cx = ((cur - 1) % maxx) + 1
		var/cy = round((cur - 1) / maxx) + 1
		var/h = abs(cx - dx) + abs(cy - dy)
		if(h < best_h)
			best_h = h
			best = cur
		var/cg = g[cur]
		for(var/way in 1 to 4)
			var/nx = cx
			var/ny = cy
			switch(way)
				if(1)
					ny++
				if(2)
					ny--
				if(3)
					nx++
				if(4)
					nx--
			if(nx < 1 || ny < 1 || nx > maxx || ny > maxy)
				continue
			var/ni = (ny - 1) * maxx + nx
			if(closed[ni])
				continue
			var/k = kinds[ni]
			if(!k || read_at[ni] < stale_before)
				k = ground_kind_now(locate(nx, ny, z))
				kinds[ni] = k
				read_at[ni] = world.time
			var/step_cost
			if(k == GROUND_OPEN || ni == d) //the spot itself, whatever stands on it (a chest, a tendril, the drake)
				step_cost = 1
			else if(k == GROUND_ROCK && dig_cost)
				step_cost = dig_cost
			else
				continue
			if(danger && danger[ni])
				step_cost += GROUND_TENDRIL_COST
			var/ng = cg + step_cost
			if(!isnull(g[ni]) && g[ni] <= ng)
				continue
			g[ni] = ng
			came[ni] = cur
			var/f = ng + abs(nx - dx) + abs(ny - dy)
			heap_i += ni
			heap_f += f
			var/pos = length(heap_i)
			while(pos > 1)
				var/parent = round(pos / 2)
				if(heap_f[parent] <= f)
					break
				heap_i[pos] = heap_i[parent]
				heap_f[pos] = heap_f[parent]
				pos = parent
			heap_i[pos] = ni
			heap_f[pos] = f
		CHECK_TICK
	if(!end && near && best_h <= near)
		end = best
	GLOB.ground_plan_stats["plans"]++
	GLOB.ground_plan_stats["opened"] += opened
	var/took = (REALTIMEOFDAY - started) * 100
	GLOB.ground_plan_stats["ms"] += took
	GLOB.ground_plan_last = "[opened] tiles looked at in [took] ms[end ? "" : (opened > max_open ? ", gave up at the cap" : ", every way there shut off")]"
	if(!end)
		return null
	GLOB.ground_plan_stats["found"]++
	var/list/back = list()
	var/at = end
	while(at && at != s)
		back += at
		at = came[at]
	. = list(start)
	for(var/i in length(back) to 1 step -1)
		var/idx = back[i]
		. += locate(((idx - 1) % maxx) + 1, round((idx - 1) / maxx) + 1, z)

/// How many tiles of rock lie along a plan
/proc/ground_plan_rock(list/plan)
	. = 0
	for(var/turf/T as anything in plan)
		if(ismineralturf(T))
			.++
