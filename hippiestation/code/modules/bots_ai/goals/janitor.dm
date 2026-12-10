// Janitor: keeps the station clean the way a player janitor does it - a mop in one hand and a bucket of
// water in the other, working outwards from wherever it is. Blood, vomit and oil before plain dirt; dead
// light tubes swapped with the light replacer; galoshes from the JaniDrobe first, so it doesn't go over
// on its own wet floor (without them it walks over what it has mopped, and runs everywhere else).
//
// The mechanics, all the player's own clicks:
//  - mop on bucket wets it 5u a click (bucket/attackby()); the bucket fills 20u a click at a water tank
//    or sink (the botanist's fill_bucket goal, goals/tend_hydroponics.dm)
//  - mop on a floor tile is a 1.5s do_after and clears every cleanable on it, for 1u of water
//    (mop/afterattack() -> clean())
//  - light replacer on a dead fixture swaps the tube (light/attackby() -> ReplaceLight())
//
// One thing peculiar to this server: a mop carrying 4u or more leaves a puddle of its own water behind
// (hippie chemistry turns it into a "chemicals" decal, reagents.dm handle_state_change()). That isn't a
// mess - bot_is_mess() doesn't count a puddle of plain water or cleaner.
//
// How a Janitor comes to do this: /datum/bot_duty/janitor (BOT_DUTY_WORK, run by run_duties() from handle_wander(), bot_brain.dm) starts
// with the gear (the JaniDrobe, once), then picks the worst mess it knows of that it can walk to (pick_mess(): blood and the like first),
// a dead light, or goes on a round of the halls and departments (start_janitor_patrol()) to find some. Each job chains the next
// (continue_janitor_round()). A call for the janitor over the radio (bot_requests.dm) puts a place on the list ahead of the rest.

/// How far from itself (tiles) a janitor looks for mess, dead lights, water and kit.
#define BOT_JANITOR_REACH 60
/// Stains and fixtures a janitor keeps track of at most (the oldest go first)
#define BOT_MESS_SEEN_MAX 200
/// How many places a round of the station looks in.
#define BOT_JANITOR_PATROL_STOPS 4
/// Tiles mopped in one stop before looking up again.
#define BOT_MOP_TILES_PER_STOP 8

/datum/bot_brain
	/// Turf (a mess on it) or light fixture -> world.time before it's worth another try.
	var/list/janitor_blocked
	/// Area -> until when this janitor knows it can walk there (pick_mess()).
	var/list/janitor_open_areas
	/// When to next think about the JaniDrobe.
	var/janitor_wardrobe_retry = 0
	/// Until when it's still working out the way to the JaniDrobe (the janitor duty's try_start()): a time, so a search that never came
	/// back (a runtime) can't hold the duty up for good.
	var/janitor_wardrobe_looking = 0
	/// Until when it's known there's no water to be had for the mop (janitor_has_water()).
	var/janitor_dry_until = 0
	/// Until when it's known there's no mop it can get to (janitor_can_get_mop()).
	var/janitor_no_mop_until = 0
	/// Area -> when the janitor last stopped in it on its rounds (janitor_patrol_stops()).
	var/list/janitor_patrolled
	/// When it next goes round the halls looking for something to clean, if there's nothing it knows of.
	var/janitor_next_patrol = 0
	/// Where it has stopped on its last few rounds, so the next ones go elsewhere.
	var/list/janitor_recent_stops
	/// Tiles this janitor has mopped clean, for the Bot Shift report.
	var/tiles_mopped = 0
	/// Dead light tubes it has swapped, for the Bot Shift report.
	var/lights_replaced = 0

/// Whether this bot cleans the station: a Janitor, or one covering for one (work_role(), bot_hopping.dm).
/datum/bot_brain/proc/is_janitor_job()
	return work_role() == "Janitor"

// ---------------------------------------------------------------------------------------------
// What it knows of
// ---------------------------------------------------------------------------------------------
// The janitor found every stain and dead tube in sixty tiles whether it had been near them or not, through bot_instances_of(): the same
// as items and the casualties before them (bot_knowledge.dm). A player janitor mops what it has walked past, what it's been radioed
// about ("janitor needed in the mech bay", bot_requests.dm), and what it can see now.

/// Mess and dead lights it has seen (weakref -> TRUE): they stay known until they're mopped up or replaced
/datum/bot_brain
	/// Weakrefs of the mess and dead lights it has seen, known till they're mopped or replaced (knows_of_mess()).
	var/list/mess_seen

/// A Bot Gym arena's janitor knows what a scenario laid out, as ever, unless the scenario sets strict_mess
/datum/bot_scenario
	/// A scenario's janitor knows only what it has seen, as on the station, and not everything laid out in its arena.
	var/strict_mess = FALSE

/// Whether this janitor knows of that stain or dead fixture: in sight now (and then remembered), seen before and still there, or somewhere
/// it was asked to come.
/datum/bot_brain/proc/knows_of_mess(atom/A)
	if(GLOB.bot_knowledge_off || QDELETED(A))
		return TRUE
	if(gym_run && !gym_run.strict_mess)
		return TRUE
	var/datum/weakref/ref = WEAKREF(A)
	if(ref in mess_seen)
		return TRUE
	if(janitor_called_to && world.time < janitor_called_until && get_dist(A, janitor_called_to) <= 7)
		return TRUE
	if(get_dist(owner, A) <= BOT_SIGHT_RANGE && (A in view(BOT_SIGHT_RANGE, owner)))
		if(length(mess_seen) >= BOT_MESS_SEEN_MAX)
			mess_seen.Cut(1, 2) //the oldest goes
		LAZYSET(mess_seen, ref, TRUE)
		return TRUE
	return FALSE

/// Whether A is on this level, within BOT_JANITOR_REACH of `from` (itself by default), and for a Bot Gym bot in its own arena.
/datum/bot_brain/proc/janitor_in_reach(atom/A, atom/from)
	if(!A || QDELETED(A) || A.z != owner.z || get_dist(from || owner, A) > BOT_JANITOR_REACH)
		return FALSE
	return !gym_run || get_area(A) == get_area(owner) //a Bot Gym bot only sees to its own arena

/// Whether it's wearing shoes that don't slip (galoshes).
/datum/bot_brain/proc/has_noslip_shoes()
	var/obj/item/clothing/shoes/S = owner.shoes
	return istype(S) && (S.clothing_flags & NOSLIP)

// ---------------------------------------------------------------------------------------------
// What needs doing
// ---------------------------------------------------------------------------------------------

/// Whether a cleanable is something to mop up, rather than the water a mop left behind.
/proc/bot_is_mess(obj/effect/decal/cleanable/C)
	if(QDELETED(C) || !isopenturf(C.loc))
		return FALSE
	if(istype(C, /obj/effect/decal/cleanable/chempile))
		for(var/datum/reagent/R in C.reagents?.reagent_list)
			if(!istype(R, /datum/reagent/water) && !istype(R, /datum/reagent/space_cleaner))
				return TRUE
		return FALSE
	return TRUE

/// 3 for what nobody wants to walk through, 1 for the dirt that's always there, 2 for the rest.
/proc/bot_mess_priority(obj/effect/decal/cleanable/C)
	if(istype(C, /obj/effect/decal/cleanable/blood) || istype(C, /obj/effect/decal/cleanable/xenoblood) || istype(C, /obj/effect/decal/cleanable/vomit) \
		|| istype(C, /obj/effect/decal/cleanable/oil) || istype(C, /obj/effect/decal/cleanable/robot_debris) || istype(C, /obj/effect/decal/cleanable/chempile) \
		|| istype(C, /obj/effect/decal/cleanable/insectguts) || istype(C, /obj/effect/decal/cleanable/greenglow))
		return 3
	if(istype(C, /obj/effect/decal/cleanable/dirt) || istype(C, /obj/effect/decal/cleanable/cobweb))
		return 1
	return 2

/// Whether there's mess to mop on this tile (bot_is_mess()).
/datum/bot_brain/proc/turf_has_mess(turf/T)
	for(var/obj/effect/decal/cleanable/C in T)
		if(bot_is_mess(C))
			return TRUE
	return FALSE

/// The mess to see to next: the worst first, the nearest among equals. Plain dirt in the maintenance tunnels is left
/// where it is - nobody mops maintenance.
/datum/bot_brain/proc/pick_mess()
	var/list/messes = list() //mess -> score
	for(var/obj/effect/decal/cleanable/C as anything in bot_instances_of(/obj/effect/decal/cleanable))
		if(!bot_is_mess(C) || !janitor_in_reach(C) || !knows_of_mess(C))
			continue
		var/turf/T = C.loc
		var/area/A = T.loc
		if(LAZYACCESS(janitor_blocked, T) > world.time || LAZYACCESS(janitor_blocked, A) > world.time || taken_by_another(C))
			continue
		var/priority = bot_mess_priority(C)
		if(priority == 1 && !gym_run && findtext(A.name, "Maintenance"))
			continue
		var/score = priority * 40 - get_dist(owner, T)
		// Somebody asked for the janitor over there (bot_requests.dm): that one first.
		if(janitor_called_to && world.time < janitor_called_until && get_dist(T, janitor_called_to) <= 7)
			score += 400
		messes[C] = score
	// The worst one there's a way to. A stain behind a door this ID doesn't open is somebody else's to see to, and
	// the janitor's ID opens very few: 86 mops in a shift were abandoned at the door of Medbay, Toxins or the mining dock.
	var/tries = 0
	while(length(messes) && tries++ < 4)
		var/obj/effect/decal/cleanable/best
		for(var/obj/effect/decal/cleanable/C as anything in messes)
			if(!best || messes[C] > messes[best])
				best = C
		messes -= best
		var/area/where = get_area(best)
		// Maintenance is one area in pieces, a door its ID doesn't open between them: a stain there gets a route search of its own.
		// One way into Port Maintenance had every stain in it taken for one there was a way to, 22 mops given up in a batch.
		var/in_pieces = istype(where, /area/maintenance)
		if(!in_pieces && LAZYACCESS(janitor_open_areas, where) > world.time)
			return best
		if(can_walk_lawfully_to(best))
			if(!in_pieces)
				LAZYSET(janitor_open_areas, where, world.time + 3 MINUTES) //a route search for each of its stains would be a waste
			return best
		LAZYSET(janitor_blocked, in_pieces ? get_turf(best) : where, world.time + 10 MINUTES)
	return null

/// A light fixture with a dead, broken or missing tube that the replacer can do something about.
/datum/bot_brain/proc/pick_dead_light()
	var/obj/item/lightreplacer/replacer = find_carried_tool(/obj/item/lightreplacer)
	if(!replacer || replacer.uses <= 0)
		return null
	var/list/dead = list() //fixture -> how far off
	for(var/obj/machinery/light/L as anything in bot_instances_of(/obj/machinery/light))
		if(L.status == LIGHT_OK || !janitor_in_reach(L) || LAZYACCESS(janitor_blocked, L) > world.time || LAZYACCESS(janitor_blocked, get_area(L)) > world.time || taken_by_another(L) || !knows_of_mess(L))
			continue
		dead[L] = get_dist(owner, L)
	// The nearest there's a way to. A dark room behind a door this ID doesn't open is somebody else's to see to:
	// the nearest dead tube as the crow flies used to be in the Toxins lab or out on the AI satellite, every time.
	var/tries = 0
	while(length(dead) && tries++ < 4)
		var/obj/machinery/light/nearest
		for(var/obj/machinery/light/L as anything in dead)
			if(!nearest || dead[L] < dead[nearest])
				nearest = L
		dead -= nearest
		if(can_walk_lawfully_to(nearest))
			return nearest
		LAZYSET(janitor_blocked, get_area(nearest), world.time + 10 MINUTES)
	return null

/// What this janitor still wants out of the JaniDrobe, as product types.
/datum/bot_brain/proc/janitor_wardrobe_wants()
	. = list()
	if(!has_noslip_shoes() && !find_carried_tool(/obj/item/clothing/shoes/galoshes))
		. += /obj/item/clothing/shoes/galoshes
	if(!find_carried_tool(/obj/item/lightreplacer))
		. += /obj/item/lightreplacer

/// The JaniDrobe to gear up at: the nearest there's a way to, anywhere on this level. A janitor knows where its own closet is. It was
/// looked for only within sixty tiles (BOT_JANITOR_REACH, how far it looks for mess), and a janitor off the arrivals shuttle was
/// further than that: none found, and the next look five minutes on. Until then it mopped at a walk with no galoshes, and went over
/// on its own wet floor (batches bm3_pairO/Q, 2026-11-28: galoshes on 5.4 to 16 minutes in for 10 of 12 janitors, up to 62 mop jobs
/// before them, up to 32 slips a shift).
/datum/bot_brain/proc/find_janidrobe(list/wanted)
	var/list/by_dist = list()
	for(var/obj/machinery/vending/wardrobe/jani_wardrobe/V as anything in bot_instances_of(/obj/machinery/vending/wardrobe/jani_wardrobe))
		if(QDELETED(V) || V.z != owner.z || (gym_run && get_area(V) != get_area(owner)))
			continue
		if(V.panel_open || (V.stat & (BROKEN|NOPOWER)) || !length(vendor_stock(V, wanted)))
			continue
		by_dist[V] = get_dist(owner, V)
	sortTim(by_dist, GLOBAL_PROC_REF(cmp_numeric_asc), TRUE)
	var/tries = 0
	for(var/obj/machinery/vending/V as anything in by_dist)
		if(can_walk_lawfully_to(V))
			return V
		if(++tries >= 3)
			break
	return null

/// Water for the bucket: a tank or a sink, further afield than the botanist's version looks - the janitor's own tank
/// is back in the closet, wherever on the station the bucket ran dry.
/// The nearest it can get to: the nearest as the crow flies was often behind a door a janitor's ID doesn't open (the Captain's sink,
/// the kitchen's), and every mop job on the way failed with it, about seventy in twelve shifts.
/datum/bot_brain/proc/find_janitor_water(atom/near)
	// From where the bucket is, while that's still to be fetched (janitor_has_water()): it's filled there, on the way to the mess.
	if(!near)
		near = owner
	var/list/by_dist = list()
	for(var/obj/structure/reagent_dispensers/watertank/T as anything in bot_instances_of(/obj/structure/reagent_dispensers/watertank))
		if(!janitor_in_reach(T, near) || T.reagents?.get_reagent_amount(/datum/reagent/water) < 20 || LAZYACCESS(janitor_blocked, T) > world.time)
			continue
		by_dist[T] = get_dist(near, T)
	for(var/obj/structure/sink/S as anything in bot_instances_of(/obj/structure/sink))
		if(!janitor_in_reach(S, near) || S.dispensedreagent != /datum/reagent/water || LAZYACCESS(janitor_blocked, S) > world.time)
			continue
		by_dist[S] = get_dist(near, S)
	sortTim(by_dist, GLOBAL_PROC_REF(cmp_numeric_asc), TRUE)
	var/tries = 0
	for(var/atom/A as anything in by_dist)
		if(can_walk_lawfully_to(A))
			return A
		LAZYSET(janitor_blocked, A, world.time + 10 MINUTES) //behind a door it can't open: not looked at again for a while
		if(++tries >= 5)
			break
	return null

// ---------------------------------------------------------------------------------------------
// The round
// ---------------------------------------------------------------------------------------------

/datum/bot_duty/janitor
	name = "janitor's rounds"
	jobs = list("Janitor")
	interval_min = 40
	interval_max = 100

/datum/bot_duty/janitor/try_start(datum/bot_brain/bot)
	if(bot.state == BOT_STATE_GOAL && bot.current_goal)
		return FALSE //a chained continuation arriving after something else took the goal slot
	if(world.time < bot.janitor_wardrobe_looking)
		return FALSE //still working out the way to the JaniDrobe (below): nothing else in the meantime
	// Kit first: galoshes and the light replacer, once. The way to the JaniDrobe is a route search, which can sleep, and the duty can be
	// asked again while it does (its own tick, a goal chained on): that ask skipped the JaniDrobe, the next look being put off already,
	// and took a mess; the search woke to a goal slot that was full, and the galoshes waited five minutes (the gym's "sixty-odd tiles
	// off", every run of a batch at once under load, 2026-11-28). The next look is put off once the search has an answer.
	if(world.time >= bot.janitor_wardrobe_retry)
		var/list/wanted = bot.janitor_wardrobe_wants()
		if(length(wanted))
			bot.janitor_wardrobe_looking = world.time + 10 SECONDS
			var/obj/machinery/vending/drobe = bot.find_janidrobe(wanted)
			bot.janitor_wardrobe_looking = 0
			if(!drobe)
				bot.janitor_wardrobe_retry = world.time + 5 MINUTES
			else if(bot.state == BOT_STATE_GOAL && bot.current_goal)
				return FALSE //something else took the goal slot while it looked: the JaniDrobe next time
			else if(bot.assign_goal(new /datum/bot_goal/janitor_wardrobe()))
				bot.janitor_wardrobe_retry = world.time + 5 MINUTES
				return TRUE
	// No mop to be had (there is one on the whole station, and two janitors): no mopping, until one turns up.
	var/can_mop = bot.find_carried_tool(/obj/item/mop) || bot.janitor_can_get_mop()
	var/obj/effect/decal/cleanable/mess = can_mop ? bot.pick_mess() : null
	if(mess && !bot.janitor_has_water())
		mess = null
	var/obj/machinery/light/dead_light = bot.pick_dead_light()
	// Something foul on the floor comes before a dead light; a dead light before everyday dirt.
	if(mess && (!dead_light || bot_mess_priority(mess) >= 3) && bot.assign_goal(new /datum/bot_goal/mop_mess(mess)))
		return TRUE
	if(dead_light && bot.assign_goal(new /datum/bot_goal/replace_light(dead_light)))
		return TRUE
	if(mess && bot.assign_goal(new /datum/bot_goal/mop_mess(mess)))
		return TRUE
	// Nothing to do: the mop and bucket go away rather than being carried about on a stroll.
	for(var/obj/item/I in bot.owner.held_items)
		if(istype(I, /obj/item/mop) || istype(I, /obj/item/reagent_containers/glass/bucket) || istype(I, /obj/item/lightreplacer))
			bot.put_away(I, allow_equip = FALSE)
	// Nothing it knows of: its rounds. A janitor looks for mess, through the halls and the departments, as a part of the job: mopping only
	// what it was radioed about or happened to stroll past left a shift's floors unmopped (bm_final: 7 of 12 shifts, one janitor mopped five
	// tiles in all). The look at each stop (janitor_look_about()) is what makes a stain known, so it can be picked.
	if(world.time >= bot.janitor_next_patrol && bot.start_janitor_patrol())
		return TRUE
	return FALSE

/// Straight on to the next thing, the way someone in the middle of their rounds does - a slacker less reliably.
/datum/bot_brain/proc/continue_janitor_round()
	if(prob((1 - diligence) * 40))
		return
	var/datum/bot_duty/janitor/duty = bot_duty_of(/datum/bot_duty/janitor)
	continue_goal_chain(CALLBACK(duty, TYPE_PROC_REF(/datum/bot_duty, try_start), src))

// ---------------------------------------------------------------------------------------------
// Mopping
// ---------------------------------------------------------------------------------------------

/datum/bot_goal/mop_mess
	lawful = TRUE
	exclusive = TRUE
	doing = "mopping the floor"
	/// The tile the mess is on - the decal itself is gone the moment it's mopped.
	var/turf/spot

/datum/bot_goal/mop_mess/New(obj/effect/decal/cleanable/mess)
	. = ..()
	target = mess
	spot = get_turf(mess)

/datum/bot_goal/mop_mess/resolve_target(datum/bot_brain/bot)
	if(QDELETED(target))
		target = null
		return
	// Somewhere with no air to breathe: left for now. It used to be picked, refused for the air, and picked again, every look.
	if(bot.in_bad_air(target) && !bot.is_eva_ready())
		LAZYSET(bot.janitor_blocked, spot, world.time + 5 MINUTES)
		target = null
		return
	// No galoshes: it runs there like anybody, and walks over wet floor as anybody does (mind_the_footing(), bot_hazards.dm), its own
	// mopping certainly (mop_floor). It used to walk the whole job, the way there included: a station has one pair of galoshes (the
	// JaniDrobe's, and no custodial closet on either map), so a second janitor walked every mop job of the shift (batch bm3_janB,
	// 2026-11-28: 4 of 12 janitors never got any).

/datum/bot_goal/mop_mess/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/janitor/S = new
	S.steps = list(new /datum/bot_step/prepare_to_mop(), new /datum/bot_step/move_to(), new /datum/bot_step/paced/mop_floor())
	return list(S)

/datum/bot_goal/mop_mess/on_success(datum/bot_brain/bot)
	bot.continue_janitor_round()

/datum/bot_goal/mop_mess/on_give_up(datum/bot_brain/bot)
	if(!spot)
		return
	LAZYSET(bot.janitor_blocked, spot, world.time + 5 MINUTES)
	// Never got near it: somewhere this janitor's ID doesn't open (medbay, the bridge). The whole room is left for
	// a while, rather than walking to its door once for every stain inside.
	if(get_dist(bot.owner, spot) > 2 && !bot.gym_run)
		LAZYSET(bot.janitor_blocked, get_area(spot), world.time + 10 MINUTES)

/datum/bot_strategy/janitor
	max_attempts = 2 //a fumbled click gets a second go before the spot is written off for five minutes

/datum/bot_strategy/janitor/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/// A mop, a bucket, water in the bucket and the mop wet - each fetched or done in turn, one try apiece.
/datum/bot_step/prepare_to_mop
	/// Which kit it has already tried to get this time ("mop", "bucket", "water"): each once.
	var/list/tried

/datum/bot_step/prepare_to_mop/execute(datum/bot_brain/bot)
	LAZYINITLIST(tried)
	var/obj/item/mop/mop = bot.find_carried_tool(/obj/item/mop)
	if(!mop)
		return fetch(bot, "mop", /obj/item/mop)
	if(mop.reagents.total_volume >= 1)
		bot.stow_for_mopping(mop)
		return GOAL_STEP_SUCCESS
	var/obj/item/reagent_containers/glass/bucket/bucket = bot.fullest_carried_bucket()
	if(!bucket)
		return fetch(bot, "bucket", /obj/item/reagent_containers/glass/bucket)
	if(bucket.reagents.total_volume < 5)
		if("water" in tried)
			bot_log(bot, "no water for the mop bucket")
			return GOAL_STEP_FAIL
		tried += "water"
		if(bot.suspend_goal_for(new /datum/bot_goal/fill_bucket/janitor()))
			return GOAL_STEP_PENDING
		return GOAL_STEP_FAIL
	if(!bot.wet_mop(mop, bucket))
		return GOAL_STEP_FAIL
	bot.stow_for_mopping(mop)
	return GOAL_STEP_SUCCESS

/// Sends it for a loose `item_type` (a mop, a bucket), the one there's a way to (janitor_kit_to_fetch()): GOAL_STEP_PENDING while it
/// goes, GOAL_STEP_FAIL with none.
/datum/bot_step/prepare_to_mop/proc/fetch(datum/bot_brain/bot, key, item_type)
	if(key in tried)
		bot_log(bot, "nowhere to get a [key]")
		no_kit_for_now(bot, key)
		return GOAL_STEP_FAIL
	tried += key
	// The one there's a way to, not the nearest (janitor_kit_to_fetch()): into a hand, never onto the head (goals/take_item.dm)
	var/obj/item/kit = bot.janitor_kit_to_fetch(item_type)
	if(!kit)
		bot_log(bot, "no [key] there's a way to")
		no_kit_for_now(bot, key)
		return GOAL_STEP_FAIL
	var/datum/bot_goal/take_item/exact/get = new(kit) //goals/robotics.dm
	get.doing = "getting the [key]"
	if(bot.suspend_goal_for(get))
		return GOAL_STEP_PENDING
	// Turned down before it set off ("no way into where the mop is lately"). The same night the janitor gave up 10 more messes this way.
	no_kit_for_now(bot, key)
	return GOAL_STEP_FAIL

/// The mop or bucket it went for couldn't be got, and the round mops nothing for a minute. A janitor slipped by the pool dropped its mop in
/// air too cold to breathe, and took up the next mess and gave it up on "nowhere to get a mop" 13 times in four minutes (Bot Shift night1
/// run1, Alexis Byrne). janitor_can_get_mop() saw a way to the mop that the fetch's own walk kept clear of.
/datum/bot_step/prepare_to_mop/proc/no_kit_for_now(datum/bot_brain/bot, key)
	if(key == "mop")
		bot.janitor_no_mop_until = max(bot.janitor_no_mop_until, world.time + 1 MINUTES)
	else if(key == "bucket")
		bot.janitor_dry_until = max(bot.janitor_dry_until, world.time + 1 MINUTES)

/// The nearest loose mop or bucket it knows of that there's a way to, from wherever on the station it's standing: the one a fetch goes
/// for. The nearest as the crow flies (find_loose_item()) was as often as not behind a door a janitor's ID doesn't open (Meta's spare
/// mop in Port Bow Maintenance, a bucket in somebody's department), and that was "no way to the mop" or "no bucket it can get to" for
/// three minutes, with its own in the Custodial Closet a little further off. A janitor stood at its JaniDrobe three times, two tiles
/// from both, and mopped its first tile fourteen minutes in. Past sixty tiles they weren't looked at either: Meta's closet is a
/// hundred from Arrivals. Six tries, not four: from the starboard side of Hippie three Hydroponics buckets come before the Service Hall's,
/// so one more seen through the window would leave it none (a failed search is a remembered region: the extra tries cost little).
/datum/bot_brain/proc/janitor_kit_to_fetch(item_type)
	glance_at_items()
	var/list/by_dist = list()
	for(var/obj/item/I as anything in bot_instances_of(item_type))
		if(QDELETED(I) || !isturf(I.loc) || I.anchored || I.z != owner.z || on_a_shuttle_without_me(I) || !knows_of(I))
			continue
		if(gym_run && get_area(I) != get_area(owner))
			continue
		by_dist[I] = get_dist(owner, I)
	sortTim(by_dist, GLOBAL_PROC_REF(cmp_numeric_asc), TRUE)
	var/tries = 0
	for(var/obj/item/I as anything in by_dist)
		if(QDELETED(I) || !isturf(I.loc))
			continue
		if(can_walk_lawfully_to(I))
			return I
		if(++tries >= 6)
			break
	return null

/// Of the buckets it's carrying, the one with the most in it. A janitor with two filled one at the tap (the first it came to in its
/// things, fill_bucket) and looked in the other for the water (the first in its hands or bag): "no water for the mop bucket" 27 times
/// in a shift, straight after 25 fills.
/datum/bot_brain/proc/fullest_carried_bucket()
	var/obj/item/reagent_containers/glass/bucket/best
	for(var/obj/item/reagent_containers/glass/bucket/B in owner.GetAllContents())
		if(!best || B.reagents.total_volume > best.reagents.total_volume)
			best = B
	return best

/// A mop lying about that it can walk to: the one the fetch would go for (janitor_kit_to_fetch(), the nearest there's a way to). The
/// station has one, and it was as often as not in the Brig or behind a maintenance door: a janitor took up each mess, set off for the
/// mop, found no way there, and gave the mess up, 40 times in twelve shifts.
/datum/bot_brain/proc/janitor_can_get_mop()
	if(world.time < janitor_no_mop_until)
		return FALSE
	if(janitor_kit_to_fetch(/obj/item/mop))
		return TRUE
	janitor_no_mop_until = world.time + 3 MINUTES
	var/obj/item/mop/M = find_loose_item(/obj/item/mop, 255) //only to say where the nearest is
	if(M)
		bot_log(src, "no way to the mop in [get_area_name(M, TRUE)]")
	return FALSE

/// Water to mop with: on the mop, in a bucket it has, or a tap or tank it can get to. With none, there's no mopping: each mess was
/// taken up, given up for want of water, and the next taken up, 29 times in a shift.
/datum/bot_brain/proc/janitor_has_water()
	var/obj/item/mop/mop = find_carried_tool(/obj/item/mop)
	if(mop?.reagents.total_volume >= 1)
		return TRUE
	var/obj/item/reagent_containers/glass/bucket/bucket = fullest_carried_bucket()
	if(!bucket) //the one it would fetch (prepare_to_mop), if it can get to it: "nowhere to get a bucket" was 14 messes given up
		if(world.time < janitor_dry_until)
			return FALSE
		bucket = janitor_kit_to_fetch(/obj/item/reagent_containers/glass/bucket)
		if(!bucket)
			janitor_dry_until = world.time + 3 MINUTES
			bot_log(src, "no bucket it can get to")
			return FALSE
	if(bucket?.reagents.total_volume >= 5)
		return TRUE
	if(world.time < janitor_dry_until)
		return FALSE
	// Near the bucket, if that's still where it's kept. From wherever the janitor happened to be, the five nearest taps were the bar's
	// and the kitchen's, behind their doors, and the tap by the bucket never got a look.
	if(find_janitor_water(isturf(bucket.loc) ? bucket : null))
		return TRUE
	janitor_dry_until = world.time + 3 MINUTES
	bot_log(src, "no water to be had for the mop")
	return FALSE

/// Whether it could take a stain up this minute: a mop in hand or one it can get to, and water for it. (The duty's try_start() asks the
/// same a piece at a time. The round's look about, the calls it takes and the rounds it starts ask this too, so that none of them sees a
/// stain it can do nothing about: Bot Shift fin1205c run5, the janitor Blake Ferreira had dropped her mop on the floor of a maintenance corridor
/// (a loot grab, acquire_item_type) and had no way back to it: 38 rounds in forty minutes each ended the moment a stain came in sight, to be
/// followed by another round, and 11 calls over the radio taken ("On my way to Dormitories with the mop") with no mop; three tiles mopped in all.)
/datum/bot_brain/proc/janitor_can_mop()
	if(!find_carried_tool(/obj/item/mop) && !janitor_can_get_mop())
		return FALSE
	return janitor_has_water()

/// Off to the mess with the mop and nothing else in its hands: the bucket back in the bag once the mop's wet, and what's still in them
/// from another job (a welder, a first-aid kit, the light replacer) away, a thing at a time. The bucket went round in the other hand from
/// the first dunk to the last stroke, and something from the job before in a sixth of it: both hands full in two thirds of the janitor's
/// mopping windows, and the Turing judge's least human goal of all the everyday ones (batches bm3_pairO/Q, 2026-11-28: mop_mess 0.21,
/// the bucket in the off hand 41% of the time, both_full 0.6-0.67 on the median).
/datum/bot_brain/proc/stow_for_mopping(obj/item/mop/mop)
	for(var/obj/item/I in owner.held_items)
		if(I == mop || bot_keeps_in_hand(I))
			continue
		if(put_away(I, allow_equip = !istype(I, /obj/item/reagent_containers/glass/bucket))) //a bucket is never put on (bucket_off_head)
			hand_beat()

/// The bucket in the off hand and the mop dunked in it until it's full - 5u a dunk, 15u to the mop.
/datum/bot_brain/proc/wet_mop(obj/item/mop/mop, obj/item/reagent_containers/glass/bucket/bucket)
	if(!(bucket in owner.held_items) && !ready_in_hand(bucket, TRUE)) //a beat after a hand is made free for it (bot_human.dm), not in the same instant
		return FALSE
	for(var/dunk in 1 to 3)
		if(mop.reagents.holder_full() || bucket.reagents.total_volume < 1)
			break
		if(!use_item_on(mop, bucket))
			return FALSE
	return mop.reagents.total_volume >= 1

/// The botanist's bucket-filling errand, from the janitor's water (find_janitor_water()).
/datum/bot_goal/fill_bucket/janitor
	lawful = TRUE
	doing = "filling the mop bucket"

/datum/bot_goal/fill_bucket/janitor/resolve_target(datum/bot_brain/bot)
	target = bot.find_janitor_water()

/// A tap behind a door that doesn't open for a janitor: not that one again for a while.
/datum/bot_goal/fill_bucket/janitor/on_give_up(datum/bot_brain/bot)
	if(target)
		LAZYSET(bot.janitor_blocked, target, world.time + 10 MINUTES)

/// Mops the tile it came for and whatever else is dirty within arm's reach, re-wetting the mop from the bucket as
/// it goes: one tile a stroke, a stroke every second and a half.
/datum/bot_step/paced/mop_floor
	max_clicks = 30
	var/turf/spot
	/// Tiles mopped this stop (BOT_MOP_TILES_PER_STOP at most).
	var/mopped = 0
	/// The mop was just wetted from the bucket, which is still in a hand: back in the bag before the next stroke (stow_for_mopping()).
	var/rewetted = FALSE

/datum/bot_step/paced/mop_floor/start(datum/bot_brain/bot)
	var/datum/bot_goal/mop_mess/G = bot.current_goal
	spot = istype(G) ? G.spot : null
	mopped = 0
	rewetted = FALSE
	return spot && get_dist(bot.owner, spot) <= 1

/datum/bot_step/paced/mop_floor/do_click(datum/bot_brain/bot)
	var/obj/item/mop/mop = bot.find_carried_tool(/obj/item/mop)
	if(!mop)
		return FALSE
	if(!spot || !bot.turf_has_mess(spot))
		if(spot)
			mopped++
			bot.tiles_mopped++
		spot = null
		if(mopped >= BOT_MOP_TILES_PER_STOP)
			return FALSE
		// Anything else dirty that can be reached from here without taking a step.
		for(var/turf/open/T in range(1, bot.owner))
			if(bot.turf_has_mess(T) && bot.owner.Adjacent(T) && !(LAZYACCESS(bot.janitor_blocked, T) > world.time))
				spot = T
				break
		if(!spot)
			return FALSE
	if(mop.reagents.total_volume < 1)
		var/obj/item/reagent_containers/glass/bucket/bucket = bot.find_carried_tool(/obj/item/reagent_containers/glass/bucket)
		if(!bucket || bucket.reagents.total_volume < 1)
			return FALSE //dry: the next round goes for water
		rewetted = TRUE
		return bot.wet_mop(mop, bucket)
	if(rewetted)
		rewetted = FALSE
		for(var/obj/item/reagent_containers/glass/bucket/B in bot.owner.held_items)
			if(bot.put_away(B, allow_equip = FALSE))
				return TRUE //a click of its own: the next stroke comes after
	if(!bot.ready_in_hand(mop, TRUE)) //drawn a beat after something is set down for it: 10 instant swaps a batch (atl_after2)
		return FALSE
	bot_log(bot, "mopping [spot] ([get_area_name(spot)])")
	var/before = mop.reagents.total_volume
	bot.use_item_on(mop, spot) //mop/afterattack(): a 1.5s do_after, then clean()
	if(mop.reagents.total_volume >= before)
		LAZYSET(bot.janitor_blocked, spot, world.time + 2 MINUTES) //the stroke never landed (jostled, or the tile's out of reach after all)
		spot = null
	else
		bot.note_footing(spot, 2 MINUTES) //it knows the tile's wet: it just mopped it (walked over, not run on, with no galoshes)
	return TRUE

/datum/bot_step/paced/mop_floor/finish(datum/bot_brain/bot)
	spot = null
	return mopped ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

// ---------------------------------------------------------------------------------------------
// Lights
// ---------------------------------------------------------------------------------------------

/datum/bot_goal/replace_light
	lawful = TRUE
	exclusive = TRUE
	doing = "changing a light tube"

/datum/bot_goal/replace_light/New(obj/machinery/light/fixture)
	. = ..()
	target = fixture

/datum/bot_goal/replace_light/resolve_target(datum/bot_brain/bot)
	if(QDELETED(target))
		target = null

/datum/bot_goal/replace_light/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/janitor/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/replace_light())
	return list(S)

/datum/bot_goal/replace_light/on_success(datum/bot_brain/bot)
	bot.continue_janitor_round()

/datum/bot_goal/replace_light/on_give_up(datum/bot_brain/bot)
	if(target)
		LAZYSET(bot.janitor_blocked, target, world.time + 5 MINUTES)

/datum/bot_step/replace_light/execute(datum/bot_brain/bot)
	var/obj/machinery/light/fixture = bot.current_goal?.target
	var/obj/item/lightreplacer/replacer = bot.find_carried_tool(/obj/item/lightreplacer)
	if(!istype(fixture) || QDELETED(fixture) || !replacer)
		return GOAL_STEP_FAIL
	if(fixture.status == LIGHT_OK)
		return GOAL_STEP_SUCCESS //someone got there first
	bot_log(bot, "replacing the [fixture.fitting] in [get_area_name(fixture)]")
	if(!bot.use_item_on(replacer, fixture) || fixture.status != LIGHT_OK)
		return GOAL_STEP_FAIL
	bot.lights_replaced++
	return GOAL_STEP_SUCCESS

// ---------------------------------------------------------------------------------------------
// The JaniDrobe
// ---------------------------------------------------------------------------------------------

/datum/bot_goal/janitor_wardrobe
	lawful = TRUE
	doing = "getting my gear"

/datum/bot_goal/janitor_wardrobe/resolve_target(datum/bot_brain/bot)
	target = bot.find_janidrobe(bot.janitor_wardrobe_wants())

/datum/bot_goal/janitor_wardrobe/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/janitor/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/vend_products(bot.janitor_wardrobe_wants()), new /datum/bot_step/wear_galoshes())
	return list(S)

/datum/bot_goal/janitor_wardrobe/on_success(datum/bot_brain/bot)
	bot.continue_janitor_round()

/// Galoshes on, the shoes they replace into the bag.
/datum/bot_step/wear_galoshes/execute(datum/bot_brain/bot)
	var/obj/item/clothing/shoes/galoshes/G = bot.find_carried_tool(/obj/item/clothing/shoes/galoshes)
	if(G && !bot.has_noslip_shoes())
		bot.wear(G, ITEM_SLOT_FEET)
	return GOAL_STEP_SUCCESS

// ---------------------------------------------------------------------------------------------
// Rounds
// ---------------------------------------------------------------------------------------------

/// Whether there's a stain or a dead fixture in sight that it can do something about (and from now on it knows of it).
/datum/bot_brain/proc/janitor_look_about()
	. = FALSE
	var/can_replace = find_carried_tool(/obj/item/lightreplacer)
	for(var/obj/effect/decal/cleanable/C in view(BOT_SIGHT_RANGE, owner))
		if(bot_is_mess(C) && janitor_in_reach(C) && knows_of_mess(C) && LAZYACCESS(janitor_blocked, get_turf(C)) <= world.time)
			. = TRUE
	if(can_replace)
		for(var/obj/machinery/light/L in view(BOT_SIGHT_RANGE, owner))
			if(L.status != LIGHT_OK && janitor_in_reach(L) && knows_of_mess(L) && LAZYACCESS(janitor_blocked, L) <= world.time)
				. = TRUE

/// The places on a round: the halls and departments it has gone round least recently, one spot in each that it can walk to, taken nearest
/// first. Not maintenance (nobody mops it), and none that are a locked door away.
/datum/bot_brain/proc/janitor_patrol_stops()
	var/list/areas = list()
	if(gym_run)
		areas += get_area(owner)
	else
		for(var/area/A as anything in GLOB.sortedAreas)
			if(!(A.type in GLOB.the_station_areas) || istype(A, /area/maintenance) || LAZYACCESS(janitor_blocked, A) > world.time)
				continue
			areas += A
	areas = shuffle(areas)
	var/list/ranked = list() //area -> when it was last gone round
	for(var/area/A as anything in areas)
		ranked[A] = LAZYACCESS(janitor_patrolled, A) || 0
	sortTim(ranked, GLOBAL_PROC_REF(cmp_numeric_asc), TRUE)
	var/list/stops = list()
	var/tries = 0
	for(var/area/A as anything in ranked)
		if(length(stops) >= BOT_JANITOR_PATROL_STOPS || tries++ >= BOT_JANITOR_PATROL_STOPS * 3)
			break
		var/list/spots = list()
		for(var/turf/open/T in A)
			if(T.z == owner.z && !T.density && !is_blocked_turf(T, TRUE) && !(locate(/obj/machinery/door) in T))
				spots += T
		if(!length(spots))
			continue
		LAZYSET(janitor_patrolled, A, world.time) //gone to, or found to be somewhere it can't: not first in line next time either
		// One spot in a room of the station; in an arena that's one room, as many as a round has, spread out
		for(var/i in 1 to (gym_run ? BOT_JANITOR_PATROL_STOPS : 1))
			var/turf/spot = janitor_spread_spot(spots, stops)
			if(!can_walk_lawfully_to(spot))
				LAZYSET(janitor_blocked, A, world.time + 10 MINUTES)
				break
			stops += spot
	// Nearest first, from where it stands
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

/// Of a few spots picked at random, the one furthest from where it has stopped lately and from the stops already chosen for this round: a
/// round that doesn't look twice at the same corner.
/datum/bot_brain/proc/janitor_spread_spot(list/spots, list/chosen)
	var/turf/best
	var/best_far = -1
	for(var/i in 1 to 6)
		var/turf/T = pick(spots)
		var/far = 99
		for(var/turf/other as anything in (janitor_recent_stops || list()) + chosen)
			far = min(far, get_dist(T, other))
		if(far > best_far)
			best = T
			best_far = far
	LAZYADD(janitor_recent_stops, best)
	if(length(janitor_recent_stops) > 10)
		janitor_recent_stops.Cut(1, 2)
	return best

/// Off on a round, if there's somewhere to go.
/datum/bot_brain/proc/start_janitor_patrol()
	if(!(is_station_level(owner.z) || gym_run) || owner.bot_life_sentence || is_in_active_cell(owner))
		return FALSE
	// No mop to be had and no water for it, and no replacer with tubes in it: a round has nothing it could do on finding something, and a
	// stain in sight would end it at once, again and again. Not before the mop turns up or three minutes are out.
	var/obj/item/lightreplacer/replacer = find_carried_tool(/obj/item/lightreplacer)
	if(!(replacer && replacer.uses > 0) && !janitor_can_mop())
		janitor_next_patrol = world.time + 3 MINUTES
		return FALSE
	var/list/stops = janitor_patrol_stops()
	janitor_next_patrol = world.time + 30 SECONDS //if it comes to nothing
	if(!length(stops))
		return FALSE
	bot_log(src, "going round the halls and departments, [length(stops)] stops, looking for something to clean")
	return assign_goal(new /datum/bot_goal/janitor_patrol(stops))

/datum/bot_goal/janitor_patrol
	lawful = TRUE
	doing = "going round looking for something to clean"
	/// The places of the round, nearest first.
	var/list/stops

/datum/bot_goal/janitor_patrol/New(list/L)
	. = ..()
	stops = L
	target = length(L) ? L[1] : null

/datum/bot_goal/janitor_patrol/resolve_target(datum/bot_brain/bot)
	target = length(stops) ? stops[1] : null

/datum/bot_goal/janitor_patrol/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/robotics/S = new
	S.steps = list(new /datum/bot_step/paced/patrol_stops())
	return list(S)

/datum/bot_goal/janitor_patrol/on_success(datum/bot_brain/bot)
	bot.continue_janitor_round() //what it found, or on to its next one when the round's over

/// From stop to stop, and a look about at each and on the way: it ends the round the moment it sees something to clean.
/datum/bot_step/paced/patrol_stops
	max_clicks = 60
	var/at = 1
	var/tries = 0
	/// Not another look about for mess before this.
	var/next_look = 0

/datum/bot_step/paced/patrol_stops/start(datum/bot_brain/bot)
	at = 1
	tries = 0
	next_look = 0
	return TRUE

/datum/bot_step/paced/patrol_stops/do_click(datum/bot_brain/bot)
	var/datum/bot_goal/janitor_patrol/G = bot.current_goal
	if(!istype(G) || at > length(G.stops))
		return FALSE
	// Something in sight that the duty would take on (not maintenance's dirt, nor what's a door too far away): then the round's over. Asked
	// every few seconds, it takes a look at every stain on the station.
	if(world.time >= next_look && bot.janitor_look_about())
		next_look = world.time + 25
		// Only what the duty will go on to do something about (a mess with no mop to be had was "seen" and the round ended on it, every round).
		if(bot.pick_dead_light() || (bot.janitor_can_mop() && bot.pick_mess()))
			bot_log(bot, "saw something to clean on my round")
			return FALSE
	var/turf/stop = G.stops[at]
	if(get_dist(bot.owner, stop) <= 1)
		bot.human_pause(stop)
		at++
		tries = 0
		// A proper look round the room, three to eight seconds of it, before the next. It was a second or two: the Turing judge's round windows
		// had stops a second and a third long on the mean and two at the longest, a player's run to eight (batch bm3_pairQ, 2026-11-28:
		// janitor_patrol 0.34, stop_len_mean and stop_len_max its strongest pulls after the walking).
		wait_for = rand(30, 80)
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

/// A janitor with no mop it can get to, or no water, leaves a call about a mess for the next one (bot_requests.dm: it said "I've got the mess in
/// Engineering" and didn't, 11 times in a shift, and kept the others from it; fin1205c run5 Blake Ferreira).
/datum/bot_request_kind/janitor/answered_by(datum/bot_brain/bot, datum/bot_request/R)
	return ..() && bot.janitor_can_mop()

#undef BOT_JANITOR_REACH
#undef BOT_JANITOR_PATROL_STOPS
#undef BOT_MESS_SEEN_MAX
#undef BOT_MOP_TILES_PER_STOP
