// A xenomorph nest on the station (the gaps list of 2026-11-29: antagonists with no crew response). The crew fought a xeno that went
// for them (goals/monster_response.dm), but the nest it left grew unchecked: eggs, resin walls, weed nodes. What the crew does about one:
//
//  - whoever comes across it calls it in, once between all of them
//  - Security, and anybody brave with a proper weapon, clears it: the eggs first (each one a facehugger waiting), then the weed nodes
//    (the weeds die back without them), then the resin, a hit at a time with what it's carrying
//  - not with a xeno about: that's a fight first (notice_monsters())
//
// Entry points: the clear_xeno_nest duty and the call-in that goes before it.

GLOBAL_LIST_INIT(bot_xeno_nest_types, typecacheof(list(/obj/structure/alien/egg, /obj/structure/alien/weeds/node, /obj/structure/alien/resin)))
/// Nest piece (REF) -> when the nest it's part of was last called in
GLOBAL_LIST_EMPTY(bot_xeno_nest_called)

/// How much clearing this first: eggs, then nodes, then resin.
/proc/bot_xeno_nest_rank(obj/structure/S)
	if(istype(S, /obj/structure/alien/egg))
		var/obj/structure/alien/egg/E = S
		return E.status == "burst" ? 0 : 3 //BURST, #undef'd after aliens.dm
	if(istype(S, /obj/structure/alien/weeds/node))
		return 2
	return 1

/// The nest pieces in sight, best to clear first: list, empty if none.
/datum/bot_brain/proc/xeno_nest_in_sight()
	. = list()
	for(var/obj/structure/S in view(7, owner))
		if(!is_type_in_typecache(S, GLOB.bot_xeno_nest_types) || !bot_xeno_nest_rank(S))
			continue
		if(!gym_run && !is_station_level(S.z))
			continue
		. += S

/datum/bot_duty/clear_xeno_nest
	name = "clearing a xeno nest"
	tier = BOT_DUTY_URGENT
	priority = 30
	interval_min = 20
	interval_max = 50

/// The duty "clearing a xeno nest" (bot_duties.dm): asked while the bot is idle, every 2 s to 5 s. Starts the goal when there is
/// something to do and returns TRUE if it did.
/datum/bot_duty/clear_xeno_nest/try_start(datum/bot_brain/bot)
	if(bot.state != BOT_STATE_WANDER || bot.gone_loud() || bot.is_bot_traitor())
		return FALSE
	var/list/nest = bot.xeno_nest_in_sight()
	if(!length(nest))
		return FALSE
	for(var/mob/living/M as anything in bot_refresh_monsters())
		if(istype(M, /mob/living/carbon/alien) && get_dist(M, bot.owner) <= 9)
			return FALSE //the xeno first
	var/obj/structure/first = nest[1]
	var/where = get_area_name(first, TRUE)
	if(world.time > GLOB.bot_xeno_nest_called[where] && bot.has_headset() && !bot.gym_scripted)
		GLOB.bot_xeno_nest_called[where] = world.time + 3 MINUTES
		bot_say(bot.owner, ";[pick("There's a xeno nest in [where]! Eggs and all.", "Xeno nest, [where]. Security!", "Alien eggs in [where]!")]")
		bot_log(bot, "XENONEST: called in a nest in [where]")
		bot_tally("xeno nests called in")
	var/obj/item/W = bot.mischief_weapon() //goals/greytide.dm: the best thing it's carrying to hit with
	if(!W || !(bot.is_security_job() || bot.nerve >= 0.6 || bot.playstyle == BOT_STYLE_HUNTER))
		return FALSE
	return bot.assign_goal(new /datum/bot_goal/clear_xeno_nest(first))

/datum/bot_goal/clear_xeno_nest
	lawful = TRUE
	doing = "clearing a xeno nest"
	var/cleared = 0

/datum/bot_goal/clear_xeno_nest/New(obj/structure/S)
	. = ..()
	target = S

/// The ways of going about "clearing a xeno nest", tried in order (bot_goals.dm); built from: staged.
/datum/bot_goal/clear_xeno_nest/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/// The work of "clearing a xeno nest", a stage (step.stage) a call: returns step.again() to come back in a moment,
/// GOAL_STEP_SUCCESS or GOAL_STEP_FAIL.
/datum/bot_goal/clear_xeno_nest/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	if(H.incapacitated())
		return GOAL_STEP_FAIL
	var/obj/structure/S = target
	if(QDELETED(S) || !bot_xeno_nest_rank(S))
		// The next piece in sight, eggs first; done when there's none
		var/list/nest = bot.xeno_nest_in_sight()
		if(!length(nest) || cleared >= 30)
			if(cleared)
				bot_log(bot, "XENONEST: cleared [cleared] in [get_area_name(H, TRUE)]")
				bot_say(H, pick("Nest's cleared.", "That's the last of the eggs.", "Nest's gone."))
			return cleared ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL
		var/obj/structure/best
		var/best_score
		for(var/obj/structure/each in nest)
			var/score = bot_xeno_nest_rank(each) * 20 - get_dist(H, each)
			if(!best || score > best_score)
				best = each
				best_score = score
		target = S = best
		step.tries = 0
	var/obj/item/W = bot.mischief_weapon()
	if(!W)
		return GOAL_STEP_FAIL
	if(!H.Adjacent(S))
		if(++step.tries > 12)
			return GOAL_STEP_FAIL
		bot.pursue(S, "follow", force = TRUE)
		return step.again(bot, 8)
	bot.stop_pursuit()
	if(!bot.ready_in_hand(W) || !bot.wield_for_swing(W)) //bot_fighting.dm: both hands on a fire axe
		return GOAL_STEP_FAIL
	var/integrity_before = S.obj_integrity
	bot.use_item_on(W, S, TRUE)
	H.changeNext_move(CLICK_CD_MELEE)
	if(QDELETED(S) || !bot_xeno_nest_rank(S))
		cleared++
		bot_tally("xeno nest pieces cleared")
	else if(S.obj_integrity >= integrity_before && ++step.actions > 40)
		return GOAL_STEP_FAIL //nothing it has touches it
	return step.again(bot, CLICK_CD_MELEE)
