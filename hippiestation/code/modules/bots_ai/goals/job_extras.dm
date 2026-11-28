// The jobs with least to do: Cargo and the Quartermaster, Detective, Lawyer, doctors between patients, Clown and Mime.
// Bot content push 2026-11-28, area "jobs" (branch bm2/jobs). See the brief: ../bm2_brief.md
//
// Measured over 18 shifts (tools/bot_gym/job_time.py): the Quartermaster was at work 7% of its shift, the Cargo Technician 17%.
// Nothing of Cargo's looked at the bounty board: a Nanotrasen bounty pays 1,000-12,000 credits into the Cargo budget (cargo/bounty.dm),
// the same budget that goes short for the crates people ask for, and not one was ever filled or claimed.

// ---------------------------------------------------------------------------------------------
// Cargo: the bounty board
// ---------------------------------------------------------------------------------------------
// What a Cargo Technician or the Quartermaster does with the bounty console (cargo/bounty_console.dm), as a player does:
//  - looks at the board and picks a bounty for something it can get hold of: lying about, in a locker it knows of, or sold by a
//    machine, as many as the bounty asks for (up to six: a bounty for fifteen shards is a day's work, not an errand)
//  - fetches them one at a time, the way it fetches anything (goals/acquire_item_type.dm), and sets each down in the cargo bay
//  - with all of them there, calls the supply shuttle in if it's away, and carries them aboard one at a time; nobody sends the
//    shuttle back while it's being loaded (the hold, goals/cargo.dm)
//  - the shuttle's sale when it gets home is what counts them (supply.dm sell(): bounty_ship_item_and_contents()), and the credits
//    only come when somebody presses Claim at the console, so one of them does
// Only one bounty is worked at a time, by whoever's in Cargo: a colleague fetches and loads for the same board.

/// Most things a bounty can ask for and still be an errand.
#define BOT_BOUNTY_MOST 6
/// A bounty not filled this long after it was picked is let go.
#define BOT_BOUNTY_LIFE (25 MINUTES)
/// Between one look at the board and the next.
#define BOT_BOUNTY_LOOK_GAP (5 MINUTES)
/// How long the shuttle's kept at the dock for a bounty's loading, refreshed while there's more to load.
#define BOT_BOUNTY_HOLD (2 MINUTES)
/// Fetches given up on before the bounty is let go.
#define BOT_BOUNTY_FAILS 3

GLOBAL_DATUM(bot_bounty_plan, /datum/bot_bounty_plan)
GLOBAL_VAR_INIT(bot_bounty_next_look, 0)
/// No cargo technician sends the supply shuttle away before this (goals/cargo.dm): a bounty's being loaded aboard it.
GLOBAL_VAR_INIT(bot_bounty_hold_until, 0)

/// The bounty being worked, and where its things have got to.
/datum/bot_bounty_plan
	var/datum/bounty/item/bounty
	/// The types it's looking for (the top of what the bounty accepts)
	var/list/roots
	var/made = 0
	/// Weakrefs of what's been set down in the bay, and what's been put aboard the shuttle
	var/list/staged
	var/list/aboard
	var/fails = 0

/datum/bot_bounty_plan/New(datum/bounty/item/B, list/R)
	. = ..()
	bounty = B
	roots = R
	made = world.time
	staged = list()
	aboard = list()

/// How many of it the shuttle still has to take for the bounty
/datum/bot_bounty_plan/proc/left()
	return max(bounty.required_count - bounty.shipped_count, 0)

/// The things on a list of weakrefs that are still about
/datum/bot_bounty_plan/proc/live(list/L)
	. = list()
	for(var/datum/weakref/W as anything in L.Copy())
		var/obj/item/I = W.resolve()
		if(QDELETED(I))
			L -= W
			continue
		. += I

/// Whether something's one the plan has already set down in the bay or put aboard: not to be fetched again
/proc/bot_bounty_set_by(obj/item/I)
	var/datum/bot_bounty_plan/plan = GLOB.bot_bounty_plan
	return plan && ((WEAKREF(I) in plan.staged) || (WEAKREF(I) in plan.aboard))

/// The plan's let go: what's been set down in the bay is Cargo's to put to some other use
/proc/bot_bounty_close(wait = BOT_BOUNTY_LOOK_GAP)
	GLOB.bot_bounty_plan = null
	GLOB.bot_bounty_hold_until = 0
	GLOB.bot_bounty_next_look = world.time + wait

/// The types at the top of what a bounty accepts, the items among them
/datum/bounty/item/proc/bot_roots()
	. = list()
	for(var/path in wanted_types)
		if(!ispath(path, /obj/item))
			continue
		var/top = TRUE
		for(var/other in wanted_types)
			if(other != path && ispath(path, other))
				top = FALSE
				break
		if(top)
			. += path

/datum/bot_brain
	/// What it fetched for the bounty and has on it still, to be set down in the bay
	var/datum/weakref/bounty_carrying

/// Whether something is in the room it's working in: always on the station; in a Bot Gym arena, only the arena's own (a scenario that
/// takes its bot out to the station's own cargo bay has all of the station)
/datum/bot_brain/proc/bounty_in_reach(atom/A)
	return !gym_run || get_area(A) == get_area(owner) || !gym_run.in_arena(get_turf(owner))

/// A bounty console it can walk to on this deck.
/datum/bot_brain/proc/find_bounty_console()
	var/list/found = list()
	for(var/obj/machinery/computer/bounty/C as anything in bot_instances_of(/obj/machinery/computer/bounty))
		if(QDELETED(C) || C.z != owner.z || (C.stat & (BROKEN|NOPOWER)) || !bounty_in_reach(C) || LAZYACCESS(cargo_blocked, C) > world.time)
			continue
		found[C] = get_dist(owner, C)
	var/tries = 0
	while(length(found) && tries++ < 3)
		var/obj/machinery/computer/bounty/nearest
		for(var/obj/machinery/computer/bounty/C as anything in found)
			if(!nearest || found[C] < found[nearest])
				nearest = C
		found -= nearest
		if(can_walk_lawfully_to(nearest))
			return nearest
	return null

/// How many of a type a bounty wants it knows of, lying about or in a locker: a machine that sells it counts as plenty.
/datum/bot_brain/proc/bounty_stock_of(datum/bounty/item/B, root)
	var/found = 0
	for(var/obj/item/I as anything in bot_instances_of(root))
		if(QDELETED(I) || I.anchored || !isturf(I.loc) || I.z != owner.z || !bounty_in_reach(I))
			continue
		if(B.applies_to(I) && knows_of(I) && !bot_bounty_set_by(I) && (found >= BOT_BOUNTY_MOST || can_walk_lawfully_to(I))) //the armory's shotguns aren't its to fetch
			found++
	for(var/obj/structure/closet/C as anything in bot_instances_of(/obj/structure/closet))
		if(QDELETED(C) || !isturf(C.loc) || C.z != owner.z || (C.secure && C.locked) || !bounty_in_reach(C))
			continue
		var/walkable
		for(var/obj/item/I in C)
			if(istype(I, root) && B.applies_to(I) && knows_of(I))
				if(isnull(walkable))
					walkable = can_walk_lawfully_to(C)
				if(walkable)
					found++
	if(length(vendors_selling(root)))
		found += BOT_BOUNTY_MOST
	return found

/// The first type a bounty accepts that there's some of to be had, and how many in all.
/datum/bot_brain/proc/bounty_source(datum/bounty/item/B, list/roots)
	var/total = 0
	var/first
	for(var/root in roots)
		var/n = bounty_stock_of(B, root)
		if(n && !first)
			first = root
		total += n
	return list(first, total)

/// A bounty worth a trip: one it can get all of from what it knows of, weighted by what it pays.
/datum/bot_brain/proc/pick_bounty()
	if(!length(GLOB.bounties_list))
		setup_bounties()
	glance_at_items() //a look round as anybody does, before saying what's about
	var/list/options = list()
	for(var/datum/bounty/item/B in GLOB.bounties_list)
		if(B.claimed || B.shipped_count >= B.required_count || istype(B, /datum/bounty/item/engineering))
			continue
		if(B.required_count - B.shipped_count > BOT_BOUNTY_MOST)
			continue
		var/list/roots = B.bot_roots()
		if(!length(roots))
			continue
		var/list/source = bounty_source(B, roots)
		if(source[2] < B.required_count - B.shipped_count)
			continue
		options[B] = B.reward
	return length(options) ? pickweight(options) : null

/// A bounty that's been filled and not claimed yet
/datum/bot_brain/proc/bounty_to_claim()
	for(var/datum/bounty/B in GLOB.bounties_list)
		if(B.can_claim())
			return B
	return null

/// Where to set a bounty's things down: a clear bit of the bay (a Bot Gym arena has a Y of its own)
/datum/bot_brain/proc/bounty_stage_spot()
	var/turf/spot = find_bay_spot()
	if(!spot && gym_run)
		spot = gym_run.first_marker("Y")
	return spot

/// What it fetched for the bounty, if it's still on it
/datum/bot_brain/proc/bounty_item_on_me()
	var/obj/item/I = bounty_carrying?.resolve()
	if(QDELETED(I) || (I.loc != owner && I.loc?.loc != owner))
		bounty_carrying = null
		return null
	return I

/datum/bot_brain/proc/continue_bounty_work()
	var/datum/bot_duty/duty = bot_duty_of(/datum/bot_duty/bounty_work)
	continue_goal_chain(CALLBACK(duty, TYPE_PROC_REF(/datum/bot_duty, try_start), src))

/datum/bot_duty/bounty_work
	name = "working the bounty board"
	jobs = list("Cargo Technician", "Quartermaster")
	priority = -1 //after the crates, the shuttle and the orders (goals/cargo.dm): those are the job, this is the downtime
	interval_min = 300
	interval_max = 700

/datum/bot_duty/bounty_work/try_start(datum/bot_brain/bot)
	if(bot.state == BOT_STATE_GOAL && bot.current_goal)
		return FALSE
	if(bot.owner.bot_life_sentence || bot.is_in_active_cell(bot.owner) || !(is_station_level(bot.owner.z) || bot.gym_run))
		return FALSE
	// Filled, and not claimed: the credits are only in once somebody presses the button.
	var/datum/bounty/done = bot.bounty_to_claim()
	if(done)
		var/obj/machinery/computer/bounty/board = bot.find_bounty_console()
		if(board && bot.assign_goal(new /datum/bot_goal/claim_bounty(board, done)))
			return TRUE
	var/datum/bot_bounty_plan/plan = GLOB.bot_bounty_plan
	if(plan && (world.time > plan.made + BOT_BOUNTY_LIFE || plan.bounty.claimed || plan.fails >= BOT_BOUNTY_FAILS))
		bot_log(bot, "letting the bounty on [plan.bounty.name] go")
		bot_bounty_close()
		plan = null
	if(!plan)
		if(world.time < GLOB.bot_bounty_next_look)
			return FALSE
		var/obj/machinery/computer/bounty/board = bot.find_bounty_console()
		if(!board)
			return FALSE
		GLOB.bot_bounty_next_look = world.time + BOT_BOUNTY_LOOK_GAP //at the start, so two of them don't walk to the board at once
		return bot.assign_goal(new /datum/bot_goal/read_bounties(board))
	return bot.work_bounty_plan(plan)

/// The next thing to do for the bounty on the go.
/datum/bot_brain/proc/work_bounty_plan(datum/bot_bounty_plan/plan)
	var/obj/item/mine = bounty_item_on_me()
	if(mine)
		var/turf/spot = bounty_stage_spot()
		return spot && assign_goal(new /datum/bot_goal/bounty_carry/stage(mine, spot))
	var/list/staged = plan.live(plan.staged)
	var/list/aboard = plan.live(plan.aboard)
	var/to_find = plan.left() - length(staged) - length(aboard)
	if(to_find > 0)
		var/list/source = bounty_source(plan.bounty, plan.roots)
		if(!source[1])
			plan.fails++ //nothing about any more: not a thing it knows where to get
			return FALSE
		return assign_goal(new /datum/bot_goal/acquire_item_type/bounty(plan.bounty, source[1], src))
	if(length(staged))
		// All of it's in the bay: the shuttle, and nobody sends it off while it's being loaded.
		if(bot_supply_shuttle_docked())
			GLOB.bot_bounty_hold_until = world.time + BOT_BOUNTY_HOLD
			var/turf/where = find_shuttle_spot()
			if(!where)
				return FALSE
			for(var/obj/item/I as anything in staged)
				if(isturf(I.loc) && !I.anchored && !taken_by_another(I))
					return assign_goal(new /datum/bot_goal/bounty_carry/load(I, where))
			return FALSE
		if(bot_supply_shuttle_away() && SSshuttle.supply.canMove() && find_cargo_console())
			GLOB.bot_bounty_hold_until = world.time + 4 MINUTES //it's on its way for this: the shuttle's flight, and the loading
			return assign_goal(new /datum/bot_goal/work_cargo_console("call"))
		return FALSE
	// Everything's aboard: the shuttle can go, and the sale when it's home is what counts it
	GLOB.bot_bounty_hold_until = 0
	return FALSE

// ---------------------------------------------------------------------------------------------
// Reading the board
// ---------------------------------------------------------------------------------------------

/datum/bot_goal/read_bounties
	lawful = TRUE
	doing = "looking at the bounty board"

/datum/bot_goal/read_bounties/New(obj/machinery/computer/bounty/C)
	. = ..()
	target = C

/datum/bot_goal/read_bounties/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/cargo/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/read_bounties())
	return list(S)

/datum/bot_goal/read_bounties/on_give_up(datum/bot_brain/bot)
	if(target)
		LAZYSET(bot.cargo_blocked, target, world.time + 2 MINUTES)

/datum/bot_goal/read_bounties/on_success(datum/bot_brain/bot)
	if(GLOB.bot_bounty_plan)
		bot.continue_bounty_work()

/// The look at the screen, a pause over it, and the pick.
/datum/bot_step/paced/read_bounties
	max_clicks = 3

/datum/bot_step/paced/read_bounties/start(datum/bot_brain/bot)
	var/obj/machinery/computer/bounty/C = bot.current_goal?.target
	return istype(C) && !QDELETED(C) && bot.owner.Adjacent(C)

/datum/bot_step/paced/read_bounties/do_click(datum/bot_brain/bot)
	var/obj/machinery/computer/bounty/C = bot.current_goal?.target
	if(QDELETED(C) || !bot.owner.Adjacent(C) || (C.stat & (BROKEN|NOPOWER)))
		return FALSE
	switch(clicks)
		if(0)
			bot.human_pause(C)
			bot.owner.face_atom(C)
			bot.telemetry_ui_action(C, "bounties")
			bot_tally("bounty boards read")
			wait_for = rand(2 SECONDS, 5 SECONDS) //reading down the list
			clicks++
			return TRUE
		if(1)
			if(GLOB.bot_bounty_plan)
				return FALSE //a colleague's picked one while it read
			var/datum/bounty/item/B = bot.pick_bounty()
			if(!B)
				bot_log(bot, "nothing on the bounty board it can get hold of")
				return FALSE
			GLOB.bot_bounty_plan = new /datum/bot_bounty_plan(B, B.bot_roots())
			bot_log(bot, "picked the bounty on [B.name] ([B.reward] credits, [B.required_count - B.shipped_count] wanted)")
			bot_tally("bounties picked")
			if(!bot.gym_scripted && prob(60))
				bot.say_after_typing(":u [pick("There's a bounty up", "Bounty board's got one", "Might do the bounty")] for [lowertext(B.name)]: [B.reward] credits. I'll round them up.")
			wait_for = rand(1 SECONDS, 2 SECONDS)
			clicks++
			return TRUE
	return FALSE

// ---------------------------------------------------------------------------------------------
// Fetching, setting down, loading
// ---------------------------------------------------------------------------------------------

/// One of what the bounty's for, off the floor, out of a locker or from a machine
/datum/bot_goal/acquire_item_type/bounty
	lawful = TRUE
	exclusive = TRUE
	doing = "getting something for a bounty"
	var/datum/bounty/item/bounty
	/// What on it already counted for the bounty before it set out: not what it fetched
	var/list/had

/datum/bot_goal/acquire_item_type/bounty/New(datum/bounty/item/B, root, datum/bot_brain/bot)
	. = ..()
	bounty = B
	item_type = root
	had = list()
	for(var/obj/item/I in bot.owner.GetAllContents())
		if(B.applies_to(I))
			had += I

/datum/bot_goal/acquire_item_type/bounty/will_do(obj/item/I)
	return ..() && !QDELETED(bounty) && bounty.applies_to(I) && !bot_bounty_set_by(I)

/datum/bot_goal/acquire_item_type/bounty/on_success(datum/bot_brain/bot)
	for(var/obj/item/I in bot.owner.GetAllContents())
		if(!(I in had) && !QDELETED(bounty) && bounty.applies_to(I))
			bot.bounty_carrying = WEAKREF(I)
			break
	had = null
	bot.continue_bounty_work()

/datum/bot_goal/acquire_item_type/bounty/on_give_up(datum/bot_brain/bot)
	had = null
	if(GLOB.bot_bounty_plan)
		GLOB.bot_bounty_plan.fails++

/// Carrying one thing from where it is to a spot, and setting it down there
/datum/bot_goal/bounty_carry
	lawful = TRUE
	doing = "seeing to a bounty"
	var/turf/spot
	var/datum/weakref/thing

/datum/bot_goal/bounty_carry/New(obj/item/I, turf/where)
	. = ..()
	thing = WEAKREF(I)
	spot = where

/// Down in the bay
/datum/bot_goal/bounty_carry/stage

/datum/bot_goal/bounty_carry/stage/New(obj/item/I, turf/where)
	. = ..()
	target = where
	doing = "putting a bounty item in the bay"

/datum/bot_goal/bounty_carry/stage/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/cargo/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/bounty_put_down())
	return list(S)

/datum/bot_goal/bounty_carry/stage/on_success(datum/bot_brain/bot)
	bot.continue_bounty_work()

/// Aboard the supply shuttle
/datum/bot_goal/bounty_carry/load
	exclusive = TRUE

/datum/bot_goal/bounty_carry/load/New(obj/item/I, turf/where)
	. = ..()
	target = I
	doing = "loading a bounty item on the supply shuttle"

/datum/bot_goal/bounty_carry/load/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/cargo/S = new
	var/datum/bot_step/move_to/aboard = new
	aboard.step_target = spot
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/pickup_item(), aboard, new /datum/bot_step/bounty_put_down())
	// And off it again: the shuttle won't go with somebody stood aboard (supply.dm check_blacklist(), the console's safety warning)
	var/turf/off = bot.bounty_stage_spot()
	if(off)
		var/datum/bot_step/move_to/leave = new
		leave.step_target = off
		S.steps += leave
	return list(S)

/datum/bot_goal/bounty_carry/load/on_success(datum/bot_brain/bot)
	bot.continue_bounty_work()

/datum/bot_goal/bounty_carry/load/on_give_up(datum/bot_brain/bot)
	if(target)
		LAZYSET(bot.cargo_blocked, target, world.time + 1 MINUTES)

/datum/bot_step/bounty_put_down/execute(datum/bot_brain/bot)
	var/datum/bot_goal/bounty_carry/G = bot.current_goal
	var/datum/bot_bounty_plan/plan = GLOB.bot_bounty_plan
	var/obj/item/I = istype(G) ? G.thing?.resolve() : null
	if(!plan || QDELETED(I) || !(I.loc == bot.owner || I.loc?.loc == bot.owner))
		return GOAL_STEP_FAIL
	var/loading = istype(G, /datum/bot_goal/bounty_carry/load)
	bot.human_pause(G.spot)
	if(QDELETED(I) || !bot.ready_in_hand(I) || !bot.owner.dropItemToGround(I))
		return GOAL_STEP_FAIL
	if(loading)
		if(!bot_aboard_supply_shuttle(I))
			return GOAL_STEP_FAIL
		plan.staged -= WEAKREF(I)
		plan.aboard |= WEAKREF(I)
		GLOB.bot_bounty_hold_until = world.time + BOT_BOUNTY_HOLD
		bot_log(bot, "put [I] aboard the supply shuttle for the bounty")
		bot_tally("bounty items loaded")
	else
		plan.staged |= WEAKREF(I)
		bot.bounty_carrying = null
		bot_log(bot, "left [I] in the bay for the bounty")
		bot_tally("bounty items set by")
	return GOAL_STEP_SUCCESS

// ---------------------------------------------------------------------------------------------
// Claiming
// ---------------------------------------------------------------------------------------------

/datum/bot_goal/claim_bounty
	lawful = TRUE
	doing = "claiming a bounty"
	var/datum/bounty/bounty

/datum/bot_goal/claim_bounty/New(obj/machinery/computer/bounty/C, datum/bounty/B)
	. = ..()
	target = C
	bounty = B

/datum/bot_goal/claim_bounty/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/cargo/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/claim_bounty())
	return list(S)

/datum/bot_goal/claim_bounty/on_give_up(datum/bot_brain/bot)
	if(target)
		LAZYSET(bot.cargo_blocked, target, world.time + 2 MINUTES)

/datum/bot_goal/claim_bounty/on_success(datum/bot_brain/bot)
	bot.continue_bounty_work()

/// The Claim button on the board (bounty_console.dm Topic())
/datum/bot_step/claim_bounty/execute(datum/bot_brain/bot)
	var/datum/bot_goal/claim_bounty/G = bot.current_goal
	var/obj/machinery/computer/bounty/C = istype(G) ? G.target : null
	var/datum/bounty/B = istype(G) ? G.bounty : null
	if(QDELETED(C) || !B || !bot.owner.Adjacent(C) || (C.stat & (BROKEN|NOPOWER)))
		return GOAL_STEP_FAIL
	bot.human_pause(C)
	if(QDELETED(C) || !bot.owner.Adjacent(C) || !B.can_claim())
		return GOAL_STEP_FAIL
	bot.owner.face_atom(C)
	bot.telemetry_ui_action(C, "claim [B.name]")
	usr = bot.owner
	C.Topic(null, list("choice" = "Claim", "d_rec" = REF(B)))
	if(!B.claimed)
		return GOAL_STEP_FAIL
	bot_log(bot, "claimed the bounty on [B.name]: [B.reward] credits")
	bot_tally("bounties claimed")
	if(!bot.gym_scripted)
		bot.say_after_typing(":u [pick("Bounty's in", "Got the bounty", "Claimed the bounty")] for [lowertext(B.name)], [B.reward] credits in the budget.")
	if(GLOB.bot_bounty_plan?.bounty == B)
		bot_bounty_close(3 MINUTES)
	return GOAL_STEP_SUCCESS

#undef BOT_BOUNTY_FAILS
