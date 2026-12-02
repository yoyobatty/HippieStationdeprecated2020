// Goliath hide plates, the miner's armour upgrade (the user's ask, 2026-11-30: "miners should also try to upgrade their mechs when
// possible"). A goliath killed, its hide cut off it with the survival knife (butchering: harm intent, the knife on the body, a few seconds),
// and the hide strapped onto the Ripley (armor_plate.dm: up to three, melee 10, bullet and laser 5 each) or, on foot, onto the explorer
// suit (up to three, melee 10 each). A pilot gets out of the mech for it and back in after, as a player does.
//
// How a bot comes to do this: the mining duty on Lavaland (goals/mining.dm try_start()) asks try_goliath_plates() every ten seconds or so,
// before the mech miner's work and the walk to the next face; it starts the goal when a dead goliath is in sight with its hide on it.

/datum/bot_brain
	var/next_plates_look = 0

/// What a hide would go on: the Ripley it's piloting (or came down in), else the explorer suit it wears, while either has room for one
/datum/bot_brain/proc/plate_wanted()
	var/obj/mecha/working/ripley/R = in_mech()
	if(istype(R) && !QDELETED(R))
		var/datum/component/armor_plate/C = R.GetComponent(/datum/component/armor_plate)
		if(C && C.amount < C.maxamount)
			return R
	var/obj/item/clothing/suit/S = owner.wear_suit
	if(istype(S))
		var/datum/component/armor_plate/C = S.GetComponent(/datum/component/armor_plate)
		if(C && C.amount < C.maxamount && C.upgrade_item == /obj/item/stack/sheet/animalhide/goliath_hide)
			return S
	return null

/// Something sharp that butchers: the survival knife a miner carries, or failing that the pick (slow, and it barely works)
/datum/bot_brain/proc/butchering_tool()
	for(var/obj/item/I in owner.GetAllContents())
		var/datum/component/butchering/B = I.GetComponent(/datum/component/butchering)
		if(B?.butchering_enabled && !istype(I, /obj/item/pickaxe))
			return I
	return find_carried_tool(/obj/item/pickaxe)

/// A dead goliath in sight with its hide still on it, and something for the hide to go on, and nothing else about. TRUE if it's off to do it.
/datum/bot_brain/proc/try_goliath_plates()
	if(world.time < next_plates_look || !(on_lavaland() || gym_run) || state == BOT_STATE_COMBAT)
		return FALSE
	next_plates_look = world.time + 10 SECONDS
	if(fauna_close(6) || bot_storm_over(owner.z))
		return FALSE
	var/atom/fit_on = plate_wanted()
	if(!fit_on || !butchering_tool())
		return FALSE
	var/turf/here = get_turf(owner)
	var/mob/living/simple_animal/hostile/asteroid/goliath/best
	for(var/mob/living/simple_animal/hostile/asteroid/goliath/G in view(8, here))
		if(G.stat == DEAD && length(G.guaranteed_butcher_results) && (!best || get_dist(here, G) < get_dist(here, best)))
			best = G
	if(!best)
		return FALSE
	var/obj/item/stack/sheet/animalhide/goliath_hide/lying = locate() in range(1, best)
	if(lying)
		best = null //already cut: the hide's lying there to be had (the goal picks it up)
	return assign_goal(new /datum/bot_goal/goliath_plates(best || lying, fit_on))

/datum/bot_goal/goliath_plates
	lawful = TRUE
	braves_bad_air = TRUE //Lavaland's air, mask on
	doing = "cutting a goliath's hide off for armour"
	var/atom/source
	var/atom/fit_on
	var/obj/mecha/mech
	var/obj/item/stack/sheet/animalhide/goliath_hide/hide

/// A: the dead goliath (or the hide already lying there), on: what the hide goes on (the Ripley or the suit).
/datum/bot_goal/goliath_plates/New(atom/A, atom/on)
	. = ..()
	source = A
	fit_on = on
	target = A

/// One staged step runs the stages: start, cut, take, fit, back.
/datum/bot_goal/goliath_plates/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/// Back into the Ripley it got out of, wherever this ended.
/datum/bot_goal/goliath_plates/on_give_up(datum/bot_brain/bot)
	bot.stop_pursuit()
	// Back in the mech it got out of, wherever this ended
	if(mech && !bot.in_mech() && !QDELETED(mech) && bot.owner.Adjacent(mech))
		bot.climb_into_mech(mech)

/// One look: out of the Ripley first if it's in one, then cut the hide off, pick it up, strap it on, and back in. Something else coming ends it, leaving the hide.
/datum/bot_goal/goliath_plates/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	if(H.incapacitated())
		return step.again(bot, 1 SECONDS)
	if(bot.fauna_close(5))
		bot_log(bot, "PLATES: something else coming - leaving the hide")
		return GOAL_STEP_FAIL
	if(++step.tries > 120)
		return GOAL_STEP_FAIL
	// In the Ripley (or put in it since this started): out of it first, and the hide's for it
	if(step.stage != "back" && bot.in_mech())
		mech = bot.in_mech()
		var/datum/component/armor_plate/MC = mech.GetComponent(/datum/component/armor_plate)
		if(MC && MC.amount < MC.maxamount)
			fit_on = mech
		bot.stop_pursuit()
		if(!bot.climb_out_of_mech())
			return GOAL_STEP_FAIL
		return step.again(bot, 1 SECONDS)
	switch(step.stage)
		if("start")
			if(istype(fit_on, /obj/mecha))
				mech = fit_on
			step.stage = istype(source, /obj/item/stack/sheet/animalhide/goliath_hide) ? "take" : "cut"
			return step.again(bot, 2)
		if("cut")
			var/mob/living/simple_animal/hostile/asteroid/goliath/G = source
			if(QDELETED(G))
				step.stage = "take"
				return step.again(bot, 2)
			if(!H.Adjacent(G))
				if(!bot.pursuing_kind)
					bot.pursue(G, "follow", force = TRUE)
				return step.again(bot, 5)
			bot.stop_pursuit()
			var/obj/item/knife = bot.butchering_tool()
			if(!knife)
				return GOAL_STEP_FAIL
			bot_log(bot, "PLATES: cutting the hide off [G] with [knife]")
			var/turf/at = get_turf(G)
			bot.use_item_on(knife, G, harm = TRUE) //item_attack.dm: harm intent on a dead body with a blade that butchers, a few seconds
			source = at
			step.stage = "take"
			return step.again(bot, 1 SECONDS)
		if("take")
			var/turf/at = get_turf(source)
			hide = locate() in range(1, at)
			if(!hide)
				bot_log(bot, "PLATES: no hide came off")
				return GOAL_STEP_FAIL
			if(!H.Adjacent(hide))
				if(!bot.pursuing_kind)
					bot.pursue(hide, "follow", force = TRUE)
				return step.again(bot, 5)
			bot.stop_pursuit()
			if(!bot.try_pickup_target(hide, TRUE))
				return GOAL_STEP_FAIL
			step.stage = "fit"
			return step.again(bot, 5)
		if("fit")
			if(QDELETED(hide) || !(hide in H.GetAllContents()))
				return GOAL_STEP_FAIL
			if(QDELETED(fit_on))
				return GOAL_STEP_FAIL
			var/datum/component/armor_plate/C = fit_on.GetComponent(/datum/component/armor_plate)
			var/before = C?.amount
			if(!H.Adjacent(fit_on))
				if(!bot.pursuing_kind)
					bot.pursue(fit_on, "follow", force = TRUE)
				return step.again(bot, 5)
			bot.stop_pursuit()
			bot.use_item_on(hide, fit_on) //armor_plate.dm applyplate(): the hide on, one of three
			if(C?.amount > before)
				bot_log(bot, "PLATES: [fit_on] has [C.amount] of [C.maxamount] goliath plates now")
				bot.telemetry_event("upgrade", list("what" = "goliath plate", "on" = "[fit_on]", "plates" = C.amount))
				bot_tally("goliath plates fitted")
			step.stage = "back"
			return step.again(bot, 5)
		if("back")
			if(!mech || QDELETED(mech) || bot.in_mech())
				return GOAL_STEP_SUCCESS
			if(!H.Adjacent(mech))
				if(!bot.pursuing_kind)
					bot.pursue(mech, "follow", force = TRUE)
				return step.again(bot, 5)
			bot.stop_pursuit()
			bot.climb_into_mech(mech)
			return GOAL_STEP_SUCCESS
	return GOAL_STEP_FAIL
