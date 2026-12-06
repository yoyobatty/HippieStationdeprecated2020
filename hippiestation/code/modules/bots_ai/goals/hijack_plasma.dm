// Capstone 10 of CAPSTONE_SCOPE_2026-11-29: hijack the escape shuttle. A hijacker who fought its way through a full shuttle got nowhere
// (batch hj1, 2026-11-29: "hijack 35 times and never managed it", 27 loyal aboard against one traitor in two minutes of flight). What a
// player who means to take the shuttle does instead is the plasma flood (goals/sabotage.dm) where nobody can get away from it:
//
//  1. Once the shuttle's called: a fire suit and a fire helmet (the fire closets), a lighter, a mask and a tank to breathe from, and a
//     canister of plasma marked for it.
//  2. When it docks, the canister dragged aboard, into the middle of the cabin, and let go of there.
//  3. Under way, with nobody able to leave: the fire suit and helmet on, internals on, the valve open all the way, a few steps back,
//     and the lighter thrown in lit. Whoever's left after the fire is the fight it already had (hijack_business(), traitor_objectives.dm).
//
// The crew's side is what the station already does: a canister of plasma dragged in among people is called in and an officer goes to
// stop it (apex/defenders.dm), the shuttle a crowd room now; gas let out is seen (bot_witness.dm); Security guards the shuttle doors
// once it's docked (shuttle_guard below).
//
// Entry points: /datum/bot_duty/hijack_prep, asked every 5-10 s of a hijacker; the evacuation duty (goals/evacuate.dm) calls
// hijack_bring_canister() and hijack_business() for one boarding, and shuttle_guard_spot() is the officers'.

/datum/bot_brain
	/// The canister it means to take aboard (REF), once it's ready for it
	var/hijack_canister_ref
	var/hijack_kitted = FALSE
	/// Whether the cabin's alight.
	var/hijack_lit = FALSE
	/// Fire closets it's been to (REF): one that came up empty isn't gone back to (batch hj4: the same one four times)
	var/list/hijack_closets_tried
	/// Walks an officer's set out on to its post aboard the docked shuttle (shuttle_guard_spot()) without getting there: at two it
	/// takes a seat instead
	var/shuttle_guard_walks = 0

/// Its hijack kit: a fire suit and a helmet for the heat, a lighter. TRUE when it has all three on it.
/datum/bot_brain/proc/hijack_kit_missing()
	if(!(locate(/obj/item/clothing/suit/fire) in owner.GetAllContents()))
		return /obj/item/clothing/suit/fire
	if(!(locate(/obj/item/clothing/head/hardhat/red) in owner.GetAllContents()) && !istype(owner.head, /obj/item/clothing/head/helmet/space))
		return /obj/item/clothing/head/hardhat/red
	if(!find_carried_tool(/obj/item/lighter))
		return /obj/item/lighter
	return null

/// The canister marked for the shuttle, while it's there and not open yet.
/datum/bot_brain/proc/hijack_canister()
	var/obj/machinery/portable_atmospherics/canister/C = locate(hijack_canister_ref)
	if(!istype(C) || QDELETED(C) || C.valve_open)
		return null
	return C

/// The middle of the cabin: the open shuttle floor furthest from its airlocks.
/proc/bot_shuttle_cabin_spot()
	var/obj/docking_port/mobile/emergency/E = SSshuttle.emergency
	if(!E?.shuttle_areas)
		return null
	var/list/doors = list()
	var/list/floors = list()
	for(var/area/A in E.shuttle_areas)
		for(var/turf/T in A)
			if(locate(/obj/machinery/door/airlock) in T)
				doors += T
			else if(isfloorturf(T) && !is_blocked_turf(T, TRUE) && !(locate(/obj/structure/chair) in T))
				floors += T
	var/turf/best
	var/best_score
	for(var/turf/T in floors)
		var/nearest_door = 100
		for(var/turf/D in doors)
			nearest_door = min(nearest_door, get_dist(T, D))
		if(!best || nearest_door > best_score)
			best = T
			best_score = nearest_door
	return best

/// Once the shuttle's called: the kit, then the canister marked. From the evacuation duty (goals/evacuate.dm) and its own duty below.
/datum/bot_duty/hijack_prep
	name = "getting ready to take the shuttle"
	tier = BOT_DUTY_URGENT //ahead of its other objectives: a hijacker of batch hj3 spent the shuttle's three minutes out on a murder
	priority = 50
	interval_min = 50
	interval_max = 100

/// Once the shuttle's called (or ten minutes in): the kit (fire suit, hat, lighter), then the canister marked; under way, the fire.
/datum/bot_duty/hijack_prep/try_start(datum/bot_brain/bot)
	var/obj/docking_port/mobile/emergency/E = SSshuttle.emergency
	if(!E || !bot.hijack_objective())
		return FALSE
	if(bot.state != BOT_STATE_WANDER && !(E.mode == SHUTTLE_ESCAPE && bot.state == BOT_STATE_GOAL && !istype(bot.current_goal, /datum/bot_goal/sabotage_plasma)))
		return FALSE
	if(bot.hijack_canister())
		// Under way: the fire, from here as well as the evacuation duty (a hijacker of batch hj4 had the canister aboard and spent the
		// flight filling a plasma tank off it for its other objective)
		if(bot.hijack_light_up())
			return TRUE
		return bot.hijack_bring_canister() //ready: to departures while it's coming
	// Ready well before it's needed: with the shuttle's three minutes out spent at departures, five of six hijackers in batch hj2 never were
	if(E.mode != SHUTTLE_CALL && (E.mode != SHUTTLE_IDLE || world.time < SSticker.round_start_time + 10 MINUTES))
		return FALSE
	// Serving time, or shut in somewhere: the kit's for when it's out. A hijacker in a cell tried for a fire suit or a fire closet somewhere on the
	// station every second or two, 32 routes that went nowhere in four minutes (Bot Shift ev1204 run3, Alexis Byrne).
	if(bot.owner.handcuffed || bot.is_in_active_cell(bot.owner) || bot.is_shut_in())
		return FALSE
	var/missing = bot.hijack_kit_missing()
	if(missing == /obj/item/lighter)
		return bot.assign_goal(new /datum/bot_goal/buy_smokes()) //goals/leisure.dm: a lighter with them
	if(missing)
		// A fire closet has the lot: the suit, the red hardhat, a mask and a tank. Looking for a fire suit on its own found nothing in
		// nine of twelve shifts (batch hj3: "couldn't find a target")
		var/obj/structure/closet/firecloset/F = bot.nearest_fire_closet()
		if(F)
			return bot.assign_goal(new /datum/bot_goal/hijack_kit(F))
		var/datum/bot_goal/acquire_item_type/fetch = new
		fetch.item_type = missing
		return bot.assign_goal(fetch)
	var/obj/machinery/portable_atmospherics/canister/C = bot_plasma_canister_for(bot) //goals/sabotage.dm
	if(!C)
		return FALSE
	bot.hijack_canister_ref = REF(C)
	bot_log(bot, "HIJACK: kit ready, [C] in [get_area_name(C, TRUE)] for the shuttle")
	return FALSE

/// The nearest fire closet it hasn't tried, can open and can walk to.
/datum/bot_brain/proc/nearest_fire_closet()
	var/obj/structure/closet/firecloset/best
	var/best_dist
	for(var/obj/structure/closet/firecloset/F as anything in bot_instances_of(/obj/structure/closet/firecloset))
		if(QDELETED(F) || F.z != owner.z || F.welded || (F.locked && !F.allowed(owner)) || (REF(F) in hijack_closets_tried))
			continue
		var/dist = get_dist(owner, F)
		if(dist > 50 || (best && dist >= best_dist) || !can_walk_lawfully_to(F))
			continue
		best = F
		best_dist = dist
	return best

/// To the fire closet: opened, the suit, the helmet, the mask and the tank out of it (whichever it hasn't got), and shut.
/datum/bot_goal/hijack_kit
	doing = "on an errand"
	breaks_in = TRUE

/datum/bot_goal/hijack_kit/New(obj/structure/closet/firecloset/F)
	. = ..()
	target = F

/datum/bot_goal/hijack_kit/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/// To the closet, opened, what it's missing out and in the bag, shut. FAIL if the suit or hat's still missing.
/datum/bot_goal/hijack_kit/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	var/obj/structure/closet/firecloset/F = target
	if(QDELETED(F))
		return GOAL_STEP_FAIL
	if(!H.Adjacent(F))
		return step.go_to(bot, F)
	LAZYOR(bot.hijack_closets_tried, REF(F))
	if(!F.opened)
		bot.use_atom(F)
		if(!F.opened)
			return GOAL_STEP_FAIL
		bot.human_pause(F)
	var/list/wants = list(/obj/item/clothing/suit/fire, /obj/item/clothing/head/hardhat/red)
	if(!H.wear_mask && !(locate(/obj/item/clothing/mask/gas) in H.GetAllContents()))
		wants += /obj/item/clothing/mask/gas
	if(!(locate(/obj/item/tank/internals) in H.GetAllContents()))
		wants += /obj/item/tank/internals/oxygen
	for(var/path in wants)
		if(locate(path) in H.GetAllContents())
			continue
		var/obj/item/I = locate(path) in get_turf(F)
		if(I && bot.try_pickup_target(I, TRUE))
			bot.stow_item(I)
	if(F.opened)
		bot.use_atom(F)
	var/missing = bot.hijack_kit_missing()
	bot_log(bot, "HIJACK: kit off [F] in [get_area_name(F, TRUE)][missing && missing != /obj/item/lighter ? ", still no [missing]" : ""]")
	return (missing && missing != /obj/item/lighter) ? GOAL_STEP_FAIL : GOAL_STEP_SUCCESS

/// A spot in the departures lounge, clear of the chairs: where the canister waits for the shuttle.
/// The open floor nearest the shuttle's dock, with room round it: a canister set down at random among the lounge's chairs and the queue
/// couldn't be got at again (batch hj7: "the plasma canister ... isn't working", three of eight).
/proc/bot_departures_spot()
	var/obj/docking_port/stationary/dock = SSshuttle.getDock("emergency_home")
	var/turf/near = dock ? get_turf(dock) : null
	var/turf/best
	var/best_dist
	for(var/area/hallway/secondary/exit/A in GLOB.sortedAreas)
		for(var/turf/open/floor/T in A)
			if(is_blocked_turf(T, TRUE) || (locate(/obj/structure/chair) in T) || (locate(/obj/machinery/door) in T))
				continue
			var/room = 0
			for(var/turf/open/floor/N in orange(1, T))
				if(!is_blocked_turf(N, TRUE) && !(locate(/obj/structure/chair) in N))
					room++
			if(room < 4)
				continue
			var/dist = near ? get_dist(T, near) : 0
			if(!best || dist < best_dist)
				best = T
				best_dist = dist
	return best

/// The canister on its way: to the departures lounge while the shuttle's coming, aboard once it's docked. TRUE if it's on it (the
/// evacuation duty asks, before it boards).
/datum/bot_brain/proc/hijack_bring_canister()
	var/obj/machinery/portable_atmospherics/canister/C = hijack_canister()
	var/obj/docking_port/mobile/emergency/E = SSshuttle.emergency
	if(!C || hijack_lit || !E || bot_aboard_shuttle(C))
		return FALSE
	if(istype(current_goal, /datum/bot_goal/sabotage_plasma/hijack))
		return TRUE
	if(E.mode == SHUTTLE_CALL)
		if(istype(get_area(C), /area/hallway/secondary/exit))
			return FALSE //waiting there
		var/turf/lounge = bot_departures_spot()
		return lounge ? assign_goal(new /datum/bot_goal/sabotage_plasma/hijack(C, lounge, null)) : FALSE
	if(!bot_shuttle_boarding())
		return FALSE
	var/turf/spot = bot_shuttle_cabin_spot()
	if(!spot)
		return FALSE
	return assign_goal(new /datum/bot_goal/sabotage_plasma/hijack(C, spot, null))

/// Under way, the canister aboard: the fire. TRUE if it's on it (from hijack_business()).
/datum/bot_brain/proc/hijack_light_up()
	var/obj/docking_port/mobile/emergency/E = SSshuttle.emergency
	var/obj/machinery/portable_atmospherics/canister/C = hijack_canister()
	if(hijack_lit || !C || !bot_aboard_shuttle(C) || E?.mode != SHUTTLE_ESCAPE)
		return FALSE
	if(istype(current_goal, /datum/bot_goal/sabotage_plasma/hijack_fire))
		return TRUE
	return assign_goal(new /datum/bot_goal/sabotage_plasma/hijack_fire(C, get_turf(C), null))

/// Dragged aboard and let go of, nothing more.
/datum/bot_goal/sabotage_plasma/hijack
	doing = "moving a canister"

/// The canister dragged to the lounge or into the cabin, and let go there.
/datum/bot_goal/sabotage_plasma/hijack/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/sabotage/S = new
	var/datum/bot_step/move_to/to_spot = new
	to_spot.step_target = spot
	S.steps = list()
	if(canister.connected_port)
		S.steps += new /datum/bot_step/ensure_wrench()
	S.steps += list(new /datum/bot_step/move_to(), new /datum/bot_step/free_portable(canister), new /datum/bot_step/grab_portable(canister), to_spot,
		new /datum/bot_step/hijack_canister_aboard())
	return list(S)

/// It's aboard, or the walk ended somewhere else (a pull let go at a door): batch hj2 had it "aboard" in the departures hallway.
/datum/bot_step/hijack_canister_aboard/execute(datum/bot_brain/bot)
	var/datum/bot_goal/sabotage_plasma/hijack/G = bot.current_goal
	if(!istype(G) || QDELETED(G.canister))
		return GOAL_STEP_FAIL
	var/there = bot_aboard_shuttle(G.spot) ? bot_aboard_shuttle(G.canister) : get_area(G.canister) == get_area(G.spot)
	return there ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/datum/bot_goal/sabotage_plasma/hijack/on_success(datum/bot_brain/bot)
	bot.owner.stop_pulling()
	if(!bot_aboard_shuttle(canister))
		bot_log(bot, "HIJACK: [canister] is waiting in [get_area_name(canister, TRUE)] for the shuttle")
		return
	bot_log(bot, "HIJACK: [canister] is aboard, in [get_area_name(canister, TRUE)]")
	log_game("BOT HIJACK: [key_name(bot.owner)] has a plasma canister aboard the shuttle")

/datum/bot_goal/sabotage_plasma/hijack/on_give_up(datum/bot_brain/bot)
	bot.owner.stop_pulling()

/// Suited, breathing from its tank, the valve open, back a few steps, and the lighter in.
/datum/bot_goal/sabotage_plasma/hijack_fire
	doing = "taking the shuttle"
	on_internals = TRUE //its tank stays open through it (emergency_internals())

/// Suit on, valve open, the lighter in, then away to the far end.
/datum/bot_goal/sabotage_plasma/hijack_fire/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/sabotage/S = new
	// No steps back to throw from: in its fire suit it needn't, and on a full shuttle the walk to a throwing spot stuck and the lighter never
	// went in (batch hj9, the valve open)
	var/datum/bot_step/move_to/far_end = new
	far_end.step_target = bot_shuttle_far_end(canister)
	S.steps = list(new /datum/bot_step/hijack_suit_up(), new /datum/bot_step/move_to(), new /datum/bot_step/paced/sabotage_open_canister/now(src),
		new /datum/bot_step/paced/sabotage_light_it(src))
	// Then away to the far end while it burns: a fire suit and hardhat cut the heat but don't make it immune, and both hijackers who lit the
	// cabin in batch hj10 died of burns stood by the canister (166 and 192 burn)
	if(far_end.step_target)
		S.steps += far_end
	return list(S)

/// The shuttle floor furthest from what's burning.
/proc/bot_shuttle_far_end(atom/from)
	var/obj/docking_port/mobile/emergency/E = SSshuttle.emergency
	if(!E?.shuttle_areas || !from)
		return null
	var/turf/best
	var/best_dist = 0
	for(var/area/A in E.shuttle_areas)
		for(var/turf/open/floor/T in A)
			if(is_blocked_turf(T, TRUE))
				continue
			var/d = get_dist(T, from)
			if(d > best_dist)
				best = T
				best_dist = d
	return best

/datum/bot_goal/sabotage_plasma/hijack_fire/on_success(datum/bot_brain/bot)
	bot.hijack_lit = TRUE
	bot_log(bot, "HIJACK: the shuttle's alight, [length(bot_shuttle_loyalists())] loyal aboard")
	log_game("BOT HIJACK: [key_name(bot.owner)] set the shuttle alight, [length(bot_shuttle_loyalists())] loyal aboard")
	bot_tally("shuttles set alight")

/// An open valve counts as lit: the fight's the same.
/datum/bot_goal/sabotage_plasma/hijack_fire/on_give_up(datum/bot_brain/bot)
	if(!QDELETED(canister) && canister.valve_open)
		bot.hijack_lit = TRUE

/// The fire suit and helmet on, and its tank: the cabin's about to be a furnace.
/datum/bot_step/hijack_suit_up/execute(datum/bot_brain/bot)
	var/mob/living/carbon/human/H = bot.owner
	var/obj/item/clothing/suit/fire/suit = locate() in H.GetAllContents()
	if(suit && H.wear_suit != suit && !bot.wear(suit, ITEM_SLOT_OCLOTHING))
		return GOAL_STEP_FAIL
	var/obj/item/clothing/head/hardhat/red/hat = locate() in H.GetAllContents()
	if(hat && H.head != hat && !istype(H.head, /obj/item/clothing/head/helmet/space) && !bot.wear(hat, ITEM_SLOT_HEAD))
		return GOAL_STEP_FAIL
	if(!bot.internals_on_for_work()) //goals/refill_internals.dm: the mask on and the tank open
		bot_log(bot, "HIJACK: nothing to breathe from")
		return GOAL_STEP_FAIL
	bot.hijack_kitted = TRUE
	return GOAL_STEP_SUCCESS

/// Opened as soon as it's there: everybody's watching, and it no longer matters.
/datum/bot_step/paced/sabotage_open_canister/now/start(datum/bot_brain/bot)
	. = ..()
	waiting_since = -INFINITY

// ---------------------------------------------------------------------------------------------
// Security's side: the shuttle doors, once it's docked
// ---------------------------------------------------------------------------------------------

/// An officer aboard a docked shuttle stands by its airlock rather than sit down: whoever comes aboard comes past it (a canister in tow
/// is the defenders' call, apex/defenders.dm). One officer to a door.
GLOBAL_LIST_EMPTY(bot_shuttle_guards)

/// The tile just inside one of the docked shuttle's boarding airlocks that no other officer holds: where an officer stands aboard.
/// Bot Shift night25 crew 100: any airlock aboard would do and the first open tile about it was taken; the birdboat docked turned a
/// quarter, and the first one about its bridge door (command access) was inside the bridge. The officer had no way in and gave the
/// walk up four times. Now a boarding airlock only, the tile in past it, and two walks there that never arrive end it.
/datum/bot_brain/proc/shuttle_guard_spot()
	var/obj/docking_port/mobile/emergency/E = SSshuttle.emergency
	if(!E?.shuttle_areas || !is_security_job() || is_bot_traitor())
		return null
	if(shuttle_guard_walks >= 2) //no way to its post: the door's another officer's to take, and it sits down
		for(var/door_ref in GLOB.bot_shuttle_guards)
			if(GLOB.bot_shuttle_guards[door_ref] == src)
				GLOB.bot_shuttle_guards -= door_ref
				bot_log(src, "no way to my post by the shuttle's door: taking a seat")
		return null
	for(var/area/A in E.shuttle_areas)
		for(var/obj/machinery/door/airlock/D in A)
			var/inward = bot_shuttle_boarding_dir(D, E.shuttle_areas)
			if(!inward || shuttle_entrance_held(D))
				continue
			var/turf/T = bot_shuttle_inside_tile(D, inward, E.shuttle_areas)
			if(T)
				GLOB.bot_shuttle_guards[REF(D)] = src
				return T
	return null

/// Whether another officer, up and about, holds D or an airlock beside it: a pair side by side is one way in, and one officer's.
/datum/bot_brain/proc/shuttle_entrance_held(obj/machinery/door/airlock/D)
	for(var/obj/machinery/door/airlock/beside in range(1, D))
		var/datum/bot_brain/other = GLOB.bot_shuttle_guards[REF(beside)]
		if(other && other != src && !QDELETED(other.owner) && other.owner.stat == CONSCIOUS)
			return TRUE
	return FALSE

/// The way in from a shuttle airlock that boards it (the dock outside it: a floor off the shuttle, not space), or null for one
/// inside it or out to space.
/proc/bot_shuttle_boarding_dir(obj/machinery/door/airlock/D, list/shuttle_areas)
	for(var/dir in GLOB.cardinals)
		var/turf/out = get_step(D, dir)
		if(out && !shuttle_areas[out.loc] && !isspaceturf(out) && !isclosedturf(out))
			return turn(dir, 180)
	return null

/// The first tile in from a boarding airlock D, past the inner airlock and the chamber between if it has them: open, aboard and clear,
/// or null.
/proc/bot_shuttle_inside_tile(obj/machinery/door/airlock/D, inward, list/shuttle_areas)
	var/turf/T = get_turf(D)
	for(var/i in 1 to 4)
		T = get_step(T, inward)
		if(!isopenturf(T) || !shuttle_areas[T.loc])
			return null
		if(locate(/obj/machinery/door) in T) //the inner airlock
			continue
		var/turf/next = get_step(T, inward)
		if(next && (locate(/obj/machinery/door) in next)) //the chamber between the two
			continue
		return is_blocked_turf(T, TRUE) ? null : T
	return null
