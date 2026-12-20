// Another way to get it done, when the obvious one fails.
//
// A bot's goal has its strategies, and when they ran out it gave up. Silver for Science sat on the supply shuttle because the one covering
// Cargo had a card that opened none of Cargo's doors, with the HoP at their desk the whole time (Bot Shift n1214d run5, Quinn Larsen).
// Here the bot looks at what went wrong and picks another way to the same result.
//
// It's asked at two moments only, both after something has failed:
//  1. no way there: try_next_strategy() (bot_goals.dm) is out of strategies and the last walk found no route. find_another_way() works out
//     which doors are in the way, then asks to be let in, or gets a card from the HoP when it's covering that job.
//  2. nothing to fetch: suspend_goal_for() (bot_items.dm) was asked for an item and there's none to be had. another_way_to_item() looks for
//     a stand-in, makes one from metal, prints one, borrows one off somebody close by, or asks to be let in to where one is.
// Each way is a /datum/bot_way: what it'd cost in seconds (null when it can't be done), and how it's started. The cheapest goes first and
// each is tried once a goal.
//
// With nothing left the job is put aside (put_aside()), and the unfinished duty goes back to it once the thing that stopped it has changed:
// its card opens the doors now, or it has the item on it.
//
// Every line it logs starts with "another way:", for tools/bot_gym/another_way.py.

/// More shut doors than this on the way and nobody's asked to open them all
#define BOT_WAY_DOORS 3
/// How long a bot leaves it before asking to be let in somewhere again
#define BOT_WAY_LET_IN_REST (3 MINUTES)
/// How long a bot leaves it before looking for another way to the same kind of item
#define BOT_WAY_ITEM_REST (3 MINUTES)
/// About how long somebody takes to come and open a door, in seconds
#define BOT_WAY_DOOR_COST 45
/// The HoP's desk and back, in seconds, on top of the walk
#define BOT_WAY_HOP_COST 60
#define BOT_UNFINISHED_MAX 3
#define BOT_UNFINISHED_KEPT (15 MINUTES)
/// How many times one job is gone back to
#define BOT_UNFINISHED_GOES 2
#define BOT_UNFINISHED_SUIT (2 MINUTES)
/// How near somebody has to be to ask them for a lend
#define BOT_BORROW_RANGE 6

/// Tools that can be knocked together from metal sheets and nothing else: the recipe for each
GLOBAL_LIST_INIT(bot_ghetto_tools, list(
	/obj/item/crowbar = /datum/crafting_recipe/crowbar_ghetto,
	/obj/item/wrench = /datum/crafting_recipe/wrench_ghetto,
	/obj/item/screwdriver = /datum/crafting_recipe/screwdriver_ghetto,
	/obj/item/wirecutters = /datum/crafting_recipe/wirecutters_ghetto,
))

/// What surgery takes in place of the proper tool, at better than four tries in ten (surgery_step implements). The hemostat has none: tending
/// wounds with a screwdriver fails two times in three, and every slip hurts the patient.
GLOBAL_LIST_INIT(bot_surgery_stand_ins, list(
	/obj/item/scalpel = /obj/item/kitchen/knife,
	/obj/item/retractor = /obj/item/screwdriver,
))

/datum/bot_goal
	/// What it says it needs to do in there when it asks to be let in. Null for an errand nobody would ask for.
	var/let_in_for
	/// Who it says it is at the door
	var/let_in_as
	/// The room past the door it's asking at, when that isn't the room the errand's in
	var/area/ask_door_room
	/// What stopped it, once something has
	var/datum/bot_setback/setback
	/// Until when its room was let be for having no way in (no_way_into, bot_movement.dm), while it's asking to be let in there. Null once it's in.
	var/room_was_let_be
	/// In the middle of working out another way
	var/looking_for_a_way = FALSE
	/// How many times it's been put aside and gone back to
	var/gone_back_to = 0

/datum/bot_goal/mop_mess
	let_in_for = "mop up a mess"

/datum/bot_goal/unload_crate
	let_in_for = "get a crate off the supply shuttle"

/datum/bot_goal/unload_crate/return_crate
	let_in_for = null

/datum/bot_goal/clean_contamination
	let_in_for = "sort the air out"

/datum/bot_goal/apc_cell
	let_in_for = "change the APC's cell"

/// It asks at the room's own door first (set_door_plan()). MetaStation's Surgery has another locked door past that one.
/datum/bot_goal/repair_apc
	let_in_for = "put the APC right"

/datum/bot_goal/acquire_item_type
	/// The job can make do with a stand-in for it (GLOB.bot_surgery_stand_ins)
	var/takes_stand_in = FALSE
	/// It's going to ask to be let in, so places it has just found no way to count as well (can_stand_at())
	var/past_doors = FALSE

/datum/bot_brain
	var/next_let_in_ask = 0
	/// Item type -> until when it doesn't look for another way to one
	var/list/item_way_rests
	/// What it's fetched to use in place of a surgery tool, as weakrefs
	var/list/stand_ins_fetched
	/// Jobs it couldn't finish and means to go back to (/datum/bot_unfinished), the oldest first
	var/list/unfinished

/// What went wrong with a goal, and what's been tried about it
/datum/bot_setback
	/// The goal it's about
	var/datum/bot_goal/goal
	/// The item there was none of. Null when it's the way there that's the trouble.
	var/item_type
	/// Whether a stand-in would do for it
	var/stand_in_ok = FALSE
	/// The shut doors in the way, nearest first: list(door, the tile this side, the tile past it, the room to ask for) for each
	var/list/doors
	/// It's off to put that right itself and needn't tell anybody
	var/seeing_to_it = FALSE
	/// Ways tried already
	var/list/tried = list()
	/// The fetch let_in_to_it worked out while it was costing it
	var/datum/bot_goal/acquire_item_type/let_in/fetch
	var/began

/datum/bot_setback/New(datum/bot_goal/G)
	goal = G
	began = world.time

// ---------------------------------------------------------------------------------------------
// The ways
// ---------------------------------------------------------------------------------------------

/datum/bot_way
	var/name
	/// For an item it can't get, rather than a place it can't get to
	var/for_item = FALSE

/// About how long it'd take, in seconds. Null when it's no good here.
/datum/bot_way/proc/cost(datum/bot_brain/bot, datum/bot_setback/S)
	return null

/// Gets it going. FALSE if it came to nothing, and the next one's tried.
/datum/bot_way/proc/start(datum/bot_brain/bot, datum/bot_setback/S)
	return FALSE

/proc/bot_ways(for_item)
	var/static/list/ways
	if(!ways)
		ways = list(list(), list())
		for(var/path in subtypesof(/datum/bot_way))
			var/datum/bot_way/W = new path
			ways[W.for_item ? 2 : 1] += W
	return ways[for_item ? 2 : 1]

/// Tries the ways there are, the quickest first, till one's started. Each is only tried once for the same setback.
/datum/bot_brain/proc/try_ways(datum/bot_setback/S)
	var/list/costs = list()
	for(var/datum/bot_way/W as anything in bot_ways(!!S.item_type))
		if(W in S.tried)
			continue
		var/seconds = W.cost(src, S)
		if(!isnull(seconds))
			costs[W] = seconds
	if(QDELETED(owner) || (S.item_type ? (current_goal || suspended_goal != S.goal) : current_goal != S.goal))
		return TRUE //something else came up while it was thinking
	var/list/reckoned = list()
	for(var/datum/bot_way/W as anything in costs)
		reckoned += "[W.name] [round(costs[W])]s"
	bot_log(src, "another way: [S.item_type ? "no [S.item_type]" : "no way to [S.goal.target]"] for [S.goal.type], could [length(reckoned) ? jointext(reckoned, ", ") : "do nothing about it"]")
	while(length(costs))
		var/datum/bot_way/best
		for(var/datum/bot_way/W as anything in costs)
			if(!best || costs[W] < costs[best])
				best = W
		costs -= best
		S.tried += best
		if(best.start(src, S))
			bot_log(src, "another way: going to [best.name], [round((world.time - S.began) / 10, 0.1)]s after it went wrong")
			bot_tally("another way: [best.name]")
			return TRUE
	return FALSE

// ---------------------------------------------------------------------------------------------
// No way there
// ---------------------------------------------------------------------------------------------

/// The goal's out of strategies. TRUE if it's carrying on another way, or has left it for now to go and get a card.
/datum/bot_brain/proc/find_another_way()
	var/datum/bot_goal/G = current_goal
	if(!G?.let_in_for || suspended_goal || QDELETED(owner) || gone_loud() || !G.still_wanted(src) || !no_way_to(G.target))
		return FALSE
	// Fire goes out, so there's no need to be let in anywhere. The errand's own rest sees to that one.
	if(bot_fire_about(owner) || bot_fire_about(G.target))
		return FALSE
	if(!G.looking_for_a_way)
		G.looking_for_a_way = TRUE
		INVOKE_ASYNC(src, TYPE_PROC_REF(/datum/bot_brain, look_for_another_way), G) //the route search can wait its turn
	return TRUE

/// The looking itself. Gives the goal up when there's nothing for it.
/datum/bot_brain/proc/look_for_another_way(datum/bot_goal/G)
	var/datum/bot_setback/S = G.setback
	if(!S || S.item_type)
		S = new(G)
		G.setback = S
	S.doors = shut_doors_to(G.target)
	G.looking_for_a_way = FALSE
	if(QDELETED(src) || QDELETED(owner) || current_goal != G)
		S.goal = null //it ended meanwhile
		return
	if(!length(S.doors) || !try_ways(S))
		if(current_goal == G)
			give_up_goal()

/// Whether there's still any point to it
/datum/bot_goal/proc/still_wanted(datum/bot_brain/bot)
	return !QDELETED(target) && !bot.taken_by_another(target)

/datum/bot_goal/repair_apc/still_wanted(datum/bot_brain/bot)
	return ..() && bot_apc_trouble(target)

/datum/bot_goal/unload_crate/still_wanted(datum/bot_brain/bot)
	return ..() && !bot_crate_in_bay(target)

/// The shut doors between this bot and A that its card doesn't open, by the way somebody with every access would walk: see
/// bot_setback/doors. Null with no way there at all, through somewhere nobody's let in to, or past a windoor (nobody waits at those).
/datum/bot_brain/proc/shut_doors_to(atom/A)
	var/static/obj/item/card/id/opens_everything
	if(!opens_everything)
		opens_everything = new
		opens_everything.access = get_all_accesses()
	var/turf/T = get_turf(A)
	if(!T || T.z != owner.z)
		return null
	var/area/room = T.loc
	if(istype(room, /area/ai_monitored) || istype(room, /area/security/nuke_storage))
		return null
	bot_tally("another way: searches for the doors in the way")
	var/list/path
	var/was = pathing_no_tailgating
	begin_reach_scope()
	pathing_no_tailgating = TRUE
	var/atom/movable/reach = (ismovable(A) && isturf(A.loc)) ? A : null
	for(var/turf/D in (list(T) + adjacent_turf_candidates(T, reach)))
		path = bot_path_to(D, /turf/proc/Distance_cardinal, /turf/proc/bot_reachable_strict, opens_everything, !can_path_through_space())
		if(length(path))
			break
	pathing_no_tailgating = was
	end_reach_scope()
	if(!length(path))
		return null
	. = list()
	var/obj/item/card/id/mine = route_card()
	for(var/i in 1 to length(path))
		var/turf/at = path[i]
		for(var/obj/machinery/door/D in at)
			if(istype(D, /obj/machinery/door/firedoor) || istype(D, /obj/machinery/door/poddoor) || D.check_access(mine))
				continue
			var/turf/before = i > 1 ? path[i - 1] : get_turf(owner)
			var/turf/past = i < length(path) ? path[i + 1] : null
			if(get_dir(D, before) & D.unres_sides)
				continue
			if(!istype(D, /obj/machinery/door/airlock) || !past || before == at)
				return null
			if(get_area(past) != room && bot_ai_restricted_area(get_area(past)))
				return null
			// The first other room past it, to ask for by name. A door can have the same area on both its sides.
			var/area/into = room
			for(var/j in i + 1 to length(path))
				if(get_area(path[j]) != get_area(before))
					into = get_area(path[j])
					break
			. += list(list(D, before, past, into))

/// What it needs let in for, with the room it's after when that's further on than the one it's asking for
/datum/bot_goal/proc/let_in_reason()
	var/area/room = get_area(target)
	if(!room || room == ask_door_room)
		return let_in_for
	return "get to [room.name] and [let_in_for]"

/// The steps that get it through those doors: up to each, asking for it, and in.
/datum/bot_goal/proc/steps_through(list/doors)
	. = list()
	for(var/list/way as anything in doors)
		var/datum/bot_step/move_to/up_to = new
		up_to.step_target = way[2]
		var/datum/bot_step/move_to/inside = new
		inside.step_target = way[3]
		. += list(new /datum/bot_step/next_door(way), up_to, new /datum/bot_step/paced/ask_ai_for_door(), inside)
	. += new /datum/bot_step/been_let_in()

// It can ask again straight away, for the way back. A door shut behind an engineer who'd been let in to a locker for a crowbar. With three
// minutes to go before its next asking it gave the APC up, crowbar in hand.
/datum/bot_step/been_let_in/execute(datum/bot_brain/bot)
	bot.current_goal.room_was_let_be = null
	bot.next_let_in_ask = 0
	bot.can_call_again()
	return GOAL_STEP_SUCCESS

/// Takes the rest off the room it's going to ask its way into
/datum/bot_goal/proc/lift_no_way_in(datum/bot_brain/bot)
	var/key = bot.no_way_key(target)
	if(!key)
		return
	room_was_let_be = LAZYACCESS(bot.no_way_into, key) || world.time
	LAZYREMOVE(bot.no_way_into, key)

/// Given up without getting in, so the rest goes back on. Without it an engineer nobody let in to the first APC of a round went on to the
/// next one behind the same door.
/datum/bot_goal/proc/still_no_way_in(datum/bot_brain/bot)
	var/key = room_was_let_be && bot.no_way_key(target)
	if(!key)
		return
	LAZYSET(bot.no_way_into, key, room_was_let_be)
	room_was_let_be = null
	bot.note_no_way_in(target)

/// This is the door it's asking at now
/datum/bot_step/next_door
	var/list/way

/datum/bot_step/next_door/New(list/way)
	. = ..()
	src.way = way

/datum/bot_step/next_door/execute(datum/bot_brain/bot)
	var/datum/bot_goal/G = bot.current_goal
	var/obj/machinery/door/airlock/D = way[1]
	if(!G || QDELETED(D))
		return GOAL_STEP_FAIL
	// Through one with the next ahead of it: whoever opened that one is still about, so it can ask again as soon as it's there. With three
	// seconds still to go on it, four engineers in turn got to a second door just inside the first, asked nobody and gave up (imp1 run2).
	if(G.ask_door_ref)
		bot.can_call_again()
	G.ask_door_ref = WEAKREF(D)
	G.ask_door_step = way[2]
	G.ask_door_room = way[4]
	G.let_in_on_errand = TRUE //bot_doors.dm
	return GOAL_STEP_SUCCESS

/// Somebody came and opened the door it called about, so that call's done with
/datum/bot_brain/proc/can_call_again()
	next_let_out_call = min(next_let_out_call, world.time)
	for(var/datum/bot_request/R as anything in GLOB.bot_requests.Copy())
		if(R.caller_ref?.resolve() == owner && istype(R.kind, /datum/bot_request_kind/let_out))
			GLOB.bot_requests -= R

/// Whether it's worth standing at a door and asking now. Too soon after the last call, nobody would hear another.
/datum/bot_brain/proc/can_ask_at_door()
	return world.time >= next_let_in_ask && (world.time >= next_let_out_call || bot_ai_can_open_doors())

/datum/bot_way/let_in
	name = "ask to be let in"

/datum/bot_way/let_in/cost(datum/bot_brain/bot, datum/bot_setback/S)
	if(!bot.can_ask_at_door() || length(S.doors) > BOT_WAY_DOORS)
		return null
	if(!S.goal.gets_back_out(bot, S.doors))
		return null
	return length(S.doors) * BOT_WAY_DOOR_COST + get_dist(bot.owner, S.doors[1][2]) * 0.3

/datum/bot_way/let_in/start(datum/bot_brain/bot, datum/bot_setback/S)
	var/datum/bot_goal/G = S.goal
	G.ask_door_step = null //the one door it had planned on (set_door_plan()). S.doors has all that's left.
	var/list/again = G.get_strategies(bot)
	var/datum/bot_strategy/first = length(again) ? again[1] : null
	if(!first?.steps)
		return FALSE
	bot.last_no_path_ref = null
	bot.next_let_in_ask = world.time + BOT_WAY_LET_IN_REST
	G.let_in_as = bot.work_role()
	first.steps = G.steps_through(S.doors) + first.steps
	G.strategies = again
	G.lift_no_way_in(bot)
	bot.try_next_strategy()
	return TRUE

/// Whether being let in would do, for a job that has to bring something back out: not when one of the doors stands between the two ends of it
/datum/bot_goal/proc/gets_back_out(datum/bot_brain/bot, list/doors)
	return TRUE

/datum/bot_goal/unload_crate/gets_back_out(datum/bot_brain/bot, list/doors)
	return length(bot.shut_doors_to(drop_spot)) == length(doors)

/// When it's covering a job with a card that hasn't got that job's access. The HoP can see to that for the rest of the shift.
/datum/bot_way/card_from_hop
	name = "get a card for the job from the HoP"

/datum/bot_way/card_from_hop/cost(datum/bot_brain/bot, datum/bot_setback/S)
	var/job = bot.standing_in_for
	var/datum/job/J = job && SSjob.GetJob(job)
	if(!J || !bot.route_card() || !bot_find_hop(bot.owner))
		return null
	for(var/list/way as anything in S.doors)
		var/obj/machinery/door/D = way[1]
		if(!D.check_access_list(J.access))
			return null
	var/turf/desk = bot.gym_run ? get_turf(bot.owner) : bot.department_doorstep(null, /area/crew_quarters/heads/hop)
	return desk ? (BOT_WAY_HOP_COST + get_dist(bot.owner, desk) * 0.6) / 2 : null //the next crate will want it too

/datum/bot_way/card_from_hop/start(datum/bot_brain/bot, datum/bot_setback/S)
	var/job = bot.standing_in_for
	S.seeing_to_it = TRUE
	bot.give_up_goal() //put aside, and gone back to with the new card
	bot.continue_goal_chain(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, ask_for_job_card), job))
	return TRUE

/datum/bot_brain/proc/ask_for_job_card(job)
	return assign_goal(new /datum/bot_goal/job_transfer(job))

// ---------------------------------------------------------------------------------------------
// Nothing to fetch
// ---------------------------------------------------------------------------------------------

/// A goal sent for an item and there's none to be had. `parked` is the goal that wants it. TRUE if it's off after one some other way.
/datum/bot_brain/proc/another_way_to_item(datum/bot_goal/fetch, datum/bot_goal/parked)
	var/item_type
	var/datum/bot_goal/acquire_tool/tool_fetch = fetch
	var/datum/bot_goal/acquire_item_type/item_fetch = fetch
	if(istype(tool_fetch))
		item_type = tool_fetch.needed_tool_type
	else if(istype(item_fetch) && !item_fetch.min_amount && !item_fetch.empty_only)
		item_type = item_fetch.item_type
	if(!item_type || !parked || QDELETED(owner) || gone_loud() || get_urgency() >= BOT_URGENCY_EMERGENCY)
		return FALSE
	if(world.time < LAZYACCESS(item_way_rests, item_type) || !parked.worth_another_way(src, item_type))
		return FALSE
	LAZYSET(item_way_rests, item_type, world.time + BOT_WAY_ITEM_REST)
	var/datum/bot_setback/S = new(parked)
	S.item_type = item_type
	S.stand_in_ok = istype(item_fetch) && item_fetch.takes_stand_in
	parked.setback = S
	return try_ways(S)

/// Whether the job's worth going to any trouble over for this item
/datum/bot_goal/proc/worth_another_way(datum/bot_brain/bot, item_type)
	return TRUE

/// A door takes both tools. Three raiders in eight shifts made or printed a screwdriver and then found there was no multitool to be had (imp3).
/datum/bot_goal/tide/raid/worth_another_way(datum/bot_brain/bot, item_type)
	return item_type == /obj/item/multitool || bot.find_carried_tool(/obj/item/multitool)

/// The nearest `item_type` it knows of and can walk to: the same look as any fetch (goals/acquire_item_type.dm), a few places at most
/datum/bot_brain/proc/nearest_known(item_type, min_amount = 0)
	var/datum/bot_goal/acquire_item_type/look = new
	look.item_type = item_type
	look.lawful = TRUE
	look.lawful_tries = 3
	look.min_amount = min_amount
	bot_tally("another way: looks for an item")
	return look.nearest_lawful_source(src, TRUE)

/// Something on it that'd do in place of this tool
/datum/bot_brain/proc/carried_stand_in(tool_type)
	var/other = GLOB.bot_surgery_stand_ins[tool_type]
	return other && find_carried_tool(other)

/datum/bot_way/stand_in
	name = "use something else for it"
	for_item = TRUE

/datum/bot_way/stand_in/cost(datum/bot_brain/bot, datum/bot_setback/S)
	var/other = S.stand_in_ok && GLOB.bot_surgery_stand_ins[S.item_type]
	var/atom/where = other && bot.nearest_known(other)
	return where ? get_dist(bot.owner, where) * 0.6 + 5 : null

/datum/bot_way/stand_in/start(datum/bot_brain/bot, datum/bot_setback/S)
	var/datum/bot_goal/acquire_item_type/stand_in/get = new
	get.item_type = GLOB.bot_surgery_stand_ins[S.item_type]
	get.lawful = TRUE
	var/obj/item/proper = S.item_type
	get.doing = "getting something to use for \a [initial(proper.name)]"
	return bot.assign_goal(get)

/datum/bot_goal/acquire_item_type/stand_in/on_success(datum/bot_brain/bot)
	..()
	var/obj/item/I = bot.find_carried_tool(item_type)
	if(I)
		LAZYADD(bot.stand_ins_fetched, WEAKREF(I))

/// What it took to use in place of a surgery tool. It's done with now and goes on the tray with the rest.
/datum/bot_brain/proc/stand_ins_to_put_back()
	. = list()
	for(var/datum/weakref/ref as anything in stand_ins_fetched)
		var/obj/item/I = ref.resolve()
		if(I && (I in owner.GetAllContents()))
			. += I
	stand_ins_fetched = null

/datum/bot_way/make_one
	name = "make one out of metal"
	for_item = TRUE

/datum/bot_way/make_one/cost(datum/bot_brain/bot, datum/bot_setback/S)
	var/recipe_type = GLOB.bot_ghetto_tools[S.item_type]
	var/datum/crafting_recipe/R = recipe_type && bot_crafting_recipe(recipe_type)
	if(!R || !bot.owner.GetComponent(/datum/component/personal_crafting))
		return null
	. = R.time / 10 + 5
	if(!bot.can_craft_now(recipe_type))
		var/atom/metal = bot.nearest_known(/obj/item/stack/sheet/metal, bot_ghetto_tool_sheets(R))
		if(!metal || istype(metal, /obj/machinery/vending))
			return null
		. += get_dist(bot.owner, metal) * 0.6
	return . * (1.5 - bot.competence * 0.5) //somebody handy thinks of it sooner

/// Sheets of metal it takes in all, with the rods made from them: two a sheet
/proc/bot_ghetto_tool_sheets(datum/crafting_recipe/R)
	return (R.reqs[/obj/item/stack/sheet/metal] || 0) + CEILING((R.reqs[/obj/item/stack/rods] || 0) / 2, 1)

/datum/bot_way/make_one/start(datum/bot_brain/bot, datum/bot_setback/S)
	return bot.assign_goal(new /datum/bot_goal/craft/ghetto_tool(GLOB.bot_ghetto_tools[S.item_type]))

/// The metal fetched first when it hasn't any on it. A craft sends for its parts by parking itself, and here there's a goal parked already.
/datum/bot_goal/craft/ghetto_tool
	no_fetching = TRUE

/datum/bot_goal/craft/ghetto_tool/New(recipe_type)
	return ..(recipe_type, FALSE, TRUE)

/datum/bot_goal/craft/ghetto_tool/resolve_target(datum/bot_brain/bot)
	..()
	if(target && !bot.can_craft_now(recipe_type))
		target = bot.nearest_known(/obj/item/stack/sheet/metal, bot_ghetto_tool_sheets(bot_crafting_recipe(recipe_type)))

/datum/bot_goal/craft/ghetto_tool/get_strategies(datum/bot_brain/bot)
	. = ..()
	if(target == bot.owner)
		return
	var/datum/bot_strategy/S = .[1]
	var/list/get_metal = list(new /datum/bot_step/move_to())
	if(istype(target, /obj/structure/closet))
		get_metal += list(new /datum/bot_step/interact(), new /datum/bot_step/pickup_from_target(/obj/item/stack/sheet/metal))
	else
		get_metal += new /datum/bot_step/pickup_item()
	S.steps = get_metal + S.steps

/// Whatever it put down to have its hands free comes with it
/datum/bot_goal/craft/ghetto_tool/on_success(datum/bot_brain/bot)
	..()
	bot.pick_up_set_down_here()

/datum/bot_way/print_one
	name = "print one at an autolathe"
	for_item = TRUE

/datum/bot_way/print_one/cost(datum/bot_brain/bot, datum/bot_setback/S)
	var/datum/design/D = bot_autolathe_design_for(S.item_type)
	var/obj/machinery/autolathe/L = D && bot.find_public_autolathe()
	return (L && bot_autolathe_can_print(L, D)) ? get_dist(bot.owner, L) * 0.6 + 10 : null

/datum/bot_way/print_one/start(datum/bot_brain/bot, datum/bot_setback/S)
	var/obj/machinery/autolathe/L = bot.find_public_autolathe()
	return L && bot.assign_goal(new /datum/bot_goal/autolathe_print/for_a_job(L, S.item_type))

/// Walked to and picked up by its own steps, with the job that wants the print parked meanwhile
/datum/bot_goal/autolathe_print/for_a_job

/datum/bot_goal/autolathe_print/for_a_job/get_strategies(datum/bot_brain/bot)
	. = ..()
	var/datum/bot_strategy/S = .[1]
	S.steps = list(new /datum/bot_step/move_to()) + S.steps

/datum/bot_goal/autolathe_print/for_a_job/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/obj/machinery/autolathe/L = target
	var/obj/item/I = (step.stage == "printing" && !QDELETED(L)) ? locate(item_path) in L.drop_location() : null
	if(!I)
		return ..()
	made = I
	if(!bot.take_in_hand(I))
		return GOAL_STEP_FAIL
	step.stage = "taking"
	return step.again(bot, 5)

/datum/bot_way/borrow
	name = "borrow one"
	for_item = TRUE

/// Only from people stood about close by. It doesn't know what's in their bags till it asks.
/datum/bot_way/borrow/cost(datum/bot_brain/bot, datum/bot_setback/S)
	return (length(bot.people_to_ask()) && (S.item_type in GLOB.bot_tool_item_roots)) ? 25 : null

/datum/bot_way/borrow/start(datum/bot_brain/bot, datum/bot_setback/S)
	var/obj/item/what = S.item_type
	var/list/about = bot.people_to_ask()
	var/called = initial(what.name)
	called = copytext(called, -1) == "s" ? "some [called]" : "\a [called]" //some wirecutters
	bot_say(bot.owner, pick("Anyone got [called] I could borrow?", "Could I borrow [called] off somebody?", "Has anyone here got [called]?"))
	for(var/mob/living/carbon/human/H as anything in about)
		var/datum/bot_brain/theirs = H.bot_brain
		if(theirs?.find_carried_tool(S.item_type))
			return bot.assign_goal(new /datum/bot_goal/borrow_tool(H, S.item_type))
	return FALSE

/// Who's close by with nothing on and would lend it something
/datum/bot_brain/proc/people_to_ask()
	. = list()
	for(var/mob/living/carbon/human/H in view(BOT_BORROW_RANGE, owner))
		var/datum/bot_brain/B = H.bot_brain
		if(H != owner && H.stat == CONSCIOUS && B && B.state == BOT_STATE_WANDER && !B.current_goal && !B.gone_loud() && !B.trusts_not(owner))
			. += H

/datum/bot_goal/borrow_tool
	lawful = TRUE
	doing = "borrowing a tool"
	var/item_type
	var/obj/item/lent

/datum/bot_goal/borrow_tool/New(mob/living/carbon/human/who, item_type)
	. = ..()
	target = who
	src.item_type = item_type

/datum/bot_goal/borrow_tool/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/datum/bot_goal/borrow_tool/on_success(datum/bot_brain/bot)
	bot.pick_up_set_down_here()

/datum/bot_goal/borrow_tool/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/who = target
	if(lent)
		return bot.take_in_hand(lent) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL
	if(QDELETED(who) || who.stat != CONSCIOUS || !who.bot_brain || ++step.tries > 12)
		return GOAL_STEP_FAIL
	if(!bot.owner.Adjacent(who))
		return step.follow(bot, who)
	bot.stop_pursuit()
	var/obj/item/I = who.bot_brain.find_carried_tool(item_type)
	bot_say(who, who.bot_brain.lend_tool(bot.owner, item_type)) //bot_chatter.dm: set down between them, as anything's passed over
	if(!I || !isturf(I.loc))
		return GOAL_STEP_FAIL
	lent = I
	if(who.bot_brain.lent_out_to(bot.owner))
		bot.took_loan(who, I) //bot_loans.dm: it brings it back once it's done with it, or it's the sort that has to be asked
	return step.again(bot, 1 SECONDS)

/// Who's close by with a person behind them, to ask for the thing itself. One ask each every ten minutes.
/datum/bot_way/ask_player
	name = "ask a player for one"
	for_item = TRUE

/datum/bot_way/ask_player/cost(datum/bot_brain/bot, datum/bot_setback/S)
	return (S.item_type in GLOB.bot_tool_item_roots + /obj/item/stock_parts/cell) && bot.player_to_ask() ? 20 : null

/datum/bot_way/ask_player/start(datum/bot_brain/bot, datum/bot_setback/S)
	var/mob/living/carbon/human/H = bot.player_to_ask()
	if(!H)
		return FALSE
	LAZYSET(bot.players_asked, REF(H), world.time + 10 MINUTES)
	return bot.assign_goal(new /datum/bot_goal/collect_loan/ask(H, S.item_type))

/datum/bot_brain
	/// REF(player) -> until when it doesn't ask them for a lend
	var/list/players_asked

/datum/bot_brain/proc/player_to_ask()
	for(var/mob/living/carbon/human/H in view(BOT_BORROW_RANGE, owner))
		if(H != owner && !H.bot_brain && (H.client || gym_run) && H.stat == CONSCIOUS && !trusts_not(H) && LAZYACCESS(players_asked, REF(H)) < world.time)
			return H

/// Walks up and asks for it. They put it down, or say no, or say nothing for long enough (bot_loans.dm).
/datum/bot_goal/collect_loan/ask
	var/turned_down = FALSE

/datum/bot_goal/collect_loan/ask/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = target
	if(turned_down)
		return GOAL_STEP_FAIL
	if(lent && isturf(lent.loc)) //picked up from here: the job that wants it is parked, and a fetch would want to park this
		if(!bot.owner.Adjacent(lent))
			return step.follow(bot, lent)
		bot.stop_pursuit()
		return bot.take_in_hand(lent) ? step.again(bot, 5) : GOAL_STEP_FAIL
	if(!wait_until && istype(H) && bot.owner.Adjacent(H))
		bot.stop_pursuit()
		bot.owner.face_atom(H)
		var/obj/item/kind = item_type
		bot.say_after_typing(pick("[H.first_name()], you got [bot_some(initial(kind.name))] I could borrow?", "Could I borrow [bot_some(initial(kind.name))] off you, [H.first_name()]?"))
		wait_until = world.time + 25 SECONDS
	return ..()

/datum/bot_goal/collect_loan/ask/proc/heard_back(lower_msg)
	if(bot_text_has_any(lower_msg, list("no problem", "no worries", "sure", "yes", "yeah", "yep", "ok", "here")))
		return null //it's stood there waiting for them to put it down
	if(!bot_text_has_any(lower_msg, list("no ", "nope", "nah", "sorry", "don't have", "dont have", "haven't", "havent", "need it", "can't", "cant")) && lower_msg != "no" && lower_msg != "no.")
		return null
	turned_down = TRUE
	return pick("No worries.", "Alright, I'll look elsewhere.", "Fair enough.")

/datum/bot_way/let_in_to_it
	name = "ask to be let in to where one is"
	for_item = TRUE

/datum/bot_way/let_in_to_it/cost(datum/bot_brain/bot, datum/bot_setback/S)
	S.doors = null
	if(!bot.can_ask_at_door())
		return null
	S.fetch = bot.one_behind_a_door(S)
	return S.fetch ? length(S.doors) * BOT_WAY_DOOR_COST + get_dist(bot.owner, S.fetch.source) * 0.6 : null

/datum/bot_way/let_in_to_it/start(datum/bot_brain/bot, datum/bot_setback/S)
	bot.next_let_in_ask = world.time + BOT_WAY_LET_IN_REST
	return bot.assign_goal(S.fetch)

/// The nearest one it knows of that's behind a door or two, as the goal to fetch it. Two looked at.
/datum/bot_brain/proc/one_behind_a_door(datum/bot_setback/S)
	var/datum/bot_goal/acquire_item_type/let_in/get = new
	get.item_type = S.item_type
	var/list/known = get.known_sources(src)
	if(gym_run) //the next arena's crowbars were the nearest two in a full run
		for(var/atom/A as anything in known.Copy())
			if(get_area(A) != get_area(owner))
				bot_log_verbose(src, "another way: [A] is in somebody else's arena")
				known -= A
	for(var/tries in 1 to 2)
		var/atom/nearest
		for(var/atom/A as anything in known)
			if(!istype(A, /obj/machinery/vending) && (!nearest || known[A] < known[nearest]))
				nearest = A
		if(!nearest)
			return null
		known -= nearest
		if(bot_ai_restricted_area(get_area(nearest)) || istype(get_area(nearest), /area/security)) //nobody lends the Brig's
			continue
		var/list/doors = shut_doors_to(nearest)
		if(!length(doors) || length(doors) > 2)
			continue
		S.doors = doors
		get.source = nearest
		get.doors = doors
		var/obj/item/what = S.item_type
		get.let_in_for = ispath(S.item_type, /obj/item/stack) ? "get some [initial(what.name)]" : "get \a [initial(what.name)]"
		get.let_in_as = work_role()
		return get
	return null

/datum/bot_goal/acquire_item_type/let_in
	lawful = TRUE
	past_doors = TRUE
	var/atom/source
	var/list/doors

/datum/bot_goal/acquire_item_type/let_in/resolve_target(datum/bot_brain/bot)
	target = QDELETED(source) ? null : source
	if(target)
		lift_no_way_in(bot)

/datum/bot_goal/acquire_item_type/let_in/get_strategies(datum/bot_brain/bot)
	. = ..()
	var/datum/bot_strategy/S = .[1]
	S.steps = steps_through(doors) + S.steps

// ---------------------------------------------------------------------------------------------
// Put aside, and gone back to
// ---------------------------------------------------------------------------------------------

/datum/bot_unfinished
	var/datum/bot_goal/goal
	/// Its doors, as weakrefs
	var/list/doors
	var/item_type
	var/until
	/// Till when it keeps its space suit on to go back in
	var/suit_until

/// Keeps a job it's giving up on because something stopped it, to go back to when that's changed
/datum/bot_brain/proc/put_aside(datum/bot_goal/G)
	var/datum/bot_setback/S = G?.setback
	if(!S || !G.let_in_for || !G.still_wanted(src) || G.gone_back_to >= BOT_UNFINISHED_GOES || QDELETED(G.target) || (!S.item_type && !length(S.doors)))
		return
	if(S.item_type && find_carried_tool(S.item_type))
		return //it had that after all, something else went wrong
	var/datum/bot_unfinished/U = new
	U.goal = G
	U.item_type = S.item_type
	if(!S.item_type)
		U.doors = list()
		for(var/list/way as anything in S.doors)
			U.doors += WEAKREF(way[1])
	U.until = world.time + BOT_UNFINISHED_KEPT
	U.suit_until = world.time + BOT_UNFINISHED_SUIT
	for(var/datum/bot_unfinished/old as anything in unfinished)
		if(old.goal.type == G.type && old.goal.target == G.target)
			unfinished -= old //kept once, as it stands now
	LAZYADD(unfinished, U)
	if(length(unfinished) > BOT_UNFINISHED_MAX)
		unfinished.Cut(1, 2)
	bot_log(src, "another way: leaving [G.target] for now, [round((world.time - S.began) / 10)]s after it went wrong")
	bot_tally("another way: put aside")
	var/line = S.seeing_to_it ? null : G.cant_do_line(src)
	if(line)
		say_after_typing(line)

/// What it tells whoever's waiting on it, when there's nothing more it can do
/datum/bot_goal/proc/cant_do_line(datum/bot_brain/bot)
	return null

/datum/bot_goal/unload_crate/cant_do_line(datum/bot_brain/bot)
	if(gone_back_to)
		return null
	var/list/delivery = GLOB.bot_cargo_deliveries[bot_crate_delivery(target)]
	return ";[delivery ? "[capitalize(delivery[1])], your" : "There's a"] [target.name] [delivery ? "is in" : "in"] on the supply shuttle, but my card won't get me to it."

/// Whether what stopped it has changed
/datum/bot_unfinished/proc/can_go_on(datum/bot_brain/bot)
	if(item_type)
		return !!bot.find_carried_tool(item_type)
	var/obj/item/card/id/mine = bot.route_card()
	for(var/datum/weakref/ref as anything in doors)
		var/obj/machinery/door/airlock/D = ref.resolve()
		if(D && !D.emergency && !D.check_access(mine))
			return FALSE
	return TRUE

/// Something it's going straight back to is where it can't breathe. Reese Tanaka took the space suit off on the way back from the HoP with the
/// card for Cargo, and the silver stayed on a shuttle with no air (Bot Shift imp2 run3).
/datum/bot_brain/proc/needs_suit_for_unfinished()
	for(var/datum/bot_unfinished/U as anything in unfinished)
		var/turf/open/T = get_turf(U.goal.target)
		if(world.time < U.suit_until && istype(T) && !turf_air_is_breathable(T))
			return TRUE
	return FALSE

/// The rests it was given when it was given up on, which were for the way it was then
/datum/bot_goal/proc/forget_rest(datum/bot_brain/bot)
	LAZYREMOVE(bot.give_up_rests, give_up_key())
	LAZYREMOVE(bot.give_up_streaks, give_up_key())
	LAZYREMOVE(bot.no_way_into, bot.no_way_key(target))

/datum/bot_goal/unload_crate/forget_rest(datum/bot_brain/bot)
	..()
	LAZYREMOVE(bot.cargo_blocked, target)

/datum/bot_goal/mop_mess/forget_rest(datum/bot_brain/bot)
	..()
	LAZYREMOVE(bot.janitor_blocked, spot)
	LAZYREMOVE(bot.janitor_blocked, get_area(spot))

/datum/bot_duty/back_to_unfinished
	name = "going back to what it couldn't finish"
	interval_min = 80
	interval_max = 160
	priority = 12

/datum/bot_duty/back_to_unfinished/try_start(datum/bot_brain/bot)
	if(!length(bot.unfinished) || (bot.state == BOT_STATE_GOAL && bot.current_goal))
		return FALSE
	for(var/datum/bot_unfinished/U as anything in bot.unfinished.Copy())
		if(world.time > U.until || QDELETED(U.goal.target))
			bot.unfinished -= U
			continue
		if(!U.goal.still_wanted(bot) || !U.can_go_on(bot))
			continue
		bot.unfinished -= U
		var/datum/bot_goal/G = U.goal
		G.forget_rest(bot)
		G.setback = null
		G.ask_door_ref = null
		G.ask_door_step = null
		G.gone_back_to++
		if(bot.assign_goal(G))
			bot_log(bot, "another way: back to [G.target], [U.item_type ? "with what it was short of" : "the doors open for it now"]")
			bot_tally("another way: gone back to")
			return TRUE
	return FALSE

#undef BOT_WAY_DOORS
#undef BOT_WAY_LET_IN_REST
#undef BOT_WAY_ITEM_REST
#undef BOT_WAY_DOOR_COST
#undef BOT_WAY_HOP_COST
#undef BOT_UNFINISHED_MAX
#undef BOT_UNFINISHED_KEPT
#undef BOT_UNFINISHED_GOES
#undef BOT_UNFINISHED_SUIT
#undef BOT_BORROW_RANGE
