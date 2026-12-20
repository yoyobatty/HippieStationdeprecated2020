// Pulling somebody who's down out of a fight that's still going on (crew night, 2026-12-20).
//
// A crewmember who saw somebody hit stepped in, ran, or shouted. Whoever was already on the floor next to it lay there for the next blow,
// the next stray and the next boot, until it was over and the doctors came. Somebody who'd rather not fight can still do something: while
// the one with the toolbox has their hands full with somebody else, take hold of the one on the floor and get them round the corner.
//
// Only with somebody else on their feet keeping the attacker busy. Walking up to take the body from under their hands is how there are two.
//
// Entry point: try_drag_clear(), from on_saw_violence() (bot_witness.dm).

#define BOT_DRAG_SKILL 0.35
/// How far off it'll come from, and how far from the fight is far enough
#define BOT_DRAG_REACH 6
#define BOT_DRAG_CLEAR 6

/datum/bot_goal/carry_casualty/drag_clear
	doing = "getting somebody out of a fight"
	var/mob/living/carbon/human/foe

/datum/bot_goal/carry_casualty/drag_clear/New(mob/living/carbon/human/H, turf/spot, mob/living/carbon/human/assailant)
	..()
	foe = assailant

/datum/bot_goal/carry_casualty/drag_clear/resolve_target(datum/bot_brain/bot)
	var/mob/living/carbon/human/H = target
	if(QDELETED(H) || H.stat == DEAD || !isturf(H.loc) || !drop_spot)
		target = null

/datum/bot_goal/carry_casualty/drag_clear/get_strategies(datum/bot_brain/bot)
	. = ..()
	var/datum/bot_strategy/S = .[1]
	S.steps[length(S.steps)] = new /datum/bot_step/out_of_the_fight()

/// Round the corner with them: on to Medbay if they're out cold, or a call for a doctor and their hand off them.
/datum/bot_step/out_of_the_fight/execute(datum/bot_brain/bot)
	var/mob/living/carbon/human/H = bot.current_goal?.target
	if(QDELETED(H) || bot.owner.pulling != H)
		return GOAL_STEP_FAIL
	bot_log(bot, "got [H] clear of the fight")
	bot_tally("dragged somebody clear of a fight")
	var/turf/medbay = H.stat == UNCONSCIOUS && bot.medbay_drop_spot() //goals/security_medevac.dm
	if(medbay)
		bot.continue_goal_chain(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, assign_goal), new /datum/bot_goal/carry_casualty(H, medbay)))
		return GOAL_STEP_SUCCESS
	bot.owner.stop_pulling()
	bot.call_help_for(H, ";Medical! [H.first_name()]'s hurt, I've got them out of it to [get_area_name(H, TRUE)]!") //goals/carry_casualty.dm
	bot_say(bot.owner, pick("You're alright, I've got you.", "Stay down, stay here.", "Okay, we're out of it."))
	return GOAL_STEP_SUCCESS

/// assailant has just hit victim in front of it. TRUE if it's gone for somebody else who's on the floor there.
/datum/bot_brain/proc/try_drag_clear(mob/living/carbon/human/assailant, mob/living/carbon/human/victim)
	if(!skill_at_least(BOT_DRAG_SKILL) || (state != BOT_STATE_WANDER && !(state == BOT_STATE_GOAL && bot_goal_can_wait(current_goal))))
		return FALSE
	if(bot_is_subdued_or_down(victim)) //nobody left to keep them busy
		bot_log_verbose(src, "leaving whoever's down by [assailant] - [victim] isn't on their feet either")
		return FALSE
	var/mob/living/carbon/human/best
	for(var/mob/living/carbon/human/H in view(BOT_DRAG_REACH, owner))
		if(H == owner || H == assailant || H == victim || H.stat == DEAD || H.pulledby || H.buckled || !bot_down_and_hurt(H))
			continue
		if(get_dist(H, assailant) > 3 || bot_is_wanted(H) || bot_is_fair_game(H) || taken_by_another(H))
			continue
		if(!best || get_dist(owner, H) < get_dist(owner, best))
			best = H
	if(!best || !can_walk_lawfully_to(best))
		return FALSE
	bot_tally("saw somebody down beside a fight")
	var/turf/spot = clear_of(assailant, best)
	if(!spot)
		return FALSE
	if(state == BOT_STATE_GOAL)
		drop_goals("[best] is down next to [assailant]")
	if(!assign_goal(new /datum/bot_goal/carry_casualty/drag_clear(best, spot, assailant)))
		return FALSE
	bot_log(src, "getting [best] away from [assailant] while [victim] has their attention")
	bot_say(owner, pick("I've got [best.first_name()]!", "Getting [best.first_name()] out of here!", "Keep them busy!"))
	return TRUE

/proc/bot_is_subdued_or_down(mob/living/carbon/human/H)
	return H.stat != CONSCIOUS || !(H.mobility_flags & MOBILITY_STAND)

/// The nearest floor to casualty that's far enough from foe, out of their sight if there is any
/datum/bot_brain/proc/clear_of(mob/living/foe, mob/living/casualty)
	var/list/seen = view(BOT_SIGHT_RANGE, foe)
	var/list/turf/spots = list()
	for(var/turf/open/T in range(10, casualty))
		var/away = get_dist(T, foe)
		if(away < BOT_DRAG_CLEAR || isspaceturf(T) || is_blocked_turf(T, TRUE))
			continue
		spots[T] = get_dist(T, casualty) + ((T in seen) ? 5 : 0)
	sortTim(spots, GLOBAL_PROC_REF(cmp_numeric_asc), TRUE)
	for(var/i in 1 to min(5, length(spots)))
		var/turf/T = spots[min(length(spots), i * i)]
		if(can_walk_lawfully_to(T))
			return T
	return null
