// The death factory (capstone 2 of CAPSTONE_SCOPE_2026-11-29, the user's "infinite disposal pipe machines/conveyor belts rooms of death as
// a traitor, capturing and throwing players in it"). On both maps every bin's pipes end on the disposal room's conveyor, and the conveyor
// runs into a recycler; with its safety sensors burnt out by an emag (recycler emag_act()) the recycler crushes whoever rides into it.
// That's the station's own death trap, and a traitor who knows the station builds on it:
//
//  1. To the disposal room unseen, the emag on the recycler: the trap's set (deathtrap_ready).
//  2. From then on anybody it has at its mercy, alone, goes in a bin: somebody knocked flat, stunned, or in cuffs, dragged to the nearest
//     bin, stuffed in and flushed (stuff_in_bin, goals/disposals.dm). A body too, as before.
//
// The crew's side is the existing one: anybody who sees somebody alive stuffed in a bin calls it in (bot_witness.dm), and a recycler's
// sparks and sensors are there for an engineer to find.
//
// Entry points: /datum/bot_sabotage/deathtrap (goals/sabotage.dm picks it); deathtrap_victim() is asked by goals/disposals.dm, and
// try_deathtrap_on() by the brain's combat (bot_brain.dm) once the trap's set.

/datum/bot_brain
	/// The disposal room's recycler is emagged by this traitor: the bins kill now
	var/deathtrap_ready = FALSE

/// The station's disposal recycler, not yet emagged, on this level.
/proc/bot_station_recycler(z)
	for(var/obj/machinery/recycler/R in GLOB.machines)
		if(R.z == z && !(R.obj_flags & EMAGGED) && !(R.stat & BROKEN))
			return R
	return null

/// The disposal room's recycler emagged, so the bins kill: the traitor's death factory.
/datum/bot_sabotage/deathtrap
	id = "deathtrap"
	name = "a death trap in the disposals"

/// 0 once it's done, with no recycler left to emag, or with no emag and no crystals for one; the cruel (temper) and the janitors and cargo crew are likelier.
/datum/bot_sabotage/deathtrap/weight(datum/bot_brain/bot)
	if(bot.deathtrap_ready || !bot_station_recycler(bot.my_z()))
		return 0
	if(!bot.find_carried_tool(/obj/item/card/emag) && !bot.can_buy_from_uplink(/obj/item/card/emag))
		return 0
	. = 1
	if(bot.temper >= 0.6)
		. += 2 //the cruel sort
	if(bot.work_role() in list("Janitor", "Cargo Technician", "Quartermaster", "Assistant"))
		. += 1 //knows the disposal room

/// The goal for the nearest unemagged recycler.
/datum/bot_sabotage/deathtrap/start(datum/bot_brain/bot)
	var/obj/machinery/recycler/R = bot_station_recycler(bot.my_z())
	return R ? bot.assign_goal(new /datum/bot_goal/emag_recycler(R)) : FALSE

/datum/bot_goal/emag_recycler
	doing = "on an errand"
	breaks_in = TRUE //the disposal room's Cargo's
	/// Seconds it's waited for the room to empty.
	var/waited = 0

/datum/bot_goal/emag_recycler/New(obj/machinery/recycler/R)
	. = ..()
	target = R

/datum/bot_goal/emag_recycler/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/// Buys the emag if it has none, goes to the recycler, waits up to 30 seconds for the room to clear, swipes. Sets deathtrap_ready.
/datum/bot_goal/emag_recycler/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	var/obj/machinery/recycler/R = target
	if(QDELETED(R))
		return GOAL_STEP_FAIL
	if(R.obj_flags & EMAGGED)
		bot.deathtrap_ready = TRUE
		return GOAL_STEP_SUCCESS
	var/obj/item/card/emag/E = bot.find_carried_tool(/obj/item/card/emag)
	if(!E)
		if(++step.tries > 1 || !bot.buy_from_uplink(/obj/item/card/emag))
			return GOAL_STEP_FAIL
		return step.again(bot, 1 SECONDS)
	if(!H.Adjacent(R))
		return step.go_to(bot, R)
	// Nobody to see it done (goals/traitor.dm watched_by_anyone()), or it gets on with it after a while
	if(bot.watched_by_anyone() && waited < 30)
		waited++
		return step.again(bot, 1 SECONDS)
	if(!bot.ready_in_hand(E))
		return GOAL_STEP_FAIL
	bot.human_pause(R)
	bot.use_tool_on(E, R) //recycler emag_act(): the safety sensors burnt out
	if(!(R.obj_flags & EMAGGED))
		return GOAL_STEP_FAIL
	bot.deathtrap_ready = TRUE
	bot.stash_stolen(E)
	GLOB.bot_sabotage_log += "deathtrap by [H.real_name] at [get_area_name(R, TRUE)]"
	bot_log(bot, "SABOTAGE: emagged [R] in [get_area_name(R, TRUE)] - the bins kill now")
	bot.telemetry_event("sabotage", list("act" = "deathtrap", "area" = get_area_name(R, TRUE)))
	bot_tally("recyclers emagged")
	return GOAL_STEP_SUCCESS

/// Somebody at its mercy, for the death trap: down, stunned or cuffed, alive, close, and nobody about to see.
/datum/bot_brain/proc/deathtrap_victim()
	if(!deathtrap_ready || !is_bot_traitor())
		return null
	for(var/mob/living/carbon/human/H in view(6, owner))
		if(H == owner || H.stat == DEAD || !isturf(H.loc) || H.buckled || on_my_side(H))
			continue
		if(!(H.incapacitated() || H.handcuffed || H.IsParalyzed() || H.IsUnconscious()))
			continue
		if(watched_by_anyone(list(H))) //the one going in sees it, and that's no witness to anybody else
			return null
		return H
	return null

/// Whether its uplink sells this and it has the crystals for it, without buying it.
/datum/bot_brain/proc/can_buy_from_uplink(item_path)
	var/datum/component/uplink/U = traitor_uplink()
	if(!U)
		return FALSE
	for(var/category in U.uplink_items)
		for(var/item_name in U.uplink_items[category])
			var/datum/uplink_item/I = U.uplink_items[category][item_name]
			if(I.item == item_path && U.telecrystals >= I.cost && I.limited_stock != 0)
				return TRUE
	return FALSE

/// In a fight with somebody now down, stunned or cuffed, nobody else about: the fight's off and they're binned. TRUE if it's on that (or the fight was called off for it).
/datum/bot_brain/proc/try_deathtrap_on(mob/living/carbon/human/H)
	if(!is_bot_traitor() || H.stat == DEAD || !isturf(H.loc) || H.buckled)
		return FALSE
	if(!(H.stat != CONSCIOUS || H.handcuffed || H.IsParalyzed() || H.IsUnconscious() || !(H.mobility_flags & MOBILITY_STAND)))
		return FALSE
	if(watched_by_anyone(list(H)))
		return FALSE
	// A fight that broke into a goal (a traitor_kill's strike) goes back to that goal once it's off, and assign_goal() turns the bin down
	// with a goal on: disengaged and turned down, the fight went on with nobody to fight, a runtime three times in half a second (Bot
	// Shift fin1205c run3, Perry Nakata). The goal it's on sees to them.
	if(current_goal)
		return FALSE
	var/obj/machinery/disposal/bin/B = bin_for(H) //goals/disposals.dm
	if(!B)
		return FALSE
	disengage_combat("into the trap with them")
	bot_log(src, "DEATHTRAP: [H] is down - into [B] with them")
	if(!assign_goal(new /datum/bot_goal/stuff_in_bin(H, B)))
		bot_log(src, "DEATHTRAP: couldn't start on binning [H]")
		return TRUE //the fight's off either way: handle_combat() has no attacker to go on with
	bot_tally("deathtrap victims binned")
	return TRUE
