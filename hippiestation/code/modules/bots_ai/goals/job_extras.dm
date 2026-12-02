// The jobs with least to do: Cargo and the Quartermaster, Detective, Lawyer, doctors between patients, Clown and Mime.
// Bot content push 2026-11-28, area "jobs" (branch bm2/jobs). See the brief: ../bm2_brief.md
//
// Measured over 18 shifts (tools/bot_gym/job_time.py): the Quartermaster was at work 7% of its shift, the Cargo Technician 17%.
// Nothing of Cargo's looked at the bounty board: a Nanotrasen bounty pays 1,000-12,000 credits into the Cargo budget (cargo/bounty.dm),
// the same budget that goes short for the crates people ask for, and not one was ever filled or claimed.
//
// Entry points, all duties run by run_duties() (bot_duties.dm): bounty_work (Cargo Technician, Quartermaster), bounty_help (a Cook,
// Botanist, Scientist, Roboticist, RD or Miner asked for what Cargo's bounty wants), ward_round (doctors between patients), entertain
// (Clown, Mime), patrol (Security and the Detective, in the halls). The Detective's questions, the forensic report, assault cases and the
// Lawyer's answer are started from goals/detective.dm and goals/quiet_jobs.dm.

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
/// What a crate for a bounty leaves in the budget for what people ask for (goals/cargo.dm BOT_CARGO_KEEP_FOR_ASKS)
#define BOT_BOUNTY_KEEP 3000
/// Fetches given up on before the bounty is let go.
#define BOT_BOUNTY_FAILS 3
/// How long Cargo waits for a department it's asked to bring something, before it lets the bounty go.
#define BOT_BOUNTY_ASK_WAIT (10 MINUTES)

GLOBAL_DATUM(bot_bounty_plan, /datum/bot_bounty_plan)
/// REF(bounty) -> when a department was last asked for it
GLOBAL_LIST_EMPTY(bot_bounty_asked)
GLOBAL_VAR_INIT(bot_bounty_next_look, 0)
/// No cargo technician sends the supply shuttle away before this (goals/cargo.dm): a bounty's being loaded aboard it.
GLOBAL_VAR_INIT(bot_bounty_hold_until, 0)

/// The bounty being worked, and where its things have got to.
/datum/bot_bounty_plan
	/// The board's bounty being worked.
	var/datum/bounty/item/bounty
	/// The types it's looking for (the top of what the bounty accepts)
	var/list/roots
	/// Pieces of what's wanted that Cargo has got together so far.
	var/made = 0
	/// Weakrefs of what's been set down in the bay, and what's been put aboard the shuttle
	var/list/staged
	/// Weakrefs of what's been put aboard the supply shuttle.
	var/list/aboard
	/// Errands for this bounty given up on: enough and it's dropped (BOT_BOUNTY_FAILS).
	var/fails = 0
	/// A crate that holds what's wanted, to order when there isn't enough about: the pack, how many, and how many are on order
	var/datum/supply_pack/order_pack
	/// Crates of the pack to order for it.
	var/crates_needed = 0
	/// Crates already on order.
	var/ordered = 0
	/// What a department might have that Cargo can't get at itself: the jobs asked, the channel it was asked on, and when
	var/list/ask_jobs
	/// The radio channel the departments were asked on.
	var/ask_freq
	/// What the departments were asked on it.
	var/ask_label
	/// When they were asked (world.time).
	var/asked_at = 0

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

/// The types at the top of what a bounty accepts, the items among them. Worked out once: checking every type against every other was 90,000
/// ispath() calls for a bounty that takes a kind of soup or pie, and a look at the board a measured half a tick.
/datum/bounty/item
	/// bot_roots() worked out once for the bounty.
	var/list/bot_roots_cache

/// The types at the top of what the bounty accepts, the items among them (see the note above): worked out once, kept in
/// bot_roots_cache.
/datum/bounty/item/proc/bot_roots()
	if(bot_roots_cache)
		return bot_roots_cache
	var/list/by_length = list()
	for(var/path in wanted_types)
		if(ispath(path, /obj/item))
			by_length[path] = length("[path]") //a kind's name is always longer than the one it comes under
	sortTim(by_length, GLOBAL_PROC_REF(cmp_numeric_asc), TRUE)
	var/list/roots = list()
	for(var/path in by_length)
		var/top = TRUE
		for(var/root in roots)
			if(ispath(path, root))
				top = FALSE
				break
		if(top)
			roots += path
	bot_roots_cache = roots
	return roots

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

/// What's in the lockers and crates it can open, by kind, once for a look at the whole board (a look at nineteen bounties went through every
/// locker's contents nineteen times over, a measured 55% of a tick): kind -> (item -> the locker it's in), and a note of which lockers it can walk to.
/datum/bot_brain/proc/bounty_pool()
	var/list/by_type = list()
	for(var/obj/structure/closet/C as anything in bot_instances_of(/obj/structure/closet))
		if(QDELETED(C) || !isturf(C.loc) || C.z != owner.z || (C.secure && C.locked) || !bounty_in_reach(C))
			continue
		for(var/obj/item/I in C)
			var/list/same = by_type[I.type]
			if(!same)
				same = list()
				by_type[I.type] = same
			same[I] = C
	return list("types" = by_type, "walk" = list())

/// How many of a type a bounty wants it knows of, lying about or in a locker: a machine that sells it counts as plenty.
/datum/bot_brain/proc/bounty_stock_of(datum/bounty/item/B, root, list/pool)
	var/found = 0
	for(var/obj/item/I as anything in bot_instances_of(root))
		if(QDELETED(I) || I.anchored || !isturf(I.loc) || I.z != owner.z || !bounty_in_reach(I))
			continue
		if(B.applies_to(I) && knows_of(I) && !bot_bounty_set_by(I) && (found >= BOT_BOUNTY_MOST || can_walk_lawfully_to(I))) //the armory's shotguns aren't its to fetch
			found++
	pool = pool || bounty_pool()
	var/list/by_type = pool["types"]
	var/list/walk = pool["walk"]
	for(var/path in by_type)
		if(!ispath(path, root))
			continue
		var/list/same = by_type[path]
		for(var/obj/item/I as anything in same)
			var/obj/structure/closet/C = same[I]
			if(QDELETED(I) || QDELETED(C) || I.loc != C || !B.applies_to(I) || !(bounty_crate_known(C) || knows_of(I)))
				continue
			if(isnull(walk[C]))
				walk[C] = can_walk_lawfully_to(C)
			if(walk[C])
				found++
	if(length(vendors_selling(root)))
		found += BOT_BOUNTY_MOST
	return found

/// The first type a bounty accepts that there's some of to be had, and how many in all.
/datum/bot_brain/proc/bounty_source(datum/bounty/item/B, list/roots, list/pool)
	pool = pool || bounty_pool()
	var/total = 0
	var/first
	for(var/root in roots)
		var/n = bounty_stock_of(B, root, pool)
		if(n && !first)
			first = root
		total += n
	return list(first, total)

/// The cheapest crate on the supply list with what a bounty wants in it, when it comes to a good deal less than the bounty pays: the pack, and
/// how many of them it takes (two at most). Not the ones that are contraband, a station goal or locked (they won't open for a technician).
/proc/bot_bounty_pack_for(datum/bounty/item/B, left)
	var/datum/supply_pack/best
	var/best_cost
	var/best_crates
	for(var/id in SSshuttle.supply_packs)
		var/datum/supply_pack/P = SSshuttle.supply_packs[id]
		if(!P || P.hidden || P.contraband || P.special || P.DropPodOnly || P.access || P.access_any || P.admin_spawned || !length(P.contains))
			continue
		var/per_crate = 0
		for(var/entry in P.contains)
			if(ispath(entry, /obj/item) && is_type_in_typecache(entry, B.wanted_types) && !is_type_in_typecache(entry, B.exclude_types))
				per_crate++
		if(!per_crate)
			continue
		var/crates = CEILING(left / per_crate, 1)
		if(crates > 2)
			continue
		var/cost = crates * P.cost
		if(cost > B.reward - 500 || (best && cost >= best_cost))
			continue
		best = P
		best_cost = cost
		best_crates = crates
	return best ? list(best, best_crates) : null

/// The bounty on the board to work, or null: one with few enough left to find (BOT_BOUNTY_MOST) that the station has the things for, a
/// crate that holds them it can order, or a department to ask for them, the best paying first.
/datum/bot_brain/proc/pick_bounty()
	if(!length(GLOB.bounties_list))
		setup_bounties()
	glance_at_items() //a look round as anybody does, before saying what's about
	var/datum/bank_account/budget = SSeconomy.get_dep_account(ACCOUNT_CAR)
	var/list/options = list()
	var/list/packs = list()
	var/list/asks = list()
	var/list/pool = bounty_pool()
	for(var/datum/bounty/item/B in GLOB.bounties_list)
		if(B.claimed || B.shipped_count >= B.required_count || istype(B, /datum/bounty/item/engineering))
			continue
		var/left = B.required_count - B.shipped_count
		if(left > BOT_BOUNTY_MOST)
			continue
		var/list/roots = B.bot_roots()
		if(!length(roots))
			continue
		var/list/source = bounty_source(B, roots, pool)
		if(source[2] >= left)
			options[B] = B.reward
			continue
		// Not enough about: a crate with them in it, if the budget can spare it (what's been asked for comes first: goals/cargo.dm)
		var/list/pack = bot_bounty_pack_for(B, left)
		if(pack && budget)
			var/datum/supply_pack/P = pack[1]
			if(bot_cargo_spendable(budget) - P.cost * pack[2] >= BOT_BOUNTY_KEEP)
				options[B] = B.reward
				packs[B] = pack
				continue
		// Or the department that makes or keeps such things, asked: if there's anybody of it about (it says if it has any)
		var/list/askable = bot_bounty_askable(B)
		if(askable && (!GLOB.bot_bounty_asked[REF(B)] || world.time > GLOB.bot_bounty_asked[REF(B)] + 30 MINUTES) && bot_on_duty(askable[1], owner))
			options[B] = max(round(B.reward / 3), 1)
			asks[B] = askable
	if(!length(options))
		return null
	var/datum/bounty/item/chosen = pickweight(options)
	var/datum/bot_bounty_plan/plan = new(chosen, chosen.bot_roots())
	var/list/ordering = packs[chosen]
	if(ordering)
		plan.order_pack = ordering[1]
		plan.crates_needed = ordering[2]
	var/list/asking = asks[chosen]
	if(asking && !ordering)
		GLOB.bot_bounty_asked[REF(chosen)] = world.time //not asked for the same thing again for half an hour
		plan.ask_jobs = asking[1]
		plan.ask_freq = asking[2]
		plan.ask_label = asking[3]
	return plan

/// Whether a crate's one it knows what's in, for the bounty: one it ordered and has had come in, and the bay's is where that is
/datum/bot_brain/proc/bounty_crate_known(obj/structure/closet/crate/C)
	var/datum/bot_bounty_plan/plan = GLOB.bot_bounty_plan
	if(!plan?.ordered || !istype(C))
		return FALSE
	return gym_run ? get_area(C) == get_area(owner) : istype(get_area(C), /area/quartermaster/storage)

/// The pack the bounty on the go is waiting on an order for, if it is (goals/cargo.dm pick_supply_pack())
/proc/bot_bounty_pack_wanted()
	var/datum/bot_bounty_plan/plan = GLOB.bot_bounty_plan
	return (plan?.order_pack && plan.ordered < plan.crates_needed) ? plan.order_pack : null

/// Who in the crew would have what a kind of bounty asks for, and the channel to ask them on: list(jobs, frequency, what to call them), or
/// null if it isn't anybody's to give (a bounty for an assistant's odds and ends, organs, or what's kept in the armory).
/proc/bot_bounty_askable(datum/bounty/item/B)
	if(istype(B, /datum/bounty/item/chef))
		return list(list("Cook"), FREQ_SERVICE, "Kitchen")
	if(istype(B, /datum/bounty/item/botany))
		return list(list("Botanist"), FREQ_SERVICE, "Botany")
	if(istype(B, /datum/bounty/item/science) || istype(B, /datum/bounty/item/slime))
		return list(list("Scientist", "Roboticist", "Research Director"), FREQ_SCIENCE, "Science")
	if(istype(B, /datum/bounty/item/mining))
		return list(list("Shaft Miner"), FREQ_SUPPLY, "Mining")
	return null

/// An order's gone in (goals/cargo.dm): if it's the bounty's crate, that's one on its way
/proc/bot_bounty_note_order(datum/supply_pack/pack)
	var/datum/bot_bounty_plan/plan = GLOB.bot_bounty_plan
	if(plan?.order_pack && pack == plan.order_pack && plan.ordered < plan.crates_needed)
		plan.ordered++

/// A bounty that's been filled and not claimed yet
/datum/bot_brain/proc/bounty_to_claim()
	for(var/datum/bounty/B in GLOB.bounties_list)
		if(B.can_claim())
			return B
	return null

/// Where to set a bounty's things down: a clear bit of the bay (a Bot Gym arena has a Y of its own)
/datum/bot_brain/proc/bounty_stage_spot()
	var/atom/spot
	if(!is_cargo_job())
		spot = nearest_desk_in(/area/quartermaster) //Cargo's front desk, from the public side, for somebody who's no business in the bay
		if(spot && gym_run)
			spot = gym_run.first_marker("Y") || spot
		if(spot)
			return spot
	spot = find_bay_spot()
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

/// On to the next errand of the bounty (a carry, a claim), or for a helper only to the Cargo desk with what it found.
/datum/bot_brain/proc/continue_bounty_work()
	if(!is_cargo_job()) //somebody lending a hand brings its find to the Cargo desk and no further
		continue_goal_chain(CALLBACK(src, PROC_REF(set_down_bounty_find)))
		return
	var/datum/bot_duty/duty = bot_duty_of(/datum/bot_duty/bounty_work)
	continue_goal_chain(CALLBACK(duty, TYPE_PROC_REF(/datum/bot_duty, try_start), src))

/// What it fetched for the bounty, to Cargo's desk: the stage goal, if it's still on it.
/datum/bot_brain/proc/set_down_bounty_find()
	var/obj/item/mine = bounty_item_on_me()
	if(!mine || state != BOT_STATE_WANDER || current_goal || !GLOB.bot_bounty_plan)
		return FALSE
	var/atom/spot = bounty_stage_spot()
	return spot && assign_goal(new /datum/bot_goal/bounty_carry/stage(mine, spot))

/// How many of the crew are fetching for the bounty or carrying what they've fetched
/datum/bot_brain/proc/bounty_hands_busy()
	. = 0
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(B == src || QDELETED(B.owner) || B.gym_run != gym_run)
			continue
		if(istype(B.current_goal, /datum/bot_goal/acquire_item_type/bounty) || B.bounty_item_on_me())
			.++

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
		var/atom/spot = bounty_stage_spot()
		return spot && assign_goal(new /datum/bot_goal/bounty_carry/stage(mine, spot))
	var/list/staged = plan.live(plan.staged)
	var/list/aboard = plan.live(plan.aboard)
	var/to_find = plan.left() - length(staged) - length(aboard)
	if(to_find > 0)
		var/list/source = bounty_source(plan.bounty, plan.roots)
		if(!source[1] || (plan.order_pack && source[2] < to_find && plan.ordered < plan.crates_needed))
			// What it needs is a crate it hasn't ordered yet: at the console, when nobody else's order is waiting for the shuttle
			if(plan.order_pack && plan.ordered < plan.crates_needed)
				if(length(SSshuttle.shoppinglist) || !find_cargo_console())
					return FALSE
				return assign_goal(new /datum/bot_goal/work_cargo_console("order"))
			if(plan.ordered)
				return FALSE //on its way: the shuttle brings it, Cargo unloads it
			if(plan.ask_jobs && world.time < plan.asked_at + BOT_BOUNTY_ASK_WAIT)
				return FALSE //asked for: whoever has some brings it, and it's waited for
			plan.fails++ //nothing about any more: not a thing it knows where to get
			return FALSE
		if(to_find - bounty_hands_busy() <= 0)
			return FALSE //enough of it's being fetched already, by whoever's on it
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

/// Cargo has asked a department for what a bounty wants (a Scientist for a slime extract, a Cook for a dish, a Botanist for flowers): whoever
/// of them knows of some brings it round to Cargo's desk, and says so. Nobody who hasn't any says anything.
/datum/bot_duty/bounty_help
	name = "bringing Cargo something for a bounty"
	jobs = list("Cook", "Botanist", "Scientist", "Roboticist", "Research Director", "Shaft Miner")
	priority = -1
	interval_min = 300
	interval_max = 700

/datum/bot_duty/bounty_help/try_start(datum/bot_brain/bot)
	var/datum/bot_bounty_plan/plan = GLOB.bot_bounty_plan
	if(!plan?.ask_jobs || !(bot.work_role() in plan.ask_jobs) || world.time > plan.asked_at + BOT_BOUNTY_ASK_WAIT)
		return FALSE
	if(world.time < plan.asked_at + 8 SECONDS)
		return FALSE //the ask has to be said, and heard, and thought about
	if(bot.state == BOT_STATE_GOAL && bot.current_goal)
		return FALSE
	if(bot.owner.bot_life_sentence || bot.is_in_active_cell(bot.owner) || bot.gone_loud() || !(is_station_level(bot.owner.z) || bot.gym_run))
		return FALSE
	var/to_find = plan.left() - length(plan.live(plan.staged)) - length(plan.live(plan.aboard))
	if(to_find - bot.bounty_hands_busy() <= 0)
		return FALSE
	var/list/source = bot.bounty_source(plan.bounty, plan.roots)
	if(!source[1])
		return FALSE //has none, or knows of none
	bot_log(bot, "has something for Cargo's bounty on [plan.bounty.name]")
	bot_tally("bounty finds brought to Cargo")
	if(!bot.gym_scripted)
		bot.say_after_typing("[bot_radio_prefix(plan.ask_freq)]Cargo, I've got something for that bounty. I'll bring it round.")
	return bot.assign_goal(new /datum/bot_goal/acquire_item_type/bounty(plan.bounty, source[1], bot))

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
			var/datum/bot_bounty_plan/plan = bot.pick_bounty()
			if(!plan)
				bot_log(bot, "nothing on the bounty board it can get hold of")
				return FALSE
			GLOB.bot_bounty_plan = plan
			var/datum/bounty/item/B = plan.bounty
			bot_log(bot, "picked the bounty on [B.name] ([B.reward] credits, [B.required_count - B.shipped_count] wanted)[plan.order_pack ? ", from [plan.crates_needed] x [plan.order_pack.name]" : ""]")
			bot_tally("bounties picked")
			if(plan.ask_jobs)
				plan.asked_at = world.time
				bot_tally("departments asked for a bounty")
				// A dish: asked of the Cook as an order if the kitchen takes them (goals/recipe_engine.dm, in the tree that has it), so that one's made
				// if there isn't one; the helper duty below brings it round either way
				var/kitchen_kind = (plan.ask_label == "Kitchen") ? text2path("/datum/bot_request_kind/food_order") : null
				var/dish = kitchen_kind ? call("/proc/bot_food_wanted")(lowertext(B.name)) : null
				if(!(dish && bot.call_for(kitchen_kind, "Cook, can we get some [lowertext(B.name)] for a Cargo bounty, please? It pays [B.reward] credits. Drop it by the Cargo desk.", dish)))
					bot.say_after_typing("[bot_radio_prefix(plan.ask_freq)][pick("[plan.ask_label], Cargo's got a bounty up", "[plan.ask_label], there's a bounty on the board")] for [lowertext(B.name)], [B.reward] credits. If anybody's got any, drop it by the Cargo desk?")
			else if(!bot.gym_scripted && prob(60))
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
	/// The bounty it's getting for.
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

/// A crate it ordered for the bounty, that's come in and stands in the bay: what's in it is known to whoever ordered it. Looked at before the
/// ordinary look (which asks round the station for one it knows of none of).
/datum/bot_goal/acquire_item_type/bounty/nearest_lawful_source(datum/bot_brain/bot)
	var/obj/structure/closet/crate/nearest
	var/nearest_dist
	for(var/obj/structure/closet/crate/C as anything in bot_instances_of(/obj/structure/closet/crate))
		if(QDELETED(C) || !isturf(C.loc) || C.z != bot.owner.z || !bot.bounty_crate_known(C) || (C.secure && C.locked))
			continue
		var/has = FALSE
		for(var/obj/item/I in C)
			if(will_do(I) && istype(I, item_type))
				has = TRUE
				break
		var/dist = get_dist(bot.owner, C)
		if(has && (!nearest || dist < nearest_dist) && can_stand_at(bot, C) && bot.can_walk_lawfully_to(C))
			nearest = C
			nearest_dist = dist
	return nearest || ..()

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
	/// Where to set it down.
	var/atom/spot
	/// What it's carrying.
	var/datum/weakref/thing

/datum/bot_goal/bounty_carry/New(obj/item/I, atom/where)
	. = ..()
	thing = WEAKREF(I)
	spot = where

/// Down in the bay
/datum/bot_goal/bounty_carry/stage

/datum/bot_goal/bounty_carry/stage/New(obj/item/I, atom/where)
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

/datum/bot_goal/bounty_carry/load/New(obj/item/I, atom/where)
	. = ..()
	target = I
	doing = "loading a bounty item on the supply shuttle"

/datum/bot_goal/bounty_carry/load/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/cargo/S = new
	var/datum/bot_step/move_to/aboard = new
	aboard.step_target = spot
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/pickup_item/bounty(), aboard, new /datum/bot_step/bounty_put_down())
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

/// The one it set off for, or another of the staged ones at its feet: any of them does for the bounty. Soap lying in the way is soap
/// underfoot (slip_on(), bot_hazards.dm), and the walk to one soap stopped short beside another, two tiles off the first, every try (the
/// full gym's "three soaps" scenario, 2026-11-29).
/datum/bot_step/pickup_item/bounty/execute(datum/bot_brain/bot)
	. = ..()
	if(. != GOAL_STEP_FAIL)
		return
	var/datum/bot_goal/bounty_carry/G = bot.current_goal
	var/datum/bot_bounty_plan/plan = GLOB.bot_bounty_plan
	if(!istype(G) || !plan)
		return
	for(var/obj/item/I in orange(1, bot.owner))
		if(isturf(I.loc) && (WEAKREF(I) in plan.staged) && bot.try_pickup_target(I, TRUE))
			bot_log(bot, "took [I] beside me for the bounty instead")
			G.target = I
			G.thing = WEAKREF(I)
			return GOAL_STEP_SUCCESS

/datum/bot_step/bounty_put_down/execute(datum/bot_brain/bot)
	var/datum/bot_goal/bounty_carry/G = bot.current_goal
	var/datum/bot_bounty_plan/plan = GLOB.bot_bounty_plan
	var/obj/item/I = istype(G) ? G.thing?.resolve() : null
	if(!plan || QDELETED(I) || !(I.loc == bot.owner || I.loc?.loc == bot.owner))
		return GOAL_STEP_FAIL
	var/loading = istype(G, /datum/bot_goal/bounty_carry/load)
	bot.human_pause(G.spot)
	if(QDELETED(I) || !bot.ready_in_hand(I))
		return GOAL_STEP_FAIL
	if(istype(G.spot, /obj/structure/table) && bot.owner.Adjacent(G.spot))
		bot.use_item_on(I, G.spot) //on to the desk, the way anything's put on one
		if(I.loc == bot.owner || (I in bot.owner.held_items))
			return GOAL_STEP_FAIL
	else if(!bot.owner.dropItemToGround(I))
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
	/// The bounty to claim at the console.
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

// ---------------------------------------------------------------------------------------------
// Doctors: a round of the station
// ---------------------------------------------------------------------------------------------
// A doctor with nobody to treat stayed in Medbay or wandered off anywhere (Medical Doctor: 13% at work, 77% between jobs over 18 shifts),
// and found the hurt only as they came past or came in. A paramedic does the other thing: walks the halls and the busy rooms with a kit,
// and sees who's hurt. Seeing is what makes them its business (knows_of_casualty(), bot_knowledge.dm): somebody who's down in a room
// nobody's looked into stays down. So every few minutes, with nobody to see to, it goes round three rooms of the station it's been
// to least lately, a look about at each, and the round's over the moment it sees somebody hurt or dead: the medical round takes it from there.

/// How many rooms to a round.
#define BOT_WARD_STOPS 3

/// Rooms a doctor doesn't make a round of: its own, where it'd be going back to, and the ones that are a danger or somebody else's.
GLOBAL_LIST_INIT(bot_ward_skip, list(/area/maintenance, /area/medical, /area/security, /area/shuttle, /area/solar, /area/ai_monitored,
	/area/tcommsat, /area/engine/supermatter, /area/mine, /area/construction, /area/space, /area/science/xenobiology, /area/science/mixing,
	/area/engine/atmos, /area/crew_quarters/toilet, /area/storage, /area/janitor, /area/lawoffice))

/// Area -> when a round last went through it: anybody's, so two doctors don't both set off for the same three rooms
GLOBAL_LIST_EMPTY(bot_ward_visited)

/datum/bot_brain
	/// Area -> when it was found not to be somewhere it can go
	var/list/wards_blocked
	/// Not another word of "anybody hurt?" at a stop before this.
	var/next_ward_call = 0
	/// Percent chance it runs the analyzer over somebody at a stop (a Bot Gym scenario says 100)
	var/ward_checkup_odds = 35

/// The rooms to go through: the ones it's been to least lately, one clear spot in each it can walk to, nearest first from where it stands.
/datum/bot_brain/proc/ward_round_stops()
	var/list/stops = list()
	if(gym_run)
		for(var/turf/T in gym_run.markers["N"]) //a scenario lays its stops out, with N
			stops += T
		return stops
	var/list/areas = list()
	for(var/area/A as anything in GLOB.sortedAreas)
		if(!(A.type in GLOB.the_station_areas) || is_type_in_list(A, GLOB.bot_ward_skip) || LAZYACCESS(wards_blocked, A) > world.time)
			continue
		areas[A] = (GLOB.bot_ward_visited[A] || 0) + rand(0, 3 MINUTES) //a little chance in who's next
	sortTim(areas, GLOBAL_PROC_REF(cmp_numeric_asc), TRUE)
	var/tries = 0
	for(var/area/A as anything in areas)
		if(length(stops) >= BOT_WARD_STOPS || tries++ >= BOT_WARD_STOPS * 4)
			break
		var/list/spots = list()
		for(var/turf/open/T in A)
			if(T.z == owner.z && !T.density && !is_blocked_turf(T, TRUE) && !(locate(/obj/machinery/door) in T))
				spots += T
		GLOB.bot_ward_visited[A] = world.time //gone to, or found to be no stop at all: not first in line next time either
		if(length(spots) < 12)
			continue //a closet of a room
		var/turf/spot = pick(spots)
		if(in_bad_air(spot) || !can_walk_lawfully_to(spot))
			LAZYSET(wards_blocked, A, world.time + 10 MINUTES)
			continue
		stops += spot
	var/list/route = list()
	var/turf/from = get_turf(owner)
	while(length(stops))
		var/turf/nearest
		for(var/turf/T as anything in stops)
			if(!nearest || get_dist(from, T) < get_dist(from, nearest))
				nearest = T
		stops -= nearest
		route += nearest
		from = nearest
	return route

/// Somebody in sight who's hurt or dead and its business: the round's over
/datum/bot_brain/proc/ward_sees_patient()
	for(var/mob/living/carbon/human/H in view(BOT_SIGHT_RANGE, owner))
		if(H == owner || QDELETED(H))
			continue
		if(H.stat == DEAD ? !bot_clonable(H) : !patient_needs_treatment(H))
			continue
		if(knows_of_casualty(H))
			return H
	return null

/datum/bot_brain
	/// Whether it's one of the doctors who goes round the station with a kit, or one who stays in Medbay (rovers_with_the_kit()): decided once
	var/roving_medic

/// Half the doctors on shift go round, at least one when there's more than one, and the rest stay in Medbay: it was
/// every one of them, and nobody home when a patient was brought in. Settled the first time it's asked, by who's already out and about, so the
/// ones that stay aren't the same each shift.
/datum/bot_brain/proc/rovers_with_the_kit()
	if(!isnull(roving_medic))
		return roving_medic
	var/doctors = 0
	var/rovers = 0
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(QDELETED(B.owner) || B.owner.stat == DEAD || B.gym_run != gym_run || !(B.work_role() in list("Medical Doctor", "Chief Medical Officer")))
			continue
		doctors++
		if(B != src && B.roving_medic)
			rovers++
	roving_medic = rovers < max(1, round(doctors / 2))
	bot_log(src, roving_medic ? "going to be the one who goes round the station with a kit" : "staying in Medbay with the sleepers")
	return roving_medic

/// Somebody hurt or down in Medbay that no doctor's seeing to: a round doesn't leave them lying while it looks in at the dormitories. In Medbay
/// they're known of (knows_of_casualty()) without being seen, and a round only came back to them when it was over.
/datum/bot_brain/proc/medbay_wants_a_doctor()
	if(gym_run)
		return FALSE
	var/list/seen_to = patients_seen_to()
	for(var/mob/living/carbon/human/H in GLOB.alive_mob_list)
		if(H == owner || H.z != owner.z || !bot_in_medbay(H) || seen_to[H] || H.bot_brain?.is_medical_job())
			continue
		if(H.stat != CONSCIOUS || patient_needs_treatment(H))
			return TRUE
	return FALSE

/datum/bot_duty/ward_round
	name = "going round the station for anybody hurt"
	jobs = list("Medical Doctor", "Chief Medical Officer")
	interval_min = 1800
	interval_max = 4200

/datum/bot_duty/ward_round/try_start(datum/bot_brain/bot)
	if(bot.state == BOT_STATE_GOAL && bot.current_goal)
		return FALSE
	if(!bot.rovers_with_the_kit())
		return FALSE //somebody's got to be in Medbay
	if(bot.owner.bot_life_sentence || bot.is_in_active_cell(bot.owner) || bot.gone_loud() || !(is_station_level(bot.owner.z) || bot.gym_run))
		return FALSE
	var/list/stops = bot.ward_round_stops()
	if(!length(stops))
		return FALSE
	bot_log(bot, "going round the station, [length(stops)] stops, for anybody hurt")
	bot_tally("ward rounds")
	return bot.assign_goal(new /datum/bot_goal/ward_round(stops))

/datum/bot_goal/ward_round
	lawful = TRUE
	doing = "going round the station looking for anybody hurt"
	/// The rooms of the round, nearest first.
	var/list/stops

/datum/bot_goal/ward_round/New(list/L)
	. = ..()
	stops = L
	target = length(L) ? L[1] : null

/datum/bot_goal/ward_round/resolve_target(datum/bot_brain/bot)
	target = length(stops) ? stops[1] : null

/datum/bot_goal/ward_round/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/robotics/S = new
	S.steps = list(new /datum/bot_step/paced/ward_stops())
	return list(S)

/datum/bot_goal/ward_round/on_success(datum/bot_brain/bot)
	bot.continue_medical_round() //whoever it found, or the rest of the medical round when nobody's hurt

/// From room to room, and a look about at each and on the way: it ends the round the moment it sees somebody it can do something for.
/datum/bot_step/paced/ward_stops
	max_clicks = 80
	/// Which stop it's on.
	var/at = 1
	/// Tries to get to this stop.
	var/tries = 0
	/// Not another look about for anybody hurt before this.
	var/next_look = 0
	/// Not another look at whether Medbay wants a doctor before this.
	var/next_back = 0
	/// Whether it has said its word ("Anyone need a doctor?") on this round.
	var/spoke = FALSE
	/// One check-up with the analyzer a round, on somebody who isn't hurt (the ones who are end the round): whether it's been done, and who it's on
	var/checked = FALSE
	/// Who it's running the analyzer over on this round.
	var/mob/living/carbon/human/checkup

/datum/bot_step/paced/ward_stops/start(datum/bot_brain/bot)
	at = 1
	tries = 0
	next_look = 0
	spoke = FALSE
	checked = FALSE
	checkup = null
	return TRUE

/datum/bot_step/paced/ward_stops/do_click(datum/bot_brain/bot)
	var/datum/bot_goal/ward_round/G = bot.current_goal
	if(!istype(G) || at > length(G.stops))
		return FALSE
	// Somebody's come into Medbay hurt while it's out: back to them
	if(world.time >= next_back)
		next_back = world.time + 5 SECONDS
		if(bot.medbay_wants_a_doctor())
			bot_log(bot, "somebody hurt in Medbay - cutting my round short")
			bot_tally("rounds cut short for Medbay")
			return FALSE
	// Mid check-up: up to them, the analyzer on them, a word
	if(checkup)
		return finish_checkup(bot)
	if(world.time >= next_look)
		next_look = world.time + 25
		bot.glance_at_items()
		var/mob/living/carbon/human/found = bot.ward_sees_patient()
		if(found)
			bot_log(bot, "saw [found] on my round - not looking any further")
			bot_tally("hurt found on a ward round")
			return FALSE
	var/turf/stop = G.stops[at]
	if(get_dist(bot.owner, stop) <= 1)
		bot.human_pause(stop)
		// A look round the room it's come to, whatever the last one was
		bot.glance_at_items()
		var/mob/living/carbon/human/here = bot.ward_sees_patient()
		if(here)
			bot_log(bot, "saw [here] on my round - not looking any further")
			bot_tally("hurt found on a ward round")
			return FALSE
		// A quick check-up on somebody stood about, with the analyzer it carries, now and then
		if(!checked && bot.find_carried_tool(/obj/item/healthanalyzer) && prob(bot.ward_checkup_odds))
			for(var/mob/living/carbon/human/H in view(BOT_SIGHT_RANGE, bot.owner))
				if(H != bot.owner && H.stat == CONSCIOUS && !H.bot_brain?.is_medical_job() && get_dist(bot.owner, H) <= 5)
					checked = TRUE
					checkup = H
					return TRUE
		// A word at the first room with company in it, now and then: what a medic going through a room says
		if(!spoke && !bot.gym_scripted && world.time >= bot.next_ward_call && prob(30))
			for(var/mob/living/carbon/human/H in view(BOT_SIGHT_RANGE, bot.owner))
				if(H != bot.owner && H.stat == CONSCIOUS && !H.bot_brain?.is_medical_job())
					spoke = TRUE
					bot.next_ward_call = world.time + 4 MINUTES
					bot_say(bot.owner, pick("Anybody hurt in here?", "Anyone need a doctor?", "Just doing my rounds. Shout if you need patching up."))
					break
		at++
		tries = 0
		wait_for = rand(15, 40)
		return TRUE
	if(bot.pursuing_kind)
		wait_for = 8
		return TRUE
	if(++tries > 3) //no way to it: on to the next
		at++
		tries = 0
		return TRUE
	bot.pursue(stop, "follow", force = TRUE)
	wait_for = 8
	return TRUE

/// Walks up to the one it picked and scans them. The ones who turn out to need a doctor are the next thing the medical round sees to.
/datum/bot_step/paced/ward_stops/proc/finish_checkup(datum/bot_brain/bot)
	var/mob/living/carbon/human/H = checkup
	var/obj/item/healthanalyzer/analyzer = bot.find_carried_tool(/obj/item/healthanalyzer)
	if(QDELETED(H) || H.stat != CONSCIOUS || !analyzer || ++tries > 12)
		checkup = null
		tries = 0
		return TRUE
	if(!bot.owner.Adjacent(H))
		if(!bot.pursuing_kind)
			bot.pursue(H, "follow", force = TRUE)
		wait_for = 8
		return TRUE
	bot.stop_pursuit()
	if(bot.use_tool_on(analyzer, H))
		bot_log(bot, "ran the analyzer over [H] on my round")
		bot_tally("check-ups")
		if(H.health < H.maxHealth * 0.95)
			bot_say(bot.owner, pick("A few bruises. Nothing to worry about.", "You've had a knock or two, but you'll live.", "Bit battered. Come by Medbay if it bothers you."))
		else
			bot_say(bot.owner, pick("All fine. Carry on.", "Clean bill of health.", "You're in good shape."))
		wait_for = rand(15, 30)
	checkup = null
	tries = 0
	return TRUE

#undef BOT_WARD_STOPS

// ---------------------------------------------------------------------------------------------
// The Detective: questioning whoever's about
// ---------------------------------------------------------------------------------------------
// A detective at a body scanned it and guessed (a scan names whoever last hit them seven times in ten, bare-handed, and three in ten
// in gloves: goals/detective.dm), though the best evidence in any case is somebody who saw it. Everybody keeps what they saw as facts
// (bot_memory.dm) and will say who did it when asked (killing_known_line()), if they're the sort to say. So after the scan the detective
// asks the people about the scene, a few words each: whoever saw it says so, the rest say they didn't, and a name from somebody who saw
// it goes on the records as the scan's would, with who said so. With nobody who saw, the scan's guess is all it has, as before.

/// Most people it asks at one scene.
#define BOT_QUESTIONS_MOST 3
/// How near it has to be to ask, a bystander's near enough: nobody shouts across a room at somebody to ask about a killing.
#define BOT_QUESTION_RANGE 5

/datum/bot_step/paced/question_witnesses
	max_clicks = 20
	/// Who it has put a question to.
	var/list/asked
	/// Who it's asking about.
	var/mob/living/carbon/human/suspect
	/// Who's told it who.
	var/mob/living/carbon/human/told_by

/datum/bot_step/paced/question_witnesses/start(datum/bot_brain/bot)
	asked = list()
	suspect = null
	told_by = null
	return TRUE

/datum/bot_step/paced/question_witnesses/do_click(datum/bot_brain/bot)
	var/mob/living/carbon/human/body = bot.current_goal?.target
	if(QDELETED(body) || suspect || length(asked) >= BOT_QUESTIONS_MOST)
		return FALSE
	// The scanner takes its time over a scan (scanner.dm sleeps three seconds a stage): it waits for the results before it says anything
	var/obj/item/detective_scanner/scanner = bot.find_carried_tool(/obj/item/detective_scanner)
	if(scanner?.scanning)
		wait_for = 2 SECONDS
		clicks++
		return TRUE
	var/mob/living/carbon/human/who
	for(var/mob/living/carbon/human/H in view(BOT_QUESTION_RANGE, bot.owner))
		if(H == bot.owner || H == body || H.stat != CONSCIOUS || (H in asked) || !H.bot_brain || H.bot_brain.gym_frozen)
			continue //somebody who's a player answers for themselves
		if(!who || get_dist(bot.owner, H) < get_dist(bot.owner, who))
			who = H
	if(!who)
		return FALSE
	asked += who
	bot.owner.face_atom(who)
	bot.human_pause(who)
	bot_say(bot.owner, pick("[who.first_name()], did you see what happened to [body.first_name()]?", "[who.first_name()], were you here? Did you see who did this?", "Excuse me, [who.first_name()]. Anything to tell me about [body.first_name()]?"))
	bot_tally("witnesses questioned")
	var/datum/bot_brain/theirs = who.bot_brain
	var/line = theirs.killing_known_line(bot.owner, "who killed [lowertext(body.real_name)]")
	if(line)
		theirs.say_after_typing(line)
		for(var/datum/bot_fact/F as anything in theirs.facts_about(body.real_name, list(BOT_FACT_KILLED), FALSE, TRUE))
			var/mob/living/carbon/human/doer = F.actor?.resolve()
			if(F.hops <= 1 && istype(doer) && doer != bot.owner && doer != body)
				suspect = doer
				told_by = who
				break
	else
		theirs.say_after_typing(pick("Didn't see anything.", "I only just got here.", "No idea what happened.", "Wasn't looking, sorry."))
	wait_for = rand(2 SECONDS, 4 SECONDS)
	clicks++
	return TRUE

/datum/bot_step/paced/question_witnesses/finish(datum/bot_brain/bot)
	var/mob/living/carbon/human/body = bot.current_goal?.target
	if(QDELETED(body))
		return GOAL_STEP_FAIL
	GLOB.bot_closed_cases[REF(body)] = TRUE
	if(suspect && !QDELETED(suspect))
		bot.report_testimony(body, suspect, told_by)
	else
		bot.report_case(body) //nobody who saw: the scan's guess
	return GOAL_STEP_SUCCESS

/// Calls in who a witness says did it: on the records for murder as a scan would put somebody, and said on the radio with who said so.
/datum/bot_brain/proc/report_testimony(mob/living/carbon/human/body, mob/living/carbon/human/suspect, mob/living/carbon/human/witness)
	var/where = get_area_name(body, TRUE)
	bot_log(src, "[witness] saw [suspect] kill [body] in [where]")
	bot_tally("cases named by a witness")
	file_murder(suspect, "[witness.real_name] told the Detective they saw them kill [body.real_name] in [where].")
	bot_say(owner, ";Security, [body.real_name] was killed in [where]. [witness.first_name()] saw it: it was [suspect.real_name]. Pick them up.")

#undef BOT_QUESTIONS_MOST
#undef BOT_QUESTION_RANGE

// ---------------------------------------------------------------------------------------------
// The Clown and the Mime: going where the crowd is
// ---------------------------------------------------------------------------------------------
// Their act (goals/civilians.dm perform) only began when somebody wandered within six tiles of one: 5% (Clown) and 2% (Mime) of a shift
// at work, 80% between jobs, over 18 shifts. A performer goes to its audience. Every few minutes, when things are quiet, it goes to
// one of the places the crew sit and talk (the bar most often, the theatre's stage, the cafeteria, the dormitories, the lounge), waits
// a little for company, and puts the act on for whoever's there: the same horn and jokes, the same invisible wall. On the theatre's stage
// with nobody in, it rehearses. Nothing here touches anybody: no pies, no peels, no one slipped (the user's rulings on griefing stand).

/// The places a performer tours and how likely each is, by what the area's called.
GLOBAL_LIST_INIT(bot_entertain_places, list("Bar" = 4, "Theatre" = 3, "Cafeteria" = 2, "Diner" = 2, "Dormitories" = 2, "Lounge" = 2,
	"Library" = 1, "Medbay" = 1, "Primary Hallway" = 1))

GLOBAL_LIST_INIT(bot_clown_rehearsals, list("practises a pratfall, carefully.", "tries out a funny walk.", "squeaks a shoe at nobody in particular.",
	"honks softly at the mirror.", "juggles, and drops one."))

/// A clear spot to put on a show in the places a performer goes to, or the scenario's own stops in an arena.
/datum/bot_brain/proc/entertain_stops()
	var/list/stops = list()
	if(gym_run)
		for(var/turf/T in gym_run.markers["E"])
			stops += T
		return stops
	// A kind of place first (the halls are one, however many of them there are), then one of that kind's rooms
	var/list/by_word = list()
	for(var/area/A as anything in GLOB.sortedAreas)
		if(!(A.type in GLOB.the_station_areas))
			continue
		for(var/word in GLOB.bot_entertain_places)
			if(findtext(bot_area_kind_name(A), word)) //bot_hangouts.dm: a bar named off its sign is still the Bar
				LAZYADD(by_word[word], A)
				break
	var/list/options = list()
	for(var/word in by_word)
		options[word] = GLOB.bot_entertain_places[word]
	var/tries = 0
	while(length(options) && tries++ < 4)
		var/word = pickweight(options)
		var/area/where = pick(by_word[word])
		by_word[word] -= where
		if(!length(by_word[word]))
			options -= word
		var/list/spots = list()
		for(var/turf/open/T in where)
			if(T.z == owner.z && !T.density && !is_blocked_turf(T, TRUE) && !(locate(/obj/machinery/door) in T))
				spots += T
		if(length(spots) < 8)
			continue
		var/turf/spot = pick(spots)
		if(in_bad_air(spot) || !can_walk_lawfully_to(spot))
			continue
		stops += spot
		break
	return stops

/datum/bot_duty/entertain
	name = "going where the crowd is"
	jobs = list("Clown", "Mime")
	pastime = TRUE //a show while the crew are dying is in poor taste, even for a clown
	interval_min = 3000
	interval_max = 6000

/datum/bot_duty/entertain/try_start(datum/bot_brain/bot)
	if(bot.state == BOT_STATE_GOAL && bot.current_goal)
		return FALSE
	if(bot.owner.bot_life_sentence || bot.is_in_active_cell(bot.owner) || bot.gone_loud() || !(is_station_level(bot.owner.z) || bot.gym_run))
		return FALSE
	if(bot.work_role() == "Clown" && !bot.find_carried_tool(/obj/item/bikehorn))
		return FALSE //no horn, no act (as the show itself says)
	var/list/stops = bot.entertain_stops()
	if(!length(stops))
		return FALSE
	var/turf/stop = stops[1]
	bot_log(bot, "off to [get_area_name(stop, TRUE)] to find an audience")
	bot_tally("entertainment tours")
	return bot.assign_goal(new /datum/bot_goal/entertain(stop))

/datum/bot_goal/entertain
	lawful = TRUE
	doing = "going to find an audience"

/datum/bot_goal/entertain/New(turf/where)
	. = ..()
	target = where

/datum/bot_goal/entertain/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/perform/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/wait_for_audience())
	return list(S)

/datum/bot_goal/entertain/on_success(datum/bot_brain/bot)
	var/datum/bot_duty/perform/show = bot_duty_of(/datum/bot_duty/perform)
	bot.continue_goal_chain(CALLBACK(show, TYPE_PROC_REF(/datum/bot_duty, try_start), bot))

/// A while stood about where they are, till somebody's in view to perform for. On the stage with nobody in, a bit of rehearsal.
/datum/bot_step/paced/wait_for_audience
	max_clicks = 10

/datum/bot_step/paced/wait_for_audience/start(datum/bot_brain/bot)
	return TRUE

/datum/bot_step/paced/wait_for_audience/do_click(datum/bot_brain/bot)
	var/datum/bot_duty/perform/show = bot_duty_of(/datum/bot_duty/perform)
	if(clicks >= 1 && show.find_audience(bot))
		return FALSE //somebody's there: the show goes on from here
	bot.idle_fidget() //a look round at who's about, as anybody stood waiting does
	if(findtext(get_area_name(bot.owner, TRUE), "Theatre") && !(clicks % 3))
		bot.owner.emote("me", EMOTE_VISIBLE, bot.owner.mind?.miming ? pick(GLOB.bot_mime_acts) : pick(GLOB.bot_clown_rehearsals), TRUE)
		bot_tally("rehearsals")
	wait_for = rand(3 SECONDS, 5 SECONDS)
	clicks++
	return TRUE

// ---------------------------------------------------------------------------------------------
// The Detective: writing it up
// ---------------------------------------------------------------------------------------------
// The forensic scanner keeps a log of everything it's scanned, and prints it as a paper report with the use-in-hand button
// (scanner.dm attack_self(), ten seconds to print). A detective who's closed a case does that, and leaves the report on the desk in Security
// for whoever wants it: what a person does with a record, instead of carrying it about or leaving it in the scanner for good.

/// Off to print what it's scanned and leave it in Security: TRUE if it set off.
/datum/bot_brain/proc/file_forensic_report()
	var/obj/item/detective_scanner/scanner = find_carried_tool(/obj/item/detective_scanner)
	if(!scanner || !length(scanner.log) || scanner.scanning || state != BOT_STATE_WANDER || current_goal)
		return FALSE
	if(!nearest_desk_in(/area/security))
		return FALSE //nowhere to leave it: the scanner keeps its log
	return assign_goal(new /datum/bot_goal/forensic_report(scanner))

/datum/bot_goal/forensic_report
	lawful = TRUE
	doing = "writing up a case"
	/// The forensic scanner with the log to write up.
	var/obj/item/detective_scanner/scanner
	/// The paper report it printed.
	var/datum/weakref/report

/datum/bot_goal/forensic_report/New(obj/item/detective_scanner/S)
	. = ..()
	scanner = S

/datum/bot_goal/forensic_report/resolve_target(datum/bot_brain/bot)
	target = QDELETED(scanner) ? null : bot.nearest_desk_in(/area/security)

/datum/bot_goal/forensic_report/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/paced/print_report(), new /datum/bot_step/move_to(), new /datum/bot_step/leave_report())
	return list(S)

/datum/bot_goal/forensic_report/on_give_up(datum/bot_brain/bot)
	scanner = null

/datum/bot_goal/forensic_report/on_success(datum/bot_brain/bot)
	scanner = null

/// The scanner's button, and a wait for the paper to come out of it: it lands in a hand, or on the floor at its feet.
/datum/bot_step/paced/print_report
	max_clicks = 4

/datum/bot_step/paced/print_report/start(datum/bot_brain/bot)
	var/datum/bot_goal/forensic_report/G = bot.current_goal
	return istype(G) && !QDELETED(G.scanner) && length(G.scanner.log) && !G.scanner.scanning

/datum/bot_step/paced/print_report/do_click(datum/bot_brain/bot)
	var/datum/bot_goal/forensic_report/G = bot.current_goal
	if(!istype(G) || QDELETED(G.scanner))
		return FALSE
	switch(clicks)
		if(0)
			if(!bot.toggle_in_hand(G.scanner))
				return FALSE
			wait_for = 11 SECONDS //it prints in ten
			clicks++
			return TRUE
		if(1)
			var/obj/item/paper/found
			for(var/obj/item/paper/P in bot.owner.held_items)
				found = P
				break
			if(!found)
				found = locate(/obj/item/paper) in get_turf(bot.owner)
			if(!found)
				return FALSE
			if(isturf(found.loc) && !bot.try_pickup_target(found, TRUE))
				return FALSE
			G.report = WEAKREF(found)
			bot_log(bot, "printed [found] off the scanner")
			bot_tally("forensic reports printed")
			wait_for = rand(5, 15)
			clicks++
			return TRUE
	return FALSE

/datum/bot_step/paced/print_report/finish(datum/bot_brain/bot)
	var/datum/bot_goal/forensic_report/G = bot.current_goal
	return (istype(G) && G.report?.resolve()) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/// Down on the desk with a click, the way anything's put on a table, and a word.
/datum/bot_step/leave_report/execute(datum/bot_brain/bot)
	var/datum/bot_goal/forensic_report/G = bot.current_goal
	var/obj/item/paper/P = istype(G) ? G.report?.resolve() : null
	var/atom/where = G?.target
	if(QDELETED(P) || QDELETED(where) || !bot.owner.Adjacent(where) || !bot.ready_in_hand(P))
		return GOAL_STEP_FAIL
	bot.human_pause(where)
	bot.use_item_on(P, where)
	if(P.loc == bot.owner || (P in bot.owner.held_items))
		return GOAL_STEP_FAIL //it's still in the hand: the desk wouldn't take it
	bot_log(bot, "left [P] on the desk in [get_area_name(where, TRUE)]")
	bot_tally("forensic reports filed")
	bot.leave_case_photos(where) //goals/hop_extras.dm
	bot_say(bot.owner, pick("Left the forensic report on the desk for Security.", "Case notes are on the desk, if anybody wants them.", "Report's on the desk. Prints and all."))
	return GOAL_STEP_SUCCESS

// ---------------------------------------------------------------------------------------------
// The Lawyer: Security answers
// ---------------------------------------------------------------------------------------------
// The Lawyer's call to the Warden about a client (goals/quiet_jobs.dm advise_client) went out on the radio and nobody ever answered it,
// so every visit ended in a line to nobody. Whoever's in charge of the brig hears it (the Warden, else the Head of Security, else an
// officer), and answers a few seconds on in its own way: a major charge is staying where it is, a strict one says the sentence stands,
// an easy-going one says they'll look at the file. It's an answer, not a release: nothing about the cell's timer changes (a timer ended
// early flushes the cell's trapdoor, bot_law.dm), and Space Law's sentences are the rulings'.

/// Who answers for the brig, if anybody's on the level to.
/proc/bot_brig_answerer(mob/living/carbon/human/lawyer)
	var/datum/bot_brain/best
	var/best_rank = 0
	for(var/datum/bot_brain/B as anything in GLOB.bot_security_brains)
		if(QDELETED(B) || QDELETED(B.owner) || B.owner.stat != CONSCIOUS || B.owner.z != lawyer.z || B.owner == lawyer || !B.radio_works() || B.gym_run != lawyer.bot_brain?.gym_run)
			continue
		var/rank = B.work_role() == "Warden" ? 3 : (B.work_role() == "Head of Security" ? 2 : 1)
		if(rank > best_rank)
			best = B
			best_rank = rank
	return best

/// The answer to a plea for a client. Said on the radio a few seconds after the plea.
/proc/bot_lawyer_plea(mob/living/carbon/human/lawyer, mob/living/carbon/human/client)
	var/datum/bot_brain/answerer = bot_brig_answerer(lawyer)
	if(!answerer)
		return
	addtimer(CALLBACK(GLOBAL_PROC, GLOBAL_PROC_REF(bot_answer_the_lawyer), WEAKREF(answerer.owner), WEAKREF(lawyer), WEAKREF(client)), rand(4 SECONDS, 8 SECONDS))

/// A Security officer's answer to a lawyer's radio call about a client, a few seconds after it (the weakrefs are of the answerer, the
/// lawyer and the client).
/proc/bot_answer_the_lawyer(datum/weakref/answerer_ref, datum/weakref/lawyer_ref, datum/weakref/client_ref)
	var/mob/living/carbon/human/answerer = answerer_ref.resolve()
	var/mob/living/carbon/human/lawyer = lawyer_ref.resolve()
	var/mob/living/carbon/human/client = client_ref.resolve()
	if(QDELETED(answerer) || QDELETED(lawyer) || QDELETED(client) || answerer.stat != CONSCIOUS || !answerer.bot_brain)
		return
	var/datum/bot_wanted/W = bot_get_wanted_entry(client)
	var/datum/bot_brain/B = answerer.bot_brain
	var/line
	if(W && W.severity >= BOT_CRIME_MAJOR)
		line = pick("That's a serious charge, counsel. [client.first_name()] stays where they are.", "Not on that charge, counsel. Murder and the like aren't negotiable.", "No. It's a major crime, and the sentence stands.")
	else if(B.strictness >= 0.6)
		line = pick("The sentence stands, counsel. Take it up with the Captain if you like.", "[client.first_name()] should've thought of that before. They stay for their time.", "Noted, counsel. It doesn't change anything.")
	else
		line = pick("Fair enough, counsel. I'll look at the file.", "All right, I'll go over [client.first_name()]'s case. No promises.", "Noted. I'll see what the record says.")
	bot_log(B, "answered the Lawyer about [client]: [line]")
	bot_tally("lawyer's pleas answered")
	bot_say(answerer, ";" + line)

// ---------------------------------------------------------------------------------------------
// The Detective: a fight that didn't kill anybody
// ---------------------------------------------------------------------------------------------
// Only a death was a case (goals/detective.dm): somebody beaten up and put on the records for assault was nobody's work but the officers',
// who arrest whoever they saw. A detective takes it up: goes to the one who was hurt, takes their statement (what they say they saw,
// out of what they know: bot_memory.dm), runs the scanner over them for what the other party left, and writes it up for Security as it
// does a body. What the statement says matches the file or it doesn't, and the Detective says which.

/// Cases it has taken up: REF(the wanted entry)
GLOBAL_LIST_EMPTY(bot_worked_cases)
/// How long after an assault went on the records it's still one to take up.
#define BOT_ASSAULT_CASE_LIFE (15 MINUTES)

/// A violent charge on the records with a living victim it can walk to, that nobody's taken up: list(the entry, the victim).
/datum/bot_brain/proc/find_unworked_assault()
	for(var/datum/weakref/ref as anything in GLOB.bot_security_wanted)
		var/datum/bot_wanted/W = GLOB.bot_security_wanted[ref]
		if(!W?.victim || W.severity >= BOT_CRIME_MURDER || !bot_crime_is_violent(W.crime) || GLOB.bot_worked_cases[REF(W)])
			continue
		if(world.time > W.time_reported + BOT_ASSAULT_CASE_LIFE)
			continue
		var/mob/living/carbon/human/victim = W.victim.resolve()
		var/mob/living/carbon/human/suspect = ref.resolve()
		if(QDELETED(victim) || victim.stat == DEAD || victim == owner || suspect == owner || !victim.bot_brain)
			continue
		if(gym_run ? get_area(victim) != get_area(owner) : victim.z != owner.z)
			continue
		if(!can_walk_lawfully_to(victim))
			continue
		return list(W, victim)
	return null

/datum/bot_goal/work_assault
	lawful = TRUE
	exclusive = TRUE
	doing = "taking a statement"
	/// The wanted list's entry for the assault.
	var/datum/bot_wanted/entry

/datum/bot_goal/work_assault/New(datum/bot_wanted/W, mob/living/carbon/human/victim)
	. = ..()
	entry = W
	target = victim

/datum/bot_goal/work_assault/resolve_target(datum/bot_brain/bot)
	var/mob/living/carbon/human/victim = target
	if(QDELETED(victim) || victim.stat == DEAD)
		target = null

/datum/bot_goal/work_assault/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/take_statement())
	return list(S)

/datum/bot_goal/work_assault/on_success(datum/bot_brain/bot)
	bot.continue_goal_chain(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, file_forensic_report))) //what it scanned, written up and left in Security

/datum/bot_goal/work_assault/on_give_up(datum/bot_brain/bot)
	if(entry)
		GLOB.bot_worked_cases[REF(entry)] = TRUE //not somewhere it can get to, as it turns out

/// A word with the victim, the scanner over them, and what they say.
/datum/bot_step/paced/take_statement
	max_clicks = 14
	/// What the victim told it.
	var/datum/bot_fact/account

/datum/bot_step/paced/take_statement/start(datum/bot_brain/bot)
	account = null
	return bot.owner.Adjacent(bot.current_goal?.target)

/datum/bot_step/paced/take_statement/do_click(datum/bot_brain/bot)
	var/datum/bot_goal/work_assault/G = bot.current_goal
	var/mob/living/carbon/human/victim = G?.target
	if(!istype(G) || QDELETED(victim) || victim.stat == DEAD || !bot.owner.Adjacent(victim) || !victim.bot_brain)
		return FALSE
	var/obj/item/detective_scanner/scanner = bot.find_carried_tool(/obj/item/detective_scanner)
	switch(clicks)
		if(0)
			bot.owner.face_atom(victim)
			bot.human_pause(victim)
			bot_say(bot.owner, pick("[victim.first_name()], I'm told you were attacked. Mind telling me what happened?", "[victim.first_name()], I'm looking into the attack on you. What can you tell me?"))
			bot_tally("statements taken")
			wait_for = rand(2 SECONDS, 3 SECONDS)
		if(1)
			// What they say: what they saw of it, if they did
			for(var/datum/bot_fact/F as anything in victim.bot_brain.facts_about(victim.real_name, list(BOT_FACT_ATTACKED, BOT_FACT_KILLED), FALSE, TRUE))
				if(!F.hops)
					account = F
					break
			if(account)
				victim.bot_brain.say_after_typing(pick("It was [account.actor_name]. In [account.place].", "[account.actor_name] went for me, in [account.place].", "[account.actor_name]. I saw them do it."))
			else
				victim.bot_brain.say_after_typing(pick("I didn't see who it was.", "Everything's a blur, sorry.", "I don't know who, I wasn't looking."))
			wait_for = rand(2 SECONDS, 3 SECONDS)
		if(2)
			if(scanner && !scanner.scanning)
				bot.use_tool_on(scanner, victim)
			wait_for = 2 SECONDS
		if(3 to 12)
			if(!scanner?.scanning)
				return FALSE //the scanner's done
			wait_for = 2 SECONDS
		else
			return FALSE
	clicks++
	return TRUE

/datum/bot_step/paced/take_statement/finish(datum/bot_brain/bot)
	var/datum/bot_goal/work_assault/G = bot.current_goal
	if(!istype(G))
		return GOAL_STEP_FAIL
	GLOB.bot_worked_cases[REF(G.entry)] = TRUE
	var/mob/living/carbon/human/victim = G.target
	if(!QDELETED(victim) && account)
		var/datum/weakref/suspect_ref
		for(var/datum/weakref/ref as anything in GLOB.bot_security_wanted)
			if(GLOB.bot_security_wanted[ref] == G.entry)
				suspect_ref = ref
				break
		var/mob/living/carbon/human/suspect = suspect_ref?.resolve()
		if(suspect && account.actor?.resolve() == suspect)
			bot_say(bot.owner, ";Security, I've had [victim.first_name()]'s statement on the assault. It was [suspect.real_name], as on the file.")
		else
			bot_say(bot.owner, ";Security, [victim.first_name()] says it was [account.actor_name]. That's not who's on the file.")
	return GOAL_STEP_SUCCESS

#undef BOT_ASSAULT_CASE_LIFE

// ---------------------------------------------------------------------------------------------
// Cargo: what the station's short of
// ---------------------------------------------------------------------------------------------
// With nothing asked for, Cargo ordered a staple at random out of seven (goals/cargo.dm): metal for a silo with twenty tonnes of it and
// medical supplies for a Medbay whose machine was full. A QM looks at what's running out first. The silo (what every lathe on the station
// draws on) and Medbay's vending machine are the two the game keeps a count of that it can read the way a person reads the screen on them.

/// Medbay's own machine, stocked with bandages and ointment: low when there's hardly any left of what it patches people up with.
#define BOT_MEDBAY_STOCK_LOW 6

/// Whether the medical vending machine has next to no bruise packs, ointment and the like left
/datum/bot_brain/proc/medical_stock_low()
	var/found = FALSE
	for(var/obj/machinery/vending/medical/V as anything in bot_instances_of(/obj/machinery/vending/medical))
		if(QDELETED(V) || V.z != owner.z || (gym_run && get_area(V) != get_area(owner)))
			continue
		found = TRUE
		var/stock = 0
		for(var/datum/data/vending_product/R in V.product_records)
			if(ispath(R.product_path, /obj/item/stack/medical))
				stock += R.amount
		if(stock >= BOT_MEDBAY_STOCK_LOW)
			return FALSE
	return found

/// How much a staple crate is wanted: four times as much where the station's running short of what's in it, as it is anywhere else.
/datum/bot_brain/proc/staple_need(datum/supply_pack/P)
	if(istype(P, /datum/supply_pack/materials/metal50))
		return (MAT_METAL in materials_short_in_silo(list(MAT_METAL))) ? 4 : 1
	if(istype(P, /datum/supply_pack/materials/glass50))
		return (MAT_GLASS in materials_short_in_silo(list(MAT_GLASS))) ? 4 : 1
	if(istype(P, /datum/supply_pack/medical/supplies))
		return medical_stock_low() ? 4 : 1
	return 1

#undef BOT_MEDBAY_STOCK_LOW

// ---------------------------------------------------------------------------------------------
// Security: a walk round the public halls
// ---------------------------------------------------------------------------------------------
// Security Officers were the most numerous jobs with nothing to do: 22 of them over 18 shifts, at work 20% of the time and between jobs
// 67%. Their wandering was only weighted toward Security, the Brig and the halls (GLOB.bot_department_keywords): no officer ever went
// *on a patrol*, which is what an officer in a quiet shift does: walk the halls and the rooms people gather in, look about, stop and have
// a word. Crime gets witnessed where people are (the reflexes that make an officer notice it already run on every step of a walk,
// keep_an_eye_out(), bot_witness.dm), so a patrol is also where an officer's eyes are put to use.
// In a quiet shift only: not at red alert, or with crew dying (station_in_trouble()), when the officers have their own work, and an
// officer on one still answers a call (it's a goal like any other).

/// Where an officer's patrol goes, by what the area's called.
GLOBAL_LIST_INIT(bot_patrol_places, list("Hallway", "Dormitories", "Cafeteria", "Diner", "Bar", "Lounge", "Library", "Locker Room", "Cargo Office", "Medbay", "Atrium"))

/// Area -> when a patrol last went through it, anybody's
GLOBAL_LIST_EMPTY(bot_patrol_visited)

/datum/bot_brain
	/// Rooms it found it couldn't walk to: not looked at again for a while.
	var/list/patrol_blocked

/// The places on a round: the least recently looked in of the halls and common rooms, one spot in each that it can walk to by its own
/// doors and air, nearest first. A Bot Gym scenario lays them out with N.
/datum/bot_brain/proc/patrol_stops()
	var/list/stops = list()
	if(gym_run)
		for(var/turf/T in gym_run.markers["N"])
			stops += T
		return stops
	var/list/areas = list()
	for(var/area/A as anything in GLOB.sortedAreas)
		if(!(A.type in GLOB.the_station_areas) || LAZYACCESS(patrol_blocked, A) > world.time || istype(A, /area/maintenance))
			continue
		for(var/word in GLOB.bot_patrol_places)
			if(findtext(bot_area_kind_name(A), word)) //bot_hangouts.dm
				areas[A] = (GLOB.bot_patrol_visited[A] || 0) + rand(0, 3 MINUTES)
				break
	sortTim(areas, GLOBAL_PROC_REF(cmp_numeric_asc), TRUE)
	var/tries = 0
	for(var/area/A as anything in areas)
		if(length(stops) >= 3 || tries++ >= 12)
			break
		var/list/spots = list()
		for(var/turf/open/T in A)
			if(T.z == owner.z && !T.density && !is_blocked_turf(T, TRUE) && !(locate(/obj/machinery/door) in T))
				spots += T
		GLOB.bot_patrol_visited[A] = world.time
		if(length(spots) < 8)
			continue
		var/turf/spot = pick(spots)
		if(in_bad_air(spot) || !can_walk_lawfully_to(spot))
			LAZYSET(patrol_blocked, A, world.time + 10 MINUTES)
			continue
		stops += spot
	var/list/route = list()
	var/turf/from = get_turf(owner)
	while(length(stops))
		var/turf/nearest
		for(var/turf/T as anything in stops)
			if(!nearest || get_dist(from, T) < get_dist(from, nearest))
				nearest = T
		stops -= nearest
		route += nearest
		from = nearest
	return route

/datum/bot_duty/patrol
	name = "patrolling the halls"
	jobs = list("Security Officer", "Detective") //the Detective's at work 13% and between jobs 78%, and walks the halls looking for what it can find as much as an officer does
	interval_min = 2400
	interval_max = 5400

/datum/bot_duty/patrol/try_start(datum/bot_brain/bot)
	if(bot.state == BOT_STATE_GOAL && bot.current_goal)
		return FALSE
	if(bot.owner.bot_life_sentence || bot.is_in_active_cell(bot.owner) || bot.gone_loud() || !(is_station_level(bot.owner.z) || bot.gym_run))
		return FALSE
	if(bot.station_in_trouble() || bot.arrest_suspect || bot.owner.handcuffed || bot.owner.health < bot.owner.maxHealth * 0.7)
		return FALSE //there's work, or it's hurt: a stroll's not what it's for
	var/list/stops = bot.patrol_stops()
	if(!length(stops))
		return FALSE
	bot_log(bot, "going on patrol, [length(stops)] stops")
	bot_tally("patrols")
	return bot.assign_goal(new /datum/bot_goal/patrol(stops))

/datum/bot_goal/patrol
	lawful = TRUE
	doing = "on patrol"
	/// The places of the round, nearest first.
	var/list/stops

/datum/bot_goal/patrol/New(list/L)
	. = ..()
	stops = L
	target = length(L) ? L[1] : null

/datum/bot_goal/patrol/resolve_target(datum/bot_brain/bot)
	target = length(stops) ? stops[1] : null

/datum/bot_goal/patrol/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/robotics/S = new
	S.steps = list(new /datum/bot_step/paced/patrol_stops_of_the_halls())
	return list(S)

/// Room to room: a stop at each, a look round and the odd word.
/datum/bot_step/paced/patrol_stops_of_the_halls
	max_clicks = 80
	/// Which stop it's on.
	var/at = 1
	/// Tries to get to this one.
	var/tries = 0

/datum/bot_step/paced/patrol_stops_of_the_halls/start(datum/bot_brain/bot)
	at = 1
	tries = 0
	return TRUE

/datum/bot_step/paced/patrol_stops_of_the_halls/do_click(datum/bot_brain/bot)
	var/datum/bot_goal/patrol/G = bot.current_goal
	if(!istype(G) || at > length(G.stops))
		return FALSE
	var/turf/stop = G.stops[at]
	if(get_dist(bot.owner, stop) <= 1)
		bot.human_pause(stop)
		bot.glance_at_items()
		bot_tally("patrol stops")
		// Somebody about: a nod, and now and then a word. Nobody: just a look
		if(!bot.gym_scripted && prob(20) && (locate(/mob/living/carbon/human) in view(4, bot.owner)))
			bot_say(bot.owner, pick("All quiet here.", "Evening.", "Everything all right in here?", "Nothing to report."))
		at++
		tries = 0
		wait_for = rand(20, 60)
		return TRUE
	if(bot.pursuing_kind)
		wait_for = 8
		return TRUE
	if(++tries > 3)
		at++
		tries = 0
		return TRUE
	bot.pursue(stop, "follow", force = TRUE)
	wait_for = 8
	return TRUE

#undef BOT_BOUNTY_MOST
#undef BOT_BOUNTY_LIFE
#undef BOT_BOUNTY_LOOK_GAP
#undef BOT_BOUNTY_HOLD
#undef BOT_BOUNTY_KEEP
#undef BOT_BOUNTY_ASK_WAIT
