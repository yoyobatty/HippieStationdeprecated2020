/*
A Star pathfinding algorithm
Returns a list of tiles forming a path from A to B, taking dense objects as well as walls, and the orientation of
windows along the route into account.
Use:
your_list = AStar(start location, end location, moving atom, distance proc, max nodes, maximum node depth, minimum distance to target, adjacent proc, atom id, turfs to exclude, check only simulated)

Optional extras to add on (in order):
Distance proc : the distance used in every A* calculation (length of path and heuristic)
MaxNodes: The maximum number of nodes the returned path can be (0 = infinite)
Maxnodedepth: The maximum number of nodes to search (default: 30, 0 = infinite)
Mintargetdist: Minimum distance to the target before path returns, could be used to get
near a target, but not right to it - for an AI mob with a gun, for example.
Adjacent proc : returns the turfs to consider around the actually processed node
Simulated only : whether to consider unsimulated turfs or not (used by some Adjacent proc)

Also added 'exclude' turf to avoid travelling over; defaults to null

Actual Adjacent procs :

	/turf/proc/reachableAdjacentTurfs : returns reachable turfs in cardinal directions (uses simulated_only)

	/turf/proc/reachableAdjacentAtmosTurfs : returns turfs in cardinal directions reachable via atmos

*/
#define PF_TIEBREAKER 0.005
//tiebreker weight.To help to choose between equal paths
//////////////////////
//datum/PathNode object
//////////////////////
#define MASK_ODD 85
#define MASK_EVEN 170


//A* nodes variables
/datum/PathNode
	var/turf/source //turf associated with the PathNode
	var/datum/PathNode/prevNode //link to the parent PathNode
	var/f		//A* Node weight (f = g + h)
	var/g		//A* movement cost variable
	var/h		//A* heuristic variable
	var/nt		//count the number of Nodes traversed
	var/bf		//bitflag for dir to expand.Some sufficiently advanced motherfuckery

/datum/PathNode/New(s,p,pg,ph,pnt,_bf)
	source = s
	prevNode = p
	g = pg
	h = ph
	f = g + h*(1+ PF_TIEBREAKER)
	nt = pnt
	bf = _bf

/datum/PathNode/proc/setp(p,pg,ph,pnt)
	prevNode = p
	g = pg
	h = ph
	f = g + h*(1+ PF_TIEBREAKER)
	nt = pnt

/datum/PathNode/proc/calc_f()
	f = g + h

//////////////////////
//A* procs
//////////////////////

//the weighting function, used in the A* algorithm
/proc/PathWeightCompare(datum/PathNode/a, datum/PathNode/b)
	return a.f - b.f

//reversed so that the Heap is a MinHeap rather than a MaxHeap
/proc/HeapPathWeightCompare(datum/PathNode/a, datum/PathNode/b)
	return b.f - a.f

// hippie start -- the open list as a plain list
// A binary heap on PathNode.f. These do exactly what /datum/Heap (heap.dm) did with
// HeapPathWeightCompare - the same comparisons and the same swaps, so the same node comes out at
// every step and every path is the same - without a proc call per comparison. A search that finds
// nothing opens most of the station, and the old heap was a third of all pathfinding time.

/// Moves heap[index] up to its place. /datum/Heap/proc/Swim()
/proc/astar_open_swim(list/heap, index)
	var/datum/PathNode/node = heap[index]
	var/node_f = node.f
	var/parent = round(index * 0.5)
	while(parent > 0)
		var/datum/PathNode/above = heap[parent]
		if(node_f >= above.f)
			break
		heap[index] = above
		index = parent
		parent = round(index * 0.5)
	heap[index] = node

/// Moves heap[index] down to its place. /datum/Heap/proc/Sink() and GetGreaterChild()
/proc/astar_open_sink(list/heap, index)
	var/count = length(heap)
	var/datum/PathNode/node = heap[index]
	var/node_f = node.f
	var/child = index * 2
	while(child <= count)
		var/datum/PathNode/below = heap[child]
		if(child < count)
			var/datum/PathNode/right = heap[child + 1]
			if(right.f < below.f)
				child++
				below = right
		if(below.f >= node_f)
			break
		heap[index] = below
		index = child
		child = index * 2
	heap[index] = node

/// Takes the node with the lowest f off the heap. /datum/Heap/proc/Pop()
/proc/astar_open_pop(list/heap)
	var/count = length(heap)
	. = heap[1]
	heap[1] = heap[count]
	heap.len = count - 1
	if(count > 1)
		astar_open_sink(heap, 1)

/// Searches run, searches that found no path, and the turfs each kind opened - the Bot Shift report
/// (hippiestation/code/modules/bots_ai/gym/bot_shift.dm) shows what pathfinding cost a shift.
/// "waited": searches that waited for a slot (astar_take_slot()), "wait_ds" the deciseconds they waited in all, "wait_ds_max" the longest wait.
GLOBAL_LIST_INIT(astar_tally, list("searches" = 0, "failed" = 0, "turfs" = 0, "failed_turfs" = 0, "waited" = 0, "wait_ds" = 0, "wait_ds_max" = 0))

/// Searches waiting for one of SSpathfinder.mobs's slots, first come first: their place in line -> world.time each last looked
GLOBAL_LIST_EMPTY(astar_waiting)
GLOBAL_VAR_INIT(astar_next_place, 0)

/// A slot for a search, in turn. A search with no slot free waited in stoplag(), which sleeps twice as long each time it wakes to a busy
/// server, and took whatever slot was free when it woke, as did every search just begun: under load a search could wait minutes while
/// later ones went past it. In a full Bot Gym two bots' 7-tile routes took 29 and 127 seconds to come back (2026-12-04). Now one that
/// finds others waiting gets in line behind them, they look every tick, and as many from the front of the line as there are slots free
/// take them: in a full gym's 4,400 searches, 53 over 5 seconds and the longest 127 s before, none over 5 seconds and the longest 3 s
/// after (tools/bot_gym/search_waits.py). A place whose search stopped looking (its proc gone) is let go after 5 seconds, so the line
/// never stalls behind it; one let go that's still looking goes to the back.
/proc/astar_take_slot(caller)
	var/datum/flowcache/slots = SSpathfinder.mobs
	var/list/line = GLOB.astar_waiting
	if(slots.lcount - slots.run > length(line)) //a slot for it and for everybody waiting
		return slots.getfree(caller)
	var/place = "[++GLOB.astar_next_place]"
	line[place] = world.time
	var/waited_from = world.time
	while(TRUE)
		sleep(world.tick_lag)
		line[place] = world.time
		while(line[1] != place && world.time - line[line[1]] > 5 SECONDS)
			line.Cut(1, 2)
		if(line.Find(place) <= slots.lcount - slots.run)
			. = slots.getfree(caller)
			if(.)
				line -= place
				break
	var/list/tally = GLOB.astar_tally
	var/waited = world.time - waited_from
	tally["waited"]++
	tally["wait_ds"] += waited
	tally["wait_ds_max"] = max(tally["wait_ds_max"], waited)

/// Lets a search's slot go when it ends, if it still has it. A search over 15 seconds has its slot let go for it (/datum/flowcache/toolong()),
/// and letting it go again when it ended counted the slots in use down once too many (more searches at once than there are slots, and
/// getfree() looping over a full list), or let go of another search's slot taken since. `held` is the slot's timer when the search took it.
/proc/astar_let_go(datum/flowcache/slots, l, held)
	if(held && slots.flow[l] == held)
		slots.found(l)
// hippie end

//wrapper that returns an empty list if A* failed to find a path
//explored: optional list, see AStar()
/proc/get_path_to(caller, end, dist, maxnodes, maxnodedepth = 30, mintargetdist, adjacent = /turf/proc/reachableTurftest, id=null, turf/exclude=null, simulated_only = TRUE, list/explored)
	var/l = astar_take_slot(caller) // hippie -- in turn (astar_take_slot())
	var/held = SSpathfinder.mobs.flow[l] // hippie -- the slot's timer, astar_let_go()
	var/list/path = AStar(caller, end, dist, maxnodes, maxnodedepth, mintargetdist, adjacent,id, exclude, simulated_only, explored)

	astar_let_go(SSpathfinder.mobs, l, held) // hippie -- was SSpathfinder.mobs.found(l)
	if(!path)
		path = list()
	return path

/proc/cir_get_path_to(caller, end, dist, maxnodes, maxnodedepth = 30, mintargetdist, adjacent = /turf/proc/reachableTurftest, id=null, turf/exclude=null, simulated_only = TRUE)
	var/l = SSpathfinder.circuits.getfree(caller)
	while(!l)
		stoplag(3)
		l = SSpathfinder.circuits.getfree(caller)
	var/held = SSpathfinder.circuits.flow[l] // hippie -- the slot's timer, astar_let_go()
	var/list/path = AStar(caller, end, dist, maxnodes, maxnodedepth, mintargetdist, adjacent,id, exclude, simulated_only)
	astar_let_go(SSpathfinder.circuits, l, held) // hippie -- was SSpathfinder.circuits.found(l)
	if(!path)
		path = list()
	return path

//explored: optional list. When a search that actually ran finds nothing, gets "reached" (every turf it
//discovered, as keys) and "depth_cut" (TRUE if maxnodedepth stopped it expanding anything). With no depth cut,
//"reached" is exactly everything reachable from the start under `adjacent` - so any other destination not in it
//can't be reached either (bot_path_to(), bot_pathing_permissive.dm, uses this to skip hopeless searches).
/proc/AStar(caller, _end, dist, maxnodes, maxnodedepth = 30, mintargetdist, adjacent = /turf/proc/reachableTurftest, id=null, turf/exclude=null, simulated_only = TRUE, list/explored)
	//sanitation
	var/turf/end = get_turf(_end)
	var/turf/start = get_turf(caller)
	if(!start || !end)
		stack_trace("Invalid A* start or destination")
		return FALSE
	if( start.z != end.z || start == end ) //no pathfinding between z levels
		return FALSE
	if(maxnodes)
		//if start turf is farther than maxnodes from end turf, no need to do anything
		if(call(start, dist)(end) > maxnodes)
			return FALSE
		maxnodedepth = maxnodes //no need to consider path longer than maxnodes
	// hippie -- the bots' own searches go to the path engine, which finds the same path (hippiestation/code/modules/bots_ai/bot_path_engine.dm)
	if(path_engine_takes(dist, adjacent, explored))
		var/native = path_engine_astar(caller, start, end, dist, maxnodedepth, mintargetdist, adjacent, id, exclude, simulated_only, explored)
		if(native != PATH_ENGINE_FALLBACK)
			return native
	var/list/open = list() //the open list - hippie -- a heap kept in a plain list, see astar_open_swim() above
	var/list/openc = new() //open list for node check
	var/list/path = null //the returned path, if any
	// hippie -- the usual cost: a step to a neighbour is 1 and the estimate is the Manhattan distance, worked out here instead of two
	// call()s per neighbour (Distance_cardinal() does just this)
	var/cardinal_cost = (dist == /turf/proc/Distance_cardinal)
	// and the bots' weighted one (bot_weighted_distance(), bot_pathing_permissive.dm): a step is 1 and the tile's penalty, the estimate
	// is the Manhattan distance and the end tile's penalty, which never changes. After a blast the bots' fallback searches called it
	// over five million times in three minutes.
	var/weighted_cost = (dist == /turf/proc/bot_weighted_distance)
	var/end_penalty = weighted_cost ? bot_turf_penalty(end) : 0
	//initialization
	var/datum/PathNode/cur = new /datum/PathNode(start,null,0,call(start,dist)(end),0,15,1)//current processed turf
	open += cur
	openc[start] = cur
	var/depth_cut = FALSE //did maxnodedepth stop us expanding anything? (see explored above)
	//then run the main loop
	while(length(open) && !path)
		cur = astar_open_pop(open) //get the lower f turf in the open list
		//get the lower f node on the open list
		//if we only want to get near the target, check if we're close enough
		var/closeenough
		if(mintargetdist)
			closeenough = call(cur.source,dist)(end) <= mintargetdist


		//found the target turf (or close enough), let's create the path to it
		if(cur.source == end || closeenough)
			path = new()
			path.Add(cur.source)
			while(cur.prevNode)
				cur = cur.prevNode
				path.Add(cur.source)
			break
		//get adjacents turfs using the adjacent proc, checking for access with id
		if((!maxnodedepth)||(cur.nt <= maxnodedepth))//if too many steps, don't process that path
			for(var/i = 0 to 3)
				var/f= 1<<i //get cardinal directions.1,2,4,8
				if(cur.bf & f)
					var/turf/T = get_step(cur.source,f)
					if(T && T != exclude) // hippie -- no neighbour past the map's edge: it never passed the adjacent proc anyway
						var/datum/PathNode/CN = openc[T]  //current checking turf
						var/r=((f & MASK_ODD)<<1)|((f & MASK_EVEN)>>1) //getting reverse direction throught swapping even and odd bits.((f & 01010101)<<1)|((f & 10101010)>>1)
						var/newg = cur.g + (cardinal_cost ? 1 : (weighted_cost ? 1 + bot_turf_penalty(T) : call(cur.source,dist)(T)))
						if(CN)
						//is already in open list, check if it's a better way from the current turf
							CN.bf &= 15^r //we have no closed, so just cut off exceed dir.00001111 ^ reverse_dir.We don't need to expand to checked turf.
							if((newg < CN.g) )
								if(call(cur.source,adjacent)(caller, T, id, simulated_only))
									CN.setp(cur,newg,CN.h,cur.nt+1)
									//reorder the changed element in the list - hippie -- as /datum/Heap/proc/ReSort() did, sinking from where it was
									var/resort_index = open.Find(CN)
									astar_open_swim(open, resort_index)
									astar_open_sink(open, resort_index)
						else
						//is not already in open list, so add it
							if(call(cur.source,adjacent)(caller, T, id, simulated_only))
								CN = new(T,cur,newg,(cardinal_cost || weighted_cost) ? abs(T.x - end.x) + abs(T.y - end.y) + end_penalty : call(T,dist)(end),cur.nt+1,15^r)
								open += CN
								astar_open_swim(open, length(open))
								openc[T] = CN
		else
			depth_cut = TRUE
		cur.bf = 0
		CHECK_TICK
	// hippie -- see GLOB.astar_tally
	var/list/tally = GLOB.astar_tally
	tally["searches"]++
	tally["turfs"] += length(openc)
	if(!path)
		tally["failed"]++
		tally["failed_turfs"] += length(openc)
	//reverse the path to get it from start to finish
	if(path)
		for(var/i = 1 to round(0.5*path.len))
			path.Swap(i,path.len-i+1)
	else if(explored)
		explored["reached"] = openc
		explored["depth_cut"] = depth_cut
	openc = null
	//cleaning after us
	return path

//Returns adjacent turfs in cardinal directions that are reachable
//simulated_only controls whether only simulated turfs are considered or not

/turf/proc/reachableAdjacentTurfs(caller, ID, simulated_only)
	var/list/L = new()
	var/turf/T
	var/static/space_type_cache = typecacheof(/turf/open/space)

	for(var/k in 1 to GLOB.cardinals.len)
		T = get_step(src,GLOB.cardinals[k])
		if(!T || (simulated_only && space_type_cache[T.type]))
			continue
		if(!T.density && !LinkBlockedWithAccess(T,caller, ID))
			L.Add(T)
	return L

/turf/proc/reachableTurftest(caller, var/turf/T, ID, simulated_only)
	if(T && !T.density && !(simulated_only && SSpathfinder.space_type_cache[T.type]) && !LinkBlockedWithAccess(T,caller, ID))
		return TRUE

//Returns adjacent turfs in cardinal directions that are reachable via atmos
/turf/proc/reachableAdjacentAtmosTurfs()
	return atmos_adjacent_turfs

/turf/proc/LinkBlockedWithAccess(turf/T, caller, ID)
	var/adir = get_dir(src, T)
	var/rdir = ((adir & MASK_ODD)<<1)|((adir & MASK_EVEN)>>1)
	// hippie start -- locate() first (native, ~20 ns a thing): a typed loop steps the VM for every thing on the tile (~85 ns)
	// even when, as on most tiles, there's no window
	if(locate(/obj/structure/window) in src)
		for(var/obj/structure/window/W in src)
			if(!W.CanAStarPass(ID, adir))
				return TRUE
	if(locate(/obj/machinery/door/window) in src)
		for(var/obj/machinery/door/window/W in src)
			if(!W.CanAStarPass(ID, adir))
				return TRUE
	// hippie end
	for(var/obj/O in T)
		if((O.density || O.astar_always_asks) && !O.CanAStarPass(ID, rdir, caller)) // hippie -- a turf is mostly cables and pipes
			return TRUE

	return FALSE
