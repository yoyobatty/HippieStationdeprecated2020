// A full oxygen tank out of a tank dispenser, the wall rack of big tanks in the mining outpost, EVA and the atmos bays (tank_dispenser.dm), the
// way a player takes one: up to it, the Oxygen button on its window, and the tank put on in place of the one running down. Only nuclear
// operatives (goals/nuke_ops.dm) and the supermatter's plasma run (setup_supermatter.dm) ever used one. A miner back at the outpost on an empty
// tank, with the outpost's air Lavaland's, walked past the outpost's dispenser to canisters it couldn't reach, and suffocated aboard the
// shuttle or in the EVA room (storm_after2: 9 air deaths, 8 of them on the shuttle or in the outpost).

/// How far a bot goes for a dispenser's tank, by straight distance: the room, or a few rooms over
#define BOT_TANK_DISPENSER_RANGE 30

/datum/bot_brain
	/// No dispenser tried again before this, after one that came to nothing
	var/next_dispenser_try = 0

/// The nearest tank dispenser with an oxygen tank left in it that it can walk to, or null
/datum/bot_brain/proc/find_tank_dispenser()
	if(world.time < next_dispenser_try || !can_wear_big_tank())
		return null
	var/turf/here = get_turf(owner)
	var/obj/structure/tank_dispenser/best
	for(var/obj/structure/tank_dispenser/D as anything in bot_instances_of(/obj/structure/tank_dispenser))
		if(QDELETED(D) || D.z != here?.z || D.oxygentanks <= 0 || get_dist(here, D) > BOT_TANK_DISPENSER_RANGE)
			continue
		if(gym_run && get_area(D) != get_area(owner))
			continue
		if(istype(get_area(D), /area/shuttle/syndicate))
			continue //the operatives' own
		if(best && get_dist(here, D) >= get_dist(here, best))
			continue
		if(can_walk_lawfully_to(D))
			best = D
	return best

/// Whether a big oxygen tank has somewhere to go: a suit's storage (the explorer suit's, a hardsuit's), or a free hand to carry it in.
/datum/bot_brain/proc/can_wear_big_tank()
	var/obj/item/clothing/suit/S = owner.wear_suit
	if(istype(S))
		for(var/allowed_type in S.allowed)
			if(ispath(/obj/item/tank/internals/oxygen, allowed_type))
				return TRUE
	// No suit to put it in: carried, valve open (the tank it breathes from isn't tidied away, bot_human.dm next_to_tidy()), with a hand free
	return !owner.get_active_held_item() || !owner.get_inactive_held_item()

/// Off for a dispenser's tank, if there's one in reach. TRUE if it's on its way. `suspend` keeps the goal in hand to come back to.
/datum/bot_brain/proc/try_tank_dispenser(suspend = FALSE)
	var/obj/structure/tank_dispenser/D = find_tank_dispenser()
	if(!D)
		return FALSE
	var/datum/bot_goal/tank_from_dispenser/G = new(D)
	if(suspend ? !suspend_goal_for(G) : !assign_goal(G))
		return FALSE
	bot_log(src, "a full tank out of [D] at [bot_coord(get_turf(D))]")
	return TRUE

/datum/bot_goal/tank_from_dispenser
	lawful = TRUE
	braves_bad_air = TRUE //it's for the air: a tank running down is why it's going
	never_rests = TRUE
	doing = "getting a full oxygen tank"
	var/obj/structure/tank_dispenser/dispenser

/datum/bot_goal/tank_from_dispenser/New(obj/structure/tank_dispenser/D)
	. = ..()
	dispenser = D
	target = D

/datum/bot_goal/tank_from_dispenser/resolve_target(datum/bot_brain/bot)
	target = (QDELETED(dispenser) || dispenser.oxygentanks <= 0) ? null : dispenser

/datum/bot_goal/tank_from_dispenser/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/staged())
	return list(S)

/datum/bot_goal/tank_from_dispenser/on_give_up(datum/bot_brain/bot)
	bot.next_dispenser_try = world.time + 2 MINUTES

/datum/bot_goal/tank_from_dispenser/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	if(QDELETED(dispenser) || !H.Adjacent(dispenser))
		return GOAL_STEP_FAIL
	switch(step.stage)
		if("start")
			if(dispenser.oxygentanks <= 0)
				bot_log(bot, "[dispenser] is out of oxygen tanks")
				return GOAL_STEP_FAIL
			bot.make_hand_free()
			// The window's Oxygen button (tank_dispenser.dm ui_act()): the tank comes out into a free hand
			bot.press_button(dispenser, "oxygen")
			var/obj/item/tank/internals/oxygen/tank = locate() in H.held_items
			if(!tank)
				bot_log(bot, "nothing came out of [dispenser]")
				return GOAL_STEP_FAIL
			bot_log(bot, "took [tank] out of [dispenser] ([round(tank.air_contents.return_pressure())] kPa)")
			bot_tally("tanks from a dispenser")
			step.stage = "wear"
			return step.again(bot, 5)
		if("wear")
			// On in place of the one running down, the valve as the air wants it (swap_to_fresh_tank(), refill_internals.dm)
			bot.swap_to_fresh_tank()
			return GOAL_STEP_SUCCESS
	return GOAL_STEP_FAIL

#undef BOT_TANK_DISPENSER_RANGE
