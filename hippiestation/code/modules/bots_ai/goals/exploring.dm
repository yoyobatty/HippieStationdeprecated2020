// Exploring: what's out there. A bot out to explore this part of the shift (bot_pursuits.dm) goes down to Lavaland on the mining
// shuttle, has a look round one of the ruins near the base, takes what's lying about worth having, and brings it home: the user's
// "have some of them explore ruins and get the spoils there".
//
//  - access: the shuttle and the miners' lockers are Mining's. Anybody else asks the HoP for it, card left at the door, the same
//    as a transfer (bot_hopping.dm), and goes without if nobody comes.
//  - kit: a kinetic accelerator from the miners' lockers for the wildlife (mind_fauna() shoots with it), and the mask and tank out
//    of the survival box, as a miner dresses (goals/mining.dm). Hurt, short of breath, or loaded up, it heads back.
//  - the ruins are where the map put them (GLOB.ruin_landmarks), the nearest the base first, and one already seen is left for
//    somebody else. Inside, it opens what can be opened and takes what's worth taking (bot_ruin_loot()), up to a bagful.
//  - home, it says what it found. Risk and reward: nobody goes with the shuttle called, or hurt, or without a gun.
//
// How a bot comes to do this: a bot whose pursuit is "explore" (bot_pursuits.dm) gets the explore duty (try_start() below); a miner takes
// it for Lavaland, anybody else is sent to space_ruins.dm. The ride down is goals/mining.dm's ride_mining_shuttle with the exploring subtype,
// so the same rest after a trip that came to nothing keeps an explorer from going back and forth (miner_resting()).

/// How long it stays down there.
#define BOT_EXPLORE_TRIP (12 MINUTES)
/// How far from the dock it walks to a ruin.
#define BOT_EXPLORE_RANGE 200 //the walk out is planned over the whole level (ground_plan(), foundation/atlas_ground.dm); nearest first
/// Things it brings back before it calls it a haul.
#define BOT_EXPLORE_HAUL 5
/// Looks, a second apart, an explorer gives itself to get up after the shuttle lands before the round goes on.
#define BOT_EXPLORE_GET_UP_LOOKS 12

/// Ruin landmarks somebody's been through already this round.
GLOBAL_LIST_EMPTY(bot_ruins_explored)
/// Until when there's nothing down there anybody can get to: nobody else goes down to find that out.
GLOBAL_VAR_INIT(bot_lavaland_done_until, 0)

/datum/bot_brain
	var/exploring_since = 0
	/// What it's found, weakrefs, until it's back to say so.
	var/list/spoils
	var/next_explore_access_ask = 0
	var/explore_blocked_until = 0

/// Somebody in crit on the doctor's level, waiting for a doctor (in its own arena, in the Bot Gym)
/proc/bot_casualty_waiting(mob/living/doctor, gym)
	for(var/mob/living/carbon/human/H in GLOB.alive_mob_list)
		if(H == doctor || H.z != doctor.z || H.stat == DEAD || H.health > H.crit_threshold || (gym && get_area(H) != get_area(doctor)))
			continue
		return TRUE
	return FALSE

/datum/bot_duty/explore
	name = "exploring"
	tier = BOT_DUTY_WORK
	priority = 5
	interval_min = 40
	interval_max = 100
	storm_aware = TRUE

/datum/bot_duty/explore/applies_to(datum/bot_brain/bot)
	return bot.pursuit == BOT_PURSUIT_EXPLORE && !bot.is_security_job()

/datum/bot_duty/explore/next_look(datum/bot_brain/bot)
	return rand(interval_min, interval_max) //once it's set out, the next thing follows straight on

/// The exploring round. On Lavaland: the explorer suit, then a ruin (or the ride home if there's none or time's up). At the station: spoils to show off and hand in,
/// then what a trip needs (access, kit, mask and tank, not resting from a trip that came to nothing) and the ride down. Not-miners go for a space ruin (try_space_ruin()).
/datum/bot_duty/explore/try_start(datum/bot_brain/bot)
	if(bot.state == BOT_STATE_GOAL && bot.current_goal)
		return FALSE
	// Not with people dying: the only doctor left his ID at the HoP's door for EVA access, "Want to go exploring", with three of the
	// crew in crit and the Captain killing the rest (2026-11-10). Anybody else stays put once the bodies are piling up.
	if(!bot.gym_run && bot_shift_gone_bad())
		return FALSE
	if((bot.work_role() in GLOB.medical_positions) && bot_casualty_waiting(bot.owner, bot.gym_run))
		return FALSE
	if(bot.on_lavaland())
		// An ash storm on, or on its way: out in it, the shelter duty has it. Under the outpost's roof, the suit goes on while it waits
		// (shelter_from_storm/while_holding(), goals/mining.dm), and out it goes once the storm's passed.
		var/storm = bot_storm_over(bot.owner.z)
		if(storm && bot.out_in_the_open())
			return FALSE
		// The explorer suit out of the outpost's suit storage before going out, as a miner goes: armour against what's out there.
		// Explorers walked out in their jumpsuits, and a watcher or a goliath had one in about the time it takes to read this.
		if(!bot.explore_time_up() && bot.explorer_suit_on(storm))
			return TRUE
		if(storm)
			return FALSE //suited, it waits for the storm to pass
		if(bot.miner_ore_first())
			return FALSE //a miner digs first: the mining round has it (goals/mining.dm), and the ruin waits for its first load at the machine
		bot.exploring_since = bot.exploring_since || world.time //down on the mining round's ride: the trip clock starts here (cleared home, note_trip_home())
		// Not on to the next ruin on an empty tank, or one that's under half. An explorer sat out its last air in a ruin with air in it, set off
		// for another ruin 167 steps off, and suffocated on the way (Bot Shift night1 run2, Casey Nakamura).
		if(!bot.explore_time_up() && (!bot.ready_for_lavaland() || bot.tank_needs_refill()))
			var/obj/item/tank/internals/tank = bot.eva_tank()
			bot_log(bot, "not off to another ruin on [tank ? "[round(tank.air_contents.return_pressure())] kPa" : "no air"] - heading home")
			return bot.assign_goal(new /datum/bot_goal/ride_mining_shuttle/exploring("mining_home"))
		var/obj/effect/landmark/ruin/R = bot.explore_time_up() ? null : bot.ruin_to_explore()
		if(!R)
			if(!bot.explore_time_up())
				GLOB.bot_lavaland_done_until = world.time + 20 MINUTES //nothing left down here to get to
			return bot.assign_goal(new /datum/bot_goal/ride_mining_shuttle/exploring("mining_home"))
		return bot.assign_goal(new /datum/bot_goal/explore_ruin(R))
	if(!is_station_level(bot.owner.z) || world.time < bot.explore_blocked_until)
		return FALSE
	if(length(bot.spoils))
		bot.show_off_spoils()
	if(bot.stashed_bag && bot.take_back_bag()) //goals/space_ruins.dm: the backpack left in EVA for the jetpack
		return TRUE
	if(length(bot.spoils_to_deliver) && bot.deliver_next_spoil())
		return TRUE
	if(bot.pursuit != BOT_PURSUIT_EXPLORE || bot_going_home_soon() || bot.owner.health < bot.owner.maxHealth * 0.8)
		return FALSE
	// Lavaland is the miners' (the user's ruling, 2026-11-04): about one explorer a batch from the station was killed by a goliath
	// down there. Anybody else out exploring goes for the space ruins instead.
	// Except on a quiet shift (goals/low_pop.dm): exploring Lavaland is what one is for, the user's own way of playing one (2026-11-09).
	if(!bot.is_miner() && !bot.low_pop_lavaland())
		return bot.try_space_ruin()
	if(bot.miner_ore_first())
		return FALSE //the mining round sends it down for ore; the ruin is for after its first load
	if(world.time < GLOB.bot_lavaland_done_until)
		bot.pick_pursuit("nothing left to explore down there") //maintenance is still there for an explorer (maint_crawl), or something else
		return FALSE
	if(!bot.has_mining_access())
		if(world.time < bot.next_explore_access_ask)
			return FALSE
		bot.next_explore_access_ask = world.time + 10 MINUTES
		if(!bot_find_card_granter(bot.owner)) //nobody to give it: it doesn't go, and keeps its card
			bot.explore_blocked_until = world.time + 10 MINUTES
			return FALSE
		return bot.assign_goal(new /datum/bot_goal/job_transfer/access(list(ACCESS_MINING, ACCESS_MINING_STATION, ACCESS_MAILSORTING), "mining"))
	var/kit_needed = !bot.find_carried_tool(/obj/item/gun/energy/kinetic_accelerator) ? /obj/item/gun/energy/kinetic_accelerator : (!bot.find_carried_tool(/obj/item/pickaxe) ? /obj/item/pickaxe : null)
	if(kit_needed)
		var/datum/bot_goal/acquire_item_type/fetch = new()
		fetch.item_type = kit_needed
		fetch.lawful = TRUE
		if(!bot.assign_goal(fetch))
			bot.explore_blocked_until = world.time + 5 MINUTES //none to be had: another time
			return FALSE
		return TRUE
	if(bot.miner_resting()) //up from a trip that came to nothing: not straight back down (goals/mining.dm note_trip_home()), nor dressed for it yet (the mining round's look)
		bot.explore_blocked_until = world.time + 2 MINUTES
		return FALSE
	if(!bot.ready_for_lavaland())
		if(world.time < bot.mining_gear_blocked_until) //no mask or no tank to be had (dress_for_lavaland's on_give_up()): another time
			bot.explore_blocked_until = world.time + 5 MINUTES
			return FALSE
		return bot.assign_goal(new /datum/bot_goal/dress_for_lavaland())
	// A tank under half is filled before it goes down, as the mining round has it (goals/mining.dm). The Ripley's pilot, out exploring, came
	// up on 183 kPa, this sent it straight back down on that, and it suffocated aboard the shuttle at Lavaland (Bot Shift batch storm_after_1
	// run1, Elliot Mbeki).
	if(bot.tank_needs_refill())
		if(bot.swap_to_fresh_tank() || bot.try_refill_internals_round() || bot.try_tank_dispenser())
			return TRUE
		bot.explore_blocked_until = world.time + 2 MINUTES //nowhere to fill it just now: not down there on what's left
		return FALSE
	var/first_go = !bot.exploring_since
	if(!bot.assign_goal(new /datum/bot_goal/ride_mining_shuttle/exploring("mining_away")))
		return FALSE
	// Said once the ride is on. A bot shut in a maintenance pocket told the crew it was off to Lavaland 25 times in a minute, the ride
	// turned down every time (batch assess1 run5, Jo Sandoval).
	if(first_go)
		bot_say(bot.owner, pick(";Heading down to Lavaland, gonna check out a ruin.", "Off exploring. Back in a bit.", ";Anyone want anything from Lavaland?"))
	return TRUE

/datum/bot_brain
	var/explorer_suit_tried_until = 0

/// The mining outpost's suit storage nearest the bot, suit in it or not: where somebody out on Lavaland runs back to.
/datum/bot_brain/proc/lavaland_outpost()
	var/obj/machinery/suit_storage_unit/mining/nearest
	for(var/obj/machinery/suit_storage_unit/mining/U as anything in bot_instances_of(/obj/machinery/suit_storage_unit/mining))
		if(!QDELETED(U) && U.z == owner.z && (!nearest || get_dist(owner, U) < get_dist(owner, nearest)))
			nearest = U
	return nearest

/// The explorer suit on before it goes out on the rock: out of its bag, or out of the outpost's suit storage (a try every ten minutes). Not
/// over a suit as good or better, like a hardsuit out of a chest. TRUE if a goal for it was given.
/datum/bot_brain/proc/explorer_suit_on(storm)
	if(in_mech() || istype(owner.wear_suit, /obj/item/clothing/suit/hooded/explorer))
		return FALSE
	if(bot_suit_armour(owner.wear_suit) >= 30) //the explorer suit's melee armour
		return FALSE
	if(find_carried_tool(/obj/item/clothing/suit/hooded/explorer))
		return assign_goal(new /datum/bot_goal/dress_for_lavaland())
	if(world.time < explorer_suit_tried_until)
		return FALSE
	var/obj/machinery/suit_storage_unit/unit = explorer_suit_storage()
	if(storm && !(unit && under_the_same_roof(unit))) //in a capsule out on the rock it waits for the storm to pass
		return FALSE
	explorer_suit_tried_until = world.time + 10 MINUTES
	return unit && assign_goal(new /datum/bot_goal/explorer_suit_up(unit))

/// The nearest suit storage unit down here with an explorer suit still in it, that it can walk to.
/datum/bot_brain/proc/explorer_suit_storage()
	var/obj/machinery/suit_storage_unit/best
	for(var/obj/machinery/suit_storage_unit/mining/U as anything in bot_instances_of(/obj/machinery/suit_storage_unit/mining))
		if(QDELETED(U) || U.z != owner.z || !istype(U.suit, /obj/item/clothing/suit/hooded/explorer) || U.locked || (U.stat & (BROKEN|NOPOWER)))
			continue
		if(best && get_dist(owner, U) >= get_dist(owner, best))
			continue
		if(bot_suit_unit_claimed(U, src))
			continue
		if(can_walk_lawfully_to(U))
			best = U
	return best

/// Over to the suit storage, the suit out of it and on: only the suit (a raid for EVA gear takes the lot, and with its hands full the
/// suit went in the bag or on the floor and never on).
/datum/bot_goal/explorer_suit_up
	lawful = TRUE
	braves_bad_air = TRUE
	doing = "getting an explorer suit on"

/datum/bot_goal/explorer_suit_up/New(obj/machinery/suit_storage_unit/U)
	. = ..()
	target = U

/// No target once the unit has no explorer suit in it.
/datum/bot_goal/explorer_suit_up/resolve_target(datum/bot_brain/bot)
	var/obj/machinery/suit_storage_unit/U = target
	if(QDELETED(U) || !istype(U.suit, /obj/item/clothing/suit/hooded/explorer))
		target = null

/datum/bot_goal/explorer_suit_up/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/robotics/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/explorer_suit_up())
	return list(S)

/// The suit was gone when it got there, taken by somebody quicker: another unit straight away, not in ten minutes. Two miners off the shuttle
/// went for the same unit, one got the suit and the other went out on the rock without one and was killed by a goliath, with a suit still in
/// the next unit (Bot Shift batch hood_sweep4 run1, Elliot Mbeki).
/datum/bot_goal/explorer_suit_up/on_give_up(datum/bot_brain/bot)
	var/obj/machinery/suit_storage_unit/U = target
	if(!istype(U) || !istype(U.suit, /obj/item/clothing/suit/hooded/explorer))
		bot.explorer_suit_tried_until = 0

/// Whether another bot is on its way to this unit for its suit
/proc/bot_suit_unit_claimed(obj/machinery/suit_storage_unit/U, datum/bot_brain/me)
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(B != me && istype(B.current_goal, /datum/bot_goal/explorer_suit_up) && B.current_goal.target == U)
			return TRUE
	return FALSE

/datum/bot_goal/explorer_suit_up/on_success(datum/bot_brain/bot)
	var/datum/bot_duty/explore/duty = bot_duty_of(/datum/bot_duty/explore)
	bot.continue_goal_chain(CALLBACK(duty, TYPE_PROC_REF(/datum/bot_duty, try_start), bot))

/// The unit's door, its "dispense suit" (it lands on the unit's tile, as the panel does it), picked up and put on.
/datum/bot_step/explorer_suit_up/execute(datum/bot_brain/bot)
	var/obj/machinery/suit_storage_unit/U = bot.current_goal?.target
	if(istype(bot.owner.wear_suit, /obj/item/clothing/suit/hooded/explorer))
		return GOAL_STEP_SUCCESS //got one on since, on the way over
	if(!istype(U) || QDELETED(U) || !bot.owner.Adjacent(U))
		return GOAL_STEP_FAIL
	bot.human_pause(U)
	if(QDELETED(U) || !bot.owner.Adjacent(U))
		return GOAL_STEP_FAIL
	bot.owner.face_atom(U)
	if(!U.state_open)
		bot.telemetry_ui_action(U, "door")
		U.open_machine(0)
		U.update_icon()
	var/obj/item/clothing/suit/hooded/explorer/suit = U.suit
	if(!istype(suit))
		return GOAL_STEP_FAIL
	bot.telemetry_ui_action(U, "dispense suit")
	U.suit = null
	suit.forceMove(U.loc)
	U.update_icon()
	if(bot.try_pickup_target(suit))
		bot.wear(suit, ITEM_SLOT_OCLOTHING)
	// By what's on, not wear()'s answer: the equip under it can say no and have put it on all the same.
	if(bot.owner.wear_suit != suit)
		bot_log(bot, "couldn't get [suit] on over [bot.owner.wear_suit || "nothing"]")
		return GOAL_STEP_FAIL
	bot_log(bot, "put on [suit]")
	return GOAL_STEP_SUCCESS

/// Whether it can use the mining shuttle and lockers: a miner, or an ID with mining access.
/datum/bot_brain/proc/has_mining_access()
	if(is_miner())
		return TRUE
	var/obj/item/card/id/card = owner.get_idcard(FALSE)
	return card && (ACCESS_MINING in card.access)

/// Whether the trip is over: the shuttle called, a bagful, not exploring any more, the trip long enough, or hurt (under 60% health) or short of breath.
/datum/bot_brain/proc/explore_time_up()
	if(bot_going_home_soon() || length(spoils) >= BOT_EXPLORE_HAUL || pursuit != BOT_PURSUIT_EXPLORE)
		return TRUE
	if(exploring_since && world.time > exploring_since + BOT_EXPLORE_TRIP)
		return TRUE
	return owner.health < owner.maxHealth * 0.6 || owner.getOxyLoss() > 20

/// The nearest ruin down here nobody's been through, near enough the base to walk to and back.
/datum/bot_brain/proc/ruin_to_explore()
	var/obj/machinery/computer/shuttle/mining/dock = bot_mining_dock_console(owner.z)
	var/list/candidates = list()
	for(var/obj/effect/landmark/ruin/R as anything in GLOB.ruin_landmarks)
		if(QDELETED(R) || R.z != owner.z || GLOB.bot_ruins_explored[R] || bot_ruin_deadly(R))
			continue
		var/dist = get_dist(dock || owner, R)
		if(dist <= BOT_EXPLORE_RANGE)
			candidates[R] = dist
	var/tries = 0
	while(length(candidates) && tries++ < 2)
		var/obj/effect/landmark/ruin/nearest
		for(var/obj/effect/landmark/ruin/R as anything in candidates)
			if(!nearest || candidates[R] < candidates[nearest])
				nearest = R
		candidates -= nearest
		var/turf/spot = bot_ruin_spot(nearest)
		// With a pick or the accelerator, the rock between is no obstacle: it's dug through on the way (head_for_ruin), the way a miner tunnels.
		if(spot && (ground_dig_cost() || can_walk_lawfully_to(spot)))
			return nearest
		bot_log(src, "can't get to [nearest.ruin_template?.name || "a ruin"] at [bot_coord(get_turf(nearest))] on foot ([spot ? "no way there" : "nowhere to stand in it"])")
		GLOB.bot_ruins_explored[nearest] = TRUE //nobody's getting in there on foot
	bot_log(src, "no ruin to explore: [length(GLOB.ruin_landmarks)] on the map, [length(candidates)] left in reach")
	return null

/// Where something lives that kills whoever walks in: the megafauna's arenas, the ash walkers' nest. Nobody who means to come back goes
/// there for the fun of it.
/proc/bot_ruin_deadly(obj/effect/landmark/ruin/R)
	var/name = lowertext(R.ruin_template?.name)
	for(var/word in list("hierophant", "blood-drunk", "colossus", "bubblegum", "legion", "ash walker", "drake", "dragon", "necropolis", "tendril"))
		if(findtext(name, word))
			return TRUE
	return FALSE

/// Somewhere to stand in a ruin: the middle of it, or the open floor nearest the middle.
/proc/bot_ruin_spot(obj/effect/landmark/ruin/R)
	var/turf/middle = get_turf(R)
	if(!middle)
		return null
	if(isopenturf(middle) && !is_blocked_turf(middle, TRUE))
		return middle
	for(var/turf/open/T in range(4, middle))
		if(!is_blocked_turf(T, TRUE) && !istype(T, /turf/open/lava))
			return T
	return null

/// Back aboard, a word about what it brought.
/datum/bot_brain/proc/show_off_spoils()
	var/list/names = list()
	for(var/datum/weakref/ref as anything in spoils)
		var/obj/item/I = ref.resolve()
		if(I && (I in owner.GetAllContents()))
			names |= I.name
			LAZYADD(spoils_to_deliver, ref) //then what it's for: kept, given to whoever needs it, or sold (deliver_next_spoil())
	spoils = null
	exploring_since = 0
	if(length(names))
		var/where = is_miner() ? "Lavaland" : "space" //everybody else's ruins are out in space (goals/space_ruins.dm)
		bot_say(owner, pick(";Back from [where]. Found [english_list(names)] in a ruin!", ";Back from the ruins with [english_list(names)].", "Look what I found out there: [english_list(names)]."))
		bot_tally("came back with spoils")

// ---------------------------------------------------------------------------------------------
// What the finds are for
// ---------------------------------------------------------------------------------------------

// The user's ruling (2026-11-04): what's brought back is kept and used, given to whoever needs it, or sold at Cargo.
//  - Minerals, cash and coins go to Cargo to sell: on to the cargo shuttle if it can get to it, on Cargo's desk if not.
//  - Circuit boards and disks go to Science, medical kits and hyposprays to Medbay (unless it's Medical itself), a space suit back to EVA.
//  - Guns, armour and anything heavy are kept by those who'd use them (Security, hunters, powergamers, the robust, the paranoid) and
//    handed in to Security by everybody else.
//  - The rest is kept, and worn where there's a slot free for it.

/datum/bot_brain
	/// Weakrefs of what it brought back and hasn't seen to yet.
	var/list/spoils_to_deliver

/// Where a find goes: an atom to take it to, or null to keep it.
/datum/bot_brain/proc/spoil_destination(obj/item/I)
	if(bot_chest_loot(I) && !istype(I, /obj/item/disk))
		return null //out of a necropolis chest: the finder's, to wear and use (goals/lavaland_gear.dm)
	if(istype(I, /obj/item/stack/sheet/mineral) || istype(I, /obj/item/stack/ore) || istype(I, /obj/item/stack/spacecash) || istype(I, /obj/item/coin))
		return cargo_shuttle_floor() || nearest_desk_in(/area/quartermaster)
	if(istype(I, /obj/item/circuitboard) || istype(I, /obj/item/disk))
		return is_science_job() ? null : nearest_desk_in(/area/science)
	if(istype(I, /obj/item/storage/firstaid) || istype(I, /obj/item/reagent_containers/hypospray))
		return is_medical_job() ? null : nearest_desk_in(/area/medical)
	if(istype(I, /obj/item/clothing/suit/space))
		return eva_suit_storage() || nearest_desk_in(/area/ai_monitored/storage/eva)
	if(istype(I, /obj/item/gun) || istype(I, /obj/item/clothing/suit/armor) || I.force >= 15)
		if(is_security_job() || playstyle == BOT_STYLE_HUNTER || playstyle == BOT_STYLE_POWERGAMER || plays_robust() || is_paranoid())
			return null
		return nearest_desk_in(/area/security)
	return null

/// The nearest table in that sort of place that it can walk up to: a department's front desk, from the public side, when it has no
/// access further in.
/datum/bot_brain/proc/nearest_desk_in(area_type)
	var/list/by_dist = list()
	for(var/obj/structure/table/T as anything in bot_instances_of(/obj/structure/table))
		if(QDELETED(T) || T.z != owner.z || get_dist(owner, T) > 150)
			continue
		if(gym_run ? get_area(T) != get_area(owner) : !istype(get_area(T), area_type))
			continue //in the Bot Gym, the arena's table is everybody's desk
		by_dist[T] = get_dist(owner, T)
	sortTim(by_dist, GLOBAL_PROC_REF(cmp_numeric_asc), TRUE)
	var/tries = 0
	for(var/obj/structure/table/T as anything in by_dist)
		if(can_walk_lawfully_to(T))
			return T
		if(++tries >= 4)
			break
	return null

/// A free tile aboard the cargo shuttle while it's docked at the station, if this bot can walk on to it: what's put aboard is sold when
/// it's sent.
/datum/bot_brain/proc/cargo_shuttle_floor()
	var/obj/docking_port/mobile/supply/S = SSshuttle.supply
	if(!S || S.mode != SHUTTLE_IDLE || !is_station_level(S.z))
		return null
	for(var/area/A in S.shuttle_areas)
		for(var/turf/open/floor/T in A)
			if(!is_blocked_turf(T, TRUE) && can_walk_lawfully_to(T))
				return T
	return null

/// The next find seen to: off to wherever it goes, or kept (and put on, if there's a slot for it).
/datum/bot_brain/proc/deliver_next_spoil()
	while(length(spoils_to_deliver))
		var/datum/weakref/ref = spoils_to_deliver[1]
		spoils_to_deliver.Cut(1, 2)
		var/obj/item/I = ref.resolve()
		if(!I || !(I in owner.GetAllContents()))
			continue
		var/atom/where = spoil_destination(I)
		if(!where)
			keep_spoil(I)
			continue
		return assign_goal(new /datum/bot_goal/deliver_spoil(I, where))
	return FALSE

/// Kept: on, if it's something worn and the slot's free, and in the bag otherwise.
/datum/bot_brain/proc/keep_spoil(obj/item/I)
	var/slot
	if(istype(I, /obj/item/clothing/suit/armor) && !owner.wear_suit)
		slot = ITEM_SLOT_OCLOTHING
	else if(istype(I, /obj/item/clothing/glasses) && !owner.glasses)
		slot = ITEM_SLOT_EYES
	else if(istype(I, /obj/item/clothing/shoes) && owner.shoes && istype(owner.shoes, /obj/item/clothing/shoes/sneakers))
		slot = ITEM_SLOT_FEET
	if(slot && wear(I, slot))
		bot_log(src, "keeping [I], and wearing it")
	else
		bot_log(src, "keeping [I]")

/datum/bot_goal/deliver_spoil
	lawful = TRUE
	doing = "taking something I found where it's wanted"
	var/datum/weakref/item_ref

/datum/bot_goal/deliver_spoil/New(obj/item/I, atom/where)
	. = ..()
	item_ref = WEAKREF(I)
	target = where

/datum/bot_goal/deliver_spoil/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/robotics/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/hand_in_spoil())
	return list(S)

/datum/bot_goal/deliver_spoil/on_success(datum/bot_brain/bot)
	var/datum/bot_duty/explore/duty = bot_duty_of(/datum/bot_duty/explore)
	bot.continue_goal_chain(CALLBACK(duty, TYPE_PROC_REF(/datum/bot_duty, try_start), bot))

/// On the table or the unit with a click, or down on the cargo shuttle's floor, and a word to whoever it's for.
/datum/bot_step/hand_in_spoil/execute(datum/bot_brain/bot)
	var/datum/bot_goal/deliver_spoil/G = bot.current_goal
	var/obj/item/I = G?.item_ref?.resolve()
	var/atom/where = G?.target
	if(!I || !where || !(I in bot.owner.GetAllContents()))
		return GOAL_STEP_FAIL
	if(isturf(where))
		if(get_turf(bot.owner) != where && !bot.owner.Adjacent(where))
			return GOAL_STEP_FAIL
		if(!bot.ready_in_hand(I))
			return GOAL_STEP_FAIL
		bot.human_pause(where)
		bot.owner.dropItemToGround(I)
		bot_say(bot.owner, pick(";Cargo, left [I] on your shuttle to sell.", ";Put [I] on the cargo shuttle, Cargo. Should fetch something."))
		bot_tally("finds sold")
		return GOAL_STEP_SUCCESS
	if(!bot.owner.Adjacent(where) || !bot.ready_in_hand(I))
		return GOAL_STEP_FAIL
	bot.human_pause(where)
	if(istype(where, /obj/structure/table))
		bot.use_item_on(I, where) //on to the table, the way anything's put on one
	else
		bot.owner.dropItemToGround(I) //by the suit storage
	var/area/A = get_area(where)
	bot_say(bot.owner, pick(";Left [I] at [A.name] for you. Found it in a ruin.", ";[A.name], there's [I] on your desk. Thought you'd want it.", "Dropping this off: [I]."))
	bot_tally("finds handed in")
	return GOAL_STEP_SUCCESS

/// Landed on Lavaland: the trip clock for the explorer (exploring_since) starts; then the next look of the exploring round.
/datum/bot_goal/ride_mining_shuttle/exploring/on_success(datum/bot_brain/bot)
	if(destination == "mining_away" && bot.on_lavaland())
		bot.exploring_since = world.time
	bot.continue_exploring_round()

/// The next look of the explore duty after the shuttle has landed: once the explorer is up on its feet with what it dropped, as for a miner
/// (continue_mining_round(), goals/mining.dm): a landing knocks down whoever isn't buckled.
/datum/bot_brain/proc/continue_exploring_round(tries = 0)
	if(tries < BOT_EXPLORE_GET_UP_LOOKS && still_getting_up())
		addtimer(CALLBACK(src, PROC_REF(continue_exploring_round), tries + 1), 1 SECONDS)
		return
	var/datum/bot_duty/explore/duty = bot_duty_of(/datum/bot_duty/explore)
	continue_goal_chain(CALLBACK(duty, TYPE_PROC_REF(/datum/bot_duty, try_start), src))

// ---------------------------------------------------------------------------------------------
// In a ruin
// ---------------------------------------------------------------------------------------------

/datum/bot_goal/explore_ruin
	lawful = TRUE
	braves_bad_air = TRUE //dressed for it before it came down (ready_for_lavaland()), the same as a miner (goals/mining.dm)
	holds_for_calls = TRUE //the trip out is its way home too (bot_goal_can_wait(), goals/carry_casualty.dm)
	doing = "exploring a ruin"
	var/obj/effect/landmark/ruin/ruin

/datum/bot_goal/explore_ruin/New(obj/effect/landmark/ruin/R)
	. = ..()
	ruin = R

/datum/bot_goal/explore_ruin/resolve_target(datum/bot_brain/bot)
	target = QDELETED(ruin) ? null : bot_ruin_spot(ruin)

/datum/bot_goal/explore_ruin/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/explore_ruin/S = new
	S.steps = list(new /datum/bot_step/paced/head_for_ruin(), new /datum/bot_step/paced/loot_ruin())
	return list(S)

/// The ruin is been through: nobody else goes.
/datum/bot_goal/explore_ruin/on_success(datum/bot_brain/bot)
	GLOB.bot_ruins_explored[ruin] = TRUE
	bot_log(bot, "been through [ruin.ruin_template?.name || "a ruin"]")
	bot_tally("ruins explored")

/// The ruin is counted as been through too: no getting in, or a trip cut short, and nobody tries it again.
/datum/bot_goal/explore_ruin/on_give_up(datum/bot_brain/bot)
	GLOB.bot_ruins_explored[ruin] = TRUE

/datum/bot_strategy/explore_ruin/is_feasible(datum/bot_brain/bot)
	return !!bot.current_goal?.target

/// Over the ground to it, the way a person crosses Lavaland: straight at it, through the rock with the pick, round lava and over
/// what's open, and the last few tiles by the ordinary route in. Lavaland's ruins sit in rock or out past the routes' reach (they
/// stop at 250 steps); every one the explorers tried by route alone was out of it.
/datum/bot_step/paced/head_for_ruin
	max_clicks = 900 //a planned walk right across Lavaland, with the digging: a click a second or so
	/// For a walk out across Lavaland that isn't an explorer's trip (goals/megafauna.dm trek_to): the trip clock doesn't end it
	var/any_errand = FALSE
	var/stuck = 0
	/// Whether it has looked for the walkable ground nearest the ruin from where it stands now.
	var/looked = FALSE
	/// Steps by hand (or digs) to go before the next look, after one that found no way to the ground it saw (do_click()).
	var/look_in = 0
	/// Turf -> times it has stepped on to it on the way.
	var/list/trodden
	/// Walks tried from close by
	var/near_tries = 0
	/// How near the target counts as there when the walk ends: a ruin is looked over from six tiles off; a trek (goals/megafauna.dm
	/// trek_to) is to the spot itself
	var/arrive_within = 6
	/// The way worked out over the whole level (ground_plan(), foundation/atlas_ground.dm), from where it stood: turfs, one step apart
	var/list/plan
	/// Where along the plan it is
	var/plan_at = 1
	/// A plan being worked out (it takes a moment, async)
	var/planning = FALSE
	/// Plans made this walk: a new one each time the ground isn't what the last one said
	var/plans_made = 0
	/// No plan found a way, or the plans ran out: the walk goes on as before, straight at it
	var/plan_failed = FALSE
	/// Looks in a row the plan's next step wouldn't take
	var/plan_stuck = 0
	/// Steps by hand along the plan before the ordinary route's asked again: after one that found no way (a no-way remembered from before a
	/// door opened), asked again at every step it walked out of the room searching for nothing (gym, blockers ruin_walk_stale_no_way)
	var/hand_steps = 0

/datum/bot_step/paced/head_for_ruin/start(datum/bot_brain/bot)
	stuck = 0
	looked = FALSE
	look_in = 0
	near_tries = 0
	trodden = list()
	plan = null
	plan_at = 1
	planning = FALSE
	plans_made = 0
	plan_failed = FALSE
	plan_stuck = 0
	hand_steps = 0
	var/turf/spot = get_turf(bot.current_goal?.target)
	return spot && bot.owner.z == spot.z

/// One look at the walk: by route if there is one, else as far as the ground goes toward the ruin, then the pick (or the accelerator) through the rock square on, never twice over
/// the same tile more than twice. Gives up after six looks with no way on.
/datum/bot_step/paced/head_for_ruin/do_click(datum/bot_brain/bot)
	var/turf/spot = get_turf(bot.current_goal?.target)
	var/mob/living/carbon/human/H = bot.owner
	var/turf/here = get_turf(H)
	if(!spot || !here || (!any_errand && bot.explore_time_up()) || H.incapacitated())
		return FALSE
	if(get_dist(here, spot) <= min(arrive_within, 1) || here.z != spot.z)
		return FALSE //there, or carried off by the shuttle
	// Getting away, into the gap the moment it's dug. The walk into it by route came a second later, and a goliath shoved in first and
	// pushed the miner into a dead end the tentacles had opened (gym, night 2026-12-10).
	var/datum/bot_goal/trek_to/trek = bot.current_goal
	if(istype(trek) && trek.getaway && get_dist(here, spot) == 1 && ground_kind_now(spot) == GROUND_OPEN && !bot_tentacle_at(spot) && bot.step_goes(here, spot))
		bot.step_on_to(spot)
		if(get_turf(H) == spot)
			return FALSE
	// Out of the pocket another way. A step off a tentacle took a miner out on to the open ground, and the plan walked it back in past the
	// goliaths to the rock it had meant to dig (gym, night 2026-12-10). It runs from where it is.
	if(istype(trek) && trek.breaking_out_from && get_dist(here, spot) > 1)
		trek.got_out = TRUE
		return FALSE
	if(bot.pursuing_kind)
		wait_for = 10 //walking it, by route
		return TRUE
	// Set down in a window (a swarmer's teleport puts its prey on any floor, and a window's tile is plating under the pane): a person steps off it
	if(bot.step_out_of_window(spot))
		wait_for = rand(2, 4)
		looked = FALSE
		return TRUE
	// Close, by route: twice, and then the pick. With rock between and no way round, the walk failed every second and it stood at the rock
	// face until the step ran out, the pick in its bag (the dig_out_for_air gym, 2026-11-29)
	// Not when it's getting away into the rock. The route's search counts no creatures, and the way to the floor by the rock it was to dig
	// went past the goliath it was getting away from. It waited for the goliath to move while the pair of them beat it (gym, night 2026-12-10).
	// Nor by the level's plan, which counts no creatures either. A miner's plan for its tunnel went round through the open past the goliath
	// beside it, and it stood bumping into the goliath till it was dead (Bot Shift night7 run2, Riley Osei). Getting away, it digs straight.
	var/digging_away = istype(trek) && trek.getaway
	if(!digging_away && get_dist(here, spot) <= 6 && near_tries++ < 2 && bot.pursue(spot, "follow", force = TRUE))
		wait_for = 10
		return TRUE
	// Further off, along the way worked out over the whole level: round the lava and through the rock where that's shorter
	if(!digging_away && get_dist(here, spot) > arrive_within && !plan_failed && follow_plan(bot, here, spot))
		return TRUE
	// Out of the shuttle and the outpost, round a wall, along a path: as far as the ground goes towards it, before the pick comes out.
	// Every explorer stood at the shuttle's console with its walls on all sides and called it "no way on".
	// A look that found no way to the ground it saw is followed by a few steps by hand before the next. Looking again after every one, a
	// miner just off the shuttle searched at each of its first 20 steps: the search remembered from inside the shuttle a moment
	// before, its door shut then, still said there was no way out (region_floods, bot_pathing_permissive.dm), and the steps went fine
	// (Bot Shift blockers9 run11, Avery Solano).
	if(!digging_away && !looked && look_in <= 0)
		looked = TRUE
		var/turf/nearest = bot.nearest_walkable_toward(spot)
		if(nearest && get_dist(nearest, spot) < get_dist(here, spot) - 2)
			if(bot.pursue(nearest, "follow", force = TRUE))
				wait_for = 10
				return TRUE
			look_in = 8
	var/obj/item/pickaxe/pick = bot.find_carried_tool(/obj/item/pickaxe)
	var/x_off = spot.x - here.x
	var/y_off = spot.y - here.y
	var/major = abs(x_off) >= abs(y_off) ? (x_off > 0 ? EAST : WEST) : (y_off > 0 ? NORTH : SOUTH)
	var/minor = abs(x_off) >= abs(y_off) ? (y_off > 0 ? NORTH : SOUTH) : (x_off > 0 ? EAST : WEST)
	for(var/direction in list(major, minor, turn(major, 90), turn(major, -90)))
		var/turf/next = get_step(here, direction)
		if(!next || bot_turf_is_deadly(next) || istype(next, /turf/closed/mineral/gibtonite))
			continue
		if(ismineralturf(next))
			if(dig_into(bot, next, pick))
				return TRUE
			continue
		// Not back over ground it has been over twice already. With lava ahead and to the side, the best step from each of two tiles
		// was the other: two explorers paced the same two tiles at the edge of a lava river for most of a minute, and one burned to
		// death there.
		if(trodden[next] >= 2)
			continue
		var/can_reach = here.bot_reachable_strict(H, next, H.get_idcard(TRUE), TRUE)
		if(can_reach && bot.bot_step_towards(next))
			trodden[next] = trodden[next] + 1
			wait_for = rand(2, 4)
			stuck = 0
			looked = FALSE
			look_in--
			return TRUE
		// Walked into a shut door: the bump opens it, and the next step goes through. It took the next way round instead while the door
		// slid open, and a miner digging out of its shelter turned off along the pod's wall from its own door (gym bm5_shelter_dig_out,
		// 2 runs in 6, 2026-12-02).
		var/obj/machinery/door/shut = can_reach && stuck < 3 ? (locate(/obj/machinery/door) in next) : null
		if(shut && (shut.density || shut.operating))
			stuck++
			wait_for = 10
			return TRUE
	look_in = 0 //nowhere to step: a look before it calls it no way on
	if(++stuck > 5)
		bot_log(bot, "no way on to the ruin from [bot_coord(here)]")
		return FALSE
	wait_for = 10
	return TRUE

/// A tile of rock in the way dug into, and the step into the gap: the pick, or with none the accelerator, a bolt into the rock (it breaks it the
/// way it breaks a goliath's hide). TRUE if it did something about it.
/datum/bot_step/paced/head_for_ruin/proc/dig_into(datum/bot_brain/bot, turf/next, obj/item/pickaxe/pick)
	var/mob/living/carbon/human/H = bot.owner
	// Digging away from a beast (drill_away_from()), the accelerator before the pick. A bolt breaks the rock at once and it's ready again
	// in a second and a half, and the pick takes four seconds a tile. A miner by two goliaths took twelve seconds over one tile with the pick.
	var/datum/bot_goal/trek_to/trek = bot.current_goal
	var/running = istype(trek) && trek.getaway
	// A beast after it within reach of its tentacles gets dealt with first, the accelerator still in hand. A miner on its way to a ruin
	// swapped the accelerator for the pick with a goliath three tiles off, and got held and beaten to death from full health (Bot Shift
	// batch real_b117_miner run4, Bailey Rourke). Looking only four tiles out, it started digging with the goliath at five and the goliath
	// walked in while the pick was out (gym "deals with the goliath before the pick comes out", 3 runs in 6).
	if(!running)
		var/mob/living/after_me = bot.beast_hunting_me(7) //goals/mining.dm
		if(after_me && bot.fight_fauna(after_me))
			wait_for = 5
			return TRUE
	if(!pick || (running && bot.find_carried_tool(/obj/item/gun/energy/kinetic_accelerator)))
		var/obj/item/gun/energy/kinetic_accelerator/KA = bot.find_carried_tool(/obj/item/gun/energy/kinetic_accelerator)
		// Paced. Putting the pick away is one input and the draw is the next. In one instant it was 12 instant_swaps in a 12-shift batch
		// (Bot Shift night4, tools/bot_gym/hand_gaps.py).
		if(!KA || !bot.ready_in_hand(KA, TRUE))
			return FALSE
		bot.beat_after_fresh_pickup() //drawn from the bag this instant: a beat before the shot (it fired in the draw's instant)
		if(KA.can_shoot() && H.is_holding(KA) && ismineralturf(next))
			H.face_atom(next)
			H.changeNext_move(CLICK_CD_RANGE)
			bot.telemetry_clicked(next)
			INVOKE_ASYNC(KA, TYPE_PROC_REF(/obj/item/gun, afterattack), next, H, FALSE, null)
		else
			bot_log_verbose(bot, "head_for_ruin: no shot at [bot_coord(next)] yet (charged [KA.can_shoot()], held [H.is_holding(KA)], in active hand [H.get_active_held_item() == KA], rock [ismineralturf(next)])")
		wait_for = running ? 2 : 5
		stuck = 0
		looked = FALSE
		look_in--
		return TRUE
	if(!bot.ready_in_hand(pick, TRUE) || !bot.use_tool_on(pick, next))
		bot_log_verbose(bot, "head_for_ruin: [pick] wouldn't dig [next] at [bot_coord(next)] (in hand: [H.get_active_held_item()])")
		return FALSE
	// Into the gap it dug, as dig_out_ore does: the ordinary step after it wouldn't take it onto fresh-dug ground with Lavaland's
	// thin air on it (bot_reachable_strict()), and it stood at the face it had just opened
	var/turf/dug = locate(next.x, next.y, next.z)
	bot_log_verbose(bot, "head_for_ruin: dug at [bot_coord(dug)] ([dug])")
	if(!ismineralturf(dug) && H.Adjacent(dug))
		bot.bot_step_towards(dug)
	wait_for = rand(3, 6)
	stuck = 0
	looked = FALSE
	look_in--
	return TRUE

/// One look along the plan (ground_plan(), foundation/atlas_ground.dm): the plan worked out first, then the ordinary route as far along it
/// as the ground stays open, the rock dug where it says rock, and a new plan when the ground ahead isn't what it said. FALSE when there's no
/// plan to follow: the walk goes on straight at it, as before.
/datum/bot_step/paced/head_for_ruin/proc/follow_plan(datum/bot_brain/bot, turf/here, turf/spot)
	var/mob/living/carbon/human/H = bot.owner
	if(planning)
		wait_for = 5
		return TRUE
	if(!plan)
		if(plans_made >= 4)
			plan_failed = TRUE
			bot_log(bot, "GROUND: four plans to [bot_coord(spot)] and still no way along them - straight at it")
			return FALSE
		plans_made++
		planning = TRUE
		INVOKE_ASYNC(src, PROC_REF(make_plan), bot, here, spot)
		wait_for = 5
		return TRUE
	// Where along it: on it, or a tile off it (the route along an open stretch cuts corners)
	var/at = plan.Find(here, plan_at)
	if(!at)
		var/best_dist = 3
		for(var/i in max(1, plan_at - 4) to min(length(plan), plan_at + 40))
			var/dist = get_dist(here, plan[i])
			if(dist < best_dist || (dist == best_dist && at && i > at))
				best_dist = dist
				at = i
		if(!at)
			bot_log_verbose(bot, "GROUND: off the plan at [bot_coord(here)] - a new one")
			plan = null
			wait_for = 2
			return TRUE
		if(get_dist(here, plan[at]) >= 1 && !bot.pursuing_kind)
			// Back on to it
			if(bot.bot_step_towards(plan[at]))
				wait_for = rand(2, 4)
				return TRUE
	plan_at = at
	if(plan_at >= length(plan))
		plan_failed = TRUE //its end: the near tile (ground_plan()'s near), the rest is the walk's own business
		return FALSE
	var/turf/next = plan[plan_at + 1]
	var/kind = ground_kind_now(next)
	if(kind == GROUND_ROCK)
		if(get_dist(here, next) > 1)
			plan = null
			wait_for = 2
			return TRUE
		if(dig_into(bot, next, bot.find_carried_tool(/obj/item/pickaxe)))
			plan_stuck = 0
			return TRUE
		plan_failed = TRUE //nothing to dig with that will
		return FALSE
	if(kind == GROUND_BLOCKED && next != spot)
		bot_log_verbose(bot, "GROUND: [next] at [bot_coord(next)] isn't the way it was - a new plan")
		plan = null
		wait_for = 2
		return TRUE
	// As far along it as the ground stays open, by the ordinary route (up to twenty tiles on, five by a tendril: ground_leg_cap())
	var/far = plan_at + 1
	for(var/j in plan_at + 2 to min(plan_at + ground_leg_cap(here, spot), length(plan)))
		if(ground_kind_now(plan[j]) != GROUND_OPEN)
			break
		far = j
	if(far > plan_at + 2 && hand_steps <= 0)
		if(bot.pursue(plan[far], "follow", force = TRUE))
			plan_stuck = 0
			wait_for = 10
			return TRUE
		hand_steps = 5
	// A step by hand
	if(here.bot_reachable_strict(H, next, H.get_idcard(TRUE), TRUE) && bot.bot_step_towards(next))
		plan_stuck = 0
		hand_steps--
		wait_for = rand(2, 4)
		return TRUE
	// A shut door in the way: the bump opens it
	var/obj/machinery/door/shut = locate() in next
	if(shut && (shut.density || shut.operating) && plan_stuck < 3)
		plan_stuck++
		bot.bot_step_towards(next)
		wait_for = 10
		return TRUE
	if(++plan_stuck > 4)
		bot_log_verbose(bot, "GROUND: stuck at [bot_coord(here)] on the plan - a new one")
		plan_stuck = 0
		plan = null
	wait_for = 5
	return TRUE

/// Works the plan out (async: a plan across the level sleeps), from where it stood to the spot.
/datum/bot_step/paced/head_for_ruin/proc/make_plan(datum/bot_brain/bot, turf/from, turf/spot)
	var/list/got = ground_plan(from, spot, bot.ground_dig_cost(), arrive_within)
	planning = FALSE
	if(QDELETED(bot.owner))
		return
	plan_at = 1
	plan_stuck = 0
	if(!got)
		plan_failed = TRUE
		bot_log(bot, "GROUND: no way across to [bot_coord(spot)] from [bot_coord(from)] ([GLOB.ground_plan_last])")
		return
	plan = got
	bot_log(bot, "GROUND: a way to [bot_coord(spot)]: [length(got) - 1] steps, [ground_plan_rock(got)] of them rock ([GLOB.ground_plan_last])")

/// Standing in the tile of a full window, set down there (a swarmer put a miner in one in the Mining Station's Port Wing, and it was stranded
/// thirty-four minutes: Bot Shift batch bm5_after_1 run7): the route search reads the pane as shut from both sides, going and coming, so
/// from that tile there is no route to anywhere, and every errand of its gave up. A pane doesn't hold somebody inside it from stepping off
/// it (CheckExit() only minds the corner it faces), so a person steps off, to the open tile beside it that's nearest `toward`.
/// Returns whether it stood in one and took the step.
/datum/bot_brain/proc/step_out_of_window(turf/toward)
	var/turf/here = get_turf(owner)
	if(!here)
		return FALSE
	var/in_a_pane = FALSE
	for(var/obj/structure/window/W in here)
		if(W.density && W.dir == FULLTILE_WINDOW_DIR)
			in_a_pane = TRUE
			break
	if(!in_a_pane)
		return FALSE
	var/turf/best
	var/best_dist
	for(var/direction in GLOB.cardinals)
		var/turf/next = get_step(here, direction)
		if(!next || next.density || bot_turf_is_deadly(next) || is_blocked_turf(next, TRUE))
			continue
		var/dist = toward ? get_dist(next, toward) : 0
		if(!best || dist < best_dist)
			best = next
			best_dist = dist
	if(!best || !bot_step_towards(best))
		return FALSE
	bot_log(src, "stepped out of the window at [bot_coord(here)]")
	return TRUE

/// The tile it can walk to by an ordinary route that's nearest `spot`, from a flood of the ground round about.
/datum/bot_brain/proc/nearest_walkable_toward(turf/spot, limit = 900)
	var/turf/start = get_turf(owner)
	if(!start || !spot)
		return null
	var/obj/item/card/id/id_card = route_card()
	var/list/seen = list()
	seen[start] = TRUE
	var/list/queue = list(start)
	var/at = 1
	var/turf/best = start
	var/best_dist = (start.x - spot.x) ** 2 + (start.y - spot.y) ** 2
	while(at <= length(queue) && length(queue) < limit)
		var/turf/T = queue[at++]
		for(var/d in GLOB.cardinals)
			var/turf/next = get_step(T, d)
			if(!next || seen[next] || !T.bot_reachable_strict(owner, next, id_card, TRUE))
				continue
			seen[next] = TRUE
			queue += next
			var/dist = (next.x - spot.x) ** 2 + (next.y - spot.y) ** 2
			if(dist < best_dist)
				best = next
				best_dist = dist
	return best

/datum/bot_step/paced/head_for_ruin/finish(datum/bot_brain/bot)
	var/turf/spot = get_turf(bot.current_goal?.target)
	var/turf/here = get_turf(bot.owner)
	var/datum/bot_goal/trek_to/trek = bot.current_goal
	if(istype(trek) && trek.got_out)
		return GOAL_STEP_SUCCESS
	if(any_errand && spot && here && here.z != spot.z)
		return GOAL_STEP_SUCCESS //a trek carried off by the shuttle on the way: home
	return (spot && get_dist(bot.owner, spot) <= arrive_within) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/// What's worth taking from a ruin: something that'd help, or sells, or is just good to have. Not rubbish, not the furniture.
/proc/bot_ruin_loot(obj/item/I)
	if(I.anchored || HAS_TRAIT(I, TRAIT_NODROP) || is_type_in_typecache(I, GLOB.bot_litter_types))
		return FALSE
	if(istype(I, /obj/item/gun) || istype(I, /obj/item/storage/firstaid) || istype(I, /obj/item/reagent_containers/hypospray) || istype(I, /obj/item/clothing/suit/space) || istype(I, /obj/item/clothing/suit/armor) || istype(I, /obj/item/disk) || istype(I, /obj/item/organ/heart/cursed) || istype(I, /obj/item/circuitboard))
		return TRUE
	if(istype(I, /obj/item/stack/sheet/mineral) || istype(I, /obj/item/stack/ore/diamond) || istype(I, /obj/item/stack/ore/gold) || istype(I, /obj/item/stack/ore/bluespace_crystal) || istype(I, /obj/item/stack/spacecash) || istype(I, /obj/item/coin))
		return TRUE
	return I.force >= 15 || istype(I, /obj/item/storage/toolbox) || istype(I, /obj/item/clothing/glasses/thermal) || istype(I, /obj/item/clothing/shoes/magboots)

/// A look round: opens what can be opened nearby, walks over to what's worth taking and takes it, until there's nothing more or the
/// bag's full.
/datum/bot_step/paced/loot_ruin
	max_clicks = 14
	var/list/opened
	/// What it's walking over to, how many looks it's had at getting there, and what it's given up on.
	var/atom/heading_for
	var/looks = 0
	var/list/skipped

/datum/bot_step/paced/loot_ruin/start(datum/bot_brain/bot)
	opened = list()
	skipped = list()
	heading_for = null
	return TRUE

/// Walking over to something: a few looks at getting there, then it's let be.
/datum/bot_step/paced/loot_ruin/proc/go_to(datum/bot_brain/bot, atom/A)
	if(heading_for != A)
		heading_for = A
		looks = 0
	if(++looks > 6)
		skipped += A
		heading_for = null
		return FALSE
	bot.pursue(A, "follow", force = TRUE) //not "goal": that one's arrival ends the step (on_goal_pursuit_finished()), after the first crate
	wait_for = 10
	return TRUE

/// One look: open a closet or crate nearby it hasn't tried, else walk to and take the nearest thing worth having (one of each kind); ends with a bagful, the trip over or nothing left.
/datum/bot_step/paced/loot_ruin/do_click(datum/bot_brain/bot)
	if(length(bot.spoils) >= BOT_EXPLORE_HAUL || bot.explore_time_up())
		return FALSE
	var/datum/bot_goal/explore_ruin/space/trip = bot.current_goal
	if(istype(trip) && trip.missed) //nowhere near it: nothing round here is from a ruin (goals/space_ruins.dm)
		return FALSE
	// Turned for home in the middle of it, low on air with no spare (air_on_a_trip(), goals/refill_internals.dm).
	if(istype(trip) && trip.turned_back)
		return FALSE
	if(bot.pursuing_kind)
		wait_for = 10
		return TRUE
	// Something to open first: a closet or a crate, shut, that it hasn't tried.
	for(var/obj/structure/closet/C in view(5, bot.owner))
		if(C.opened || C.locked || C.welded || (C in opened) || (C in skipped))
			continue
		if(!bot.owner.Adjacent(C))
			if(go_to(bot, C))
				return TRUE
			continue
		opened += C
		bot.human_pause(C)
		C.open(bot.owner)
		return TRUE
	var/obj/item/best
	var/list/have = list()
	for(var/datum/weakref/ref as anything in bot.spoils)
		var/obj/item/kept = ref.resolve()
		if(kept)
			have[kept.type] = TRUE
	for(var/obj/item/I in view(6, bot.owner))
		if(have[I.type]) //one of each: an explorer came back with four of the same tool
			continue
		if(isturf(I.loc) && !(I in skipped) && bot_ruin_loot(I) && !bot.taken_by_another(I) && (!best || get_dist(bot.owner, I) < get_dist(bot.owner, best)))
			best = I
	if(!best)
		return FALSE
	if(!bot.owner.Adjacent(best))
		return go_to(bot, best) || TRUE
	bot.try_pickup_target(best)
	if(best.loc == bot.owner)
		bot.put_away(best)
		LAZYADD(bot.spoils, WEAKREF(best))
		bot_log(bot, "found [best] in a ruin")
		bot_tally("ruin loot")
	return TRUE

// ---------------------------------------------------------------------------------------------
// Asking the HoP for the access
// ---------------------------------------------------------------------------------------------

/// To the HoP's door, card down, a word on the radio, and a wait: a transfer (bot_hopping.dm) with access instead of a job.
/datum/bot_goal/job_transfer/access
	doing = "asking the HoP for access"
	var/list/add_access
	var/access_names

/datum/bot_goal/job_transfer/access/New(list/accesses, names)
	. = ..(null)
	add_access = accesses
	access_names = names

/datum/bot_goal/job_transfer/access/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/await_transfer/access(add_access, access_names))
	return list(S)

/// Nothing to fall back to (it isn't a job transfer): it goes without.
/datum/bot_goal/job_transfer/access/on_give_up(datum/bot_brain/bot)
	return //no job to fall back on: it goes without

/datum/bot_step/paced/await_transfer/access
	var/list/add_access
	var/access_names

/datum/bot_step/paced/await_transfer/access/New(list/accesses, names)
	. = ..(null)
	add_access = accesses
	access_names = names

/// Card down at the HoP's door and the ask on the radio (to the Captain if there's no HoP); three minutes for somebody to come.
/datum/bot_step/paced/await_transfer/access/start(datum/bot_brain/bot)
	var/obj/item/card/id/card = bot.card_in_hand()
	if(!card || !bot.owner.dropItemToGround(card))
		return FALSE
	transfer = new(card, null, bot.owner)
	transfer.add_access = add_access
	transfer.access_names = access_names
	give_up_at = world.time + 3 MINUTES
	if(bot_find_hop(bot.owner))
		bot_say(bot.owner, ";HoP, could I get [access_names] access? Want to go exploring. My card's at your door.")
	else
		bot_say(bot.owner, ";Captain, there's no HoP on. Could I get [access_names] access? Want to go exploring. My card's at the HoP's door.")
	bot_log(bot, "left [card] for the HoP, for [access_names] access")
	return TRUE

/// The card picked up again; SUCCESS if the access was added.
/datum/bot_step/paced/await_transfer/access/finish(datum/bot_brain/bot)
	var/got_it = transfer?.done
	bot.check_card_back(transfer?.card)
	qdel(transfer)
	transfer = null
	bot_log(bot, got_it ? "got [access_names] access" : "nobody came for the card")
	return got_it ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

#undef BOT_EXPLORE_TRIP
#undef BOT_EXPLORE_RANGE
#undef BOT_EXPLORE_HAUL
#undef BOT_EXPLORE_GET_UP_LOOKS
